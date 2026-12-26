-- VS Code-style "Customize Layout" popup (<leader>uL): one centered float to
-- toggle visibility, alignment and behavior of the editor's panes.
-- Reading state never loads lazy plugins (sidekick, outline, zen-mode).
local M = {}

local api = vim.api
local ns = api.nvim_create_namespace "LayoutMenu"
local state ---@type { win: integer, buf: integer, origin: integer, rows: table[], busy: boolean }?

local function agent_open()
  local layout = require "utils.layout"
  for _, win in ipairs(require("utils.win").tab_wins()) do
    if layout.is_agent_win(win) then
      return true
    end
  end
  return false
end

local function toggle_agent()
  local sessions = package.loaded["sidekick.cli.terminal"]
  if agent_open() then
    if sessions then
      for _, term in pairs(sessions.terminals or {}) do
        if term:is_open() then
          term:hide()
        end
      end
    end
    return false
  end
  if sessions then
    for _, term in pairs(sessions.terminals or {}) do
      term:show()
      return false
    end
  end
  require("sidekick.cli").toggle()
  return true
end

local function toggle_bottom()
  local term = require "utils.term"
  if term.is_open() then
    term.hide()
    return
  end
  for _, win in ipairs(require("utils.win").tab_wins()) do
    if term.is_panel_win(win) then
      vim.w[win].nvterm_close = true
      pcall(api.nvim_win_close, win, false)
      return
    end
  end
  term.open_terminal()
end

local function zen_active()
  local zen = package.loaded["zen-mode.view"]
  return zen ~= nil and zen.is_open and zen.is_open() or false
end

local function sections()
  local sidebar = require "utils.git_sidebar"
  local term = require "utils.term"
  local layout = require "utils.layout"
  local outline = require "utils.outline_dock"
  local autoresize = require "utils.autoresize"
  return {
    {
      title = "Visibility",
      items = {
        {
          key = "s",
          label = "Primary Side Bar",
          on = sidebar.is_open(),
          value = sidebar.is_open() and "Shown" or "Hidden",
          hint = "C-b",
          run = function()
            sidebar.toggle()
          end,
        },
        {
          key = "b",
          label = "Bottom Panel",
          on = term.is_panel_open(),
          value = term.is_panel_open() and "Shown" or "Hidden",
          hint = "C-j",
          run = toggle_bottom,
        },
        {
          key = "a",
          label = "Agent Side Pane",
          on = agent_open(),
          value = agent_open() and "Shown" or "Hidden",
          hint = "<leader>aa",
          close_if_new = true,
          run = toggle_agent,
        },
        {
          key = "o",
          label = "Symbol Outline",
          on = outline.is_open(),
          value = outline.is_open() and "Shown" or "Hidden",
          hint = "<leader>co",
          run = function()
            outline.toggle()
          end,
        },
      },
    },
    {
      title = "Alignment & Position",
      items = {
        {
          key = "f",
          label = "Right Panes Full Height",
          on = layout.right_full_height(),
          value = layout.right_full_height() and "On · Center" or "Off · Wide",
          run = function()
            layout.toggle_right_full_height()
          end,
        },
        {
          key = "O",
          label = "Outline Position",
          on = outline.dock() == "right",
          value = outline.dock() == "left" and "Left (Side Bar)" or "Right (Side Pane)",
          hint = "<leader>cO",
          run = function()
            outline.switch()
          end,
        },
      },
    },
    {
      title = "Behavior",
      items = {
        {
          key = "m",
          label = "Bottom Panel Maximized",
          on = term.is_maximized(),
          value = term.is_maximized() and "On" or "Off",
          hint = "<leader>tz",
          run = function()
            term.toggle_height()
          end,
        },
        {
          key = "r",
          label = "Auto-Resize Splits",
          on = autoresize.enabled,
          value = autoresize.enabled and "On" or "Off",
          hint = "<leader>uf",
          run = function()
            autoresize.toggle()
          end,
        },
        {
          key = "M",
          label = "Minimap",
          on = vim.g.minimap_auto_open == true,
          value = vim.g.minimap_auto_open and "On" or "Off",
          hint = "<leader>uM",
          run = function()
            local t = Snacks and Snacks.toggle and Snacks.toggle.get and Snacks.toggle.get "minimap"
            if t then
              t:toggle()
            end
          end,
        },
        {
          key = "z",
          label = "Zen Mode",
          on = zen_active(),
          value = zen_active() and "On" or "Off",
          hint = "<leader>uz",
          close = true,
          run = function()
            require("utils.diff_zen").toggle()
          end,
        },
      },
    },
  }
end

local function win_config(width, height)
  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - height) / 2) - 1),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    style = "minimal",
    border = "rounded",
    title = " Customize Layout ",
    title_pos = "center",
    footer = " ⏎/Space toggle · key quick · q/Esc close ",
    footer_pos = "center",
    zindex = 200,
  }
end

local function render()
  local s = state
  if not (s and api.nvim_buf_is_valid(s.buf) and api.nvim_win_is_valid(s.win)) then
    return
  end

  local secs = sections()
  local label_w, val_w = 0, 0
  for _, sec in ipairs(secs) do
    for _, item in ipairs(sec.items) do
      label_w = math.max(label_w, api.nvim_strwidth(item.label))
      val_w = math.max(val_w, api.nvim_strwidth(item.value or ""))
    end
  end

  local lines, marks, rows = {}, {}, {}
  local max_w = 46

  for si, sec in ipairs(secs) do
    if si > 1 then
      lines[#lines + 1] = ""
      marks[#lines] = {}
    end
    local hdr = "  " .. sec.title
    lines[#lines + 1] = hdr
    marks[#lines] = { { 0, #hdr, "Title" } }
    max_w = math.max(max_w, api.nvim_strwidth(hdr) + 2)

    for _, item in ipairs(sec.items) do
      local dot = item.on and "●" or "○"
      local dot_hl = item.on and "DiagnosticOk" or "Comment"
      local key_txt = item.key
      local label_pad = string.rep(" ", label_w - api.nvim_strwidth(item.label))
      local val = item.value or ""
      local val_pad = string.rep(" ", val_w - api.nvim_strwidth(val))
      local hint = item.hint or ""
      local prefix = ("  %s %s  %s%s   "):format(dot, key_txt, item.label, label_pad)
      local mid = val .. val_pad
      local suffix = hint ~= "" and ("   " .. hint) or ""
      local line = prefix .. mid .. suffix
      lines[#lines + 1] = line
      max_w = math.max(max_w, api.nvim_strwidth(line) + 2)
      local dot_s = 2
      local dot_e = dot_s + #dot
      local key_s = dot_e + 1
      local key_e = key_s + #key_txt
      local val_s = #prefix
      local val_e = val_s + #val
      marks[#lines] = {
        { dot_s, dot_e, dot_hl },
        { key_s, key_e, "Special" },
        { val_s, val_e, item.on and "DiagnosticOk" or "Comment" },
        { val_s + #mid, #line, "Comment" },
      }
      rows[#lines] = item
    end
  end

  local width = math.min(max_w, math.max(vim.o.columns - 4, 20))
  local height = math.min(#lines, math.max(vim.o.lines - 4, 1))
  local cursor = api.nvim_win_get_cursor(s.win)

  vim.bo[s.buf].modifiable = true
  api.nvim_buf_set_lines(s.buf, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(s.buf, ns, 0, -1)
  for lnum, row_marks in pairs(marks) do
    for _, m in ipairs(row_marks) do
      if m[2] > m[1] then
        api.nvim_buf_set_extmark(s.buf, ns, lnum - 1, m[1], { end_col = m[2], hl_group = m[3] })
      end
    end
  end
  vim.bo[s.buf].modifiable = false
  s.rows = rows

  api.nvim_win_set_config(s.win, win_config(width, height))
  local lnum = math.min(cursor[1], #lines)
  if not rows[lnum] then
    for i = 1, #lines do
      if rows[i] then
        lnum = i
        break
      end
    end
  end
  pcall(api.nvim_win_set_cursor, s.win, { lnum, 0 })
end

local function move(dir)
  local s = state
  if not (s and api.nvim_win_is_valid(s.win)) then
    return
  end
  local count = api.nvim_buf_line_count(s.buf)
  local line = api.nvim_win_get_cursor(s.win)[1]
  for _ = 1, count do
    line = (line - 1 + dir) % count + 1
    if s.rows[line] then
      api.nvim_win_set_cursor(s.win, { line, 0 })
      return
    end
  end
end

local function run_item(item)
  local s = state
  if not (s and item) then
    return
  end
  if item.close then
    M.close()
    item.run()
    return
  end
  s.busy = true
  local ok, close_after = pcall(item.run)
  if not ok then
    s.busy = false
    vim.notify("Layout: " .. tostring(close_after), vim.log.levels.ERROR)
    return
  end
  if item.close_if_new and close_after then
    s.busy = false
    M.close()
    return
  end
  vim.schedule(function()
    if not (state and state == s and api.nvim_win_is_valid(s.win)) then
      return
    end
    local mode = vim.api.nvim_get_mode().mode
    if mode:match "^[it]" then
      vim.cmd.stopinsert()
    end
    api.nvim_set_current_win(s.win)
    s.busy = false
    render()
  end)
end

function M.close()
  local s = state
  if not s then
    return
  end
  state = nil
  if api.nvim_win_is_valid(s.win) then
    pcall(api.nvim_win_close, s.win, true)
  end
  if api.nvim_buf_is_valid(s.buf) then
    pcall(api.nvim_buf_delete, s.buf, { force = true })
  end
  if s.origin and api.nvim_win_is_valid(s.origin) then
    pcall(api.nvim_set_current_win, s.origin)
  end
end

function M.open()
  if state and api.nvim_win_is_valid(state.win) then
    api.nvim_set_current_win(state.win)
    render()
    return
  end

  local origin = api.nvim_get_current_win()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "layout_menu"

  local win = api.nvim_open_win(buf, true, win_config(50, 12))
  vim.wo[win].cursorline = true
  vim.wo[win].winhighlight = "CursorLine:PmenuSel,FloatBorder:FloatBorder"

  state = { win = win, buf = buf, origin = origin, rows = {}, busy = false }
  render()

  local opts = { buffer = buf, nowait = true, silent = true }
  local function map(lhs, rhs)
    vim.keymap.set("n", lhs, rhs, opts)
  end

  map("q", M.close)
  map("<Esc>", M.close)
  map("j", function()
    move(1)
  end)
  map("<Down>", function()
    move(1)
  end)
  map("k", function()
    move(-1)
  end)
  map("<Up>", function()
    move(-1)
  end)
  local function activate()
    if state then
      run_item(state.rows[api.nvim_win_get_cursor(state.win)[1]])
    end
  end
  map("<CR>", activate)
  map("<Space>", activate)
  map("<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if state and pos.winid == state.win and state.rows[pos.line] then
      api.nvim_win_set_cursor(state.win, { pos.line, 0 })
      run_item(state.rows[pos.line])
    end
  end)

  for _, sec in ipairs(sections()) do
    for _, item in ipairs(sec.items) do
      local key = item.key
      map(key, function()
        if not state then
          return
        end
        for lnum, row in pairs(state.rows) do
          if row.key == key then
            api.nvim_win_set_cursor(state.win, { lnum, 0 })
            run_item(row)
            return
          end
        end
      end)
    end
  end

  api.nvim_create_autocmd("BufLeave", {
    buffer = buf,
    callback = function()
      if state and state.buf == buf and not state.busy then
        M.close()
      end
    end,
  })
end

function M.toggle()
  if state and api.nvim_win_is_valid(state.win) then
    M.close()
  else
    M.open()
  end
end

return M
