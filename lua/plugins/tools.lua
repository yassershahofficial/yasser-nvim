return {
  -- Formatting
  -- Tools are not preinstalled. Install with :MasonInstall (e.g. prettier, stylua, clang-format, sql-formatter)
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

      format_on_save = function()
        if not require("settings.apply").get("coding", "format_on_save") then
          return nil
        end
        return {
          timeout_ms = 500,
          lsp_fallback = true,
        }
      end,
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
          if not require("settings.apply").get("coding", "auto_lint") then
            return
          end
          -- Skip missing binaries so BufEnter cannot abort neo-tree / file open.
          local names = lint.linters_by_ft[vim.bo.filetype] or {}
          local available = {}
          for _, name in ipairs(names) do
            local linter = lint.linters[name]
            local cmd = type(linter) == "table" and linter.cmd or name
            if type(cmd) == "function" then
              cmd = cmd()
            end
            if type(cmd) == "string" and vim.fn.executable(cmd) == 1 then
              table.insert(available, name)
            end
          end
          if #available > 0 then
            lint.try_lint(available)
          end
        end,
      })
    end,
  },
}
