-- VS Code's Ctrl+Tab: a popup listing this tab page's tabs, most recently
-- used first.
--
-- Hold Ctrl, tap Tab: each press shows the next file straight away (Shift
-- walks back from the oldest). Let go and keep working. Esc returns to where
-- you started.
--
-- VS Code commits when Ctrl is released, but Nvim drops key-release events
-- (even under the kitty protocol), so the switch commits on the first other
-- key, or after COMMIT_MS without a Ctrl+Tab. The order stays frozen until
-- then, so the walk can't reshuffle under you.
local M = {}

local COMMIT_MS = 600 -- a re-tap later than this starts a fresh switch

local api = vim.api
local mru = {} -- bufnrs, most recent first
local ns = api.nvim_create_namespace "BufMru"
local popup -- { win, list, idx } while switching; list[1] is where we started

-- "nowrite" is image.nvim's buftype for image files it displays
local function is_code_buf(buf)
  if not (api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted) then
    return false
  end
  local bt = vim.bo[buf].buftype
  return bt == "" or bt == "nowrite"
end

local function forget(buf)
  for i, b in ipairs(mru) do
    if b == buf then
      table.remove(mru, i)
      return
    end
  end
end

local function touch(buf)
  if not is_code_buf(buf) then
    return
  end
  forget(buf)
  table.insert(mru, 1, buf)
end

local group = api.nvim_create_augroup("BufMru", { clear = true })

api.nvim_create_autocmd("BufEnter", {
  group = group,
  callback = function(ev)
    if not popup then -- files passed while switching don't count
      touch(ev.buf)
    end
  end,
})

-- Closed tabs leave the list, so it only ever holds open buffers
api.nvim_create_autocmd("BufDelete", {
  group = group,
  callback = function(ev)
    forget(ev.buf)
  end,
})

-- Seed with buffers entered before this module loaded (NvChad requires
-- mappings in a vim.schedule), oldest first so the newest ends up in front.
local seen = vim.fn.getbufinfo { buflisted = 1 }
table.sort(seen, function(a, b)
  return a.lastused < b.lastused
end)
for _, info in ipairs(seen) do
  if info.lastused > 0 then
    touch(info.bufnr)
  end
end
touch(api.nvim_get_current_buf())

-- This tab page's tabs (tabufline's vim.t.bufs), most recent first; ones
-- never entered (e.g. opened from the command line) follow in tabline order.
local function snapshot()
  local tab_bufs, list, seen = vim.t.bufs or {}, {}, {}
  local in_tab = {}
  for _, b in ipairs(tab_bufs) do
    in_tab[b] = true
  end
  for _, b in ipairs(mru) do
    if in_tab[b] and is_code_buf(b) then
      list[#list + 1], seen[b] = b, true
    end
  end
  for _, b in ipairs(tab_bufs) do
    if not seen[b] and is_code_buf(b) then
      list[#list + 1] = b
    end
  end
  return list
end

-- One row per tab: icon, name, modified dot, then its directory dimmed (so
-- same-named files can be told apart).
local function render(list)
  local ok, devicons = pcall(require, "nvim-web-devicons")
  local lines, marks, width = {}, {}, 0
  for i, b in ipairs(list) do
    local path = api.nvim_buf_get_name(b)
    local name = path == "" and "[No Name]" or vim.fn.fnamemodify(path, ":t")
    local dir = path == "" and "" or vim.fn.fnamemodify(path, ":~:.:h")
    dir = dir == "." and "" or dir
    local icon, icon_hl = "󰈙", "Normal"
    if ok then
      local ic, hl = devicons.get_icon(name, nil, { default = true })
      icon, icon_hl = ic or icon, hl or icon_hl
    end
    local key = i <= 9 and tostring(i) or " "
    local mod = vim.bo[b].modified and " ●" or ""
    local head = (" %s  %s %s%s"):format(key, icon, name, mod)
    local line = dir == "" and head or head .. "  " .. dir
    lines[i] = line
    width = math.max(width, api.nvim_strwidth(line) + 1)
    local icon_col = #(" " .. key .. "  ")
    marks[i] = {
      { 1, 1 + #key, "Comment" },
      { icon_col, icon_col + #icon, icon_hl },
      { #head - #mod, #head, "DiagnosticWarn" },
      { #head, #line, "Comment" },
    }
  end
  return lines, marks, width
end

local function show(b)
  require("nvchad.tabufline").goto_buf(b)
end
local timer = assert(vim.uv.new_timer())

-- Esc goes back to where you started; anything else keeps the file shown
local function finish(cancel)
  local p = popup
  if not p then
    return
  end
  popup = nil
  timer:stop()
  if not cancel then
    touch(p.list[p.idx])
  end
  vim.schedule(function()
    if api.nvim_win_is_valid(p.win) then
      api.nvim_win_close(p.win, true)
    end
    if cancel and api.nvim_buf_is_valid(p.list[1]) then
      show(p.list[1])
    end
  end)
end

local commit = vim.schedule_wrap(finish) -- the timer passes no args: not a cancel

-- Each Ctrl+Tab shows the file at once and restarts the commit countdown
local function pick(idx)
  local p = popup
  p.idx = (idx - 1) % #p.list + 1
  api.nvim_win_set_cursor(p.win, { p.idx, 0 })
  show(p.list[p.idx])
  timer:start(COMMIT_MS, 0, commit)
end

-- Any key but Ctrl+(Shift+)Tab ends the switch and then does its usual job
-- in the file now shown
local cycle_keys = { ["<C-Tab>"] = true, ["<C-S-Tab>"] = true }
vim.on_key(function(_, typed)
  if popup and typed and typed ~= "" and not cycle_keys[vim.fn.keytrans(typed)] then
    finish(typed == "\27")
  end
end, ns)

--- Ctrl+Tab: 1 = the previous tab, -1 = the oldest.
function M.cycle(dir)
  if popup then
    return pick(popup.idx + dir)
  end

  touch(api.nvim_get_current_buf())
  local list = snapshot()
  if #list < 2 then
    return
  end

  -- Leave Insert/Visual so we land in Normal mode, as VS Code would
  local mode = api.nvim_get_mode().mode
  if mode:match "^[vV\22sS\19]" then
    api.nvim_feedkeys(api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  elseif mode:match "^[it]" then
    vim.cmd.stopinsert()
  end

  local lines, marks, width = render(list)
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  for i, row in ipairs(marks) do
    for _, m in ipairs(row) do
      if m[2] > m[1] then
        api.nvim_buf_set_extmark(buf, ns, i - 1, m[1], { end_col = m[2], hl_group = m[3] })
      end
    end
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  width = math.min(math.max(width, 40), vim.o.columns - 4)
  local height = math.min(#list, math.max(vim.o.lines - 6, 1))
  local win = api.nvim_open_win(buf, false, {
    relative = "editor",
    row = math.floor((vim.o.lines - height) / 5),
    col = math.floor((vim.o.columns - width) / 2),
    width = width,
    height = height,
    style = "minimal",
    border = "rounded",
    focusable = false,
    zindex = 250,
    title = " Open Tabs ",
    title_pos = "center",
    footer = " release ctrl to open · esc back ",
    footer_pos = "center",
  })
  vim.wo[win].cursorline = true
  vim.wo[win].winhighlight = "CursorLine:PmenuSel,FloatBorder:FloatBorder"

  popup = { win = win, list = list, idx = 1 }
  pick(dir == 1 and 2 or #list)
end

return M
