local fuse = require("remote.fuse")
local store = require("remote.store")

local M = {}

M.unmount = fuse.unmount

local function sh_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.list(saved)
	saved = saved or {}
	local lines = {}

	local alias_names = vim.tbl_keys(saved)
	table.sort(alias_names)
	if #alias_names > 0 then
		table.insert(lines, "Saved SSH aliases:")
		for _, name in ipairs(alias_names) do
			local h = saved[name]
			local p = (h.path and h.path ~= "") and (" " .. h.path) or ""
			table.insert(lines, string.format("  %s -> %s%s", name, h.address, p))
		end
	end

	local cfg_hosts = store.ssh_config_hosts()
	if #cfg_hosts > 0 then
		if #lines > 0 then
			table.insert(lines, "")
		end
		table.insert(lines, "SSH config hosts (~/.ssh/config):")
		for _, host in ipairs(cfg_hosts) do
			table.insert(lines, "  " .. host)
		end
	end

	if #lines == 0 then
		vim.notify(
			"No saved SSH aliases or ~/.ssh/config hosts. Use: :Yconnect ssh user@ip [path] [--save <alias>]",
			vim.log.levels.INFO
		)
		return
	end

	vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end

function M.terminal_cmd(info, remote_dir)
	local addr = sh_quote(info.address)
	if not remote_dir or remote_dir == "" or remote_dir == "~" then
		return "ssh -t " .. addr
	end

	local cd_target
	if vim.startswith(remote_dir, "~/") then
		cd_target = "~/" .. sh_quote(remote_dir:sub(3))
	else
		cd_target = sh_quote(remote_dir)
	end

	local remote_sh = "cd " .. cd_target .. ' 2>/dev/null; exec "${SHELL:-/bin/sh}" -l'
	return "ssh -t " .. addr .. " " .. sh_quote(remote_sh)
end

function M.mount(opts, cb)
	if vim.fn.executable("sshfs") ~= 1 then
		cb(false, "sshfs is not installed. Install it with: sudo apt install sshfs")
		return
	end

	local address = opts.address
	local remote_path = opts.path or ""
	local target = address .. ":" .. remote_path
	local mount_dir = opts.mount_dir

	if fuse.is_stale_mount(mount_dir) then
		fuse.unmount(mount_dir, { sync = true })
	end

	vim.fn.mkdir(mount_dir, "p")

	local meta = {
		mount_dir = mount_dir,
		workspace_dir = mount_dir,
		mount_remote_root = remote_path,
		remote_dir = remote_path,
	}

	if fuse.is_mounted(mount_dir) then
		cb(true, nil, meta)
		return
	end

	vim.system({
		"sshfs",
		target,
		mount_dir,
		"-o",
		-- BatchMode: never prompt for a password on the terminal behind Neovim; fail instead.
		"reconnect,BatchMode=yes,ServerAliveInterval=15,ServerAliveCountMax=3,follow_symlinks",
	}, { text = true }, function(res)
		vim.schedule(function()
			if res.code ~= 0 then
				pcall(vim.fn.delete, mount_dir, "d")
				local err = (res.stderr and res.stderr ~= "") and vim.trim(res.stderr) or "sshfs failed"
				cb(false, err)
				return
			end
			cb(true, nil, meta)
		end)
	end)
end

return M
