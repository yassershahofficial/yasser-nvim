return {
	{
		"mason-org/mason.nvim",
		lazy = false,
		config = function()
			require("mason").setup({
				firewall = {
					enabled = true,
				},
			})
		end,
	},
	{
		"mason-org/mason-lspconfig.nvim",
		dependencies = {
			"neovim/nvim-lspconfig",
		},

		opts = {
			ensure_installed = { "lua_ls", "pyright", "ts_ls", "html", "cssls", "clangd" },
			automatic_enable = true,
		},
	},
	{
		"neovim/nvim-lspconfig",
		lazy = false,
		dependencies = {
			"hrsh7th/cmp-nvim-lsp",
		},

		config = function()
			local capabilities = require("cmp_nvim_lsp").default_capabilities()
			vim.lsp.config("*", {
				capabilities = capabilities,
			})

			vim.lsp.config("clangd", {
				cmd = {
					"clangd",
					"--background-index",
					"--clang-tidy",
					"--query-driver=/home/yasser/.platformio/packages/toolchain-xtensa-esp-elf/bin/xtensa-esp32-elf-*",
				},
			})
		end,

		keys = {
			-- The Essential 4: Navigation & Information
			{ "gd", vim.lsp.buf.definition, desc = "Go to Definition" },
			{ "gr", vim.lsp.buf.references, desc = "Go to References" },
			{ "K", vim.lsp.buf.hover, desc = "Hover Documentation" },

			-- The Essential 2: Code Actions & Editing
			{ "<leader>cr", vim.lsp.buf.rename, desc = "Rename Symbol" },
			{ "<leader>ca", vim.lsp.buf.code_action, desc = "Code Actions", mode = { "n", "v" } },
		},
	},
}
