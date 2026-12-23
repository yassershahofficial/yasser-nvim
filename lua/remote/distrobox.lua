local fuse = require("remote.fuse")

local M = {}

M.unmount = fuse.unmount

local uv = vim.uv or vim.loop

local function sh_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function safe_slug(str)
	return (str:gsub("[^%w%._%-]", "_"))
end

local function normalize_container_path(path)
	if not path or path == "" then
		return "/"
	end

	local parts = {}
	for comp in path:gmatch("[^/]+") do
		if comp == ".." then
			if #parts > 0 then
				table.remove(parts)
			end
		elseif comp ~= "." then
			table.insert(parts, comp)
		end
	end

	if #parts == 0 then
		return "/"
	end
	return "/" .. table.concat(parts, "/")
end

function M.mount_dir(opts)
	return vim.fn.stdpath("cache") .. "/yconnect/distrobox/" .. safe_slug(opts.address)
end

local function bridge_script_path()
	local src = debug.getinfo(1, "S").source
	if vim.startswith(src, "@") then
		src = src:sub(2)
	end
	return vim.fs.joinpath(vim.fn.fnamemodify(src, ":h"), "distrobox_sftp.py")
end

local function candidate_runtimes()
	local seen = {}
	local out = {}
	local function add(bin)
		if bin and bin ~= "" and not seen[bin] and vim.fn.executable(bin) == 1 then
			seen[bin] = true
			table.insert(out, bin)
		end
	end

	add(vim.env.DBX_CONTAINER_MANAGER)
	add("podman")
	add("docker")
	add("lilipod")
	return out
end

local function parse_distrobox_list(stdout)
	local rows = {}
	local first = true
	for line in (stdout or ""):gmatch("[^\r\n]+") do
		if first then
			first = false
		else
			local parts = vim.split(line, "|", { plain = true })
			local name = parts[2] and vim.trim(parts[2]) or ""
			if name ~= "" then
				table.insert(rows, {
					id = parts[1] and vim.trim(parts[1]) or "",
					name = name,
					status = parts[3] and vim.trim(parts[3]) or "",
					image = parts[4] and vim.trim(parts[4]) or "",
				})
			end
		end
	end
	table.sort(rows, function(a, b)
		return a.name < b.name
	end)
	return rows
end

local function detect_container(name, cb)
	local runtimes = candidate_runtimes()
	if #runtimes == 0 then
		cb(nil, nil, "No container runtime found (podman, docker, or lilipod).")
		return
	end

	local function try_index(i)
		if i > #runtimes then
			cb(nil, nil, "Distrobox container '" .. name .. "' not found. Run :Yconnect distrobox list")
			return
		end

		local rt = runtimes[i]
		vim.system(
			{ rt, "inspect", "--type", "container", "--format", "{{.State.Status}}", name },
			{ text = true },
			function(res)
				vim.schedule(function()
					if res.code == 0 and res.stdout then
						cb(rt, vim.trim(res.stdout), nil)
					else
						try_index(i + 1)
					end
				end)
			end
		)
	end

	try_index(1)
end

local function ensure_running(runtime, name, status, cb)
	if status == "running" then
		cb(true, nil)
		return
	end

	vim.notify("Starting distrobox container '" .. name .. "'...", vim.log.levels.INFO)

	local cmd
	if vim.fn.executable("distrobox") == 1 then
		cmd = { "distrobox", "enter", "--no-tty", name, "--", "true" }
	else
		cmd = { runtime, "start", name }
	end

	vim.system(cmd, { text = true }, function(res)
		vim.schedule(function()
			if res.code ~= 0 then
				local err = (res.stderr and res.stderr ~= "") and vim.trim(res.stderr)
					or ("failed to start container '" .. name .. "'")
				cb(false, err)
				return
			end
			cb(true, nil)
		end)
	end)
end

local function resolve_container_path(runtime, name, raw_path, cb)
	if not raw_path or raw_path == "" then
		cb("/")
		return
	end

	if vim.startswith(raw_path, "/") then
		cb(normalize_container_path(raw_path))
		return
	end

	vim.system(
		{ runtime, "inspect", "--type", "container", "--format", "{{range .Config.Env}}{{println .}}{{end}}", name },
		{ text = true },
		function(res)
			vim.schedule(function()
				local home = vim.env.HOME or "/"
				if res.code == 0 and res.stdout then
					for line in res.stdout:gmatch("[^\r\n]+") do
						local val = line:match("^HOME=(.+)$")
						if val and val ~= "" then
							home = val
							break
						end
					end
				end

				if raw_path == "~" then
					cb(normalize_container_path(home))
				elseif vim.startswith(raw_path, "~/") then
					cb(normalize_container_path(home .. raw_path:sub(2)))
				else
					cb(normalize_container_path(home:gsub("/+$", "") .. "/" .. raw_path))
				end
			end)
		end
	)
end

function M.list_containers()
	if vim.fn.executable("distrobox") ~= 1 then
		return {}
	end

	local res = vim.system({ "distrobox", "list", "--no-color" }, { text = true }):wait(1500)
	if not res or res.code ~= 0 or not res.stdout then
		return {}
	end

	local rows = parse_distrobox_list(res.stdout)
	local out = {}
	local seen = {}
	for _, row in ipairs(rows) do
		if not seen[row.name] then
			seen[row.name] = true
			table.insert(out, row.name)
		end
	end
	return out
end

function M.list_containers_async(cb)
	if vim.fn.executable("distrobox") ~= 1 then
		vim.schedule(function()
			cb({})
		end)
		return
	end

	vim.system({ "distrobox", "list", "--no-color" }, { text = true }, function(res)
		vim.schedule(function()
			if not res or res.code ~= 0 or not res.stdout then
				cb({})
				return
			end
			cb(parse_distrobox_list(res.stdout))
		end)
	end)
end

function M.list(saved)
	saved = saved or {}

	local function append_saved(lines)
		local alias_names = vim.tbl_keys(saved)
		table.sort(alias_names)
		if #alias_names > 0 then
			if #lines > 0 then
				table.insert(lines, "")
			end
			table.insert(lines, "Saved distrobox aliases:")
			for _, name in ipairs(alias_names) do
				local h = saved[name]
				local p = (h.path and h.path ~= "") and (" " .. h.path) or ""
				table.insert(lines, string.format("  %s -> %s%s", name, h.address, p))
			end
		end
	end

	if vim.fn.executable("distrobox") ~= 1 then
		local lines = { "distrobox is not installed." }
		append_saved(lines)
		vim.notify(table.concat(lines, "\n"), vim.log.levels.WARN)
		return
	end

	vim.system({ "distrobox", "list", "--no-color" }, { text = true }, function(res)
		vim.schedule(function()
			if res.code ~= 0 then
				local err = (res.stderr and res.stderr ~= "") and vim.trim(res.stderr) or "distrobox list failed"
				vim.notify("Yconnect distrobox list failed: " .. err, vim.log.levels.ERROR)
				return
			end

			local rows = parse_distrobox_list(res.stdout)
			local lines = { "Distrobox containers:" }
			if #rows == 0 then
				table.insert(lines, "  (none)")
			else
				for _, row in ipairs(rows) do
					local details = {}
					if row.status ~= "" then
						table.insert(details, "[" .. row.status .. "]")
					end
					if row.image ~= "" then
						table.insert(details, row.image)
					end
					local suffix = #details > 0 and ("  " .. table.concat(details, "  ")) or ""
					table.insert(lines, "  " .. row.name .. suffix)
				end
			end

			append_saved(lines)
			vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
		end)
	end)
end

function M.terminal_cmd(info, container_dir)
	local name = sh_quote(info.address)
	local dir = container_dir or ""

	if vim.fn.executable("distrobox") == 1 then
		-- `--no-workdir` prevents distrobox from trying to cd into the host FUSE mountpoint.
		-- `distrobox-enter` evals `--additional-flags`, so inner single-quoting preserves spaces safely.
		if dir ~= "" and dir ~= "~" and not vim.startswith(dir, "~/") then
			return "distrobox enter --no-workdir --additional-flags "
				.. sh_quote("--workdir=" .. sh_quote(dir))
				.. " --name "
				.. name
		end
		return "distrobox enter --no-workdir --name " .. name
	end

	local rt = info.runtime or candidate_runtimes()[1] or "podman"
	local user = vim.env.USER or tostring(uv.getuid and uv.getuid() or "root")
	local args = { sh_quote(rt), "exec", "-it", "--user", sh_quote(user) }
	if dir ~= "" and dir ~= "~" and not vim.startswith(dir, "~/") then
		table.insert(args, "--workdir")
		table.insert(args, sh_quote(dir))
	end
	table.insert(args, name)
	table.insert(args, "/bin/sh")
	table.insert(args, "-l")
	return table.concat(args, " ")
end

function M.agent_cmd(info, container_dir, opts)
	opts = opts or {}
	local bin = opts.bin
	if not bin or bin == "" then
		return nil
	end

	local agent_parts = { sh_quote(bin) }
	for _, arg in ipairs(opts.args or {}) do
		table.insert(agent_parts, sh_quote(arg))
	end

	if vim.fn.executable("distrobox") == 1 then
		return M.terminal_cmd(info, container_dir) .. " -- " .. table.concat(agent_parts, " ")
	end

	local rt = info.runtime or candidate_runtimes()[1] or "podman"
	local user = vim.env.USER or tostring(uv.getuid and uv.getuid() or "root")
	local dir = container_dir or ""
	local args = { sh_quote(rt), "exec", "-it", "--user", sh_quote(user) }
	if dir ~= "" and dir ~= "~" and not vim.startswith(dir, "~/") then
		table.insert(args, "--workdir")
		table.insert(args, sh_quote(dir))
	end
	table.insert(args, sh_quote(info.address))
	for _, part in ipairs(agent_parts) do
		table.insert(args, part)
	end
	return table.concat(args, " ")
end

function M.mount(opts, cb)
	if vim.fn.executable("sshfs") ~= 1 then
		cb(false, "sshfs is not installed. Install it with: sudo apt install sshfs")
		return
	end
	if vim.fn.executable("python3") ~= 1 then
		cb(false, "python3 is required on the host to bridge distrobox files")
		return
	end

	local bridge = bridge_script_path()
	if not uv.fs_stat(bridge) then
		cb(false, "Missing distrobox SFTP bridge: " .. bridge)
		return
	end
	if not uv.fs_access(bridge, "X") then
		pcall(uv.fs_chmod, bridge, tonumber("755", 8))
	end

	local container = opts.address
	local mount_dir = opts.mount_dir

	detect_container(container, function(runtime, status, detect_err)
		if not runtime then
			cb(false, detect_err)
			return
		end

		ensure_running(runtime, container, status, function(started, start_err)
			if not started then
				cb(false, start_err)
				return
			end

			resolve_container_path(runtime, container, opts.path, function(target_path)
				local workspace_dir = (target_path == "/") and mount_dir or (mount_dir .. target_path)

				local function finish_mount(newly_mounted)
					if vim.fn.isdirectory(workspace_dir) ~= 1 then
						if newly_mounted then
							fuse.unmount(mount_dir, { sync = false })
						end
						cb(false, "Directory not found in container '" .. container .. "': " .. target_path)
						return
					end

					cb(true, nil, {
						mount_dir = mount_dir,
						workspace_dir = workspace_dir,
						mount_remote_root = "/",
						remote_dir = target_path,
						runtime = runtime,
					})
				end

				if fuse.is_stale_mount(mount_dir) then
					fuse.unmount(mount_dir, { sync = true })
				end

				vim.fn.mkdir(mount_dir, "p")

				if fuse.is_mounted(mount_dir) then
					finish_mount(false)
					return
				end

				local escaped_bridge = bridge:gsub(",", "\\,")
				vim.system({
					"sshfs",
					container .. ":/",
					mount_dir,
					"-o",
					"ssh_command=" .. escaped_bridge,
					"-o",
					"reconnect,transform_symlinks",
				}, {
					text = true,
					env = {
						YCONNECT_DBX_RUNTIME = runtime,
						YCONNECT_DBX_CONTAINER = container,
						YCONNECT_DBX_MOUNT_DIR = mount_dir,
					},
				}, function(res)
					vim.schedule(function()
						if res.code ~= 0 then
							pcall(vim.fn.delete, mount_dir, "d")
							local err = (res.stderr and res.stderr ~= "") and vim.trim(res.stderr)
								or "sshfs distrobox mount failed"
							cb(false, err)
							return
						end
						finish_mount(true)
					end)
				end)
			end)
		end)
	end)
end

return M
