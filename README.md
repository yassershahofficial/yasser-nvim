<p align="center">
  <img src="ynvim-logo.jpg" alt="y-nvim logo" width="220" />
</p>

<h1 align="center">y-nvim</h1>

y-nvim is a lightweight, modular and performance-focused Neovim configuration for developers transitioning from VS Code to a terminal-based IDE workflow. Features lazy-loaded plugins, LSP, autocompletion, Treesitter, code formatting, linting, DAP debugging, fuzzy search, file-tree navigation, terminal integration, PlatformIO and CLI Agent support. Built for fast startup, efficient resource usage, and a streamlined development workflow across software and embedded systems.

## Table of Contents

- [Installation](#installation)
- [Structure](#structure)
- [Features](#features)
- [Keymaps](#keymaps)

## Installation

Requirements (Debian / Ubuntu / WSL apt examples):

- Neovim 0.10 or newer (`sudo apt install neovim`)
- Git (`sudo apt install git`)
- A Nerd Font for icons (install from [Nerd Fonts](https://www.nerdfonts.com/), then set that font in your terminal)
- `make` and a C compiler for telescope-fzf-native (`sudo apt install build-essential`)
- Optional on WSL: [win32yank](https://github.com/equalsraf/win32yank) for Windows clipboard sync (download the release binary and put `win32yank.exe` on your `PATH`)
- Optional: Cursor Agent CLI for the agent split (install from [Cursor](https://cursor.com/) docs / CLI)

If your distro's `neovim` package is older than 0.10, install a newer build from the [Neovim releases](https://github.com/neovim/neovim/releases) or your distro's backports / PPA instead of relying on the default apt version.

Back up any existing Neovim config, then clone this repo into your config directory:

```bash
# Linux / macOS / WSL
mv ~/.config/nvim ~/.config/nvim.bak 2>/dev/null
git clone https://github.com/yassershahofficial/yasser-nvim.git ~/.config/nvim
nvim
```

On first launch, lazy.nvim bootstraps itself and installs the plugins. Mason then installs language servers, formatters, and linters as needed. You do not need a manual plugin install step.

You still install system tools (Neovim, Git, Nerd Font, compiler toolchain) and optional CLIs (win32yank, Agent, PlatformIO) if you want those workflows.

If you already keep this repo as `~/.config/nvim`, pull the latest changes instead:

```bash
cd ~/.config/nvim
git pull
nvim
```

## Structure

```text
init.lua              # leaders bootstrap via options, lazy.nvim, keymaps, Cursor Agent
lua/options.lua       # leaders, editor options, clipboard, timeoutlen
lua/keymaps.lua       # global maps + index of plugin-owned maps
lua/plugins/          # lazy.nvim plugin specs
```

## Features

- Plugin management with lazy.nvim
- Modular config: options and global keymaps extracted from `init.lua`
- Catppuccin Mocha colorscheme
- Lualine statusline with git and diagnostics
- Neo-tree file explorer
- Neo-tree shows dotfiles and gitignored files by default
- Telescope fuzzy finder for files, grep, buffers, and help (`<leader>f*`)
- Treesitter syntax highlighting and indentation
- LSP via Mason and nvim-lspconfig (Lua, Python, TypeScript, HTML, CSS, C/C++)
- Autocomplete with nvim-cmp, LuaSnip, and friendly-snippets
- Format on save with Conform (clang-format, prettier, stylua, sql-formatter)
- Manual format with `<leader>cf` (Conform) and `<leader>gf` (LSP/none-ls)
- Linting with nvim-lint / none-ls (eslint_d, ruff, shellcheck)
- Debugging with nvim-dap, dap-ui, and codelldb
- ToggleTerm integrated terminals
- Horizontal terminal toggle with `<leader>tt` (works in normal and terminal mode)
- `<leader>tt` opens under the editor only, so it does not span under Cursor Agent
- Shell uses ToggleTerm id 1; Cursor Agent uses id 2
- ToggleTerm does not steal Space or insert maps inside terminals
- Vertical terminals size to about 42% width (agent and ToggleTerm)
- Cursor Agent in a right vertical split (`<leader>a` or `Alt-a`)
- Cursor Agent runs with `--force`, forwards Esc / Shift-Tab, and uses Ctrl-q for terminal normal mode
- PlatformIO integration for embedded workflows
- which-key popup for discovering keymaps
- which-key groups for code, debug, find, and terminal
- Buffer-local keymap help with `<leader>?`
- Sensible defaults: relative numbers, cursorline, 2-space indent, WSL clipboard
- Faster leader cancel (`timeoutlen` 400ms)
- Window navigation with Ctrl-h/j/k/l and line move with Alt-j/k
- Select all with Ctrl-a
- Diagnostic float with `E`

## Keymaps

Leader is Space.

| Keys                                       | Action                                               |
| ------------------------------------------ | ---------------------------------------------------- |
| `<leader>e`                                | Toggle Neo-tree                                      |
| `<leader>ff` / `fg` / `fb` / `fh`          | Find files / grep / buffers / help                   |
| `<leader>tt`                               | Toggle terminal under editor (not under Agent)       |
| `<leader>a`                                | Toggle Cursor Agent (normal mode)                    |
| `Alt-a`                                    | Toggle Cursor Agent (normal and terminal)            |
| `Ctrl-q`                                   | Leave terminal mode in the agent split               |
| `<leader>cr` / `ca` / `cf`                 | Rename / code action / format buffer                 |
| `gd` / `gr` / `K`                          | Definition / references / hover                      |
| `<leader>gf` / `gl` / `[d` / `]d`          | Format / line diagnostics / prev / next diagnostic   |
| `E`                                        | Open diagnostic float                                |
| `<leader>db` / `dc` / `dn` / `dsi` / `dso` | Debug breakpoint / continue / step over / into / out |
| `<leader>?`                                | Show buffer-local keymaps (which-key)                |
| `Ctrl-h/j/k/l`                             | Move between windows                                 |
| `Alt-j` / `Alt-k`                          | Move line or selection down / up                     |
| `Ctrl-a`                                   | Select all                                           |
