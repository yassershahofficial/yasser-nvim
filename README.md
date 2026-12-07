![y-nvim logo](ynvim-logo.jpg)

# y-nvim

y-nvim is a lightweight, modular Neovim config for a terminal IDE workflow: lazy-loaded plugins, multi-theme, startup dashboard, LSP, completion, Treesitter, format/lint, DAP, fuzzy find, file tree, ToggleTerm, PlatformIO and Cursor Agent. Tuned for fast startup and day to day coding including embedded work.

## Table of Contents

- [Installation](#installation)
- [Troubleshooting](#troubleshooting)
- [Features](#features)
- [Theme](#theme)
- [Dashboard](#dashboard)
- [Keymaps](#keymaps)

## Installation

Fresh setup on Debian / Ubuntu / WSL.

Install the required tools:

```bash
sudo apt install git neovim build-essential ripgrep
```

Neovim must be 0.10 or newer. Run `nvim --version` and see [Troubleshooting](#troubleshooting) if it is older.

Install a Nerd Font for icons from [Nerd Fonts](https://www.nerdfonts.com/), then set that font in your terminal.

Optional tools, install only what you need:

```bash
# Cursor Agent CLI for the agent split
curl https://cursor.com/install -fsS | bash

# PlatformIO Core for embedded workflows
sudo apt install platformio
```

On WSL, [win32yank](https://github.com/equalsraf/win32yank) syncs the clipboard with Windows. Download the release binary and put `win32yank.exe` on your `PATH`.

Back up any existing Neovim config, then clone this repo into your config directory:

```bash
mv ~/.config/nvim ~/.config/nvim.bak 2>/dev/null
git clone https://github.com/yassershahofficial/yasser-nvim.git ~/.config/nvim
nvim
```

On first launch, lazy.nvim bootstraps itself and installs the plugins. Mason then installs language servers, formatters, and linters as needed. You do not need a manual plugin install step.

## Troubleshooting

### Neovim is older than 0.10

Check the version you are running and which binary comes first on your `PATH`:

```bash
nvim --version | head -1
which -a nvim
```

If the version is 0.9.x, or `/usr/bin/nvim` is listed first, install the official release into your home directory (no `sudo` needed). This is the x86_64 build; on ARM use `nvim-linux-arm64.tar.gz`:

```bash
mkdir -p ~/.local/opt ~/.local/bin
cd /tmp
curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
tar xzf nvim-linux-x86_64.tar.gz -C ~/.local/opt
ln -sf ~/.local/opt/nvim-linux-x86_64/bin/nvim ~/.local/bin/nvim
```

Put `~/.local/bin` before `/usr/bin` on your `PATH` (run this once), then reload the shell and clear the command cache:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
hash -r
nvim --version | head -1
```

The last command should print `NVIM v0.10.x` or newer. If it still shows 0.9.x, run `which -a nvim` again and check that `~/.local/bin/nvim` is listed first. Open a new terminal after changing `~/.bashrc` if `source` does not pick up the change.

## Features

### Core

- Plugin management with lazy.nvim
- Modular layout under `lua/plugins` and `lua/theme`
- Startup dashboard with Ynvim logo and quick actions
- which-key popup for discovering keymaps (groups for code, debug, find, toggle)
- Buffer-local keymap help with `<leader>?`
- Sensible defaults: relative numbers, cursorline, 2-space indent, WSL clipboard
- Faster leader cancel (`timeoutlen` 400ms)
- Window navigation with Ctrl-h/j/k/l and line move with Alt-j/k
- Select all with Ctrl-a
- Diagnostic float with `E`

### UI and navigation

- Multi-theme picker (`<leader>th`) with live preview across Catppuccin, Tokyo Night, Gruvbox, and Rose Pine
- Advanced theme options (transparency, dim inactive, floats, italics/bold) filtered by the active theme family
- Theme choice and options persist across sessions
- Lualine statusline with git and diagnostics (theme-aware)
- Neo-tree file explorer (dotfiles and gitignored files visible by default)
- Telescope fuzzy finder for files, grep, buffers, and help (`<leader>f*`)

### Editing and language tooling

- Treesitter syntax highlighting and indentation
- LSP via Mason and nvim-lspconfig (Lua, Python, TypeScript, HTML, CSS, C/C++)
- Autocomplete with nvim-cmp, LuaSnip, and friendly-snippets
- Format on save with Conform (clang-format, prettier, stylua, sql-formatter)
- Manual format with `<leader>cf` (Conform) and `<leader>gf` (LSP/none-ls)
- Linting with nvim-lint / none-ls (eslint_d, ruff, shellcheck)
- Debugging with nvim-dap, dap-ui, and codelldb

### Terminals and agents

- ToggleTerm integrated terminals
- Horizontal terminal toggle with `<leader>tt` (normal and terminal mode)
- `<leader>tt` opens under the editor only, so it does not span under Cursor Agent
- Shell uses ToggleTerm id 1; Cursor Agent uses id 2
- ToggleTerm does not steal Space or insert maps inside terminals
- Vertical terminals size to about 42% width (agent and ToggleTerm)
- Cursor Agent in a right vertical split (`<leader>a` or `Alt-a`)
- Cursor Agent runs with `--force`, forwards Esc / Shift-Tab, and uses Ctrl-q for terminal normal mode
- PlatformIO integration for embedded workflows

## Theme

Open the theme menu with `<leader>th`, or press `t` on the dashboard.

Default color: Catppuccin Mocha. Preferences are stored at `stdpath("state")/ynvim-theme.json` (typically `~/.local/state/nvim/ynvim-theme.json`).

### Color packs

| Family      | Variants                                                     |
| ----------- | ------------------------------------------------------------ |
| Catppuccin  | Latte, Frappe, Macchiato, Mocha, Auto (follows `background`) |
| Tokyo Night | Night, Storm, Moon, Day                                      |
| Gruvbox     | Gruvbox                                                      |
| Rose Pine   | Main, Moon, Dawn                                             |

### Picker flow

1. **Choose color**: browse all packs with live preview on move. Enter keeps the selection; Esc restores the previous theme.
2. **Advanced customization**: options for the active theme family. Bools toggle and apply live; enums open a nested live-preview picker. Save & close persists; Esc cancels and restores; Reset restores advanced defaults.

Advanced options depend on the provider (examples): transparent background, terminal colors, dim inactive windows, transparent/solid floats, disable italics/bold/underline.

## Dashboard

On startup (empty buffer), dashboard-nvim shows the Ynvim logo and these actions:

| Key | Action                      |
| --- | --------------------------- |
| `f` | Find file (Telescope)       |
| `n` | New file                    |
| `r` | Recent files                |
| `g` | Find text (live grep)       |
| `c` | Open Neovim config          |
| `t` | Theme picker (`<leader>th`) |
| `l` | Lazy plugin manager         |
| `q` | Quit                        |

Footer shows lazy.nvim load stats (plugins loaded / total and startup ms).

## Keymaps

Leader is Space.

| Keys                                       | Action                                               |
| ------------------------------------------ | ---------------------------------------------------- |
| `<leader>e`                                | Toggle Neo-tree                                      |
| `<leader>ff` / `fg` / `fb` / `fh`          | Find files / grep / buffers / help                   |
| `<leader>th`                               | Theme picker                                         |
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
