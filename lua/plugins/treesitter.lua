
return {
  {
    "nvim-treesitter/nvim-treesitter",
    build = ":TSUpdate", -- Automatically updates language parsers
    config = function()
      local configs = require("nvim-treesitter.config")

      configs.setup({
        auto_install = true,     
        sync_install = false,
        highlight = { enable = true },
        indent = { enable = true },  
      })
    end
  }
}

