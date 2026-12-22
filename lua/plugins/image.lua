return {
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    opts = {
      image = {
        enabled = true,
      },
    },
    config = function(_, opts)
      require("snacks").setup(opts)

      -- Fallback for terminals without Kitty graphics protocol (e.g. GNOME Terminal):
      -- open image files in the system image viewer instead of showing an error.
      local buf_mod = require("snacks.image.buf")
      local orig_attach = buf_mod._attach
      buf_mod._attach = function(buf, attach_opts)
        if not Snacks.image.supports_terminal() then
          local file = (attach_opts and attach_opts.src) or vim.api.nvim_buf_get_name(buf)
          if file ~= "" and Snacks.image.supports_file(file) and vim.fn.filereadable(file) == 1 then
            vim.ui.open(file)

            vim.bo[buf].modifiable = true
            vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
              "# Image opened in external viewer",
              "",
              "- **File**: `" .. file .. "`",
              "- Press `<CR>` to open again, or `q` to close this buffer.",
            })
            vim.bo[buf].filetype = "markdown"
            vim.bo[buf].modifiable = false
            vim.bo[buf].modified = false

            vim.keymap.set("n", "<CR>", function()
              vim.ui.open(file)
            end, { buffer = buf, silent = true, desc = "Open image externally" })
            vim.keymap.set("n", "q", "<cmd>bd<cr>", { buffer = buf, silent = true, desc = "Close image buffer" })
            return
          end
        end
        return orig_attach(buf, attach_opts)
      end
    end,
  },
}
