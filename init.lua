--  Author : https://github.com/yassershahofficial
-- Date : 11/9/2026
-- This is complete code editor that contains all the necessary plugins to have the best programming experience
-- Everything here are learn and copy from other programmer and AI

-- Detect the active shell dynamically so Neovim follows whatever shell the user is using
-- (e.g. bash -> bash, zsh -> zsh) instead of relying on a stale $SHELL or hardcoding zsh.
local function detect_shell()
	local known_shells = {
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

	-- 1. Walk parent processes on Linux to find the shell that launched Neovim.
	if vim.fn.has("linux") == 1 then
		local pid = vim.fn.getpid()
		for _ = 1, 6 do
			local ok, lines = pcall(vim.fn.readfile, "/proc/" .. pid .. "/status")
			if not ok or type(lines) ~= "table" then
				break
			end
			local ppid = nil
			for _, line in ipairs(lines) do
				local m = line:match("^PPid:%s*(%d+)")
				if m then
					ppid = tonumber(m)
					break
				end
			end
			if not ppid or ppid <= 1 then
				break
			end
			local exe = vim.fn.resolve("/proc/" .. ppid .. "/exe")
			local base = vim.fn.fnamemodify(exe, ":t")
			if known_shells[base] and vim.fn.executable(exe) == 1 then
				return exe
			end
			pid = ppid
		end
	end

	-- 2. Otherwise use $SHELL if it exists and is executable.
	if vim.env.SHELL and vim.env.SHELL ~= "" and vim.fn.executable(vim.env.SHELL) == 1 then
		return vim.env.SHELL
	end

	-- 3. Fallback to an available POSIX shell (bash first, never forcing zsh).
	for _, candidate in ipairs({ "/bin/bash", "/usr/bin/bash", "/bin/sh", "/usr/bin/sh" }) do
		if vim.fn.executable(candidate) == 1 then
			return candidate
		end
	end

	return nil
end

local detected_shell = detect_shell()
if detected_shell then
	vim.o.shell = detected_shell
	vim.env.SHELL = detected_shell
end

-- basics(indention, numbering, blablaba)
vim.opt.expandtab = true
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.shiftwidth = 2
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.cursorline = true
vim.opt.wildmenu = true
vim.opt.wildmode = "longest:full,full"
vim.opt.splitright = true
vim.opt.splitbelow = true
vim.opt.autoread = true

-- Reload buffers changed outside Neovim, for example by Cursor Agent or shell commands.
-- Runs on Ctrl-q via the terminal mappings below, and also when leaving a terminal,
-- switching windows, or regaining focus, so the change is visible as soon as you look.
vim.api.nvim_create_autocmd({ "FocusGained", "TermLeave", "BufEnter", "WinEnter" }, {
	group = vim.api.nvim_create_augroup("auto_reload_checktime", { clear = true }),
	callback = function()
		if vim.api.nvim_get_mode().mode ~= "c" then
			vim.cmd("checktime")
		end
	end,
})

-- Global Keymapz
vim.keymap.set("n", "<C-h>", "<C-w>h", { desc = "Go to Left Window" })
vim.keymap.set("n", "<C-l>", "<C-w>l", { desc = "Go to Right Window" })
vim.keymap.set("n", "<C-j>", "<C-w>j", { desc = "Go to Lower Window" })
vim.keymap.set("n", "<C-k>", "<C-w>k", { desc = "Go to Upper Window" })
vim.keymap.set({ "n", "v" }, "<C-a>", "ggVG", { desc = "Select all text" })
vim.keymap.set("n", "<A-j>", "<cmd>m .+1<cr>==", { desc = "Move line down" })
vim.keymap.set("n", "<A-k>", "<cmd>m .-2<cr>==", { desc = "Move line up" })
vim.keymap.set("v", "<A-j>", ":m '>+1<cr>gv=gv", { desc = "Move block down" })
vim.keymap.set("v", "<A-k>", ":m '<-2<cr>gv=gv", { desc = "Move block up" })
vim.keymap.set(
	"n",
	"E",
	"<cmd>lua vim.diagnostic.open_float({ focusable = true })<CR>",
	{ desc = "Open diagnostic float" }
)

-- Bootstrap lazy.nvim
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
	local lazyrepo = "https://github.com/folke/lazy.nvim.git"
	local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
	if vim.v.shell_error ~= 0 then
		vim.api.nvim_echo({
			{ "Failed to clone lazy.nvim:\n", "ErrorMsg" },
			{ out, "WarningMsg" },
			{ "\nPress any key to exit..." },
		}, true, {})
		vim.fn.getchar()
		os.exit(1)
	end
end
vim.opt.rtp:prepend(lazypath)

vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

-- Mason installs tools under stdpath("data")/mason/bin. Put that on PATH before
-- plugins load so nvim-lint / none-ls can find shellcheck, ruff, eslint_d, etc.
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
if vim.fn.isdirectory(mason_bin) == 1 then
	local path = vim.env.PATH or ""
	if not (":" .. path .. ":"):find(":" .. mason_bin .. ":", 1, true) then
		vim.env.PATH = mason_bin .. ":" .. path
	end
end

-- Setup lazy.nvim
require("lazy").setup({
	spec = {
		{ import = "plugins" },
	},
	install = { colorscheme = { "habamax" } },
	checker = { enabled = true },
})

require("settings.apply").setup_from_prefs()
require("remote").setup()
require("mode").setup()

-- Windows clipboard
vim.opt.clipboard = "unnamedplus"

if vim.fn.has("wsl") == 1 then
	vim.g.clipboard = {
		name = "win32yank-wsl",
		copy = {
			["+"] = "win32yank.exe -i --crlf",
			["*"] = "win32yank.exe -i --crlf",
		},
		paste = {
			["+"] = "win32yank.exe -o --lf",
			["*"] = "win32yank.exe -o --lf",
		},
		cache_enabled = 0,
	}
end

-- Faster leader cancel so accidental Space presses feel less sticky in normal mode.
vim.opt.timeoutlen = 400

-- Cursor Agent: right vertical split
-- Space a only in normal mode (never in terminal, or typing " a..." would toggle it).
-- Alt-a works in normal and terminal without eating Space while you write.
local function cursor_agent_bin()
	-- Prefer real Cursor Agent. ~/.local/bin/agent may be overwritten by other tools (e.g. Grok).
	local pattern = vim.fn.expand("~/.local/share/cursor-agent/versions") .. "/*/cursor-agent"
	local versions = vim.fn.glob(pattern, false, true)
	table.sort(versions)
	if #versions > 0 and vim.fn.executable(versions[#versions]) == 1 then
		return versions[#versions]
	end

	local candidates = {
		vim.fn.expand("~/.local/bin/cursor-agent"),
		vim.fn.expand("~/.local/bin/agent"),
		"cursor-agent",
		"agent",
	}
	for _, bin in ipairs(candidates) do
		if vim.fn.executable(bin) == 1 then
			-- Skip Grok hijack of the agent name.
			local resolved = vim.fn.resolve(bin)
			if not tostring(resolved):find("%.grok/", 1, true) then
				return bin
			end
		end
	end
	return nil
end

local LOCAL_AGENT_ID = 2
local REMOTE_AGENT_ID_BASE = 200

local agent_term = nil
-- { [workspace_key] = { id = number, term = Terminal } }
local remote_agent_terms = {}
local next_remote_agent_id = REMOTE_AGENT_ID_BASE

local function agent_width()
	local ratio = require("settings.apply").get("terminal", "agent_width") or 0.3
	return math.max(30, math.floor(vim.o.columns * ratio))
end

local function notify_mode_agent_changed()
	local ok_mode, ymode = pcall(require, "mode")
	if ok_mode and ymode.on_agent_changed then
		ymode.on_agent_changed()
	end
end

local function is_agent_open_in_tab(term, tabpage)
	if not term or not term:is_open() or not term.window or not vim.api.nvim_win_is_valid(term.window) then
		return false
	end
	return vim.api.nvim_win_get_tabpage(term.window) == (tabpage or vim.api.nvim_get_current_tabpage())
end

local function close_agent_term(term, opts)
	opts = opts or {}
	if term and term:is_open() then
		term:close()
	end
	if not opts.skip_notify then
		notify_mode_agent_changed()
	end
end

local function open_agent_sidebar(term, opts)
	opts = opts or {}
	local ui = require("toggleterm.ui")

	-- If already open in another tabpage, close that window first so we dock cleanly here.
	if term:is_open() and term.window and vim.api.nvim_win_is_valid(term.window) then
		if vim.api.nvim_win_get_tabpage(term.window) ~= vim.api.nvim_get_current_tabpage() then
			pcall(vim.api.nvim_win_close, term.window, true)
			term.window = nil
		end
	end

	-- If currently in a floating window, move to a regular window before splitting.
	local cur = vim.api.nvim_get_current_win()
	if vim.api.nvim_win_get_config(cur).relative ~= "" then
		for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
			if vim.api.nvim_win_get_config(win).relative == "" then
				vim.api.nvim_set_current_win(win)
				break
			end
		end
	end

	ui.set_origin_window()

	-- Always open as a full-height far-right vertical sidebar.
	-- Bypass toggleterm's ui.open_split(), which runs `rightbelow split` (horizontal)
	-- whenever another toggleterm window (like <leader>tt) is already open.
	vim.cmd("botright vsplit")
	vim.cmd("vertical resize " .. agent_width())

	local win = vim.api.nvim_get_current_win()
	local buf_ok = term.bufnr and vim.api.nvim_buf_is_valid(term.bufnr)
	if not buf_ok then
		term.bufnr = ui.create_buf()
	end

	vim.api.nvim_win_set_buf(win, term.bufnr)
	term.window = win
	term:__set_options()
	vim.wo[win].winfixwidth = true

	if not buf_ok then
		term:spawn()
	end

	ui.hl_term(term)

	if term.on_open then
		term:on_open()
	end

	if not opts.skip_notify then
		notify_mode_agent_changed()
	end
end

local function bind_agent_open(term)
	-- Force width every open; toggleterm defaults vertical size to 12 cols.
	vim.cmd("vertical resize " .. agent_width())
	if term.window and vim.api.nvim_win_is_valid(term.window) then
		vim.wo[term.window].winfixwidth = true
	end
	vim.cmd("startinsert!")

	local opts = { buffer = term.bufnr, silent = true, nowait = true }
	-- Do not map <leader> here: Space+letter while chatting closes the split.
	vim.keymap.set({ "n", "t" }, "<A-a>", function()
		if is_agent_open_in_tab(term) then
			close_agent_term(term)
		else
			open_agent_sidebar(term)
		end
	end, vim.tbl_extend("force", opts, { desc = "Toggle Cursor Agent" }))

	-- Forward Esc / Shift-Tab to the agent TUI instead of Neovim stealing them.
	vim.keymap.set("t", "<Esc>", "<Esc>", opts)
	vim.keymap.set("t", "<S-Tab>", "<S-Tab>", opts)
	-- Leave terminal mode with Ctrl-q (safe; Esc is for the agent).
	vim.keymap.set(
		"t",
		"<C-q>",
		"<C-\\><C-n><Cmd>checktime<CR>",
		vim.tbl_extend("force", opts, { desc = "Terminal normal mode, reload changed files" })
	)
end

local function find_current_managed_agent()
	local cur_buf = vim.api.nvim_get_current_buf()
	if agent_term and agent_term.bufnr == cur_buf then
		return agent_term
	end
	for _, entry in pairs(remote_agent_terms) do
		if entry.term and entry.term.bufnr == cur_buf then
			return entry.term
		end
	end
	return nil
end

local function get_local_agent_term(cmd)
	local terms = require("toggleterm.terminal")
	agent_term = terms.get(LOCAL_AGENT_ID, true)
	if not agent_term then
		agent_term = terms.Terminal:new({
			-- Keep Agent off shell id 1 so <leader>tt never targets this split.
			count = LOCAL_AGENT_ID,
			cmd = cmd,
			display_name = "cursor-agent",
			direction = "vertical",
			hidden = true,
			close_on_exit = true,
			start_in_insert = true,
			on_open = bind_agent_open,
		})
	elseif agent_term.cmd ~= cmd then
		-- Apply updated --force preference on the next spawn.
		agent_term.cmd = cmd
	end
	return agent_term
end

local function get_remote_agent_term(spec)
	local terms = require("toggleterm.terminal")
	local entry = remote_agent_terms[spec.key]

	if entry then
		local existing = terms.get(entry.id, true)
		if existing and existing.bufnr and vim.api.nvim_buf_is_valid(existing.bufnr) then
			entry.term = existing
			return existing
		end
	else
		entry = { id = next_remote_agent_id }
		next_remote_agent_id = next_remote_agent_id + 1
		remote_agent_terms[spec.key] = entry
	end

	local term = terms.Terminal:new({
		count = entry.id,
		cmd = spec.cmd,
		dir = spec.dir,
		display_name = spec.name,
		direction = "vertical",
		hidden = true,
		close_on_exit = true,
		start_in_insert = true,
		on_open = bind_agent_open,
	})
	entry.term = term
	return term
end

local function close_remote_agent_term(key)
	local entry = remote_agent_terms[key]
	if not entry then
		return
	end
	remote_agent_terms[key] = nil
	if entry.term then
		pcall(function()
			if entry.term:is_open() then
				entry.term:close()
			end
			entry.term:shutdown()
		end)
	end
end

vim.api.nvim_create_autocmd("User", {
	group = vim.api.nvim_create_augroup("yconnect_agent_cleanup", { clear = true }),
	pattern = "YconnectDisconnect",
	callback = function(ev)
		if ev.data then
			local key = ev.data.key or ev.data.mount_dir
			if key then
				close_remote_agent_term(key)
			end
		end
	end,
})

local function resolve_agent_term()
	local bin = cursor_agent_bin()
	if not bin then
		vim.notify("Cursor agent not found. Install Cursor CLI, then run: agent login", vim.log.levels.ERROR)
		return nil
	end

	local ok, _ = pcall(require, "toggleterm.terminal")
	if not ok then
		vim.notify("toggleterm.nvim is not available", vim.log.levels.ERROR)
		return nil
	end

	-- --force auto-allows tool/web prompts so y / Shift+Tab / Esc are not required in the split.
	local use_force = require("settings.apply").get("terminal", "agent_force") ~= false
	local agent_args = use_force and { "--force" } or {}
	local local_cmd = use_force and string.format("%s --force", vim.fn.shellescape(bin)) or vim.fn.shellescape(bin)

	local remote_ok, remote = pcall(require, "remote")
	local spec = remote_ok and remote.agent_spec and remote.agent_spec({ bin = bin, args = agent_args }) or nil
	return spec and get_remote_agent_term(spec) or get_local_agent_term(local_cmd)
end

local function find_open_agent_in_tab(tabpage)
	local target_tab = tabpage or vim.api.nvim_get_current_tabpage()
	if is_agent_open_in_tab(agent_term, target_tab) then
		return agent_term
	end
	for _, entry in pairs(remote_agent_terms) do
		if is_agent_open_in_tab(entry.term, target_tab) then
			return entry.term
		end
	end
	return nil
end

local function toggle_cursor_agent()
	-- If currently focused inside any managed agent terminal (local or remote), close it.
	local active = find_current_managed_agent()
	if active and is_agent_open_in_tab(active) then
		close_agent_term(active)
		return
	end

	local term = resolve_agent_term()
	if not term then
		return
	end

	if is_agent_open_in_tab(term) then
		close_agent_term(term)
	else
		open_agent_sidebar(term)
	end
end

_G.ynvim_agent = {
	toggle = toggle_cursor_agent,
	width = agent_width,
	get_open_window = function(tabpage)
		local term = find_open_agent_in_tab(tabpage)
		return term and term.window or nil
	end,
	open = function(opts)
		local term = resolve_agent_term()
		if not term then
			return
		end
		if not is_agent_open_in_tab(term) then
			open_agent_sidebar(term, opts)
		end
	end,
	close = function(opts)
		local open_term = find_open_agent_in_tab()
		if open_term then
			close_agent_term(open_term, opts)
		end
	end,
}

vim.keymap.set("n", "<leader>a", toggle_cursor_agent, {
	desc = "Toggle Cursor Agent (right split)",
	silent = true,
})

vim.keymap.set({ "n", "t" }, "<A-a>", toggle_cursor_agent, {
	desc = "Toggle Cursor Agent (safe in terminal)",
	silent = true,
})
