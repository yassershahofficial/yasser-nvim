return {
	"anurag3301/nvim-platformio.lua",
	dependencies = {
		"nvim-lua/plenary.nvim",
		"akinsho/toggleterm.nvim",
	},

	config = function()
		require("platformio").setup({})
	end,
}
