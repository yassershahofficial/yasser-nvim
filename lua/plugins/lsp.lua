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
			-- Only these are preinstalled. Install others manually with :MasonInstall <name>
			ensure_installed = { "lua_ls", "clangd" },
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

			local clangd_cmd = { "clangd", "--background-index", "--clang-tidy" }
			local pio_toolchain = vim.fn.expand("~/.platformio/packages/toolchain-xtensa-esp-elf")
			if vim.fn.isdirectory(pio_toolchain) == 1 then
				table.insert(clangd_cmd, "--query-driver=" .. pio_toolchain .. "/bin/xtensa-esp32-elf-*")
			end
			vim.lsp.config("clangd", { cmd = clangd_cmd })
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
