<p align="center">
  <img src="ynvim-logo.jpg" alt="y-nvim logo" width="200">
</p>

# y-nvim

y-nvim is a lightweight, fast and customizable Neovim config for terminal IDE workflow. Its intention is to maintain the same layout as VSCode while having the ability to use V-motion. It was meant for low memory or live server with complete IDE and agentic workflow. Tuned for fast startup and day to day coding including embedded work.

## Table of Contents

- [Installation](#installation)
- [Features](#features)
- [Theme](#theme)
- [Dashboard](#dashboard)
- [Keymaps](#keymaps)
- [Troubleshooting](#troubleshooting)

## Installation

Typical setup on Debian / Ubuntu / WSL

### 1. Install required tools

```bash
sudo apt update && sudo apt install -y git curl unzip build-essential ripgrep python3 kitty imagemagick wl-clipboard
```

`kitty` and `imagemagick` enable inline image previews via `snacks.nvim` (other terminals automatically fall back to your system image viewer).

### 2. Install Neovim is 0.10 or newer

```bash
mkdir -p ~/.local/opt ~/.local/bin
cd /tmp
curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
tar xzf nvim-linux-x86_64.tar.gz -C ~/.local/opt
ln -sf ~/.local/opt/nvim-linux-x86_64/bin/nvim ~/.local/bin/nvim
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
hash -r
nvim --version
```

### 3. Install Cursor Agent CLI and log in

```bash
curl https://cursor.com/install -fsS | bash
agent login
```

### 4. Install a Nerd Font (optional, recommended for icons)

Neovim works without a Nerd Font, but file tree, statusline, and dashboard icons will show as missing boxes (`□`) without one.

On Linux:

```bash
sudo apt install -y unzip fontconfig
mkdir -p ~/.local/share/fonts
curl -fLo /tmp/JetBrainsMono.zip https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip
unzip -o /tmp/JetBrainsMono.zip -d ~/.local/share/fonts/JetBrainsMono
fc-cache -fv
```

On WSL, the terminal renders fonts on Windows, so install the font on the Windows side. Run this from your WSL shell:

```bash
powershell.exe -Command "winget install --id DEVCOM.JetBrainsMonoNerdFont -e --accept-package-agreements --accept-source-agreements"
```

Try restarting the terminal/server to update the changes.
If not automatically assigned, then manually set **JetBrainsMono Nerd Font** as your terminal font (Windows Terminal: Settings, Profile, Appearance, Font face).

### 5. Clone this config and launch Neovim

```bash
// Move only when you've your own setup
mv ~/.config/nvim ~/.config/nvim.bak 2>/dev/null
git clone https://github.com/yassershahofficial/yasser-nvim.git ~/.config/nvim
nvim
```

On first launch, lazy.nvim bootstraps itself and installs the plugins. Mason then installs language servers, formatters, and linters as needed. You do not need a manual plugin install step.

### 6. Optional tools

Pick and choose only what you need:

| Tool                | Purpose                                                              | Install                                                                                                                      |
| ------------------- | -------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| **win32yank**       | Sync Neovim clipboard with Windows on WSL                            | Download from [win32yank releases](https://github.com/equalsraf/win32yank/releases) and place `win32yank.exe` on your `PATH` |
| **PlatformIO Core** | Embedded development workflows (loaded only when `pio` is installed) | `sudo apt install -y platformio`                                                                                             |
| **sshfs**           | Mount remote SSH & Distrobox workspaces (`:Yconnect ssh` / `:Yconnect distrobox`)                 | `sudo apt install -y sshfs`                                                                                                  |
| **Distrobox**       | Mount & open terminals in containerized Linux environments (`:Yconnect distrobox`, needs `sshfs`) | `sudo apt install -y distrobox podman`                                                                                       |

## Features

### Core

- **10x less memory & 50%+ less storage** than typical VSCode Session 
- **Modular & lazy-loaded**: cleanly organized under `lua/plugins`, `lua/theme`, `lua/settings`, and `lua/remote` for fast startup
- **Unified Settings & Theme system**: live-preview picker (`<leader>th` or `s` on the dashboard) with preferences persisted across sessions
- **Remote & container workspaces (`:Yconnect`)**: mount and edit SSH servers and Distrobox containers with per-workspace terminals and remote-aware Cursor Agent splits
- **Built-in agentic workflow**: Cursor Agent in a full-height right sidebar (`<leader>a` or `Alt-a`) with automatic buffer reloading when files change externally
- **Keyboard-first IDE**: Space leader, `which-key` discovery (`<leader>?`), dynamic shell detection, and automatic Linux/WSL clipboard integration

### UI and navigation

- **Multi-theme picker (`<leader>th`)**: live preview across Catppuccin, Tokyo Night, Gruvbox, and Rose Pine, plus persistent per-family options (transparency, dim inactive, floats, italics/bold)
- **Live Settings menu**: toggle editor, coding/diagnostics, UI, and terminal preferences (line numbers, wrap, indent, ruler, scrolloff, whitespace, spell check, format on save, inline diagnostics, split sizes) without editing Lua
- **Inline image previews (`snacks.nvim`)**: renders images directly inside Kitty-compatible terminals and automatically falls back to your system image viewer elsewhere
- **Startup dashboard**: `dashboard-nvim` with quick actions and `lazy.nvim` startup stats
- **Statusline & explorer**: theme-aware Lualine statusline and Neo-tree file explorer (`<leader>e`) with dotfiles and gitignored files visible by default
- **Fuzzy finding**: Telescope for files, live grep, buffers, recent files, and help (`<leader>f*`)

### Editing and language tooling

- **Treesitter**: fast syntax highlighting and indentation
- **LSP**: managed via Mason and `nvim-lspconfig`, with `lua_ls` and `clangd` configured by default (add more anytime with `:MasonInstall`)
- **Autocomplete & snippets**: `nvim-cmp`, `LuaSnip`, and `friendly-snippets`
- **Formatting**: toggleable format-on-save with Conform (`clang-format`, `prettier`, `stylua`, `sql-formatter`) and manual format via `<leader>cf`
- **Linting**: async linting with `nvim-lint` / `none-ls` (`eslint_d`, `ruff`, `shellcheck`), safely skipping uninstalled binaries
- **Debugging**: `nvim-dap`, `dap-ui`, and `codelldb`
- **Lean by default**: formatters and linters are not preinstalled—add only what you need with `:MasonInstall`

### Git

- **Gutter signs & blame**: `gitsigns.nvim` diff indicators and optional inline git blame (toggleable in Settings)
- **Neo-tree git decorations** (`lua/neotree_git.lua`): color-coded statuses for gitignored, untracked, staged, deleted, and modified items
- **Per-file diff counts**: `+N -M` line counts on each file row measured against `HEAD` (cleared on commit; capped past 500 untracked files)
- **Folder summaries**: closed folders show `+N -M files` totals recursively at any depth; open folders show red `-N files` counts for directly deleted files

### Remote workspaces (`:Yconnect`)

- **SSH & Distrobox support**: mount remote directories (`:Yconnect ssh`) or Distrobox containers (`:Yconnect distrobox`) over `sshfs` and cleanly unmount with `:Ydisconnect`
- **Saved aliases & discovery**: save/remove named targets (`--save <alias>` / `--remove <alias>`) and list SSH hosts or containers with `list`
- **Workspace-aware terminals & agent**: `<leader>tt` and Cursor Agent (`<leader>a` / `Alt-a`) automatically open inside the active remote or container workspace

### Terminals and agents

- **Dynamic shell detection**: automatically uses the shell that launched Neovim (`bash`, `zsh`, `fish`, etc.) instead of hardcoding one
- **Integrated shell (`<leader>tt`)**: ToggleTerm horizontal terminal anchored under the editor split with configurable height
- **Cursor Agent sidebar (`<leader>a` / `Alt-a`)**: full-height right vertical split with configurable width, optional `--force`, `Esc`/`Shift-Tab` passthrough, and `Ctrl-q` to enter terminal normal mode and reload changed files
- **Auto-reload**: `autoread` + `checktime` automatically refreshes buffers modified by Cursor Agent or external shell commands
- **Embedded development**: optional PlatformIO integration, loaded only when `pio` is installed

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

## Troubleshooting

### 1. Neovim is older than 0.10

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

### 2. Errors continue after `git pull origin main`

lazy.nvim rewrites `lazy-lock.json` on its own, which can make `git pull` refuse to merge, so you keep running the old config. Check whether the latest commit arrived:

```bash
cd ~/.config/nvim
git status
git log --oneline -3
```

If `git log` does not show the newest commit, or `git status` lists modified files, discard the local edits to the files it lists and pull again. This deletes any changes you made by hand in those files:

```bash
git checkout -- lazy-lock.json init.lua
git pull origin main
```

Quit every open Neovim and start it again, because a running Neovim keeps the old config until it restarts.
