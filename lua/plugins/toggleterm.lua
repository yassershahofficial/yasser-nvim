return {
  {
    "akinsho/toggleterm.nvim",
    version = "*",
    lazy = false,
    opts = {
      shade_terminals = true,
      start_in_insert = true,
      -- Avoid restoring a tiny previous vertical width.
      persist_size = false,
      -- Do not steal keys inside terminals (Space / insert maps).
      insert_mappings = false,
      terminal_mappings = false,
      size = function(term)
        if term.direction == "vertical" then
          return math.max(40, math.floor(vim.o.columns * 0.42))
        end
        return 15
      end,
    },
    keys = {
      {
        "<leader>tt",
        "<cmd>ToggleTerm direction=horizontal<cr>",
        mode = { "n", "t" },
        desc = "Toggle terminal",
      },
    },
  },
}
