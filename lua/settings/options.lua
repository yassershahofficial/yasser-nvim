local M = {}

M.categories = {
	{
		id = "editor",
		label = "Editor",
		desc = "Line numbers, wrap, indent, ruler, scroll, search, spell",
		items = {
			{
				id = "line_numbers",
				label = "Line numbers",
				desc = "Relative, absolute, or hidden",
				type = "enum",
				path = { "editor", "line_numbers" },
				values = {
					{ id = "relative", label = "Relative" },
					{ id = "absolute", label = "Absolute" },
					{ id = "off", label = "Off" },
				},
			},
			{
				id = "wrap",
				label = "Word wrap",
				desc = "Soft-wrap long lines at word boundaries",
				type = "bool",
				path = { "editor", "wrap" },
			},
			{
				id = "indent_width",
				label = "Indent width",
				desc = "Spaces per indentation level (tabstop/shiftwidth)",
				type = "enum",
				path = { "editor", "indent_width" },
				values = {
					{ id = 2, label = "2 spaces" },
					{ id = 4, label = "4 spaces" },
					{ id = 8, label = "8 spaces" },
				},
			},
			{
				id = "expandtab",
				label = "Expand tabs",
				desc = "Insert spaces instead of tab characters",
				type = "bool",
				path = { "editor", "expandtab" },
			},
			{
				id = "cursorline",
				label = "Cursor line",
				desc = "Highlight the line under the cursor",
				type = "bool",
				path = { "editor", "cursorline" },
			},
			{
				id = "colorcolumn",
				label = "Ruler (colorcolumn)",
				desc = "Vertical line length guide",
				type = "enum",
				path = { "editor", "colorcolumn" },
				values = {
					{ id = "", label = "Off" },
					{ id = "80", label = "80 cols" },
					{ id = "100", label = "100 cols" },
					{ id = "120", label = "120 cols" },
				},
			},
			{
				id = "scrolloff",
				label = "Scroll padding",
				desc = "Minimum lines kept above/below cursor",
				type = "enum",
				path = { "editor", "scrolloff" },
				values = {
					{ id = 0, label = "0 lines" },
					{ id = 4, label = "4 lines" },
					{ id = 8, label = "8 lines" },
				},
			},
			{
				id = "list",
				label = "Show whitespace",
				desc = "Render tabs and trailing spaces (list)",
				type = "bool",
				path = { "editor", "list" },
			},
			{
				id = "smart_case",
				label = "Smart case search",
				desc = "Case-insensitive unless pattern has uppercase",
				type = "bool",
				path = { "editor", "smart_case" },
			},
			{
				id = "spell",
				label = "Spell check",
				desc = "Highlight spelling mistakes in text",
				type = "bool",
				path = { "editor", "spell" },
			},
		},
	},
	{
		id = "coding",
		label = "Coding & Diagnostics",
		desc = "Format on save, diagnostics, inlay hints, lint, cmp",
		items = {
			{
				id = "format_on_save",
				label = "Format on save",
				desc = "Auto-format buffer on write (conform + none-ls)",
				type = "bool",
				path = { "coding", "format_on_save" },
			},
			{
				id = "diagnostics_virtual_text",
				label = "Inline diagnostics",
				desc = "Show diagnostic messages inline as virtual text",
				type = "bool",
				path = { "coding", "diagnostics_virtual_text" },
			},
			{
				id = "inlay_hints",
				label = "LSP inlay hints",
				desc = "Show inline type and parameter hints from LSP",
				type = "bool",
				path = { "coding", "inlay_hints" },
			},
			{
				id = "auto_lint",
				label = "Auto-linting",
				desc = "Run nvim-lint automatically on enter/save/insert leave",
				type = "bool",
				path = { "coding", "auto_lint" },
			},
			{
				id = "autocomplete",
				label = "Autocomplete (nvim-cmp)",
				desc = "Show completion popup while typing",
				type = "bool",
				path = { "coding", "autocomplete" },
			},
			{
				id = "cmp_confirm_select",
				label = "Enter auto-selects item",
				desc = "Confirm first completion item on <CR> without selecting",
				type = "bool",
				path = { "coding", "cmp_confirm_select" },
			},
		},
	},
	{
		id = "ui",
		label = "UI, Git & Explorer",
		desc = "Statusline, gitsigns blame/gutter, neo-tree",
		items = {
			{
				id = "globalstatus",
				label = "Global statusline",
				desc = "Single bottom lualine bar instead of per-split",
				type = "bool",
				path = { "ui", "globalstatus" },
			},
			{
				id = "git_blame",
				label = "Git inline blame",
				desc = "Show current line git blame via gitsigns",
				type = "bool",
				path = { "ui", "git_blame" },
			},
			{
				id = "git_signs",
				label = "Git gutter signs",
				desc = "Show added/changed/deleted signs in the gutter",
				type = "bool",
				path = { "ui", "git_signs" },
			},
			{
				id = "neotree_dotfiles",
				label = "Neo-tree: show dotfiles",
				desc = "Display hidden dotfiles in the file explorer",
				type = "bool",
				path = { "ui", "neotree_dotfiles" },
			},
			{
				id = "neotree_gitignored",
				label = "Neo-tree: show gitignored",
				desc = "Display gitignored files in the file explorer",
				type = "bool",
				path = { "ui", "neotree_gitignored" },
			},
			{
				id = "neotree_git_stats",
				label = "Neo-tree: git +/- stats",
				desc = "Show line/file +/- counts on the right of Neo-tree",
				type = "bool",
				path = { "ui", "neotree_git_stats" },
			},
		},
	},
	{
		id = "terminal",
		label = "Terminal & Agent",
		desc = "Agent sidebar width & auto-approve, shell height",
		items = {
			{
				id = "agent_width",
				label = "Agent sidebar width",
				desc = "Cursor Agent split width as % of screen",
				type = "enum",
				path = { "terminal", "agent_width" },
				values = {
					{ id = 0.25, label = "25%" },
					{ id = 0.30, label = "30%" },
					{ id = 0.40, label = "40%" },
					{ id = 0.50, label = "50%" },
				},
			},
			{
				id = "agent_force",
				label = "Agent auto-approve (--force)",
				desc = "Pass --force when spawning Cursor Agent (next spawn)",
				type = "bool",
				path = { "terminal", "agent_force" },
			},
			{
				id = "shell_height",
				label = "Bottom shell height",
				desc = "Height of the <leader>tt terminal split",
				type = "enum",
				path = { "terminal", "shell_height" },
				values = {
					{ id = 10, label = "10 lines" },
					{ id = 15, label = "15 lines" },
					{ id = 20, label = "20 lines" },
				},
			},
		},
	},
}

local by_id = {}
for _, cat in ipairs(M.categories) do
	by_id[cat.id] = cat
end

function M.category(id)
	return by_id[id]
end

local function get_path(tbl, path)
	local cur = tbl
	for _, key in ipairs(path) do
		if type(cur) ~= "table" then
			return nil
		end
		cur = cur[key]
	end
	return cur
end

local function set_path(tbl, path, value)
	local cur = tbl
	for i = 1, #path - 1 do
		local key = path[i]
		if type(cur[key]) ~= "table" then
			cur[key] = {}
		end
		cur = cur[key]
	end
	cur[path[#path]] = value
end

function M.get(state, option)
	return get_path(state, option.path)
end

function M.set(state, option, value)
	set_path(state, option.path, value)
end

function M.toggle_bool(state, option)
	M.set(state, option, not M.get(state, option))
end

function M.format_value(option, value)
	if option.type == "bool" then
		return value and "on" or "off"
	end

	if option.values then
		for _, item in ipairs(option.values) do
			if item.id == value then
				return item.label
			end
		end
	end

	return tostring(value)
end

return M
