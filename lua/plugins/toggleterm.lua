local SHELL_ID = 1
local REMOTE_ID_BASE = 100

local function shell_height()
  return require("settings.apply").get("terminal", "shell_height") or 15
end

local shell_term = nil
-- { [mount_dir] = { id = number, term = Terminal } }
local remote_terms = {}
local next_remote_id = REMOTE_ID_BASE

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

local function bind_term_open(term)
  vim.keymap.set("t", "<C-q>", "<C-\\><C-n><Cmd>checktime<CR>", {
    buffer = term.bufnr,
    silent = true,
    nowait = true,
    desc = "Terminal normal mode, reload changed files",
  })
  vim.cmd("startinsert!")
end

local function get_local_shell_term()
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
    on_open = bind_term_open,
  })
  return shell_term
end

local function get_remote_shell_term(spec)
  local terms = require("toggleterm.terminal")
  local entry = remote_terms[spec.key]

  if entry then
    local existing = terms.get(entry.id, true)
    if existing and existing.bufnr and vim.api.nvim_buf_is_valid(existing.bufnr) then
      entry.term = existing
      return existing
    end
  else
    entry = { id = next_remote_id }
    next_remote_id = next_remote_id + 1
    remote_terms[spec.key] = entry
  end

  local term = terms.Terminal:new({
    count = entry.id,
    cmd = spec.cmd,
    dir = spec.dir,
    display_name = spec.name,
    direction = "horizontal",
    hidden = true,
    close_on_exit = true,
    start_in_insert = true,
    on_open = bind_term_open,
  })
  entry.term = term
  return term
end

local function find_current_managed_term()
  local cur_buf = vim.api.nvim_get_current_buf()
  if shell_term and shell_term.bufnr == cur_buf then
    return shell_term
  end
  for _, entry in pairs(remote_terms) do
    if entry.term and entry.term.bufnr == cur_buf then
      return entry.term
    end
  end
  return nil
end

local function close_remote_term(mount_dir)
  local entry = remote_terms[mount_dir]
  if not entry then
    return
  end
  remote_terms[mount_dir] = nil
  if entry.term then
    pcall(function()
      if entry.term:is_open() then
        entry.term:close()
      end
      entry.term:shutdown()
    end)
  end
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
  local ok_mode, ymode = pcall(require, "mode")
  if ok_mode and ymode.is_terms_mode and ymode.is_terms_mode() then
    vim.notify("Toggle terminal (<leader>tt) is disabled in :Ymode terms", vim.log.levels.INFO)
    return
  end

  local ok, _ = pcall(require, "toggleterm.terminal")
  if not ok then
    vim.notify("toggleterm.nvim is not available", vim.log.levels.ERROR)
    return
  end

  -- If currently focused inside any managed shell terminal (local or remote), close it.
  local active = find_current_managed_term()
  if active and active:is_open() then
    active:close()
    return
  end

  local remote_ok, remote = pcall(require, "remote")
  local spec = remote_ok and remote.terminal_spec and remote.terminal_spec() or nil
  local term = spec and get_remote_shell_term(spec) or get_local_shell_term()

  if term:is_open() then
    term:close()
    return
  end

  open_shell_under_editor(term)
end

vim.api.nvim_create_autocmd("User", {
  group = vim.api.nvim_create_augroup("yconnect_toggleterm_cleanup", { clear = true }),
  pattern = "YconnectDisconnect",
  callback = function(ev)
    if ev.data then
      local key = ev.data.key or ev.data.mount_dir
      if key then
        close_remote_term(key)
      end
    end
  end,
})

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
