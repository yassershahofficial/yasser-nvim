local SHELL_ID = 1

local function shell_height()
  return require("settings.apply").get("terminal", "shell_height") or 15
end

local shell_term = nil

local function is_editor_win(win)
  if not vim.api.nvim_win_is_valid(win) then
    return false
  end
  local buf = vim.api.nvim_win_get_buf(win)
  local bt = vim.bo[buf].buftype
  local ft = vim.bo[buf].filetype
  if ft == "toggleterm" or ft == "neo-tree" then
    return false
  end
  if bt == "terminal" or bt == "nofile" or bt == "prompt" or bt == "quickfix" then
    return false
  end
  return true
end

local function find_editor_win()
  local cur = vim.api.nvim_get_current_win()
  if is_editor_win(cur) then
    return cur
  end
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if is_editor_win(win) then
      return win
    end
  end
  return nil
end

local function get_shell_term()
  local terms = require("toggleterm.terminal")
  local existing = terms.get(SHELL_ID, true)
  if existing then
    shell_term = existing
    return shell_term
  end

  shell_term = terms.Terminal:new({
    count = SHELL_ID,
    display_name = "shell",
    direction = "horizontal",
    -- Keep out of ToggleTerm smart_toggle bookkeeping; we manage open/close ourselves.
    hidden = true,
    close_on_exit = true,
    start_in_insert = true,
    on_open = function(term)
      vim.keymap.set("t", "<C-q>", "<C-\\><C-n><Cmd>checktime<CR>", {
        buffer = term.bufnr,
        silent = true,
        nowait = true,
        desc = "Terminal normal mode, reload changed files",
      })
      vim.cmd("startinsert!")
    end,
  })
  return shell_term
end

local function open_shell_under_editor(term)
  local ui = require("toggleterm.ui")
  local editor = find_editor_win()

  if not editor then
    -- No normal editor window: fall back to ToggleTerm's full-width split.
    term:open(shell_height(), "horizontal")
    return
  end

  vim.api.nvim_set_current_win(editor)
  ui.set_origin_window()

  -- Window-local split so the shell stays under the editor, not under Agent.
  vim.cmd("belowright split")
  vim.cmd("resize " .. shell_height())

  local win = vim.api.nvim_get_current_win()
  local buf_ok = term.bufnr and vim.api.nvim_buf_is_valid(term.bufnr)

  if not buf_ok then
    term:spawn()
  end

  vim.api.nvim_win_set_buf(win, term.bufnr)
  term.window = win
  term:__set_options()
  ui.hl_term(term)

  if term.on_open then
    term:on_open()
  end
end

local function toggle_editor_terminal()
  local ok, _ = pcall(require, "toggleterm.terminal")
  if not ok then
    vim.notify("toggleterm.nvim is not available", vim.log.levels.ERROR)
    return
  end

  local term = get_shell_term()
  if term:is_open() then
    term:close()
    return
  end

  open_shell_under_editor(term)
end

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
        return shell_height()
      end,
    },
    keys = {
      {
        "<leader>tt",
        toggle_editor_terminal,
        mode = { "n", "t" },
        desc = "Toggle terminal under editor",
      },
    },
  },
}
