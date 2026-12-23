local layouts = require("mode.layouts")
local sidebar = require("mode.sidebar")
local store = require("remote.store")

local M = {}

local KNOWN_SHELLS = {
	bash = true,
	zsh = true,
	fish = true,
	sh = true,
	dash = true,
	ksh = true,
	nu = true,
	tcsh = true,
	csh = true,
}

local state = {
	terms_tab = nil,
	last_code_tab = nil,
	count = layouts.DEFAULT_COUNT,
	slots = {}, -- [1..count] = { id, bufnr, job_id, win, label, detail, exited, closing, is_remote_shell, workspace_key }
	last_focused_slot = 1,
	workspace = nil, -- { key, name, workspace_dir, mount_dir } when bound to :Yconnect
	local_only = false,
	origin_cwd = nil,
	rebuilding = false,
}

local function sh_quote(s)
	return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function is_valid_tab(tab)
	return tab ~= nil and vim.api.nvim_tabpage_is_valid(tab)
end

local function is_terms_running()
	return is_valid_tab(state.terms_tab)
end

function M.is_terms_running()
	return is_terms_running()
end

function M.is_terms_mode()
	return is_terms_running() and vim.api.nvim_get_current_tabpage() == state.terms_tab
end

function M.current_mode()
	return M.is_terms_mode() and "terms" or "code"
end

function M.status()
	if not M.is_terms_mode() then
		return ""
	end
	if state.local_only then
		return string.format("TERMS (%d·local)", state.count)
	end
	return string.format("TERMS (%d)", state.count)
end

local function get_agent_bridge()
	return _G.ynvim_agent
end

local function agent_win_in_terms()
	if not is_terms_running() then
		return nil, nil
	end
	local bridge = get_agent_bridge()
	if not bridge or not bridge.get_open_window then
		return nil, nil
	end
	local win = bridge.get_open_window(state.terms_tab)
	if win and vim.api.nvim_win_is_valid(win) then
		return win, bridge.width and bridge.width() or vim.api.nvim_win_get_width(win)
	end
	return nil, nil
end

local function find_slot_by_win(win)
	for i, slot in ipairs(state.slots) do
		if slot.win == win then
			return i, slot
		end
	end
	return nil, nil
end

local function get_slot_proc_state(slot)
	if not slot or slot.exited or not slot.job_id then
		return "exited"
	end
	local wait_res = vim.fn.jobwait({ slot.job_id }, 0)
	if not wait_res or wait_res[1] ~= -1 then
		slot.exited = true
		return "exited"
	end
	if slot.is_remote_shell then
		return "busy"
	end

	if vim.fn.has("linux") == 1 then
		local ok_pid, pid = pcall(vim.fn.jobpid, slot.job_id)
		if ok_pid and pid and pid > 0 then
			-- Check root executable is an interactive shell.
			local ok_comm, comm_lines = pcall(vim.fn.readfile, "/proc/" .. pid .. "/comm")
			if ok_comm and comm_lines and comm_lines[1] then
				local comm = vim.trim(comm_lines[1])
				if not KNOWN_SHELLS[comm] then
					return "busy"
				end
			end

			-- Compare pgrp (field 5) vs controlling terminal foreground pgrp tpgid (field 8).
			local ok_stat, stat_lines = pcall(vim.fn.readfile, "/proc/" .. pid .. "/stat")
			if ok_stat and stat_lines and stat_lines[1] then
				local rest = stat_lines[1]:match("%)%s+(.+)$")
				if rest then
					local fields = vim.split(rest, "%s+")
					local pgrp = tonumber(fields[3])
					local tpgid = tonumber(fields[6])
					if pgrp and tpgid and tpgid > 0 and pgrp ~= tpgid then
						return "busy"
					end
				end
			end

			-- Also check direct child processes.
			local ok_ch, ch_lines = pcall(vim.fn.readfile, "/proc/" .. pid .. "/task/" .. pid .. "/children")
			if ok_ch and ch_lines and vim.trim(table.concat(ch_lines, " ")) ~= "" then
				return "busy"
			end

			return "free"
		end
	end

	return slot.connected_label and "busy" or "free"
end

local function is_slot_free(slot)
	local st = get_slot_proc_state(slot)
	return st == "free" or st == "exited"
end

local function format_winbar(slot)
	local tag = string.format(" %%#Title#[%d]%%*", slot.id)
	if slot.exited then
		return tag .. " %#WarningMsg#exited (Enter to restart)%*"
	end
	local proc_state = get_slot_proc_state(slot)
	if proc_state == "free" and not slot.is_remote_shell then
		slot.connected_label = nil
		slot.connected_detail = nil
	end
	local label = slot.connected_label or slot.label or "local"
	local detail = slot.connected_detail
	if detail and detail ~= "" and detail ~= label then
		return string.format("%s %%#Identifier#%s%%* %%#Comment#(%s)%%*", tag, label, detail)
	end
	return string.format("%s %%#Comment#%s%%*", tag, label)
end

local function refresh_slot_winbar(slot)
	if slot and slot.win and vim.api.nvim_win_is_valid(slot.win) then
		vim.wo[slot.win].winbar = format_winbar(slot)
	end
end

local function refresh_all_winbars()
	for _, slot in ipairs(state.slots) do
		refresh_slot_winbar(slot)
	end
end

local function apply_term_win_opts(win, slot)
	if not win or not vim.api.nvim_win_is_valid(win) then
		return
	end
	local wo = vim.wo[win]
	wo.number = false
	wo.relativenumber = false
	wo.signcolumn = "no"
	wo.foldcolumn = "0"
	wo.cursorline = false
	wo.wrap = false
	wo.spell = false
	wo.list = false
	wo.winfixwidth = false
	wo.winfixheight = false
	if slot then
		wo.winbar = format_winbar(slot)
	end
end

local function equalize_terms_grid()
	if not is_terms_running() or state.rebuilding then
		return
	end
	if vim.api.nvim_get_current_tabpage() ~= state.terms_tab then
		return
	end

	local wins = {}
	for i = 1, state.count do
		local slot = state.slots[i]
		if not slot or not slot.win or not vim.api.nvim_win_is_valid(slot.win) then
			return
		end
		wins[i] = slot.win
	end

	local left_win = sidebar.is_open(state.terms_tab) and sidebar.window() or nil
	local left_width = left_win and sidebar.width() or nil
	local right_win, right_width = agent_win_in_terms()

	layouts.equalize(state.count, wins, {
		left_win = left_win,
		left_width = left_width,
		right_win = right_win,
		right_width = right_width,
	})
end

local function bind_term_keymaps(buf)
	vim.keymap.set("t", "<C-q>", "<C-\\><C-n><Cmd>checktime<CR>", {
		buffer = buf,
		silent = true,
		nowait = true,
		desc = "Terminal normal mode, reload changed files",
	})
end

local function resolve_default_spawn()
	if not state.local_only and state.workspace then
		local ok_r, remote = pcall(require, "remote")
		if ok_r and remote.terminal_spec then
			local spec = remote.terminal_spec(state.workspace.workspace_dir)
			if spec and spec.cmd then
				return {
					cmd = spec.cmd,
					cwd = spec.dir or (vim.env.HOME or "/"),
					label = spec.name or state.workspace.name or "remote",
					is_remote_shell = true,
					workspace_key = spec.key or state.workspace.key,
				}
			end
		end
	end

	local cwd = state.origin_cwd
	if not cwd or vim.fn.isdirectory(cwd) ~= 1 then
		cwd = vim.fn.getcwd()
	end
	return {
		cmd = { vim.o.shell },
		cwd = cwd,
		label = "local",
		is_remote_shell = false,
		workspace_key = nil,
	}
end

local function stop_slot_job(slot)
	if not slot then
		return
	end
	slot.closing = true
	if slot.job_id then
		pcall(vim.fn.jobstop, slot.job_id)
		slot.job_id = nil
	end
	if slot.bufnr and vim.api.nvim_buf_is_valid(slot.bufnr) then
		pcall(vim.api.nvim_buf_delete, slot.bufnr, { force = true })
	end
	slot.bufnr = nil
	slot.exited = false
end

local spawn_slot

spawn_slot = function(slot_idx, custom_opts)
	custom_opts = custom_opts or {}
	local slot = state.slots[slot_idx]
	if not slot or not slot.win or not vim.api.nvim_win_is_valid(slot.win) then
		return
	end

	local old_buf = slot.bufnr
	local old_job = slot.job_id
	slot.closing = true
	if old_job then
		pcall(vim.fn.jobstop, old_job)
	end

	local spec = custom_opts.cmd and {
		cmd = custom_opts.cmd,
		cwd = custom_opts.cwd or state.origin_cwd or vim.fn.getcwd(),
		label = custom_opts.label or "local",
		is_remote_shell = custom_opts.is_remote_shell == true,
		workspace_key = custom_opts.workspace_key,
	} or resolve_default_spawn()

	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].bufhidden = "hide"
	vim.bo[buf].buflisted = false
	vim.bo[buf].swapfile = false

	slot.bufnr = buf
	slot.job_id = nil
	slot.label = spec.label
	slot.connected_label = custom_opts.connected_label
	slot.connected_detail = custom_opts.connected_detail
	slot.is_remote_shell = spec.is_remote_shell
	slot.workspace_key = spec.workspace_key
	slot.exited = false
	slot.closing = false

	vim.api.nvim_win_set_buf(slot.win, buf)
	apply_term_win_opts(slot.win, slot)

	if old_buf and old_buf ~= buf and vim.api.nvim_buf_is_valid(old_buf) then
		pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
	end

	vim.api.nvim_win_call(slot.win, function()
		local job_id = vim.fn.termopen(spec.cmd, {
			cwd = spec.cwd,
			on_exit = function()
				vim.schedule(function()
					if slot.closing or slot.bufnr ~= buf then
						return
					end
					slot.exited = true
					slot.connected_label = nil
					slot.connected_detail = nil
					refresh_slot_winbar(slot)
					if vim.api.nvim_buf_is_valid(buf) then
						vim.keymap.set("n", "<CR>", function()
							if state.slots[slot_idx] == slot then
								spawn_slot(slot_idx)
								vim.cmd("startinsert!")
							end
						end, { buffer = buf, silent = true, nowait = true, desc = "Restart terminal shell" })
					end
				end)
			end,
		})
		slot.job_id = job_id
	end)

	bind_term_keymaps(buf)
	refresh_slot_winbar(slot)
end

local function build_connect_cmd(item)
	if item.type == "distrobox" then
		return "distrobox enter " .. sh_quote(item.address)
	end
	if item.ssh_alias_ready then
		return "ssh " .. item.name
	end
	if item.port and item.port ~= "" then
		return string.format("ssh -p %s %s", sh_quote(item.port), sh_quote(item.address))
	end
	return "ssh " .. sh_quote(item.address)
end

local function connect_in_slot(slot_idx, item)
	local slot = state.slots[slot_idx]
	if not slot or not slot.win or not vim.api.nvim_win_is_valid(slot.win) then
		return
	end

	local cmd = build_connect_cmd(item)
	local display_label = (item.type == "distrobox" and "box:" or "ssh:") .. item.name
	local display_detail = item.hostname ~= "" and item.hostname or item.address

	state.last_focused_slot = slot_idx
	vim.api.nvim_set_current_win(slot.win)

	local proc_state = get_slot_proc_state(slot)
	if proc_state == "free" and not slot.is_remote_shell and slot.job_id then
		slot.connected_label = display_label
		slot.connected_detail = display_detail
		refresh_slot_winbar(slot)
		vim.fn.chansend(slot.job_id, cmd .. "\r")
		vim.cmd("startinsert!")
		return
	end

	-- Pane is busy or exited: cleanly respawn a local shell that runs the connect command
	-- and drops back into an interactive shell once the remote session exits.
	local wrapped = string.format("%s; exec %s", cmd, vim.fn.shellescape(vim.o.shell))
	spawn_slot(slot_idx, {
		cmd = { "/bin/sh", "-c", wrapped },
		cwd = state.origin_cwd or vim.fn.getcwd(),
		label = "local",
		connected_label = display_label,
		connected_detail = display_detail,
		is_remote_shell = false,
	})
	vim.cmd("startinsert!")
end

local function handle_sidebar_connect(item, explicit_slot)
	if not is_terms_running() then
		return
	end

	if explicit_slot then
		if explicit_slot < 1 or explicit_slot > state.count then
			vim.notify(
				string.format("Pane %d is not open (currently %d panes — use :Ymode terms %d)", explicit_slot, state.count, explicit_slot),
				vim.log.levels.WARN
			)
			return
		end
		connect_in_slot(explicit_slot, item)
		return
	end

	local preferred = math.min(state.count, math.max(1, state.last_focused_slot or 1))
	local preferred_slot = state.slots[preferred]
	if preferred_slot and is_slot_free(preferred_slot) then
		connect_in_slot(preferred, item)
		return
	end

	-- Last focused pane is busy: ask the user to pick pane 1..N.
	local choices = {}
	for i = 1, state.count do
		local slot = state.slots[i]
		local st = get_slot_proc_state(slot)
		local desc
		if st == "free" then
			desc = string.format("[%d] free (%s)", i, slot.label or "local")
		elseif st == "exited" then
			desc = string.format("[%d] exited (restart)", i)
		else
			local current = slot.connected_label or slot.label or "running"
			desc = string.format("[%d] busy (%s) — replace", i, current)
		end
		table.insert(choices, { index = i, label = desc })
	end

	vim.ui.select(choices, {
		prompt = string.format("Pane [%d] is busy. Pick pane (1..%d) for %s:", preferred, state.count, item.name),
		format_item = function(c)
			return c.label
		end,
	}, function(choice)
		if choice then
			connect_in_slot(choice.index, item)
		end
	end)
end

local function sidebar_callbacks()
	return {
		on_connect = handle_sidebar_connect,
		on_resize = function()
			vim.schedule(equalize_terms_grid)
		end,
	}
end

function M.toggle_sidebar()
	if not M.is_terms_mode() then
		return
	end
	sidebar.toggle(sidebar_callbacks())
end

function M.on_agent_changed()
	if M.is_terms_mode() then
		vim.schedule(equalize_terms_grid)
	end
end

local function rebuild_terms_layout(new_count, opts)
	opts = opts or {}
	if not is_terms_running() then
		return
	end

	vim.api.nvim_set_current_tabpage(state.terms_tab)
	state.rebuilding = true

	local had_sidebar = sidebar.is_open(state.terms_tab)
	local agent_win = agent_win_in_terms()
	local had_agent = agent_win ~= nil
	local want_agent = had_agent
	if opts.agent == true then
		want_agent = true
	elseif opts.agent == false then
		want_agent = false
	end

	-- Temporarily detach sidebars (keeping their buffers/jobs alive).
	if had_sidebar then
		sidebar.close({ skip_resize = true })
	end
	if had_agent then
		local bridge = get_agent_bridge()
		if bridge and bridge.close then
			pcall(bridge.close, { skip_notify = true })
		elseif agent_win and vim.api.nvim_win_is_valid(agent_win) then
			pcall(vim.api.nvim_win_close, agent_win, true)
		end
	end

	-- Ensure we have a single clean anchor window on the terms tabpage before stopping old jobs.
	local cur_wins = vim.api.nvim_tabpage_list_wins(state.terms_tab)
	local anchor = cur_wins[1]
	for _, w in ipairs(cur_wins) do
		if vim.api.nvim_win_get_config(w).relative == "" then
			anchor = w
			break
		end
	end
	vim.api.nvim_set_current_win(anchor)
	pcall(vim.cmd, "silent! only")
	anchor = vim.api.nvim_get_current_win()

	local temp_buf = nil
	local old_count = #state.slots

	-- Reset mode: park a temporary scratch buffer on the anchor window so deleting old
	-- terminal buffers never causes Neovim to close the terms tabpage.
	if opts.reset then
		temp_buf = vim.api.nvim_create_buf(false, true)
		vim.api.nvim_win_set_buf(anchor, temp_buf)
		for i = old_count, 1, -1 do
			stop_slot_job(state.slots[i])
			state.slots[i] = nil
		end
		old_count = 0
	elseif new_count < old_count then
		-- Shrinking: terminate and remove only the last panes, preserving 1..new_count.
		-- Park anchor on slot 1's preserved buffer first so anchor never holds a deleted buffer.
		if state.slots[1] and state.slots[1].bufnr and vim.api.nvim_buf_is_valid(state.slots[1].bufnr) then
			vim.api.nvim_win_set_buf(anchor, state.slots[1].bufnr)
		end
		for i = old_count, new_count + 1, -1 do
			stop_slot_job(state.slots[i])
			state.slots[i] = nil
		end
		old_count = new_count
	end

	-- Build exact preset grid windows for new_count.
	local wins = layouts.build(new_count, anchor)
	state.count = new_count

	-- Re-attach preserved slots 1..old_count, and spawn new slots (old_count+1)..new_count.
	for i = 1, new_count do
		local slot = state.slots[i]
		if slot and slot.bufnr and vim.api.nvim_buf_is_valid(slot.bufnr) then
			slot.id = i
			slot.win = wins[i]
			vim.api.nvim_win_set_buf(wins[i], slot.bufnr)
			apply_term_win_opts(wins[i], slot)
		else
			state.slots[i] = {
				id = i,
				win = wins[i],
				bufnr = nil,
				job_id = nil,
				label = "local",
				exited = false,
				closing = false,
			}
			spawn_slot(i)
		end
	end

	if temp_buf and vim.api.nvim_buf_is_valid(temp_buf) then
		pcall(vim.api.nvim_buf_delete, temp_buf, { force = true })
	end

	state.last_focused_slot = math.min(new_count, math.max(1, state.last_focused_slot or 1))
	local focus_slot = state.slots[state.last_focused_slot] or state.slots[1]
	if focus_slot and focus_slot.win and vim.api.nvim_win_is_valid(focus_slot.win) then
		vim.api.nvim_set_current_win(focus_slot.win)
	end

	-- Re-attach sidebars if they were open (or requested via --agent).
	if had_sidebar then
		sidebar.open(sidebar_callbacks(), { focus = false, skip_resize = true })
	end
	if want_agent then
		local bridge = get_agent_bridge()
		if bridge and bridge.open then
			pcall(bridge.open, { skip_notify = true })
		end
		if focus_slot and focus_slot.win and vim.api.nvim_win_is_valid(focus_slot.win) and opts.agent ~= true then
			vim.api.nvim_set_current_win(focus_slot.win)
		end
	end

	state.rebuilding = false
	equalize_terms_grid()
	vim.cmd("redrawtabline")
end

local function detect_active_workspace()
	local ok_r, remote = pcall(require, "remote")
	if not ok_r or not remote.active then
		return nil
	end
	local info = remote.active()
	if not info then
		return nil
	end
	local name = info.alias and (info.type .. ":" .. info.alias) or (info.type .. ":" .. (info.label or info.address))
	return {
		key = info.key,
		name = name,
		workspace_dir = info.workspace_dir,
		mount_dir = info.mount_dir,
	}
end

local function enter_terms(opts)
	opts = opts or {}

	-- Remember which code tab we came from.
	if not M.is_terms_mode() then
		state.last_code_tab = vim.api.nvim_get_current_tabpage()
	end

	local target_count = opts.count
	if target_count then
		if target_count < layouts.MIN_COUNT or target_count > layouts.MAX_COUNT then
			vim.notify(
				string.format("Ymode terms supports %d..%d terminals (max 9 for 3x3)", layouts.MIN_COUNT, layouts.MAX_COUNT),
				vim.log.levels.WARN
			)
			return
		end
	end

	-- Sync saved SSH aliases so `ssh <name>` works in terminals.
	pcall(store.sync_ssh_config)

	-- First-time creation of terms tabpage.
	if not is_terms_running() then
		local count = target_count or layouts.DEFAULT_COUNT
		state.origin_cwd = vim.fn.getcwd()
		state.local_only = opts.local_only == true
		state.workspace = (not state.local_only) and detect_active_workspace() or nil
		state.slots = {}
		state.last_focused_slot = 1

		vim.cmd("tabnew")
		state.terms_tab = vim.api.nvim_get_current_tabpage()

		if state.workspace and state.workspace.workspace_dir and vim.fn.isdirectory(state.workspace.workspace_dir) == 1 then
			pcall(vim.cmd, "tcd " .. vim.fn.fnameescape(state.workspace.workspace_dir))
		elseif state.origin_cwd and vim.fn.isdirectory(state.origin_cwd) == 1 then
			pcall(vim.cmd, "tcd " .. vim.fn.fnameescape(state.origin_cwd))
		end

		rebuild_terms_layout(count, { agent = opts.agent })

		local focus_slot = state.slots[1]
		if focus_slot and focus_slot.win and vim.api.nvim_win_is_valid(focus_slot.win) and opts.agent ~= true then
			vim.api.nvim_set_current_win(focus_slot.win)
			vim.cmd("startinsert!")
		end

		local scope = state.workspace and (" (" .. state.workspace.name .. ")") or " (local)"
		vim.notify(
			string.format("Ymode terms: %d panes [%s]%s", count, layouts.describe(count), scope),
			vim.log.levels.INFO
		)
		return
	end

	-- Terms tabpage already exists: switch to it and preserve sessions unless count/reset changed.
	if opts.local_only then
		state.local_only = true
		state.workspace = nil
	end

	vim.api.nvim_set_current_tabpage(state.terms_tab)

	local count = target_count or state.count
	local need_rebuild = opts.reset or (count ~= state.count)

	if need_rebuild then
		rebuild_terms_layout(count, { reset = opts.reset, agent = opts.agent })
		local msg = opts.reset and string.format("Ymode terms: reset %d panes [%s]", count, layouts.describe(count))
			or string.format("Ymode terms: %d panes [%s]", count, layouts.describe(count))
		vim.notify(msg, vim.log.levels.INFO)
	else
		if opts.agent == true then
			local bridge = get_agent_bridge()
			if bridge and bridge.open then
				pcall(bridge.open)
			end
		elseif opts.agent == false then
			local bridge = get_agent_bridge()
			if bridge and bridge.close then
				pcall(bridge.close)
			end
		end
		equalize_terms_grid()
		refresh_all_winbars()
		vim.cmd("redrawtabline")
	end
end

local function end_terms()
	if not is_terms_running() then
		vim.notify("Ymode terms is not running", vim.log.levels.INFO)
		return
	end

	local terms_tab = state.terms_tab
	state.rebuilding = true

	-- Close servers sidebar and agent window on the terms tabpage.
	sidebar.destroy()
	local agent_win = agent_win_in_terms()
	if agent_win and vim.api.nvim_win_is_valid(agent_win) then
		local bridge = get_agent_bridge()
		if bridge and bridge.close then
			pcall(bridge.close, { skip_notify = true })
		else
			pcall(vim.api.nvim_win_close, agent_win, true)
		end
	end

	-- Step out of any FUSE mount dir before closing jobs/tabpage.
	if vim.api.nvim_tabpage_is_valid(terms_tab) then
		pcall(vim.api.nvim_set_current_tabpage, terms_tab)
		pcall(vim.cmd, "tcd " .. vim.fn.fnameescape(vim.env.HOME or "/"))
	end

	-- Pick a code tab to return to before closing the terms tabpage.
	local target_tab = nil
	if is_valid_tab(state.last_code_tab) and state.last_code_tab ~= terms_tab then
		target_tab = state.last_code_tab
	else
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			if tab ~= terms_tab then
				target_tab = tab
				break
			end
		end
	end

	-- Stop all terminal jobs and delete their buffers.
	for i = #state.slots, 1, -1 do
		stop_slot_job(state.slots[i])
		state.slots[i] = nil
	end

	if vim.api.nvim_tabpage_is_valid(terms_tab) then
		if #vim.api.nvim_list_tabpages() > 1 then
			local tabnr = vim.api.nvim_tabpage_get_number(terms_tab)
			pcall(vim.cmd, tabnr .. "tabclose!")
		else
			-- Edge case: terms was the only tabpage; turn it into a clean empty code buffer.
			pcall(vim.api.nvim_set_current_tabpage, terms_tab)
			pcall(vim.cmd, "enew")
		end
	end

	if target_tab and vim.api.nvim_tabpage_is_valid(target_tab) then
		vim.api.nvim_set_current_tabpage(target_tab)
	end

	state.terms_tab = nil
	state.slots = {}
	state.workspace = nil
	state.local_only = false
	state.count = layouts.DEFAULT_COUNT
	state.last_focused_slot = 1
	state.rebuilding = false

	vim.cmd("redrawtabline")
	vim.notify("Ymode terms ended (returned to code mode)", vim.log.levels.INFO)
end

local function enter_code(opts)
	opts = opts or {}

	if opts.end_mode then
		vim.notify("Code mode is the primary workspace; use `:Ymode terms --end` to end terms mode", vim.log.levels.INFO)
		return
	end

	if not M.is_terms_mode() then
		if opts.agent == true then
			local bridge = get_agent_bridge()
			if bridge and bridge.open then
				pcall(bridge.open)
			end
		elseif opts.agent == false then
			local bridge = get_agent_bridge()
			if bridge and bridge.close then
				pcall(bridge.close)
			end
		end
		return
	end

	local target = nil
	if is_valid_tab(state.last_code_tab) and state.last_code_tab ~= state.terms_tab then
		target = state.last_code_tab
	else
		for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
			if tab ~= state.terms_tab then
				target = tab
				break
			end
		end
	end

	if target then
		vim.api.nvim_set_current_tabpage(target)
	else
		vim.cmd("tabnew")
		state.last_code_tab = vim.api.nvim_get_current_tabpage()
	end

	if opts.agent == true then
		local bridge = get_agent_bridge()
		if bridge and bridge.open then
			pcall(bridge.open)
		end
	elseif opts.agent == false then
		local bridge = get_agent_bridge()
		if bridge and bridge.close then
			pcall(bridge.close)
		end
	end

	vim.cmd("redrawtabline")
end

local function parse_args(fargs, bang)
	local parsed = {
		mode = nil,
		count = nil,
		end_mode = false,
		reset = bang == true,
		local_only = false,
		agent = nil,
	}

	for _, arg in ipairs(fargs) do
		if arg == "code" or arg == "terms" then
			parsed.mode = arg
		elseif arg == "--end" then
			parsed.end_mode = true
		elseif arg == "--reset" then
			parsed.reset = true
		elseif arg == "--local" then
			parsed.local_only = true
		elseif arg == "--agent" then
			parsed.agent = true
		elseif arg == "--no-agent" then
			parsed.agent = false
		elseif arg:match("^%d+$") then
			parsed.count = tonumber(arg)
		else
			return nil, "Unknown argument: " .. arg
		end
	end

	return parsed, nil
end

local function cmd_ymode(cmd_opts)
	local parsed, err = parse_args(cmd_opts.fargs, cmd_opts.bang)
	if err then
		vim.notify("Ymode: " .. err .. " (usage: :Ymode <code|terms> [1-9] [--local] [--reset] [--end] [--agent|--no-agent])", vim.log.levels.ERROR)
		return
	end

	-- No mode given: toggle between code and terms (unless count/flags imply terms).
	if not parsed.mode then
		if parsed.count or parsed.end_mode or parsed.reset or parsed.local_only then
			parsed.mode = "terms"
		else
			parsed.mode = M.is_terms_mode() and "code" or "terms"
		end
	end

	if parsed.mode == "code" then
		enter_code(parsed)
		return
	end

	if parsed.mode == "terms" then
		if parsed.end_mode then
			end_terms()
		else
			enter_terms(parsed)
		end
	end
end

local function complete_ymode(arglead, cmdline)
	local before = cmdline:sub(1, vim.fn.getcmdpos() - 1)
	local tokens = vim.split(vim.trim(before), "%s+")
	local trailing_space = before:match("%s$") ~= nil
	local idx = trailing_space and #tokens or (#tokens - 1)

	local candidates = {}
	if idx <= 1 then
		candidates = { "code", "terms" }
	elseif tokens[2] == "terms" then
		candidates = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "--end", "--reset", "--local", "--agent", "--no-agent" }
	elseif tokens[2] == "code" then
		candidates = { "--agent", "--no-agent" }
	end

	local out = {}
	for _, c in ipairs(candidates) do
		if vim.startswith(c, arglead) then
			table.insert(out, c)
		end
	end
	return out
end

--- Custom top tabline shown automatically by `showtabline = 1` ONLY when >1 tabpage is active.
function M.tabline()
	local tabs = vim.api.nvim_list_tabpages()
	if #tabs <= 1 then
		return ""
	end

	local cur_tab = vim.api.nvim_get_current_tabpage()
	local ok_r, remote = pcall(require, "remote")
	local parts = {}

	for i, tab in ipairs(tabs) do
		local hl = (tab == cur_tab) and "%#TabLineSel#" or "%#TabLine#"
		local label

		if tab == state.terms_tab then
			local suffix = ""
			if state.workspace and state.workspace.name then
				suffix = " · " .. state.workspace.name
			elseif state.local_only then
				suffix = " · local"
			end
			label = string.format(" 󰆍 Terms (%d)%s ", state.count, suffix)
		else
			local cwd = vim.fn.getcwd(-1, i)
			local remote_label = ""
			if ok_r and remote.active then
				local info = remote.active(cwd)
				if info then
					remote_label = " · " .. (info.alias and (info.type .. ":" .. info.alias) or (info.type .. ":" .. (info.label or info.address)))
				end
			end
			label = string.format(" 󰨞 Code%s ", remote_label)
		end

		table.insert(parts, string.format("%s%%%dT%s", hl, i, label))
	end

	table.insert(parts, "%#TabLineFill#%T")
	return table.concat(parts)
end

function M.setup()
	vim.o.showtabline = 1
	vim.o.tabline = "%!v:lua.require('mode').tabline()"

	vim.api.nvim_create_user_command("Ymode", cmd_ymode, {
		nargs = "*",
		bang = true,
		complete = complete_ymode,
		desc = "Switch workspace layout mode (:Ymode code | :Ymode terms [1-9] [--local] [--reset] [--end] [--agent|--no-agent])",
	})

	local group = vim.api.nvim_create_augroup("ynvim_mode", { clear = true })

	-- Track last focused terminal slot and keep winbars fresh.
	vim.api.nvim_create_autocmd({ "WinEnter", "TermLeave" }, {
		group = group,
		callback = function()
			if not M.is_terms_mode() then
				return
			end
			local win = vim.api.nvim_get_current_win()
			local idx, slot = find_slot_by_win(win)
			if idx then
				state.last_focused_slot = idx
				refresh_slot_winbar(slot)
			end
		end,
	})

	-- Track last code tab when moving between non-terms tabs.
	vim.api.nvim_create_autocmd("TabEnter", {
		group = group,
		callback = function()
			local cur = vim.api.nvim_get_current_tabpage()
			if cur ~= state.terms_tab then
				state.last_code_tab = cur
			else
				vim.schedule(function()
					equalize_terms_grid()
					refresh_all_winbars()
				end)
			end
		end,
	})

	-- Clean up state if the user manually closes the terms tabpage (e.g. :tabclose).
	vim.api.nvim_create_autocmd("TabClosed", {
		group = group,
		callback = function()
			if state.terms_tab and not vim.api.nvim_tabpage_is_valid(state.terms_tab) then
				sidebar.destroy()
				for i = #state.slots, 1, -1 do
					stop_slot_job(state.slots[i])
					state.slots[i] = nil
				end
				state.terms_tab = nil
				state.workspace = nil
				state.local_only = false
			end
		end,
	})

	-- Re-equalize terms grid on terminal emulator resize.
	vim.api.nvim_create_autocmd("VimResized", {
		group = group,
		callback = function()
			if M.is_terms_mode() then
				vim.schedule(equalize_terms_grid)
			end
		end,
	})

	-- Step out of FUSE mount if a bound :Yconnect workspace disconnects.
	vim.api.nvim_create_autocmd("User", {
		group = group,
		pattern = "YconnectDisconnect",
		callback = function(ev)
			if not is_terms_running() or not state.workspace or not ev.data then
				return
			end
			local key = ev.data.key or ev.data.mount_dir
			if key ~= state.workspace.key and ev.data.mount_dir ~= state.workspace.mount_dir then
				return
			end
			local prev_tab = vim.api.nvim_get_current_tabpage()
			pcall(vim.api.nvim_set_current_tabpage, state.terms_tab)
			pcall(vim.cmd, "tcd " .. vim.fn.fnameescape(vim.env.HOME or "/"))
			state.workspace = nil
			for i, slot in ipairs(state.slots) do
				if slot.is_remote_shell and slot.workspace_key == key then
					spawn_slot(i)
				end
			end
			if vim.api.nvim_tabpage_is_valid(prev_tab) then
				pcall(vim.api.nvim_set_current_tabpage, prev_tab)
			end
			vim.cmd("redrawtabline")
		end,
	})
end

return M
