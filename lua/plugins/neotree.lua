
return {
  {
    "nvim-neo-tree/neo-tree.nvim",
    branch = "v3.x",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "MunifTanjim/nui.nvim",
      "nvim-tree/nvim-web-devicons",
    },
    lazy = false, -- neo-tree will lazily load itself
    config = function()
      local git_ui = require("neotree_git")

      require("neo-tree").setup({
        -- git colors, +/- counts and folder summaries live in lua/neotree_git.lua
        renderers = git_ui.renderers(),
        event_handlers = git_ui.event_handlers(),
        filesystem = {
          components = git_ui.components(),
          filtered_items = {
            visible = true,
            hide_dotfiles = require("settings.apply").get("ui", "neotree_dotfiles") == false,
            hide_gitignored = require("settings.apply").get("ui", "neotree_gitignored") == false,
          },
        },
      })

      git_ui.setup()

      vim.keymap.set("n", "<leader>e", ":Neotree toggle left<CR>", { silent = true, desc = "Toggle File Explorer" })
    end,
  },
}
