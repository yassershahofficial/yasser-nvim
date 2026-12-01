return {
	{
		"catppuccin/nvim",
		name = "catppuccin",
		priority = 1000,
		config = function()
			require("catppuccin").setup({
				flavour = "mocha",
				term_colors = true,
				dim_inactive = {
					enabled = true,
					shade = "dark",
					percentage = 0.15,
				},
				custom_highlights = function(colors)
					return {
						VertSplit = { fg = colors.surface1 },
						CursorLine = { bg = colors.surface1 },
					}
				end,
				integrations = {
					cmp = true,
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
				},
			})

			vim.cmd.colorscheme("catppuccin")
		end,
	},
}
