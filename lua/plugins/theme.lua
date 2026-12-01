
return {
  { 
    "catppuccin/nvim", 
    name = "catppuccin", 
    priority = 1000,
    config = function()
      
      require("catppuccin").setup({
        flavour = "mocha",
        custom_highlights = function(colors)
          return {
            VertSplit = { fg = colors.surface1 },

            CursorLine = { bg = colors.surface1 },
          }
        end,
      })

      vim.cmd.colorscheme("catppuccin")
    end
  }
}
