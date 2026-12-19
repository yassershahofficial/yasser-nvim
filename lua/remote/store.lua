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

function M.set(name, entry)
	local hosts = M.load()
	hosts[name] = {
		type = entry.type,
		address = entry.address,
		path = entry.path or "",
	}
	M.save(hosts)
	return hosts[name]
end

function M.remove(name)
	local hosts = M.load()
	if not hosts[name] then
		return false
	end
	hosts[name] = nil
	M.save(hosts)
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
	local cfg = vim.fn.expand("~/.ssh/config")
	local ok, lines = pcall(vim.fn.readfile, cfg)
	if not ok or not lines then
		return {}
	end

	local seen = {}
	local out = {}
	for _, line in ipairs(lines) do
		local host_list = line:match("^%s*[Hh][Oo][Ss][Tt]%s+(.+)$")
		if host_list then
			for token in host_list:gmatch("%S+") do
				if not token:find("[%*%?%!]") and not seen[token] then
					seen[token] = true
					table.insert(out, token)
				end
			end
		end
	end
	table.sort(out)
	return out
end

return M
