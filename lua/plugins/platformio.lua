return {
	"anurag3301/nvim-platformio.lua",
	-- Optional: only load when `pio` is runnable. The plugin itself runs `which pio`
	-- on load, so this guard must check the same thing or startup shows an error.
	enabled = function()
		-- PlatformIO's own installer puts pio here without touching PATH
		local penv_bin = vim.fn.expand("~/.platformio/penv/bin")
		if
			vim.fn.executable(penv_bin .. "/pio") == 1
			and not (":" .. vim.env.PATH .. ":"):find(":" .. penv_bin .. ":", 1, true)
		then
			vim.env.PATH = vim.env.PATH .. ":" .. penv_bin
		end
		return vim.fn.executable("pio") == 1
	end,
	dependencies = {
		"nvim-lua/plenary.nvim",
		"akinsho/toggleterm.nvim",
	},

	config = function()
		require("platformio").setup({})
	end,
}
