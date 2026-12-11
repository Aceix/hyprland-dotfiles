-- Questions every window-managing module asks: is this a float, which windows
-- are really on screen, where is the code. One answer for all of them.
local M = {}

local api = vim.api

--- False for a window that is gone, too
function M.is_float(win)
  local ok, config = pcall(api.nvim_win_get_config, win)
  return ok and config.relative ~= ""
end

--- The tab page's windows that take part in the layout (no floats)
function M.tab_wins(tab)
  return vim.tbl_filter(function(win)
    return api.nvim_win_get_config(win).relative == ""
  end, api.nvim_tabpage_list_wins(tab or 0))
end

--- Filetype of the buffer shown in `win`
function M.ft(win)
  return vim.bo[api.nvim_win_get_buf(win)].filetype
end

--- The current tab page's layout windows showing filetype `ft` (a string, or
--- a predicate on the filetype)
function M.find_by_ft(ft)
  local match = type(ft) == "function" and ft or function(name)
    return name == ft
  end
  return vim.tbl_filter(function(win)
    return match(M.ft(win))
  end, M.tab_wins())
end

--- Closes `win` if it is still there and may be closed; true when it went
function M.close(win, force)
  return win ~= nil and api.nvim_win_is_valid(win) and pcall(api.nvim_win_close, win, force or false)
end

--- Moves the cursor to `win` if it still exists; true when it did
function M.focus(win)
  if win and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
    return true
  end
  return false
end

return M
