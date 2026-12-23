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

      -- Prefer tools that exist so a missing binary cannot error on BufEnter/BufWrite.
      local sources = {
        b.completion.spell,
      }

      if vim.fn.executable("stylua") == 1 then
        table.insert(sources, b.formatting.stylua)
      end
      if vim.fn.executable("prettier") == 1 then
        table.insert(sources, b.formatting.prettier)
      end
      if vim.fn.executable("clang-format") == 1 then
        table.insert(sources, b.formatting.clang_format)
      end
      if vim.fn.executable("sql-formatter") == 1 then
        table.insert(sources, b.formatting.sql_formatter)
      end

      if vim.fn.executable("eslint") == 1 or vim.fn.executable("eslint_d") == 1 then
        table.insert(sources, require("none-ls.diagnostics.eslint"))
      end
      if vim.fn.executable("ruff") == 1 then
        table.insert(sources, require("none-ls.diagnostics.ruff"))
      end
      if vim.fn.executable("shellcheck") == 1 then
        table.insert(sources, require("none-ls-shellcheck.diagnostics"))
      end

      null_ls.setup({
        sources = sources,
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
          if not require("settings.apply").get("coding", "format_on_save") then
            return
          end
          vim.lsp.buf.format({ async = false })
        end,
      })

      vim.filetype.add({ extension = { mdc = "markdown" } })
    end,
  },
}
