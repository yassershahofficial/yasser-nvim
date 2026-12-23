local M = {}

local path = vim.fn.stdpath("state") .. "/ynvim-remotes.json"

function M.path()
	return path
end

function M.load()
	local ok, data = pcall(vim.fn.readfile, path)
	if not ok or not data or #data == 0 then
		return {}
	end

	local decoded_ok, hosts = pcall(vim.json.decode, table.concat(data, "\n"))
	if not decoded_ok or type(hosts) ~= "table" then
		return {}
	end

	return hosts
end

function M.save(hosts)
	local encoded = vim.json.encode(hosts or {})
	vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
	vim.fn.writefile({ encoded }, path)
	return hosts
end

function M.get(name)
	if not name or name == "" then
		return nil
	end
	return M.load()[name]
end

local ssh_dir = vim.fn.expand("~/.ssh")
local ssh_config_path = ssh_dir .. "/config"
local ynvim_ssh_hosts_path = ssh_dir .. "/ynvim_hosts"
local ynvim_include_line = "Include ~/.ssh/ynvim_hosts"

function M.parse_ssh_address(address)
	local s = vim.trim(tostring(address or ""))
	local user = nil
	local host = s
	local port = nil

	local u, rest = s:match("^([^@%s]+)@(.+)$")
	if u and rest then
		user = u
		host = rest
	end

	-- Support host:port (avoid matching IPv6 literals with multiple colons unless bracketed).
	local bracket_host, bracket_port = host:match("^%[([^%]]+)%]:(%d+)$")
	if bracket_host then
		host = bracket_host
		port = bracket_port
	else
		local h, p = host:match("^([^:%s]+):(%d+)$")
		if h and p then
			host = h
			port = p
		end
	end

	return {
		user = user,
		hostname = host,
		port = port,
	}
end

local function is_valid_ssh_alias(name)
	return type(name) == "string" and name ~= "" and name:match("^[%w%._%-]+$") ~= nil
end

local function expand_include_paths(pattern, base_dir)
	local p = pattern
	if vim.startswith(p, "~/") then
		p = vim.fn.expand(p)
	elseif not vim.startswith(p, "/") then
		p = base_dir .. "/" .. p
	end
	return vim.fn.glob(p, false, true)
end

local function parse_ssh_config_file(filepath, visited, out, opts)
	opts = opts or {}
	local norm = vim.fs.normalize(filepath)
	if visited[norm] then
		return
	end
	if opts.skip_path and norm == vim.fs.normalize(opts.skip_path) then
		return
	end
	visited[norm] = true

	local ok, lines = pcall(vim.fn.readfile, norm)
	if not ok or not lines then
		return
	end

	local base_dir = vim.fn.fnamemodify(norm, ":h")
	local current_entries = {}

	for _, raw_line in ipairs(lines) do
		local line = raw_line:gsub("#.*$", "")
		line = vim.trim(line)
		if line ~= "" then
			local key, val = line:match("^([%w_%-]+)%s*[=%s]%s*(.+)$")
			if key and val then
				local lkey = key:lower()
				val = vim.trim(val):gsub('^"(.*)"$', "%1")

				if lkey == "include" then
					for token in val:gmatch("%S+") do
						for _, inc_file in ipairs(expand_include_paths(token, base_dir)) do
							parse_ssh_config_file(inc_file, visited, out, opts)
						end
					end
				elseif lkey == "host" then
					current_entries = {}
					for token in val:gmatch("%S+") do
						if not token:find("[%*%?%!]") then
							if not out.by_name[token] then
								local entry = {
									name = token,
									hostname = "",
									user = "",
									port = "",
									source = norm == vim.fs.normalize(ynvim_ssh_hosts_path) and "saved" or "ssh_config",
								}
								out.by_name[token] = entry
								table.insert(out.list, entry)
							end
							table.insert(current_entries, out.by_name[token])
						end
					end
				elseif lkey == "match" then
					current_entries = {}
				elseif lkey == "hostname" then
					for _, entry in ipairs(current_entries) do
						if entry.hostname == "" then
							entry.hostname = val
						end
					end
				elseif lkey == "user" then
					for _, entry in ipairs(current_entries) do
						if entry.user == "" then
							entry.user = val
						end
					end
				elseif lkey == "port" then
					for _, entry in ipairs(current_entries) do
						if entry.port == "" then
							entry.port = val
						end
					end
				end
			end
		end
	end
end

function M.ssh_config_entries(opts)
	local out = { by_name = {}, list = {} }
	parse_ssh_config_file(ssh_config_path, {}, out, opts)
	table.sort(out.list, function(a, b)
		return a.name < b.name
	end)
	return out.list
end

function M.sync_ssh_config()
	local saved = M.load()
	-- Parse user's ~/.ssh/config excluding our managed include file so manual entries take precedence.
	local manual = { by_name = {}, list = {} }
	parse_ssh_config_file(ssh_config_path, {}, manual, { skip_path = ynvim_ssh_hosts_path })

	local names = {}
	for name, entry in pairs(saved) do
		if entry.type == "ssh" and is_valid_ssh_alias(name) and not manual.by_name[name] then
			table.insert(names, name)
		end
	end
	table.sort(names)

	local uv = vim.uv or vim.loop
	if #names == 0 then
		if uv.fs_stat(ynvim_ssh_hosts_path) then
			pcall(vim.fn.writefile, { "# Managed by yasser-nvim (:Yconnect / :Ymode terms)" }, ynvim_ssh_hosts_path)
			pcall(uv.fs_chmod, ynvim_ssh_hosts_path, tonumber("600", 8))
		end
		return true
	end

	vim.fn.mkdir(ssh_dir, "p")
	pcall(uv.fs_chmod, ssh_dir, tonumber("700", 8))

	local lines = {
		"# Managed by yasser-nvim (:Yconnect / :Ymode terms)",
		"# Do not edit manually; entries sync from ynvim-remotes.json",
		"",
	}
	for _, name in ipairs(names) do
		local entry = saved[name]
		local parsed = M.parse_ssh_address(entry.address)
		if parsed.hostname and parsed.hostname ~= "" then
			table.insert(lines, "Host " .. name)
			table.insert(lines, "    HostName " .. parsed.hostname)
			if parsed.user and parsed.user ~= "" then
				table.insert(lines, "    User " .. parsed.user)
			end
			if parsed.port and parsed.port ~= "" then
				table.insert(lines, "    Port " .. parsed.port)
			end
			table.insert(lines, "")
		end
	end

	vim.fn.writefile(lines, ynvim_ssh_hosts_path)
	pcall(uv.fs_chmod, ynvim_ssh_hosts_path, tonumber("600", 8))

	-- Ensure ~/.ssh/config includes ~/.ssh/ynvim_hosts unconditionally at the top.
	local cfg_lines = {}
	local has_include = false
	if uv.fs_stat(ssh_config_path) then
		local ok, existing = pcall(vim.fn.readfile, ssh_config_path)
		if ok and existing then
			cfg_lines = existing
			for _, line in ipairs(existing) do
				if line:match("^%s*[Ii][Nn][Cc][Ll][Uu][Dd][Ee]%s+.*ynvim_hosts") then
					has_include = true
					break
				end
			end
		end
	end

	if not has_include then
		local updated = { ynvim_include_line, "" }
		for _, line in ipairs(cfg_lines) do
			table.insert(updated, line)
		end
		vim.fn.writefile(updated, ssh_config_path)
		pcall(uv.fs_chmod, ssh_config_path, tonumber("600", 8))
	end

	return true
end

function M.set(name, entry)
	local hosts = M.load()
	hosts[name] = {
		type = entry.type,
		address = entry.address,
		path = entry.path or "",
	}
	M.save(hosts)
	if entry.type == "ssh" then
		pcall(M.sync_ssh_config)
	end
	return hosts[name]
end

function M.remove(name)
	local hosts = M.load()
	if not hosts[name] then
		return false
	end
	local was_ssh = hosts[name].type == "ssh"
	hosts[name] = nil
	M.save(hosts)
	if was_ssh then
		pcall(M.sync_ssh_config)
	end
	return true
end

function M.names(conn_type)
	local hosts = M.load()
	local out = {}
	for name, entry in pairs(hosts) do
		if not conn_type or entry.type == conn_type then
			table.insert(out, name)
		end
	end
	table.sort(out)
	return out
end

function M.ssh_config_hosts()
	local entries = M.ssh_config_entries()
	local out = {}
	for _, entry in ipairs(entries) do
		table.insert(out, entry.name)
	end
	return out
end

function M.all_servers()
	local saved = M.load()
	local cfg_entries = M.ssh_config_entries({ skip_path = ynvim_ssh_hosts_path })

	local ssh_by_name = {}
	local ssh_list = {}
	local distrobox_list = {}

	for name, entry in pairs(saved) do
		if entry.type == "ssh" then
			local parsed = M.parse_ssh_address(entry.address)
			local item = {
				name = name,
				hostname = parsed.hostname ~= "" and parsed.hostname or entry.address,
				user = parsed.user or "",
				port = parsed.port or "",
				address = entry.address,
				path = entry.path or "",
				type = "ssh",
				source = "saved",
				deletable = true,
				ssh_alias_ready = is_valid_ssh_alias(name),
			}
			ssh_by_name[name] = item
			table.insert(ssh_list, item)
		elseif entry.type == "distrobox" then
			table.insert(distrobox_list, {
				name = name,
				hostname = entry.address,
				address = entry.address,
				path = entry.path or "",
				type = "distrobox",
				source = "saved",
				deletable = true,
			})
		end
	end

	for _, entry in ipairs(cfg_entries) do
		local existing = ssh_by_name[entry.name]
		if existing then
			-- Fill in hostname/user/port from ~/.ssh/config if saved entry referenced the alias itself.
			if (existing.hostname == "" or existing.hostname == entry.name) and entry.hostname ~= "" then
				existing.hostname = entry.hostname
			end
			if existing.user == "" and entry.user ~= "" then
				existing.user = entry.user
			end
			if existing.port == "" and entry.port ~= "" then
				existing.port = entry.port
			end
			existing.ssh_alias_ready = true
		else
			local addr = entry.hostname ~= "" and entry.hostname or entry.name
			if entry.user ~= "" then
				addr = entry.user .. "@" .. addr
			end
			local item = {
				name = entry.name,
				hostname = entry.hostname ~= "" and entry.hostname or entry.name,
				user = entry.user or "",
				port = entry.port or "",
				address = addr,
				path = "",
				type = "ssh",
				source = "ssh_config",
				deletable = false,
				ssh_alias_ready = true,
			}
			ssh_by_name[entry.name] = item
			table.insert(ssh_list, item)
		end
	end

	table.sort(ssh_list, function(a, b)
		return a.name < b.name
	end)
	table.sort(distrobox_list, function(a, b)
		return a.name < b.name
	end)

	return {
		ssh = ssh_list,
		distrobox = distrobox_list,
	}
end

return M
