return {
	"anurag3301/nvim-platformio.lua",
	-- Optional: only load when PlatformIO is installed on this machine
	enabled = function()
		return vim.fn.executable("pio") == 1
			or vim.fn.executable("platformio") == 1
			or vim.fn.executable(vim.fn.expand("~/.platformio/penv/bin/pio")) == 1
	end,
	dependencies = {
		"nvim-lua/plenary.nvim",
		"akinsho/toggleterm.nvim",
	},

	config = function()
		require("platformio").setup({})
	end,
}
