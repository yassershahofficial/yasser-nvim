local store = require("remote.store")
local ssh = require("remote.ssh")
local distrobox = require("remote.distrobox")

local M = {}

local handlers = {
	ssh = ssh,
	distrobox = distrobox,
}

-- { [workspace_dir] = { key, type, alias, label, address, path, mount_dir, workspace_dir, mount_remote_root, remote_dir, runtime, tabpage, origin_cwd } }
local active_workspaces = {}

local function safe_slug(str)
	return (str:gsub("[^%w%._%-]", "_"))
end

local function make_mount_dir(conn_type, label, remote_path)
	local suffix = (remote_path and remote_path ~= "") and ("_" .. safe_slug(remote_path)) or ""
	local dir_name = safe_slug(label) .. suffix
	return vim.fn.stdpath("cache") .. "/yconnect/" .. conn_type .. "/" .. dir_name
end

local function mount_dir_for(conn_type, handler, address, label, remote_path)
	if handler.mount_dir then
		return handler.mount_dir({
			address = address,
			label = label,
			path = remote_path,
		})
	end
	return make_mount_dir(conn_type, label, remote_path)
end

local function path_inside(path, dir)
	if not path or not dir or path == "" or dir == "" then
		return false
	end
	local norm_path = vim.fs.normalize(path)
	local norm_dir = vim.fs.normalize(dir)
	return norm_path == norm_dir or vim.startswith(norm_path, norm_dir .. "/")
end

local function workspace_display_name(info)
	if info.alias then
		return info.type .. ":" .. info.alias
	end
	local dir = info.remote_dir or info.path or ""
	if dir ~= "" and dir ~= "/" and dir ~= "~" then
		return info.type .. ":" .. info.label .. ":" .. dir
	end
	return info.type .. ":" .. info.label
end

local function count_workspaces_for_mount(mount_dir, exclude_key)
	local count = 0
	for key, info in pairs(active_workspaces) do
		if key ~= exclude_key and info.mount_dir == mount_dir then
			count = count + 1
		end
	end
	return count
end

local function most_specific_workspace_for_path(path, exclude_key)
	local best = nil
	local best_len = -1
	for key, info in pairs(active_workspaces) do
		if key ~= exclude_key and path_inside(path, info.workspace_dir) then
			local len = #vim.fs.normalize(info.workspace_dir)
			if len > best_len then
				best = info
				best_len = len
			end
		end
	end
	return best
end

local function find_workspace(cwd)
	local explicit_cwd = cwd ~= nil
	local target_cwd = vim.fs.normalize(cwd or vim.fn.getcwd())

	if not explicit_cwd then
		local cur_tab = vim.api.nvim_get_current_tabpage()
		for _, info in pairs(active_workspaces) do
			if info.tabpage == cur_tab and path_inside(target_cwd, info.mount_dir) then
				return info
			end
		end
	end

	local best = most_specific_workspace_for_path(target_cwd)
	if best then
		return best
	end

	local best_mount = nil
	local best_mount_len = -1
	for _, info in pairs(active_workspaces) do
		if path_inside(target_cwd, info.mount_dir) then
			local len = #vim.fs.normalize(info.mount_dir)
			if len > best_mount_len then
				best_mount = info
				best_mount_len = len
			end
		end
	end
	return best_mount
end

local function effective_remote_dir(info, cwd)
	local norm_cwd = vim.fs.normalize(cwd or vim.fn.getcwd())
	local norm_mnt = vim.fs.normalize(info.mount_dir)

	if not path_inside(norm_cwd, norm_mnt) then
		return info.remote_dir or info.path or ""
	end

	local base = info.mount_remote_root
	if base == nil then
		base = info.remote_dir
	end
	if base == nil then
		base = info.path or ""
	end

	if norm_cwd == norm_mnt then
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
	-- Reuse existing tab if this workspace is already open.
	if info.tabpage and vim.api.nvim_tabpage_is_valid(info.tabpage) then
		vim.api.nvim_set_current_tabpage(info.tabpage)
		return
	end

	vim.cmd("tabnew")
	vim.cmd("tcd " .. vim.fn.fnameescape(info.workspace_dir))
	info.tabpage = vim.api.nvim_get_current_tabpage()

	pcall(vim.cmd, "Neotree show dir=" .. vim.fn.fnameescape(info.workspace_dir))
end

local function disconnect_one(info, force)
	local still_shared = count_workspaces_for_mount(info.mount_dir, info.key) > 0

	-- Check for modified buffers belonging to this workspace (or the whole mount if unmounting).
	local remote_bufs = {}
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) then
			local name = vim.api.nvim_buf_get_name(buf)
			local belongs
			if not still_shared then
				belongs = path_inside(name, info.mount_dir)
			else
				belongs = path_inside(name, info.workspace_dir)
					and most_specific_workspace_for_path(name) == info
			end

			if belongs then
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

	-- Let listeners (e.g. remote ToggleTerm) close sessions bound to this workspace before cleanup.
	pcall(vim.api.nvim_exec_autocmds, "User", {
		pattern = "YconnectDisconnect",
		data = info,
	})

	-- Step out of the workspace/mount directory so fusermount doesn't report "Device or resource busy".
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

	if not still_shared and path_inside(vim.fn.getcwd(), info.mount_dir) then
		pcall(vim.cmd, "cd " .. vim.fn.fnameescape(fallback_dir))
	end

	for _, buf in ipairs(remote_bufs) do
		if vim.api.nvim_buf_is_valid(buf) then
			pcall(vim.api.nvim_buf_delete, buf, { force = true })
		end
	end

	active_workspaces[info.key] = nil
	local display = workspace_display_name(info)

	if still_shared then
		vim.notify("Closed workspace: " .. display .. " (mount still in use)", vim.log.levels.INFO)
		return true
	end

	local handler = handlers[info.type]
	if handler then
		handler.unmount(info.mount_dir, { sync = false }, function(ok, err)
			if ok then
				vim.notify("Disconnected: " .. display, vim.log.levels.INFO)
			else
				vim.notify("Ydisconnect warning (" .. display .. "): " .. tostring(err), vim.log.levels.WARN)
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
	local alias = parsed.save_alias or (saved and (not remote_path or remote_path == saved.path) and target_arg) or nil
	local label = alias or address

	if parsed.save_alias == "" then
		vim.notify("Provide an alias name after --save", vim.log.levels.WARN)
		return
	end

	local mount_dir = mount_dir_for(conn_type, handler, address, label, resolved_path)
	if not handler.mount_dir and active_workspaces[mount_dir] then
		if parsed.save_alias then
			store.set(parsed.save_alias, {
				type = conn_type,
				address = address,
				path = resolved_path,
			})
			active_workspaces[mount_dir].alias = parsed.save_alias
			active_workspaces[mount_dir].label = parsed.save_alias
			vim.notify("Saved remote alias: " .. parsed.save_alias .. " -> " .. address, vim.log.levels.INFO)
		end
		open_remote_workspace(active_workspaces[mount_dir])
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
		local actual_mount_dir = meta.mount_dir or mount_dir
		local workspace_dir = meta.workspace_dir or actual_mount_dir
		local remote_dir = meta.remote_dir ~= nil and meta.remote_dir or resolved_path
		local mount_remote_root = meta.mount_remote_root ~= nil and meta.mount_remote_root or remote_dir

		-- Only save the alias once the connection actually worked.
		if parsed.save_alias then
			store.set(parsed.save_alias, {
				type = conn_type,
				address = address,
				path = resolved_path,
			})
			vim.notify("Saved remote alias: " .. parsed.save_alias .. " -> " .. address, vim.log.levels.INFO)
		end

		local existing = active_workspaces[workspace_dir]
		if existing then
			if parsed.save_alias then
				existing.alias = parsed.save_alias
				existing.label = parsed.save_alias
			end
			open_remote_workspace(existing)
			return
		end

		local info = {
			key = workspace_dir,
			type = conn_type,
			alias = alias,
			label = label,
			address = address,
			path = resolved_path,
			mount_dir = actual_mount_dir,
			workspace_dir = workspace_dir,
			mount_remote_root = mount_remote_root,
			remote_dir = remote_dir,
			runtime = meta.runtime,
			origin_cwd = origin_cwd,
		}
		active_workspaces[workspace_dir] = info

		open_remote_workspace(info)
		vim.notify("Connected: " .. workspace_display_name(info), vim.log.levels.INFO)
	end)
end

local function cmd_ydisconnect(cmd_opts)
	local args = cmd_opts.fargs
	local force = cmd_opts.bang

	if next(active_workspaces) == nil then
		vim.notify("No active remote connections.", vim.log.levels.INFO)
		return
	end

	-- `:Ydisconnect` -> current tab's workspace, or the only active workspace
	if #args == 0 then
		local current = find_workspace()
		if current then
			disconnect_one(current, force)
			return
		end
		local list = vim.tbl_values(active_workspaces)
		if #list == 1 then
			disconnect_one(list[1], force)
			return
		end
		vim.notify("Multiple active remotes. Specify: :Ydisconnect <type> [alias]", vim.log.levels.WARN)
		return
	end

	local arg1, arg2, arg3 = args[1], args[2], args[3]
	local targets = {}

	if handlers[arg1] then
		for _, info in pairs(active_workspaces) do
			local match_target = not arg2 or info.label == arg2 or info.address == arg2
			local match_path = not arg3 or info.path == arg3 or info.remote_dir == arg3
			if info.type == arg1 and match_target and match_path then
				table.insert(targets, info)
			end
		end
	else
		-- `:Ydisconnect user-laptop2 [path]`
		for _, info in pairs(active_workspaces) do
			local match_target = info.label == arg1 or info.address == arg1
			local match_path = not arg2 or info.path == arg2 or info.remote_dir == arg2
			if match_target and match_path then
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

	for _, info in pairs(active_workspaces) do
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
	return find_workspace(cwd)
end

function M.terminal_spec(cwd)
	local info = find_workspace(cwd)
	if not info then
		return nil
	end

	local handler = handlers[info.type]
	if not handler or not handler.terminal_cmd then
		return nil
	end

	local dir = effective_remote_dir(info, cwd)
	return {
		key = info.key,
		name = workspace_display_name(info),
		cmd = handler.terminal_cmd(info, dir),
		-- Run host ssh/distrobox process outside the FUSE mount so fusermount never sees it busy.
		dir = vim.env.HOME or "/",
	}
end

function M.agent_spec(opts, cwd)
	local info = find_workspace(cwd)
	if not info then
		return nil
	end

	local handler = handlers[info.type]
	if not handler or not handler.agent_cmd then
		return nil
	end

	local dir = effective_remote_dir(info, cwd)
	local cmd = handler.agent_cmd(info, dir, opts)
	if not cmd or cmd == "" then
		return nil
	end

	return {
		key = info.key,
		name = "cursor-agent:" .. workspace_display_name(info),
		cmd = cmd,
		-- Run host ssh/distrobox process outside the FUSE mount so fusermount never sees it busy.
		dir = vim.env.HOME or "/",
	}
end

function M.status()
	local info = find_workspace()
	if not info then
		return ""
	end
	local icon = info.type == "distrobox" and "󰆦 " or "󰣀 "
	return icon .. workspace_display_name(info)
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
			if next(active_workspaces) == nil then
				return
			end
			pcall(vim.cmd, "cd " .. vim.fn.fnameescape(vim.env.HOME or "/"))
			local unmounted = {}
			for key, info in pairs(active_workspaces) do
				if not unmounted[info.mount_dir] then
					unmounted[info.mount_dir] = true
					local handler = handlers[info.type]
					if handler then
						handler.unmount(info.mount_dir, { sync = true })
					end
				end
				active_workspaces[key] = nil
			end
		end,
	})
end

return M
