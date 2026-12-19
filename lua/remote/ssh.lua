local M = {}

local function unmount_cmd(mount_dir, lazy)
	if vim.fn.executable("fusermount3") == 1 then
		return { "fusermount3", lazy and "-uz" or "-u", mount_dir }
	elseif vim.fn.executable("fusermount") == 1 then
		return { "fusermount", lazy and "-uz" or "-u", mount_dir }
	else
		return { "umount", mount_dir }
	end
end

local function is_mounted(mount_dir)
	if vim.fn.executable("mountpoint") == 1 then
		local res = vim.system({ "mountpoint", "-q", mount_dir }):wait(1000)
		return res and res.code == 0
	end
	return false
end

local function is_stale_mount(mount_dir)
	local stat = (vim.uv or vim.loop).fs_stat(mount_dir)
	if stat then
		return false
	end
	-- Directory path exists as a broken FUSE mount when fs_stat fails but mountpoint or readdir sees it.
	return is_mounted(mount_dir)
end

function M.unmount(mount_dir, opts, cb)
	opts = opts or {}
	local sync = opts.sync == true

	if sync then
		local res = vim.system(unmount_cmd(mount_dir, false)):wait(2000)
		if not res or res.code ~= 0 then
			vim.system(unmount_cmd(mount_dir, true)):wait(1000)
		end
		pcall(vim.fn.delete, mount_dir, "d")
		return true
	end

	vim.system(unmount_cmd(mount_dir, false), { text = true }, function(res)
		if res.code == 0 then
			vim.schedule(function()
				pcall(vim.fn.delete, mount_dir, "d")
				if cb then
					cb(true, nil)
				end
			end)
			return
		end

		vim.system(unmount_cmd(mount_dir, true), { text = true }, function(lazy_res)
			vim.schedule(function()
				pcall(vim.fn.delete, mount_dir, "d")
				if cb then
					if lazy_res.code == 0 then
						cb(true, nil)
					else
						cb(false, lazy_res.stderr or res.stderr or "failed to unmount")
					end
				end
			end)
		end)
	end)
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

	if is_stale_mount(mount_dir) then
		M.unmount(mount_dir, { sync = true })
	end

	vim.fn.mkdir(mount_dir, "p")

	if is_mounted(mount_dir) then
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
