return {
  {
    "nvimtools/none-ls.nvim",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "mason-org/mason.nvim",

      -- External packages required for removed/deprecated builtins
      "nvimtools/none-ls-extras.nvim", -- For eslint and ruff
      "gbprod/none-ls-shellcheck.nvim", -- For shellcheck
    },
    config = function()
      local null_ls = require("null-ls")
      local b = null_ls.builtins

      local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
      if vim.fn.isdirectory(mason_bin) == 1 then
        vim.env.PATH = mason_bin .. ":" .. vim.env.PATH
      end

      null_ls.setup({
        sources = {
          require("none-ls.diagnostics.eslint"),
          require("none-ls.diagnostics.ruff"),
          require("none-ls-shellcheck.diagnostics"),

          b.formatting.stylua,
          b.formatting.prettier,
          b.formatting.clang_format,
          b.formatting.sql_formatter,
          b.completion.spell,
        },
      })

      vim.keymap.set("n", "<leader>gf", vim.lsp.buf.format, { desc = "Format Code File" })

      -- Show the warning details under your cursor in a floating window
      vim.keymap.set("n", "gl", vim.diagnostic.open_float, { desc = "Show line diagnostics" })

      -- Jump between warnings/errors in the file
      vim.keymap.set("n", "[d", vim.diagnostic.goto_prev, { desc = "Go to previous diagnostic" })
      vim.keymap.set("n", "]d", vim.diagnostic.goto_next, { desc = "Go to next diagnostic" })

      -- Auto-format on save
      vim.api.nvim_create_autocmd("BufWritePre", {
        pattern = { "*.py", "*.lua", "*.js", "*.ts" },
        callback = function()
          vim.lsp.buf.format({ async = false })
        end,
      })

      vim.filetype.add({ extension = { mdc = "markdown" } })
    end,
  },
}
