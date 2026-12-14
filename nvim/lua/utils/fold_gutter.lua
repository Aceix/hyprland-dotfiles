-- VS Code's folding gutter, the last lane of utils/statuscolumn.lua:
--   * a chevron on every line that starts a fold; clicking it folds/unfolds
--   * open-fold chevrons only show while the mouse is over that window's
--     gutter, collapsed ones always do
--   * a folded line keeps its syntax highlighting, then "… N lines"
local M = {}

local OPEN, CLOSED = vim.fn.nr2char(0xeab4), vim.fn.nr2char(0xeab6) -- codicon chevron-down/right

---@type integer? window whose gutter the mouse is over
local hovered

--- Columns the fold chevrons take in `win`.
function M.width(win)
  local buf = vim.api.nvim_win_get_buf(win)
  return (vim.bo[buf].buftype == "" or vim.wo[win].diff) and 2 or 0
end

-- Whether a fold starts on `lnum` of the current window
local function starts_fold(lnum)
  local level = vim.fn.foldlevel(lnum)
  if level == 0 then
    return false
  end
  if vim.wo.foldmethod == "expr" then
    -- ">N" also catches a fold starting right where a sibling ends
    local saved = vim.v.lnum
    vim.v.lnum = lnum
    local ok, expr = pcall(vim.fn.eval, vim.wo.foldexpr)
    vim.v.lnum = saved
    if ok and tostring(expr):sub(1, 1) == ">" then
      return true
    end
  end
  return level > vim.fn.foldlevel(lnum - 1)
end

--- 'statuscolumn' fold item, evaluated in the window being drawn.
function M.render()
  local win = vim.api.nvim_get_current_win()
  if M.width(win) == 0 then
    return ""
  end
  local lnum = vim.v.lnum
  if vim.v.virtnum ~= 0 then
    return "  "
  end
  if vim.fn.foldclosed(lnum) == lnum then
    return "%#FoldColumn#" .. CLOSED .. " "
  end
  if hovered == win and starts_fold(lnum) then
    return "%#FoldColumn#" .. OPEN .. " "
  end
  return "  "
end

--- %@ click handler for the fold item.
function M.click(_, _, button)
  if button ~= "l" then
    return
  end
  local m = vim.fn.getmousepos()
  if m.winid == 0 or m.line == 0 then
    return
  end
  vim.api.nvim_win_call(m.winid, function()
    if vim.fn.foldclosed(m.line) ~= -1 then
      vim.cmd(m.line .. "foldopen")
    elseif starts_fold(m.line) then
      vim.cmd(m.line .. "foldclose")
    end
  end)
end

local function set_hovered(win)
  if win == hovered then
    return
  end
  local old = hovered
  hovered = win
  for _, w in pairs { old or false, win or false } do -- (ipairs stops at a nil)
    if w and vim.api.nvim_win_is_valid(w) then
      vim.api.nvim__redraw { win = w, statuscolumn = true, flush = true }
    end
  end
end

-- buf -> { tick, [lnum] = chunks }: the highlighted first line of each fold,
-- kept until the buffer changes ('foldtext' runs for every closed fold on
-- every redraw, a smooth scroll included)
local heads = {}

-- The line's text in runs of one highlight group each: the last treesitter
-- capture on a byte wins, as the highlighter draws it
local function fold_head(buf, lnum)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = heads[buf]
  if not cached or cached.tick ~= tick then
    cached = { tick = tick }
    heads[buf] = cached
  end
  if cached[lnum] then
    return cached[lnum]
  end

  local line, row = vim.fn.getline(lnum), lnum - 1
  local hls = {}
  for _, c in ipairs(vim.treesitter.get_captures(buf, row)) do
    if c.capture ~= "spell" and c.capture ~= "nospell" then
      local hl = "@" .. c.capture .. "." .. c.lang
      for col = c.row < row and 1 or c.col + 1, c.end_row > row and #line or c.end_col do
        hls[col] = hl
      end
    end
  end
  local chunks, tab = {}, string.rep(" ", vim.bo[buf].tabstop)
  local col = 1
  while col <= #line do
    local stop = col
    while stop < #line and hls[stop + 1] == hls[col] do
      stop = stop + 1
    end
    chunks[#chunks + 1] = { (line:sub(col, stop):gsub("\t", tab)), hls[col] }
    col = stop + 1
  end
  -- (no colours yet usually means the parser hasn't run: ask again next time)
  if next(hls) or not vim.treesitter.highlighter.active[buf] then
    cached[lnum] = chunks
  end
  return chunks
end

--- First line with its syntax highlighting, then "… N lines"
function M.foldtext()
  local lnum = vim.v.foldstart
  local chunks = vim.list_slice(fold_head(vim.api.nvim_get_current_buf(), lnum))
  table.insert(chunks, { ("  … %d lines"):format(vim.v.foldend - lnum + 1), "Comment" })
  return chunks
end

function M.setup()
  vim.o.foldtext = M.foldtext
  vim.opt.fillchars:append { fold = " " }
  vim.o.mousemoveevent = true

  local move = vim.keycode "<MouseMove>"
  vim.on_key(function(_, typed)
    if typed ~= move then
      return
    end
    local m = vim.fn.getmousepos()
    local win = nil
    if m.winid ~= 0 and vim.api.nvim_win_get_config(m.winid).relative == "" then
      local info = vim.fn.getwininfo(m.winid)[1]
      if info and m.wincol <= info.textoff then
        win = m.winid
      end
    end
    vim.schedule(function()
      set_hovered(win)
    end)
  end, vim.api.nvim_create_namespace "fold_gutter")
  local group = vim.api.nvim_create_augroup("FoldGutter", { clear = true })
  vim.api.nvim_create_autocmd("BufWipeout", {
    group = group,
    callback = function(ev)
      heads[ev.buf] = nil
    end,
  })
  vim.api.nvim_create_autocmd("FocusLost", {
    group = group,
    callback = function()
      set_hovered(nil)
    end,
  })
end

return M
