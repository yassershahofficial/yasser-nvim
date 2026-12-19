local M = {}

local path = vim.fn.stdpath("state") .. "/ynvim-settings.json"

local defaults = {
	editor = {
		line_numbers = "relative", -- "relative" | "absolute" | "off"
		wrap = true,
		indent_width = 2, -- 2 | 4 | 8
		expandtab = true,
		cursorline = true,
		colorcolumn = "", -- "" | "80" | "100" | "120"
		scrolloff = 0, -- 0 | 4 | 8
		list = false,
		smart_case = false,
		spell = false,
	},
	coding = {
		format_on_save = true,
		diagnostics_virtual_text = true,
		inlay_hints = false,
		auto_lint = true,
		autocomplete = true,
		cmp_confirm_select = true,
	},
	ui = {
		globalstatus = false,
		git_blame = false,
		git_signs = true,
		neotree_dotfiles = true,
		neotree_gitignored = true,
		neotree_git_stats = true,
	},
	terminal = {
		agent_width = 0.30, -- 0.25 | 0.30 | 0.40 | 0.50
		agent_force = true,
		shell_height = 15, -- 10 | 15 | 20
	},
}

local valid_line_numbers = { relative = true, absolute = true, off = true }
local valid_indent_widths = { [2] = true, [4] = true, [8] = true }
local valid_colorcolumns = { [""] = true, ["80"] = true, ["100"] = true, ["120"] = true }
local valid_scrolloffs = { [0] = true, [4] = true, [8] = true }
local valid_agent_widths = { [0.25] = true, [0.30] = true, [0.40] = true, [0.50] = true }
local valid_shell_heights = { [10] = true, [15] = true, [20] = true }

local function normalize(prefs)
	local merged = vim.tbl_deep_extend("force", M.defaults(), prefs or {})

	if not valid_line_numbers[merged.editor.line_numbers] then
		merged.editor.line_numbers = defaults.editor.line_numbers
	end
	if not valid_indent_widths[merged.editor.indent_width] then
		merged.editor.indent_width = defaults.editor.indent_width
	end
	if not valid_colorcolumns[merged.editor.colorcolumn] then
		merged.editor.colorcolumn = defaults.editor.colorcolumn
	end
	if not valid_scrolloffs[merged.editor.scrolloff] then
		merged.editor.scrolloff = defaults.editor.scrolloff
	end
	if not valid_agent_widths[merged.terminal.agent_width] then
		merged.terminal.agent_width = defaults.terminal.agent_width
	end
	if not valid_shell_heights[merged.terminal.shell_height] then
		merged.terminal.shell_height = defaults.terminal.shell_height
	end

	return merged
end

function M.path()
	return path
end

function M.defaults()
	return vim.deepcopy(defaults)
end

function M.load()
	local ok, data = pcall(vim.fn.readfile, path)
	if not ok or not data or #data == 0 then
		return M.defaults()
	end

	local decoded_ok, prefs = pcall(vim.json.decode, table.concat(data, "\n"))
	if not decoded_ok or type(prefs) ~= "table" then
		return M.defaults()
	end

	return normalize(prefs)
end

function M.save(prefs)
	local merged = normalize(prefs or {})
	local encoded = vim.json.encode(merged)
	vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
	vim.fn.writefile({ encoded }, path)
	return merged
end

return M
