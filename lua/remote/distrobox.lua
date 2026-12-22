local fuse = require("remote.fuse")

local M = {}

M.unmount = fuse.unmount

local uv = vim.uv or vim.loop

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

local function detect_container(name, cb)
	local runtimes = candidate_runtimes()
	if #runtimes == 0 then
		cb(nil, nil, "No container runtime found (podman, docker, or lilipod).")
		return
	end

	local function try_index(i)
		if i > #runtimes then
			cb(nil, nil, "Distrobox container '" .. name .. "' not found. Check :!distrobox list")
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
		cb(raw_path)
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
					cb(home)
				elseif vim.startswith(raw_path, "~/") then
					cb(home .. raw_path:sub(2))
				else
					cb(home:gsub("/+$", "") .. "/" .. raw_path)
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

	local out = {}
	local seen = {}
	local first = true
	for line in res.stdout:gmatch("[^\r\n]+") do
		if first then
			first = false
		else
			local parts = vim.split(line, "|", { plain = true })
			if parts[2] then
				local name = vim.trim(parts[2])
				if name ~= "" and not seen[name] then
					seen[name] = true
					table.insert(out, name)
				end
			end
		end
	end
	table.sort(out)
	return out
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
				if fuse.is_stale_mount(mount_dir) then
					fuse.unmount(mount_dir, { sync = true })
				end

				vim.fn.mkdir(mount_dir, "p")

				if fuse.is_mounted(mount_dir) then
					cb(true, nil)
					return
				end

				local escaped_bridge = bridge:gsub(",", "\\,")
				local symlink_opt = (target_path == "/") and "transform_symlinks" or "follow_symlinks"
				vim.system({
					"sshfs",
					container .. ":" .. target_path,
					mount_dir,
					"-o",
					"ssh_command=" .. escaped_bridge,
					"-o",
					"reconnect," .. symlink_opt,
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
						cb(true, nil)
					end)
				end)
			end)
		end)
	end)
end

return M
