-- Global keymaps loaded from init.lua after lazy.nvim setup.
--
-- Keymaps kept outside this file (plugin-owned or tied to local helpers):
-- <leader>a / <A-a> / agent buffer maps  -> init.lua (Cursor Agent block)
-- <leader>e                              -> lua/plugins/neotree.lua
-- <leader>ff/fg/fb/fh                    -> lua/plugins/telescope.lua
-- <leader>th                             -> lua/plugins/theme.lua (Settings & theme popup)
-- <leader>tt                             -> lua/plugins/toggleterm.lua (under editor)
-- gd / gr / K / <leader>cr / <leader>ca  -> lua/plugins/lsp.lua
-- <leader>cf                             -> lua/plugins/tools.lua
-- <leader>gf / gl / [d / ]d              -> lua/plugins/none-ls.lua
-- <leader>db/dc/dn/dsi/dso               -> lua/plugins/dap.lua
-- <leader>?                              -> lua/plugins/which-key.lua

vim.keymap.set("n", "<C-h>", "<C-w>h", { desc = "Go to Left Window" })
vim.keymap.set("n", "<C-l>", "<C-w>l", { desc = "Go to Right Window" })
vim.keymap.set("n", "<C-j>", "<C-w>j", { desc = "Go to Lower Window" })
vim.keymap.set("n", "<C-k>", "<C-w>k", { desc = "Go to Upper Window" })
vim.keymap.set({ "n", "v" }, "<C-a>", "ggVG", { desc = "Select all text" })
vim.keymap.set("n", "<A-j>", "<cmd>m .+1<cr>==", { desc = "Move line down" })
vim.keymap.set("n", "<A-k>", "<cmd>m .-2<cr>==", { desc = "Move line up" })
vim.keymap.set("v", "<A-j>", ":m '>+1<cr>gv=gv", { desc = "Move block down" })
vim.keymap.set("v", "<A-k>", ":m '<-2<cr>gv=gv", { desc = "Move block up" })
vim.keymap.set(
	"n",
	"E",
	"<cmd>lua vim.diagnostic.open_float({ focusable = true })<CR>",
	{ desc = "Open diagnostic float" }
)
