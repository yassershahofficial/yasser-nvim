return {
	{
		"catppuccin/nvim",
		name = "catppuccin",
		lazy = false,
		priority = 1000,
		dependencies = {
			"nvim-telescope/telescope.nvim",
		},
		config = function()
			require("theme.apply").setup_from_prefs()

			vim.keymap.set("n", "<leader>th", function()
				require("theme.picker").open()
			end, { desc = "Theme picker" })
		end,
	},
	{
		"folke/tokyonight.nvim",
		lazy = false,
		priority = 1000,
	},
	{
		"ellisonleao/gruvbox.nvim",
		lazy = false,
		priority = 1000,
	},
	{
		"rose-pine/neovim",
		name = "rose-pine",
		lazy = false,
		priority = 1000,
	},
}
