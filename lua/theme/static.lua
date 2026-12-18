-- Static Catppuccin settings that are not user-toggled in the picker.
local M = {}

M.background = {
	light = "latte",
	dark = "mocha",
}

M.custom_highlights = function(colors)
	return {
		VertSplit = { fg = colors.surface1 },
		CursorLine = { bg = colors.surface1 },
	}
end

M.integrations = {
	cmp = true,
	gitsigns = true,
	telescope = true,
	neotree = true,
	treesitter = true,
	which_key = true,
	mason = true,
	dap = true,
	dap_ui = true,
	native_lsp = {
		enabled = true,
		underlines = {
			errors = { "underline" },
			hints = { "underline" },
			warnings = { "underline" },
			information = { "underline" },
		},
	},
}

return M
