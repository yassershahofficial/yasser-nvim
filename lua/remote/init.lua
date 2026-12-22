local store = require("remote.store")
local ssh = require("remote.ssh")
local distrobox = require("remote.distrobox")

local M = {}

local handlers = {
	ssh = ssh,
	distrobox = distrobox,
}

-- { [mount_dir] = { type, alias, label, address, path, remote_dir, runtime, mount_dir, tabpage, origin_cwd } }
local active_mounts = {}

local function safe_slug(str)
	return (str:gsub("[^%w%._%-]", "_"))
end

local function make_mount_dir(conn_type, label, remote_path)
	local suffix = (remote_path and remote_path ~= "") and ("_" .. safe_slug(remote_path)) or ""
	local dir_name = safe_slug(label) .. suffix
	return vim.fn.stdpath("cache") .. "/yconnect/" .. conn_type .. "/" .. dir_name
end

local function path_inside(path, dir)
	if not path or not dir or path == "" or dir == "" then
		return false
	end
	local norm_path = vim.fs.normalize(path)
	local norm_dir = vim.fs.normalize(dir)
	return norm_path == norm_dir or vim.startswith(norm_path, norm_dir .. "/")
end

local function find_mount_for_cwd(cwd)
	cwd = cwd or vim.fn.getcwd()
	for mount_dir, info in pairs(active_mounts) do
		if path_inside(cwd, mount_dir) then
			return info
		end
	end
	return nil
end

local function effective_remote_dir(info, cwd)
	local base = info.remote_dir
	if base == nil then
		base = info.path or ""
	end

	local norm_cwd = vim.fs.normalize(cwd or vim.fn.getcwd())
	local norm_mnt = vim.fs.normalize(info.mount_dir)
	if norm_cwd == norm_mnt or not vim.startswith(norm_cwd, norm_mnt .. "/") then
		return base
	end

	local rel = norm_cwd:sub(#norm_mnt + 2)
	if rel == "" then
		return base
	end

	if base == "" or base == "~" then
		return "~/" .. rel
	elseif base == "/" then
		return "/" .. rel
	else
		return base:gsub("/+$", "") .. "/" .. rel
	end
end

local function saved_for_type(conn_type)
	local all = store.load()
	local filtered = {}
	for name, entry in pairs(all) do
		if entry.type == conn_type then
			filtered[name] = entry
		end
	end
	return filtered
end

local function parse_connect_args(fargs)
	local opts = {
		save_alias = nil,
		remove_alias = nil,
		positional = {},
	}

	local i = 1
	while i <= #fargs do
		local arg = fargs[i]
		if arg == "--save" then
			opts.save_alias = fargs[i + 1]
			i = i + 2
		elseif vim.startswith(arg, "--save=") then
			opts.save_alias = arg:sub(#"--save=" + 1)
			i = i + 1
		elseif arg == "--remove" then
			opts.remove_alias = fargs[i + 1]
			i = i + 2
		elseif vim.startswith(arg, "--remove=") then
			opts.remove_alias = arg:sub(#"--remove=" + 1)
			i = i + 1
		else
			table.insert(opts.positional, arg)
			i = i + 1
		end
	end

	return opts
end

local function open_remote_workspace(info)
	-- Reuse existing tab if this mount is already open.
	if info.tabpage and vim.api.nvim_tabpage_is_valid(info.tabpage) then
		vim.api.nvim_set_current_tabpage(info.tabpage)
		return
	end

	vim.cmd("tabnew")
	vim.cmd("tcd " .. vim.fn.fnameescape(info.mount_dir))
	info.tabpage = vim.api.nvim_get_current_tabpage()

	pcall(vim.cmd, "Neotree show dir=" .. vim.fn.fnameescape(info.mount_dir))
end

local function disconnect_one(info, force)
	-- Check for modified buffers inside this mount unless forced.
	local remote_bufs = {}
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) then
			local name = vim.api.nvim_buf_get_name(buf)
			if path_inside(name, info.mount_dir) then
				if not force and vim.bo[buf].modified then
					vim.notify(
						"Unsaved changes in " .. vim.fn.fnamemodify(name, ":t") .. ". Save or use :Ydisconnect!",
						vim.log.levels.WARN
					)
					return false
				end
				table.insert(remote_bufs, buf)
			end
		end
	end

	-- Let listeners (e.g. remote ToggleTerm) close sessions bound to this mount before unmount.
	pcall(vim.api.nvim_exec_autocmds, "User", {
		pattern = "YconnectDisconnect",
		data = info,
	})

	-- Step out of the mount directory so fusermount doesn't report "Device or resource busy".
	local fallback_dir = (info.origin_cwd and vim.fn.isdirectory(info.origin_cwd) == 1) and info.origin_cwd
		or (vim.env.HOME or "/")

	if info.tabpage and vim.api.nvim_tabpage_is_valid(info.tabpage) then
		local tab_count = #vim.api.nvim_list_tabpages()
		vim.api.nvim_set_current_tabpage(info.tabpage)
		pcall(vim.cmd, "Neotree close")
		pcall(vim.cmd, "tcd " .. vim.fn.fnameescape(fallback_dir))
		if tab_count > 1 then
			pcall(vim.cmd, "tabclose!")
		end
	end

	if path_inside(vim.fn.getcwd(), info.mount_dir) then
		pcall(vim.cmd, "cd " .. vim.fn.fnameescape(fallback_dir))
	end

	for _, buf in ipairs(remote_bufs) do
		if vim.api.nvim_buf_is_valid(buf) then
			pcall(vim.api.nvim_buf_delete, buf, { force = true })
		end
	end

	active_mounts[info.mount_dir] = nil

	local handler = handlers[info.type]
	if handler then
		handler.unmount(info.mount_dir, { sync = false }, function(ok, err)
			if ok then
				vim.notify("Disconnected: " .. info.type .. ":" .. info.label, vim.log.levels.INFO)
			else
				vim.notify("Ydisconnect warning (" .. info.label .. "): " .. tostring(err), vim.log.levels.WARN)
			end
		end)
	end

	return true
end

local function cmd_yconnect(cmd_opts)
	local parsed = parse_connect_args(cmd_opts.fargs)

	if parsed.remove_alias then
		if store.remove(parsed.remove_alias) then
			vim.notify("Removed saved remote: " .. parsed.remove_alias, vim.log.levels.INFO)
		else
			vim.notify("Saved remote not found: " .. parsed.remove_alias, vim.log.levels.WARN)
		end
		return
	end

	local pos = parsed.positional

	-- Per-backend listing: `:Yconnect ssh list` or `:Yconnect distrobox list`
	if pos[1] and handlers[pos[1]] and pos[2] == "list" and not parsed.save_alias then
		local handler = handlers[pos[1]]
		if handler.list then
			handler.list(saved_for_type(pos[1]))
		end
		return
	end

	local conn_type, target_arg, remote_path

	-- Support shorthand: `:Yconnect user-laptop2 [override_path]`
	if pos[1] and not handlers[pos[1]] then
		local saved = store.get(pos[1])
		if saved then
			conn_type = saved.type
			target_arg = pos[1]
			remote_path = pos[2]
		end
	end

	if not conn_type then
		conn_type = pos[1]
		target_arg = pos[2]
		remote_path = pos[3]
	end

	local handler = conn_type and handlers[conn_type]
	if not handler or not target_arg then
		vim.notify(
			"Usage: :Yconnect <ssh|distrobox> <target|alias|list> [remote_path] [--save <alias> | --remove <alias>]",
			vim.log.levels.WARN
		)
		return
	end

	local saved = store.get(target_arg)
	if saved and saved.type ~= conn_type then
		saved = nil
	end
	local address = saved and saved.address or target_arg
	local resolved_path = remote_path or (saved and saved.path) or ""
	local alias = parsed.save_alias or (saved and target_arg) or nil
	local label = alias or address

	if parsed.save_alias == "" then
		vim.notify("Provide an alias name after --save", vim.log.levels.WARN)
		return
	end

	local mount_dir = make_mount_dir(conn_type, label, resolved_path)
	if active_mounts[mount_dir] then
		open_remote_workspace(active_mounts[mount_dir])
		return
	end

	local origin_cwd = vim.fn.getcwd()
	local target_display = resolved_path ~= "" and (address .. ":" .. resolved_path) or address
	vim.notify("Connecting (" .. conn_type .. ") to " .. target_display .. "...", vim.log.levels.INFO)

	handler.mount({
		address = address,
		path = resolved_path,
		mount_dir = mount_dir,
	}, function(ok, err, meta)
		if not ok then
			vim.notify("Yconnect failed: " .. tostring(err), vim.log.levels.ERROR)
			return
		end

		meta = meta or {}
		local info = {
			type = conn_type,
			alias = alias,
			label = label,
			address = address,
			path = resolved_path,
			remote_dir = meta.remote_dir ~= nil and meta.remote_dir or resolved_path,
			runtime = meta.runtime,
			mount_dir = mount_dir,
			origin_cwd = origin_cwd,
		}
		active_mounts[mount_dir] = info

		-- Only save the alias once the connection actually worked.
		if parsed.save_alias then
			store.set(parsed.save_alias, {
				type = conn_type,
				address = address,
				path = resolved_path,
			})
			vim.notify("Saved remote alias: " .. parsed.save_alias .. " -> " .. address, vim.log.levels.INFO)
		end

		open_remote_workspace(info)
		vim.notify("Connected: " .. conn_type .. ":" .. label, vim.log.levels.INFO)
	end)
end

local function cmd_ydisconnect(cmd_opts)
	local args = cmd_opts.fargs
	local force = cmd_opts.bang

	if next(active_mounts) == nil then
		vim.notify("No active remote connections.", vim.log.levels.INFO)
		return
	end

	-- `:Ydisconnect` -> current tab's mount, or the only active mount
	if #args == 0 then
		local current = find_mount_for_cwd()
		if current then
			disconnect_one(current, force)
			return
		end
		local list = vim.tbl_values(active_mounts)
		if #list == 1 then
			disconnect_one(list[1], force)
			return
		end
		vim.notify("Multiple active remotes. Specify: :Ydisconnect <type> [alias]", vim.log.levels.WARN)
		return
	end

	local arg1, arg2 = args[1], args[2]
	local targets = {}

	if handlers[arg1] then
		for _, info in pairs(active_mounts) do
			if info.type == arg1 and (not arg2 or info.label == arg2 or info.address == arg2) then
				table.insert(targets, info)
			end
		end
	else
		-- `:Ydisconnect user-laptop2`
		for _, info in pairs(active_mounts) do
			if info.label == arg1 or info.address == arg1 then
				table.insert(targets, info)
			end
		end
	end

	if #targets == 0 then
		vim.notify("No matching active remote connection found.", vim.log.levels.WARN)
		return
	end

	for _, info in ipairs(targets) do
		disconnect_one(info, force)
	end
end

local function complete_yconnect(arglead, cmdline)
	local parts = vim.split(cmdline, "%s+", { trimempty = true })
	local trailing_space = cmdline:match("%s$") ~= nil
	local idx = trailing_space and #parts or (#parts - 1)

	local items = {}
	if idx == 1 then
		vim.list_extend(items, vim.tbl_keys(handlers))
		vim.list_extend(items, store.names())
		vim.list_extend(items, { "--remove" })
	elseif idx == 2 then
		if parts[2] == "--remove" then
			vim.list_extend(items, store.names())
		elseif handlers[parts[2]] then
			table.insert(items, "list")
			vim.list_extend(items, store.names(parts[2]))
			if parts[2] == "ssh" then
				vim.list_extend(items, store.ssh_config_hosts())
			elseif parts[2] == "distrobox" then
				vim.list_extend(items, distrobox.list_containers())
			end
		else
			vim.list_extend(items, { "--save" })
		end
	else
		vim.list_extend(items, { "--save", "--remove" })
	end

	local seen = {}
	local out = {}
	for _, item in ipairs(items) do
		if not seen[item] and vim.startswith(item, arglead) then
			seen[item] = true
			table.insert(out, item)
		end
	end
	return out
end

local function complete_ydisconnect(arglead, cmdline)
	local parts = vim.split(cmdline, "%s+", { trimempty = true })
	local trailing_space = cmdline:match("%s$") ~= nil
	local idx = trailing_space and #parts or (#parts - 1)

	local seen = {}
	local items = {}
	local function add(v)
		if v and not seen[v] then
			seen[v] = true
			table.insert(items, v)
		end
	end

	for _, info in pairs(active_mounts) do
		if idx == 1 then
			add(info.type)
			add(info.label)
		elseif idx == 2 and info.type == parts[2] then
			add(info.label)
		end
	end

	return vim.tbl_filter(function(item)
		return vim.startswith(item, arglead)
	end, items)
end

function M.current(cwd)
	return find_mount_for_cwd(cwd)
end

function M.terminal_spec(cwd)
	local info = find_mount_for_cwd(cwd)
	if not info then
		return nil
	end

	local handler = handlers[info.type]
	if not handler or not handler.terminal_cmd then
		return nil
	end

	local dir = effective_remote_dir(info, cwd)
	return {
		key = info.mount_dir,
		name = info.type .. ":" .. info.label,
		cmd = handler.terminal_cmd(info, dir),
		-- Run host ssh/distrobox process outside the FUSE mount so fusermount never sees it busy.
		dir = vim.env.HOME or "/",
	}
end

function M.status()
	local info = find_mount_for_cwd()
	if not info then
		return ""
	end
	local icon = info.type == "distrobox" and "󰆦 " or "󰣀 "
	return icon .. info.type .. ":" .. info.label
end

function M.setup()
	vim.api.nvim_create_user_command("Yconnect", cmd_yconnect, {
		nargs = "+",
		complete = complete_yconnect,
		desc = "Mount a remote or distrobox directory (:Yconnect <ssh|distrobox> <target|list> [path] [--save alias])",
	})

	vim.api.nvim_create_user_command("Ydisconnect", cmd_ydisconnect, {
		nargs = "*",
		bang = true,
		complete = complete_ydisconnect,
		desc = "Unmount active remote directory (:Ydisconnect [ssh|distrobox] [alias])",
	})

	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = vim.api.nvim_create_augroup("yconnect_cleanup", { clear = true }),
		callback = function()
			if next(active_mounts) == nil then
				return
			end
			pcall(vim.cmd, "cd " .. vim.fn.fnameescape(vim.env.HOME or "/"))
			for mount_dir, info in pairs(active_mounts) do
				local handler = handlers[info.type]
				if handler then
					handler.unmount(mount_dir, { sync = true })
				end
				active_mounts[mount_dir] = nil
			end
		end,
	})
end

return M
