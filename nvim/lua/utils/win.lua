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

--- A "code window": a real, listed file buffer in a window that isn't a float.
--- Excludes the terminal pane, the agent and every plugin panel (none are
--- 'buflisted'). "nowrite" is image.nvim's buftype for the images it shows.
---@param opts? { allow_nvdash?: boolean }
function M.is_code_win(win, opts)
  if not win or not api.nvim_win_is_valid(win) or M.is_float(win) then
    return false
  end
  local buf = api.nvim_win_get_buf(win)
  local bo = vim.bo[buf]
  if (bo.buftype == "" or bo.buftype == "nowrite") and bo.buflisted then
    return true
  end
  return (opts and opts.allow_nvdash and bo.filetype == "nvdash") or false
end

--- Where the cursor should land: the previous window if it is a code window,
--- else the first one in the tab; nil when there is none.
---@param opts? { exclude?: integer, allow_nvdash?: boolean }
function M.pick_code_win(opts)
  local exclude = opts and opts.exclude
  local prev = vim.fn.win_getid(vim.fn.winnr "#")
  if prev ~= 0 and prev ~= exclude and M.is_code_win(prev, opts) then
    return prev
  end
  for _, win in ipairs(M.tab_wins()) do
    if win ~= exclude and M.is_code_win(win, opts) then
      return win
    end
  end
end

--- Moves the cursor to a code window unless it is in one; with `opts.create`
--- an editor window is opened when there is none. Returns the window.
---@param opts? { exclude?: integer, allow_nvdash?: boolean, create?: boolean }
function M.focus_code_win(opts)
  local cur = api.nvim_get_current_win()
  if M.is_code_win(cur, opts) then
    return cur
  end
  local target = M.pick_code_win(opts)
  if target then
    api.nvim_set_current_win(target)
    return target
  end
  if opts and opts.create then
    return require("utils.layout").new_editor()
  end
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
