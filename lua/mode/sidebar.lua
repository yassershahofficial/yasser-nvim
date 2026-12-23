local store = require("remote.store")
local distrobox = require("remote.distrobox")

local M = {}

local NS = vim.api.nvim_create_namespace("ymode_servers_sidebar")
local MIN_WIDTH = 38
local MAX_WIDTH = 48

local state = {
	buf = nil,
	win = nil,
	width = 38,
	line_items = {}, -- { [1-based lnum] = server_item }
	detail_lnum = nil,
	callbacks = nil,
	live_distrobox = {}, -- cached rows from `distrobox list --no-color`
	distrobox_loading = false,
}

local function truncate(str, max_len)
	str = tostring(str or "")
	if vim.fn.strdisplaywidth(str) <= max_len then
		return str
	end
	if max_len <= 1 then
		return str:sub(1, max_len)
	end
	-- Keep prefix + ellipsis within display width.
	local out = ""
	for i = 1, #str do
		local ch = str:sub(i, i)
		if vim.fn.strdisplaywidth(out .. ch) > max_len - 1 then
			break
		end
		out = out .. ch
	end
	return out .. "…"
end

local function pad_right(str, width)
	local s = truncate(str, width)
	local w = vim.fn.strdisplaywidth(s)
	if w < width then
		return s .. string.rep(" ", width - w)
	end
	return s
end

local function format_detail(item)
	if not item then
		return " Select a server and press Enter"
	end
	if item.type == "distrobox" then
		return " → distrobox enter " .. item.address
	end
	local cmd = item.ssh_alias_ready and ("ssh " .. item.name) or ("ssh " .. item.address)
	if item.address and item.address ~= "" and item.address ~= item.name then
		return string.format(" → %s  (%s)", cmd, item.address)
	end
	return " → " .. cmd
end

local function compute_columns(servers)
	local max_name = 6 -- min width for "NAME"
	local max_host = 11 -- min width for "IP / HOST"

	for _, item in ipairs(servers.ssh) do
		max_name = math.max(max_name, vim.fn.strdisplaywidth(item.name))
		max_host = math.max(max_host, vim.fn.strdisplaywidth(item.hostname))
	end
	for _, item in ipairs(servers.distrobox) do
		max_name = math.max(max_name, vim.fn.strdisplaywidth(item.name))
		max_host = math.max(max_host, vim.fn.strdisplaywidth(item.hostname))
	end

	local name_w = math.min(16, math.max(8, max_name))
	local host_w = math.min(24, math.max(15, max_host))
	local total = math.min(MAX_WIDTH, math.max(MIN_WIDTH, 1 + name_w + 2 + host_w + 1))

	-- Rebalance host_w to fit exact sidebar width.
	host_w = math.max(12, total - 1 - name_w - 2 - 1)
	return name_w, host_w, total
end

local function update_detail_line()
	if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
		return
	end
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return
	end
	if not state.detail_lnum then
		return
	end

	local lnum = vim.api.nvim_win_get_cursor(state.win)[1]
	local item = state.line_items[lnum]
	local text = truncate(format_detail(item), state.width - 1)

	vim.bo[state.buf].modifiable = true
	vim.api.nvim_buf_set_lines(state.buf, state.detail_lnum - 1, state.detail_lnum, false, { text })
	vim.bo[state.buf].modifiable = false

	vim.api.nvim_buf_clear_namespace(state.buf, NS, state.detail_lnum - 1, state.detail_lnum)
	vim.api.nvim_buf_add_highlight(state.buf, NS, item and "Special" or "Comment", state.detail_lnum - 1, 0, -1)
end

local function merge_distrobox(saved_list)
	local live_by_name = {}
	for _, row in ipairs(state.live_distrobox or {}) do
		live_by_name[row.name] = row
	end

	local seen_containers = {}
	local out = {}

	-- First include saved distrobox aliases (enriching with live status if present).
	for _, item in ipairs(saved_list or {}) do
		local live = live_by_name[item.address]
		local display = item.hostname
		if live and live.status and live.status ~= "" then
			local short_status = live.status:match("^(%S+)") or live.status
			if item.name == item.address then
				display = live.status
			else
				display = string.format("%s (%s)", item.address, short_status)
			end
		end
		table.insert(out, {
			name = item.name,
			hostname = display,
			address = item.address,
			path = item.path or "",
			type = "distrobox",
			source = "saved",
			deletable = true,
			status = live and live.status or "",
		})
		seen_containers[item.address] = true
	end

	-- Then include auto-discovered local distrobox containers not already covered by a saved alias.
	for _, row in ipairs(state.live_distrobox or {}) do
		if not seen_containers[row.name] then
			local display = (row.status and row.status ~= "") and row.status or (row.image or "container")
			table.insert(out, {
				name = row.name,
				hostname = display,
				address = row.name,
				path = "",
				type = "distrobox",
				source = "local_distrobox",
				deletable = false,
				status = row.status or "",
			})
		end
	end

	table.sort(out, function(a, b)
		return a.name < b.name
	end)
	return out
end

local function refresh_distrobox_async()
	if state.distrobox_loading then
		return
	end
	if vim.fn.executable("distrobox") ~= 1 then
		state.live_distrobox = {}
		return
	end
	state.distrobox_loading = true
	distrobox.list_containers_async(function(rows)
		state.distrobox_loading = false
		state.live_distrobox = rows or {}
		if M.is_open() then
			M.render()
			if state.callbacks and state.callbacks.on_resize then
				state.callbacks.on_resize()
			end
		end
	end)
end

function M.render()
	if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
		return
	end

	local servers = store.all_servers()
	servers.distrobox = merge_distrobox(servers.distrobox)
	local name_w, host_w, total_w = compute_columns(servers)
	state.width = total_w

	local rule = " " .. string.rep("─", math.max(10, total_w - 2))
	local lines = {}
	local hls = {} -- { lnum_0, hl, col_start, col_end }
	local line_items = {}

	local function add_line(text, hl_entries)
		table.insert(lines, text)
		local idx0 = #lines - 1
		if hl_entries then
			for _, h in ipairs(hl_entries) do
				table.insert(hls, { idx0, h[1], h[2], h[3] })
			end
		end
		return #lines
	end

	-- Header
	add_line(" 󰣀 Servers (SSH)", { { "Title", 0, -1 } })
	add_line(rule, { { "Comment", 0, -1 } })

	local header_str = " " .. pad_right("NAME", name_w) .. "  " .. pad_right("IP / HOST", host_w)
	add_line(header_str, { { "Directory", 0, -1 } })
	add_line(rule, { { "Comment", 0, -1 } })

	local first_item_lnum = nil
	if #servers.ssh == 0 then
		add_line(" (no servers saved yet)", { { "Comment", 0, -1 } })
		add_line(" Press [a] to add a host", { { "Comment", 0, -1 } })
	else
		for _, item in ipairs(servers.ssh) do
			local name_col = pad_right(item.name, name_w)
			local host_col = pad_right(item.hostname, host_w)
			local row = " " .. name_col .. "  " .. host_col
			local name_end = 1 + #name_col
			local host_start = name_end + 2
			local lnum = add_line(row, {
				{ "Identifier", 1, name_end },
				{ "String", host_start, -1 },
			})
			line_items[lnum] = item
			if not first_item_lnum then
				first_item_lnum = lnum
			end
		end
	end

	-- Distrobox section (shown when distrobox is installed or any entries exist)
	local has_distrobox_bin = vim.fn.executable("distrobox") == 1
	if #servers.distrobox > 0 or has_distrobox_bin then
		add_line("")
		add_line(" 󰆦 Distrobox", { { "Title", 0, -1 } })
		add_line(rule, { { "Comment", 0, -1 } })
		local db_hdr = " " .. pad_right("NAME", name_w) .. "  " .. pad_right("STATUS / BOX", host_w)
		add_line(db_hdr, { { "Directory", 0, -1 } })
		add_line(rule, { { "Comment", 0, -1 } })
		if #servers.distrobox == 0 then
			local empty_msg = state.distrobox_loading and " (loading containers...)" or " (no distrobox containers)"
			add_line(empty_msg, { { "Comment", 0, -1 } })
		else
			for _, item in ipairs(servers.distrobox) do
				local name_col = pad_right(item.name, name_w)
				local host_col = pad_right(item.hostname, host_w)
				local row = " " .. name_col .. "  " .. host_col
				local name_end = 1 + #name_col
				local host_start = name_end + 2
				local status_hl = (item.status and item.status:match("^Up")) and "DiagnosticOk" or "String"
				local lnum = add_line(row, {
					{ "Identifier", 1, name_end },
					{ status_hl, host_start, -1 },
				})
				line_items[lnum] = item
				if not first_item_lnum then
					first_item_lnum = lnum
				end
			end
		end
	end

	-- Detail preview + keybind footer
	add_line("")
	add_line(rule, { { "Comment", 0, -1 } })
	state.detail_lnum = add_line(" Select a server and press Enter", { { "Comment", 0, -1 } })
	add_line(rule, { { "Comment", 0, -1 } })
	add_line(" [Enter] connect   [1-9] pane #", { { "Comment", 0, -1 } })
	add_line(" [a] add  [d] del  [r] refresh", { { "Comment", 0, -1 } })
	add_line(" [q] close", { { "Comment", 0, -1 } })

	state.line_items = line_items

	vim.bo[state.buf].modifiable = true
	vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, lines)
	vim.bo[state.buf].modifiable = false

	vim.api.nvim_buf_clear_namespace(state.buf, NS, 0, -1)
	for _, h in ipairs(hls) do
		pcall(vim.api.nvim_buf_add_highlight, state.buf, NS, h[2], h[1], h[3], h[4])
	end

	if state.win and vim.api.nvim_win_is_valid(state.win) then
		vim.wo[state.win].winfixwidth = true
		pcall(vim.api.nvim_win_set_width, state.win, state.width)
		local cur = vim.api.nvim_win_get_cursor(state.win)[1]
		if not state.line_items[cur] and first_item_lnum then
			pcall(vim.api.nvim_win_set_cursor, state.win, { first_item_lnum, 1 })
		end
		update_detail_line()
	end
end

local function current_item()
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return nil
	end
	local lnum = vim.api.nvim_win_get_cursor(state.win)[1]
	return state.line_items[lnum]
end

local function prompt_add_ssh()
	vim.ui.input({ prompt = "SSH alias (for `ssh <alias>`): " }, function(name)
		if not name then
			return
		end
		name = vim.trim(name)
		if name == "" then
			return
		end
		if not name:match("^[%w%._%-]+$") then
			vim.notify("Alias can only contain letters, numbers, '.', '_', and '-'", vim.log.levels.WARN)
			return
		end

		vim.ui.input({ prompt = "Address (e.g. ubuntu@190.x.x.x or 190.x.x.x): " }, function(address)
			if not address then
				return
			end
			address = vim.trim(address)
			if address == "" then
				return
			end

			store.set(name, {
				type = "ssh",
				address = address,
				path = "",
			})
			vim.notify(string.format("Saved SSH %s -> %s (ready for `ssh %s`)", name, address, name), vim.log.levels.INFO)
			M.render()
			if state.callbacks and state.callbacks.on_resize then
				state.callbacks.on_resize()
			end
		end)
	end)
end

local function prompt_add_distrobox()
	vim.ui.input({ prompt = "Distrobox container name: " }, function(container)
		if not container then
			return
		end
		container = vim.trim(container)
		if container == "" then
			return
		end

		vim.ui.input({ prompt = "Display alias (leave empty to use '" .. container .. "'): " }, function(alias)
			if alias == nil then
				return
			end
			alias = vim.trim(alias)
			if alias == "" then
				alias = container
			end

			store.set(alias, {
				type = "distrobox",
				address = container,
				path = "",
			})
			vim.notify(string.format("Saved Distrobox %s -> %s", alias, container), vim.log.levels.INFO)
			M.render()
			if state.callbacks and state.callbacks.on_resize then
				state.callbacks.on_resize()
			end
		end)
	end)
end

local function prompt_add_server()
	vim.ui.select({ "SSH server", "Distrobox container" }, {
		prompt = "Add to Ymode sidebar:",
	}, function(choice)
		if choice == "SSH server" then
			prompt_add_ssh()
		elseif choice == "Distrobox container" then
			prompt_add_distrobox()
		end
	end)
end

local function prompt_delete_server()
	local item = current_item()
	if not item then
		return
	end
	if not item.deletable then
		if item.source == "local_distrobox" then
			vim.notify(
				string.format("'%s' is an auto-discovered local Distrobox container (remove it via `distrobox rm %s`)", item.name, item.name),
				vim.log.levels.WARN
			)
		else
			vim.notify(
				string.format("'%s' comes from ~/.ssh/config — edit ~/.ssh/config directly to remove it", item.name),
				vim.log.levels.WARN
			)
		end
		return
	end

	vim.ui.select({ "Yes, delete", "Cancel" }, {
		prompt = string.format("Delete saved %s '%s' (%s)?", item.type, item.name, item.address),
	}, function(choice)
		if choice ~= "Yes, delete" then
			return
		end
		store.remove(item.name)
		vim.notify("Removed saved entry: " .. item.name, vim.log.levels.INFO)
		M.render()
		if state.callbacks and state.callbacks.on_resize then
			state.callbacks.on_resize()
		end
	end)
end

local function bind_keymaps(buf)
	local opts = { buffer = buf, silent = true, nowait = true }

	vim.keymap.set("n", "<CR>", function()
		local item = current_item()
		if item and state.callbacks and state.callbacks.on_connect then
			state.callbacks.on_connect(item, nil)
		end
	end, vim.tbl_extend("force", opts, { desc = "Connect server in terminal pane" }))

	for slot = 1, 9 do
		vim.keymap.set("n", tostring(slot), function()
			local item = current_item()
			if item and state.callbacks and state.callbacks.on_connect then
				state.callbacks.on_connect(item, slot)
			end
		end, vim.tbl_extend("force", opts, { desc = "Connect server in pane " .. slot }))
	end

	vim.keymap.set("n", "a", prompt_add_server, vim.tbl_extend("force", opts, { desc = "Add SSH server or Distrobox" }))
	vim.keymap.set("n", "d", prompt_delete_server, vim.tbl_extend("force", opts, { desc = "Delete saved entry" }))
	vim.keymap.set("n", "r", function()
		pcall(store.sync_ssh_config)
		M.render()
		refresh_distrobox_async()
		if state.callbacks and state.callbacks.on_resize then
			state.callbacks.on_resize()
		end
	end, vim.tbl_extend("force", opts, { desc = "Refresh servers & distrobox list" }))

	vim.keymap.set("n", "q", function()
		M.close()
	end, vim.tbl_extend("force", opts, { desc = "Close servers sidebar" }))

	vim.api.nvim_create_autocmd("CursorMoved", {
		group = vim.api.nvim_create_augroup("ymode_servers_cursor", { clear = true }),
		buffer = buf,
		callback = update_detail_line,
	})
end

local function ensure_buf()
	if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
		return state.buf
	end

	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = "hide"
	vim.bo[buf].swapfile = false
	vim.bo[buf].buflisted = false
	vim.bo[buf].filetype = "ymode-servers"
	vim.bo[buf].modifiable = false
	pcall(vim.api.nvim_buf_set_name, buf, "Ymode Servers")

	bind_keymaps(buf)
	state.buf = buf
	return buf
end

function M.is_open(tabpage)
	if not state.win or not vim.api.nvim_win_is_valid(state.win) then
		return false
	end
	if tabpage then
		return vim.api.nvim_win_get_tabpage(state.win) == tabpage
	end
	return true
end

function M.window()
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		return state.win
	end
	return nil
end

function M.width()
	return state.width
end

function M.open(callbacks, opts)
	opts = opts or {}
	if callbacks then
		state.callbacks = callbacks
	end

	-- Sync any existing saved aliases to ~/.ssh/ynvim_hosts so `ssh <name>` works in terminals.
	pcall(store.sync_ssh_config)

	local cur_tab = vim.api.nvim_get_current_tabpage()
	if M.is_open(cur_tab) then
		M.render()
		if opts.focus ~= false then
			vim.api.nvim_set_current_win(state.win)
		end
		return state.win
	end

	-- Close stale window on any other tabpage before reopening on this tabpage.
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		pcall(vim.api.nvim_win_close, state.win, true)
		state.win = nil
	end

	local prev_win = vim.api.nvim_get_current_win()
	local buf = ensure_buf()

	vim.cmd("topleft vertical " .. state.width .. "split")
	local win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_set_buf(win, buf)
	state.win = win

	local wo = vim.wo[win]
	wo.number = false
	wo.relativenumber = false
	wo.signcolumn = "no"
	wo.foldcolumn = "0"
	wo.wrap = false
	wo.cursorline = true
	wo.winfixwidth = true
	wo.spell = false
	wo.list = false

	M.render()
	refresh_distrobox_async()

	if opts.focus == false and vim.api.nvim_win_is_valid(prev_win) then
		vim.api.nvim_set_current_win(prev_win)
	end

	if state.callbacks and state.callbacks.on_resize and not opts.skip_resize then
		state.callbacks.on_resize()
	end

	return win
end

function M.close(opts)
	opts = opts or {}
	if state.win and vim.api.nvim_win_is_valid(state.win) then
		pcall(vim.api.nvim_win_close, state.win, true)
	end
	state.win = nil
	if state.callbacks and state.callbacks.on_resize and not opts.skip_resize then
		state.callbacks.on_resize()
	end
end

function M.toggle(callbacks)
	if callbacks then
		state.callbacks = callbacks
	end
	local cur_tab = vim.api.nvim_get_current_tabpage()
	if M.is_open(cur_tab) then
		M.close()
	else
		M.open(callbacks, { focus = true })
	end
end

function M.destroy()
	M.close({ skip_resize = true })
	if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
		pcall(vim.api.nvim_buf_delete, state.buf, { force = true })
	end
	state.buf = nil
	state.line_items = {}
end

return M
