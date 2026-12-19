-- Editor options and leaders. Loaded early from init.lua before plugins.

vim.g.mapleader = " "
vim.g.maplocalleader = "\\"

vim.opt.expandtab = true
vim.opt.tabstop = 2
vim.opt.softtabstop = 2
vim.opt.shiftwidth = 2
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.cursorline = true
vim.opt.wildmenu = true
vim.opt.wildmode = "longest:full,full"
vim.opt.splitright = true
vim.opt.splitbelow = true

if vim.fn.has("wsl") == 1 then
	if vim.fn.executable("win32yank.exe") == 1 then
		vim.opt.clipboard = "unnamedplus"
		vim.g.clipboard = {
			name = "win32yank-wsl",
			copy = {
				["+"] = "win32yank.exe -i --crlf",
				["*"] = "win32yank.exe -i --crlf",
			},
			paste = {
				["+"] = "win32yank.exe -o --lf",
				["*"] = "win32yank.exe -o --lf",
			},
			cache_enabled = 0,
		}
	end
else
	vim.opt.clipboard = "unnamedplus"
end

-- Faster leader cancel so accidental Space presses feel less sticky in normal mode.
vim.opt.timeoutlen = 400
