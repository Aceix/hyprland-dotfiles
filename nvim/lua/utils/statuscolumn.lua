-- VS Code's gutter, drawn through 'statuscolumn' as fixed lanes, so no icon
-- hides another and the text never shifts when one appears:
--
--   [glyph][number] [bar][fold] text
--
--   glyph  breakpoints, test buttons and every other sign; a debugger sign
--          wins over the rest, then the highest priority
--   bar    git changes (gitsigns) and coverage, one cell; coverage wins while
--          it is shown, since it is switched on on purpose
--   fold   chevrons (utils/fold_gutter.lua)
--
-- Diagnostics stay out of the gutter (`signs = false` in configs/lspconfig.lua);
-- they show inline. A window with 'signcolumn' "no" gets no glyph/bar lanes.
local M = {}

local GLYPH, BAR = 2, 1 -- lane widths in cells

local fold = require "utils.fold_gutter"

-- Bar-lane signs by highlight group; coverage ranks above git
local bar_rank = { { "^Coverage", 2 }, { "^GitSigns", 1 } }

local function bar_rank_of(hl)
  for _, r in ipairs(bar_rank) do
    if hl:find(r[1]) then
      return r[2]
    end
  end
end

local function has_signs(win)
  return vim.wo[win].signcolumn ~= "no"
end

-- Signs are read once per stretch of lines per redraw, not once per line:
-- buf -> row -> { glyph = { text, hl }?, bar = { text, hl }? }. Emptied when a
-- redraw starts (the decoration provider in setup), so it is never stale.
local cache = {}
local NONE = {}

local function read_signs(buf, first, last, rows)
  for row = first, last do
    rows[row] = NONE
  end
  local marks = vim.api.nvim_buf_get_extmarks(buf, -1, { first, 0 }, { last, -1 }, { details = true, type = "sign" })
  for _, m in ipairs(marks) do
    local d = m[4]
    local hl = d.sign_hl_group or ""
    local text = d.sign_text
    if text then
      local e = rows[m[2]]
      if e == NONE or e == nil then
        e = { glyph_rank = -1, bar_rank = -1 }
        rows[m[2]] = e
      end
      local rank = bar_rank_of(hl)
      if rank then
        if rank > e.bar_rank then
          e.bar, e.bar_rank = { text, hl }, rank
        end
      else
        -- dap's signs are legacy ones named Dap*; rank them above the rest
        local r = (d.priority or 0) + ((d.sign_name or ""):find "^Dap" and 1e6 or 0)
        if r > e.glyph_rank then
          e.glyph, e.glyph_rank = { text, hl }, r
        end
      end
    end
  end
end

-- Highest ranked sign on `row` for each lane: `{ text, hl }` or nil
local function line_signs(win, buf, row)
  local rows = cache[buf]
  if not rows then
    rows = {}
    cache[buf] = rows
  end
  if rows[row] == nil then
    -- lines are drawn top to bottom: read a window's worth from here on
    read_signs(buf, row, row + vim.api.nvim_win_get_height(win), rows)
  end
  local e = rows[row]
  return e.glyph, e.bar
end

-- `text` padded/cut to `width` cells, in `hl` (formatted once per sign look)
local cells = {}
local function cell(sign, width)
  if not sign then
    return string.rep(" ", width)
  end
  local key = sign[1] .. "\0" .. sign[2] .. width
  local out = cells[key]
  if not out then
    local text = vim.fn.strcharpart(vim.trim(sign[1]), 0, width)
    text = text .. string.rep(" ", width - vim.fn.strdisplaywidth(text))
    out = "%#" .. sign[2] .. "#" .. text:gsub("%%", "%%%%") .. "%*"
    cells[key] = out
  end
  return out
end

--- The whole column for v:lnum of the window being drawn.
function M.render()
  local win = vim.api.nvim_get_current_win()
  local fold_item = "%@v:lua.require'utils.fold_gutter'.click@" .. fold.render() .. "%T"
  if not has_signs(win) then
    return "%l " .. fold_item
  end
  local glyph, bar
  if vim.v.virtnum >= 0 then
    glyph, bar = line_signs(win, vim.api.nvim_win_get_buf(win), vim.v.lnum - 1)
    if vim.v.virtnum > 0 then
      glyph = nil -- wrapped line: the bar carries on, the icon doesn't
    end
  end
  return cell(glyph, GLYPH) .. "%l " .. cell(bar, BAR) .. fold_item
end

--- Which lane a click at `wincol` (getmousepos().wincol) in `win` landed in:
--- "glyph", "number", "bar", "fold", or nil for the text area.
function M.lane_at(win, wincol)
  local info = vim.fn.getwininfo(win)[1]
  if not info or wincol > info.textoff then
    return
  end
  local fold_w = fold.width(win)
  if wincol > info.textoff - fold_w then
    return "fold"
  end
  if has_signs(win) then
    if wincol <= GLYPH then
      return "glyph"
    end
    if wincol > info.textoff - fold_w - BAR then
      return "bar"
    end
  end
  return "number"
end

function M.setup()
  vim.api.nvim_set_decoration_provider(vim.api.nvim_create_namespace "statuscolumn_cache", {
    on_start = function()
      if next(cache) then
        cache = {}
      end
    end,
  })
  vim.o.statuscolumn = "%{%v:lua.require'utils.statuscolumn'.render()%}"
  fold.setup()
end

return M
