local fuse = require("remote.fuse")

local M = {}

M.unmount = fuse.unmount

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

	if fuse.is_mounted(mount_dir) then
		cb(true, nil)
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
			cb(true, nil)
		end)
	end)
end

return M
