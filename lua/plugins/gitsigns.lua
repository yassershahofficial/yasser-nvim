return {
	{
		"lewis6991/gitsigns.nvim",
		event = { "BufReadPre", "BufNewFile" },
		opts = function()
			local settings = require("settings.apply")
			return {
				signs = {
					add = { text = "▎" },
					change = { text = "▎" },
					delete = { text = " " },
					topdelete = { text = " " },
					changedelete = { text = "▎" },
					untracked = { text = "▎" },
				},
				signcolumn = settings.get("ui", "git_signs") ~= false,
				current_line_blame = settings.get("ui", "git_blame") == true,
				signs_staged_enable = false,
			}
		end,
	},
}
