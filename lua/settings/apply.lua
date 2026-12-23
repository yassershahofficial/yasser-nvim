local prefs = require("settings.prefs")

local M = {}

local cached_state = nil

local function ensure_state()
	if not cached_state then
		cached_state = prefs.load()
	end
	return cached_state
end

function M.current()
	return vim.deepcopy(ensure_state())
end

function M.snapshot()
	return vim.deepcopy(ensure_state())
end

function M.get(section, key)
	local state = ensure_state()
	local group = state[section]
	if type(group) ~= "table" then
		return nil
	end
	return group[key]
end

local function is_normal_editor_win(win)
	if not vim.api.nvim_win_is_valid(win) then
		return false
	end
	if vim.api.nvim_win_get_config(win).relative ~= "" then
		return false
	end
	local buf = vim.api.nvim_win_get_buf(win)
	local bt = vim.bo[buf].buftype
	local ft = vim.bo[buf].filetype
	if bt ~= "" then
		return false
	end
	if ft == "neo-tree" or ft == "toggleterm" or ft == "dashboard" or ft == "TelescopePrompt" or ft == "ymode-servers" then
		return false
	end
	return true
end

local function apply_editor(editor)
	local num = editor.line_numbers ~= "off"
	local rel = editor.line_numbers == "relative"

	-- Use vim.go for window/buffer-local defaults so non-editor windows
	-- (dashboard, neo-tree, toggleterm) are never clobbered.
	vim.go.number = num
	vim.go.relativenumber = rel
	vim.go.wrap = editor.wrap
	vim.go.linebreak = editor.wrap
	vim.go.expandtab = editor.expandtab
	vim.go.tabstop = editor.indent_width
	vim.go.softtabstop = editor.indent_width
	vim.go.shiftwidth = editor.indent_width
	vim.go.cursorline = editor.cursorline
	vim.go.colorcolumn = editor.colorcolumn
	vim.go.scrolloff = editor.scrolloff
	vim.go.list = editor.list
	vim.o.ignorecase = editor.smart_case
	vim.o.smartcase = editor.smart_case
	vim.go.spell = editor.spell

	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if is_normal_editor_win(win) then
			local wo = vim.wo[win]
			wo.number = num
			wo.relativenumber = rel
			wo.wrap = editor.wrap
			wo.linebreak = editor.wrap
			wo.cursorline = editor.cursorline
			wo.colorcolumn = editor.colorcolumn
			wo.scrolloff = editor.scrolloff
			wo.list = editor.list
			wo.spell = editor.spell
		end
	end

	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" and vim.bo[buf].modifiable then
			local bo = vim.bo[buf]
			bo.expandtab = editor.expandtab
			bo.tabstop = editor.indent_width
			bo.softtabstop = editor.indent_width
			bo.shiftwidth = editor.indent_width
		end
	end
end

local function apply_coding(coding)
	vim.diagnostic.config({
		virtual_text = coding.diagnostics_virtual_text,
	})

	if vim.lsp.inlay_hint and vim.lsp.inlay_hint.enable then
		pcall(vim.lsp.inlay_hint.enable, coding.inlay_hints)
	end
end

local function apply_ui(ui)
	vim.o.laststatus = ui.globalstatus and 3 or 2

	if package.loaded["lualine"] then
		local ok_ll, lualine = pcall(require, "lualine")
		if ok_ll then
			local cfg = lualine.get_config()
			if cfg and cfg.options and cfg.options.globalstatus ~= ui.globalstatus then
				cfg.options.globalstatus = ui.globalstatus
				pcall(lualine.setup, cfg)
			end
		end
	end

	if package.loaded["gitsigns"] then
		local ok_gs, gitsigns = pcall(require, "gitsigns")
		if ok_gs then
			pcall(gitsigns.toggle_current_line_blame, ui.git_blame)
			pcall(gitsigns.toggle_signs, ui.git_signs)
		end
	end

	if package.loaded["neo-tree"] then
		local ok_nt, neotree = pcall(require, "neo-tree")
		if ok_nt and neotree.config and neotree.config.filesystem and neotree.config.filesystem.filtered_items then
			neotree.config.filesystem.filtered_items.hide_dotfiles = not ui.neotree_dotfiles
			neotree.config.filesystem.filtered_items.hide_gitignored = not ui.neotree_gitignored
		end

		local ok_mgr, manager = pcall(require, "neo-tree.sources.manager")
		if ok_mgr then
			local state = manager.get_state("filesystem")
			if state then
				local items_changed = false
				if state.filtered_items then
					local want_hide_dot = not ui.neotree_dotfiles
					local want_hide_gi = not ui.neotree_gitignored
					if
						state.filtered_items.hide_dotfiles ~= want_hide_dot
						or state.filtered_items.hide_gitignored ~= want_hide_gi
					then
						state.filtered_items.hide_dotfiles = want_hide_dot
						state.filtered_items.hide_gitignored = want_hide_gi
						items_changed = true
					end
				end

				if state.winid and vim.api.nvim_win_is_valid(state.winid) then
					if items_changed then
						local ok_fs, fs = pcall(require, "neo-tree.sources.filesystem")
						if ok_fs and fs.navigate then
							pcall(fs.navigate, state)
						end
					else
						local ok_ren, renderer = pcall(require, "neo-tree.ui.renderer")
						if ok_ren and renderer.redraw then
							pcall(renderer.redraw, state)
						end
					end
				end
			end
		end
	end
end

local function apply_terminal(terminal)
	if not package.loaded["toggleterm.terminal"] then
		return
	end
	local ok, terms = pcall(require, "toggleterm.terminal")
	if not ok then
		return
	end

	-- Resize bottom shell (id 1) if currently open.
	local shell = terms.get(1, true)
	if shell and shell:is_open() and shell.window and vim.api.nvim_win_is_valid(shell.window) then
		pcall(vim.api.nvim_win_set_height, shell.window, terminal.shell_height)
	end

	-- Resize Cursor Agent sidebar (id 2 and remote agent sidebars 200+) if currently open.
	local width = math.max(30, math.floor(vim.o.columns * terminal.agent_width))
	for _, agent in ipairs(terms.get_all(true)) do
		if (agent.id == 2 or agent.id >= 200) and agent:is_open() and agent.window and vim.api.nvim_win_is_valid(agent.window) then
			pcall(vim.api.nvim_win_set_width, agent.window, width)
		end
	end
end

function M.apply(state, opts)
	opts = opts or {}
	state = vim.tbl_deep_extend("force", prefs.defaults(), state or {})
	cached_state = vim.deepcopy(state)

	apply_editor(state.editor)
	apply_coding(state.coding)
	apply_ui(state.ui)
	apply_terminal(state.terminal)

	if opts.persist then
		cached_state = prefs.save(state)
	end

	if opts.notify then
		local label = opts.notify == true and "Settings saved" or tostring(opts.notify)
		vim.notify(label, vim.log.levels.INFO)
	end

	return true
end

function M.restore(state, opts)
	opts = opts or {}
	return M.apply(state, {
		persist = opts.persist == true,
		notify = false,
	})
end

function M.reset_all()
	local defaults = prefs.defaults()
	M.apply(defaults, { persist = true, notify = false })

	local ok_tp, theme_prefs = pcall(require, "theme.prefs")
	local ok_ta, theme_apply = pcall(require, "theme.apply")
	if ok_tp and ok_ta then
		theme_apply.apply(theme_prefs.defaults(), { persist = true, notify = false })
	end

	vim.notify("All settings and theme reset to defaults", vim.log.levels.INFO)
end

function M.setup_from_prefs()
	local state = prefs.load()
	M.apply(state, { persist = false, notify = false })

	vim.api.nvim_create_autocmd("User", {
		pattern = "VeryLazy",
		once = true,
		callback = function()
			M.apply(ensure_state(), { persist = false, notify = false })
		end,
	})
end

return M
