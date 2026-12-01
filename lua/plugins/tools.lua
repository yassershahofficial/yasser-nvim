return {
  -- Mason: install formatters and linters
  {
    "mason-org/mason.nvim",
    opts = {
      ensure_installed = {
        -- Formatters
        "clang-format",
        "prettier",
        "stylua",
        "sql-formatter",

        -- Linters
        "eslint_d",
        "ruff",
        "shellcheck",
      },
    },
  },

  -- Formatting
  {
    "stevearc/conform.nvim",
    event = { "BufWritePre" },

    opts = {
      formatters_by_ft = {
        c = { "clang_format" },
        cpp = { "clang_format" },

        lua = { "stylua" },

        javascript = { "prettier" },
        typescript = { "prettier" },
        javascriptreact = { "prettier" },
        typescriptreact = { "prettier" },

        html = { "prettier" },
        css = { "prettier" },
        scss = { "prettier" },
        json = { "prettier" },
        yaml = { "prettier" },
        markdown = { "prettier" },

        sql = { "sql_formatter" },
      },

      format_on_save = {
        timeout_ms = 500,
        lsp_fallback = true,
      },
    },

    keys = {
      {
        "<leader>cf",
        function()
          require("conform").format({
            async = true,
            lsp_fallback = true,
          })
        end,
        desc = "Format Buffer",
      },
    },
  },

  -- Linting
  {
    "mfussenegger/nvim-lint",
    event = {
      "BufReadPre",
      "BufNewFile",
    },

    config = function()
      local lint = require("lint")

      lint.linters_by_ft = {
        python = { "ruff" },

        javascript = { "eslint_d" },
        typescript = { "eslint_d" },
        javascriptreact = { "eslint_d" },
        typescriptreact = { "eslint_d" },

        sh = { "shellcheck" },
        bash = { "shellcheck" },
      }

      local lint_group = vim.api.nvim_create_augroup("UserLint", { clear = true })

      vim.api.nvim_create_autocmd({
        "BufEnter",
        "BufWritePost",
        "InsertLeave",
      }, {
        group = lint_group,
        callback = function()
          lint.try_lint()
        end,
      })
    end,
  },
}
