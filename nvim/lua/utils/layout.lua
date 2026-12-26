-- VS Code's layout always keeps an editor area: closing the last code window
-- leaves the side bar and the bottom panel (utils/term.lua) at their size.
-- Here that window used to just go, so the terminal or the Explorer took the
-- whole screen, the next file opened into whatever was left (a file in the
-- terminal's window) and the next terminal split off beside the Explorer.
--
-- The right-hand panes (the agent from plugins/sidekick.lua, the outline when
-- docked right) take the whole height with the bottom panel beside them, like
-- the left side bar, unless M.set_right_full_height(false) (<leader>uL) lets
-- the panel run under them.
local M = {}

local api = vim.api
local Win = require "utils.win"
local splits = Win.tab_wins

-- dap-ui's left layout (configs/dap.lua): the debug side bar
local DAP_SIDE = { dapui_scopes = true, dapui_watches = true, dapui_stacks = true, dapui_breakpoints = true }

--- The agent pane (plugins/sidekick.lua). Told apart by what sidekick sets on
--- its window, never by loading the plugin.
function M.is_agent_win(win)
  return api.nvim_win_is_valid(win)
    and not Win.is_float(win)
    and (vim.w[win].sidekick_session_id ~= nil or Win.ft(win) == "sidekick_terminal")
end

--- A pane on the right: the agent, or the outline docked right
function M.is_right_side_win(win)
  if M.is_agent_win(win) then
    return true
  end
  return api.nvim_win_is_valid(win)
    and not Win.is_float(win)
    and Win.ft(win) == "Outline"
    and require("utils.outline_dock").dock() == "right"
end

local function is_left_side(win)
  local ft = Win.ft(win)
  return DAP_SIDE[ft] == true
    or require("utils.git_sidebar").is_sidebar_win(win)
    or (ft == "Outline" and require("utils.outline_dock").dock() == "left")
end

local function is_panel(win)
  return require("utils.git_sidebar").is_sidebar_win(win)
    or require("utils.term").is_panel_win(win)
    or M.is_right_side_win(win)
end

--- Whether the right-hand panes run the whole height, the bottom panel beside
--- them (the default). A string g: var, which shada keeps; booleans it drops.
function M.right_full_height()
  return vim.g.PANEL_ALIGN ~= "right"
end

function M.set_right_full_height(on)
  vim.g.PANEL_ALIGN = on and "center" or "right"
  M.dock()
end

function M.toggle_right_full_height()
  M.set_right_full_height(not M.right_full_height())
end

-- A window in the editor area: a file, an empty buffer, the dashboard or a
-- diff (a staged diff's sides are both scratch buffers)
local function is_editor(win)
  local buf = api.nvim_win_get_buf(win)
  local bo = vim.bo[buf]
  return bo.buflisted
    or bo.filetype == "nvdash"
    or (bo.buftype == "" and api.nvim_buf_get_name(buf) == "")
    or vim.wo[win].diff
end

-- The most recently used listed buffer, else a new empty one
local function recent_buf()
  local bufs = vim.fn.getbufinfo { buflisted = 1 }
  table.sort(bufs, function(a, b)
    return a.lastused > b.lastused
  end)
  return bufs[1] and bufs[1].bufnr or api.nvim_create_buf(true, false)
end

--- Opens an editor window where VS Code's editor area is: above the bottom
--- panel, else left of the right-hand panes, else right of the side bar.
--- Shows `buf` (default: the last used file) and returns the window.
---@param buf? integer
function M.new_editor(buf)
  buf = buf or recent_buf()
  local panel, sidebar, right
  for _, win in ipairs(splits()) do
    if require("utils.term").is_panel_win(win) then
      panel = panel or win
    elseif require("utils.git_sidebar").is_sidebar_win(win) then
      sidebar = sidebar or win
    elseif M.is_right_side_win(win) then
      if not right or api.nvim_win_get_position(win)[2] < api.nvim_win_get_position(right)[2] then
        right = win
      end
    end
  end

  -- A panel under the right-hand panes spans them: the editor goes left of those
  local under = panel
    and right
    and api.nvim_win_get_position(right)[1] + api.nvim_win_get_height(right)
      < api.nvim_win_get_position(panel)[1] + api.nvim_win_get_height(panel)

  local win
  if panel and not under then
    win = api.nvim_open_win(buf, true, { split = "above", win = panel })
    api.nvim_win_resize(panel, -1, require("utils.term").height())
  elseif right then
    local width = api.nvim_win_get_width(right)
    win = api.nvim_open_win(buf, true, { split = "left", win = right })
    api.nvim_win_resize(right, width, -1)
  else
    win = api.nvim_open_win(buf, true, { split = "right", win = -1 })
  end
  if sidebar then
    api.nvim_win_resize(sidebar, require("utils.git_sidebar").width(), -1)
  end
  return win
end

--- A buffer that entered `win`, a pane that only holds its own buffer (the
--- terminal, the agent), moves to a code window (a new editor if there is
--- none), and `restore(win)` gives the pane its own back.
---@param win integer
---@param buf integer
---@param restore fun(win: integer)
function M.redirect_foreign_buf(win, buf, restore)
  if not (api.nvim_win_is_valid(win) and api.nvim_buf_is_valid(buf) and api.nvim_win_get_buf(win) == buf) then
    return
  end
  local cursor = api.nvim_win_get_cursor(win)
  local target = Win.pick_code_win { exclude = win, allow_nvdash = true } or M.new_editor(buf)
  api.nvim_win_set_buf(target, buf)
  pcall(api.nvim_win_set_cursor, target, cursor)
  vim.w[win].empty_state = nil -- (utils/empty_state.lua would hand the pane's options back as the editor's)
  restore(win)
  api.nvim_set_current_win(target)
end

-- Gives the bottom panel its height (utils/term.lua's M.height) without
-- changing the split right above it, e.g. dap-ui's REPL/Console strip: the
-- lines go to or come from the editor above that instead.
local function fit_panel(panel)
  local function leaf(node)
    return node[1] == "leaf" and node[2] or leaf(node[2][1])
  end
  local function find(node)
    if node[1] == "col" then
      for i, child in ipairs(node[2]) do
        if child[1] == "leaf" and child[2] == panel then
          return node[2][i - 1], node[2][i - 2]
        end
      end
    end
    if node[1] ~= "leaf" then
      for _, child in ipairs(node[2]) do
        local above, editor = find(child)
        if above then
          return above, editor
        end
      end
    end
  end

  local above, editor = find(vim.fn.winlayout())
  local keep = above and editor and api.nvim_win_get_height(leaf(above))
  api.nvim_win_resize(panel, -1, require("utils.term").height())
  if keep then
    local win = leaf(editor)
    api.nvim_win_resize(win, -1, api.nvim_win_get_height(win) + api.nvim_win_get_height(leaf(above)) - keep)
  end
end

-- dap-ui's open layouts (its side bar first is "vertical", the strip "horizontal")
local function dap_layouts()
  -- (only once dap-ui is loaded: asking for its module would load it)
  if not package.loaded["dapui"] then
    return {}
  end
  local ok, windows = pcall(require, "dapui.windows")
  return ok and windows.layouts or {}
end

-- Whether the panel is where VS Code keeps it: the bottom of the editor
-- column, right of a full-height side bar and (right_full_height) left of
-- the full-height right-hand panes
local function docked(panel, left_side, right_side)
  local row, col = unpack(api.nvim_win_get_position(panel))
  local height, width = api.nvim_win_get_height(panel), api.nvim_win_get_width(panel)
  local left = left_side[1] and api.nvim_win_get_width(left_side[1]) + 1 or 0
  local beside = M.right_full_height() and #right_side > 0
  local fits
  if beside then
    for _, win in ipairs(right_side) do
      if api.nvim_win_get_position(win)[1] + api.nvim_win_get_height(win) < row + height then
        return false
      end
    end
    fits = api.nvim_win_get_position(right_side[1])[2] - 1 - left
  else
    fits = vim.o.columns - left
  end
  if col ~= left or width ~= fits then
    return false
  end
  for _, win in ipairs(splits()) do
    local other = win ~= panel and not is_left_side(win) and not (beside and M.is_right_side_win(win))
    if other and api.nvim_win_get_position(win)[1] > row then
      return false
    end
  end
  return true
end

--- Puts the bottom panel back under the editor column when a split landed
--- below it (dap-ui's REPL/Console strip) or it went under a side bar Neovim
--- doesn't keep full height itself (dap-ui's; edgy.nvim docks the Explorer),
--- and, unless the right-hand panes were let go (right_full_height), beside
--- them rather than under.
function M.dock()
  local term = require "utils.term"
  local panel
  local side, right = {}, {}
  for _, win in ipairs(splits()) do
    if term.is_panel_win(win) then
      panel = panel or win
    elseif is_left_side(win) then
      side[#side + 1] = win
    elseif M.is_right_side_win(win) then
      right[#right + 1] = win
    end
  end
  if not panel or docked(panel, side, right) then
    return
  end
  table.sort(side, function(a, b)
    return api.nvim_win_get_position(a)[1] < api.nvim_win_get_position(b)[1]
  end)
  table.sort(right, function(a, b)
    return api.nvim_win_get_position(a)[2] < api.nvim_win_get_position(b)[2]
  end)
  local cur = api.nvim_get_current_win()
  local width = side[1] and api.nvim_win_get_width(side[1])
  local widths = {}
  for _, win in ipairs(right) do
    widths[win] = api.nvim_win_get_width(win)
  end

  -- Panel across the bottom, then the side bar back to full height left of it
  api.nvim_win_call(panel, function()
    vim.cmd "wincmd J"
  end)
  for i, win in ipairs(side) do
    if i == 1 then
      api.nvim_win_call(win, function()
        -- (at its width: a bare H takes half the screen, and shrinking it back
        -- gives the columns to the rightmost split, the agent)
        vim.cmd(width .. "wincmd H")
      end)
    else
      api.nvim_win_set_config(win, { split = "below", win = side[i - 1] })
    end
  end
  if width then
    api.nvim_win_resize(side[1], width, -1)
  end

  -- The right-hand panes the same way, at the far right: the panel ends up
  -- between the two (left to right, so they keep their order)
  if M.right_full_height() then
    for _, win in ipairs(right) do
      api.nvim_win_call(win, function()
        vim.cmd(widths[win] .. "wincmd L")
      end)
    end
  end
  for _, win in ipairs(right) do
    api.nvim_win_resize(win, widths[win], -1)
    vim.w[win].fixed_width = widths[win] -- (the WinResized handler below)
  end

  -- dap-ui keeps its windows' sizes (as of its last open/close) and puts them
  -- back itself; the panel then gets its own height back
  for _, layout in ipairs(dap_layouts()) do
    layout:resize()
  end
  fit_panel(panel)
  if api.nvim_win_is_valid(cur) then
    api.nvim_set_current_win(cur)
  end
end

-- In a tab with the side bar or the bottom panel but no editor left, open one.
-- Other tabs (Diffview, Neogit's views, ...) are left alone.
local function ensure_editor()
  if vim.v.exiting ~= vim.NIL or vim.fn.getcmdwintype() ~= "" then
    return
  end
  local has_panel, stray = false, nil
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if api.nvim_win_get_config(win).relative == "" then
      if is_panel(win) then
        has_panel = true
      elseif is_editor(win) then
        return
      elseif require("utils.term").owns(api.nvim_win_get_buf(win)) then
        -- a pane terminal outside the pane, e.g. what edgy.nvim reopened
        -- as the main window after :only from the Explorer
        stray = stray or win
      end
    end
  end
  if stray then
    api.nvim_win_set_buf(stray, recent_buf())
  elseif has_panel then
    M.new_editor()
  end
end

function M.setup()
  local group = api.nvim_create_augroup("EditorArea", { clear = true })

  -- The Explorer / Source Control opening, closing or resized gave dap-ui's
  -- side bar and the 'winfixwidth' splits (the agent) columns or took them
  -- (Neovim's choice, 'winfixwidth' or not), so each toggle left them a
  -- different size. Put their sizes back instead, so the editor gives or takes
  -- them; other resizes (drags) are their new sizes.
  local sidebars = ""
  api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = function()
      local wins, now = splits(), ""
      for _, win in ipairs(wins) do
        if require("utils.git_sidebar").is_sidebar_win(win) then
          now = ("%s %d:%d"):format(now, win, api.nvim_win_get_width(win))
        end
      end
      local changed = now ~= sidebars
      sidebars = now
      for _, layout in ipairs(dap_layouts()) do
        if changed then
          layout:resize()
        else
          layout:update_sizes()
        end
      end
      for _, win in ipairs(wins) do
        if vim.wo[win].winfixwidth and not is_left_side(win) then
          local width = changed and vim.w[win].fixed_width
          if width then
            api.nvim_win_resize(win, width, -1)
          else
            vim.w[win].fixed_width = api.nvim_win_get_width(win)
          end
        end
      end
    end,
  })

  -- Only the agent's own buffer lives in its pane. Whatever else enters it
  -- (Telescope or :e from the agent, a plugin's "open in current window")
  -- moves to a code window and the agent gets its terminal back.
  api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    callback = function(args)
      local win = api.nvim_get_current_win()
      local id = vim.w[win].sidekick_session_id
      if not id or vim.bo[args.buf].filetype == "sidekick_terminal" then
        return
      end
      vim.schedule(function()
        -- (only once sidekick is loaded: nothing here asks for the plugin)
        if not api.nvim_win_is_valid(win) or not api.nvim_buf_is_valid(args.buf) then
          return
        end
        if vim.bo[args.buf].filetype == "sidekick_terminal" then
          return
        end
        local sessions = package.loaded["sidekick.cli.terminal"]
        local term = sessions and sessions.get(id)
        if
          not (
            term
            and term.win == win
            and term:buf_valid()
            and args.buf ~= term.buf
            and not (term.scrollback and args.buf == term.scrollback.buf)
          )
        then
          return
        end
        M.redirect_foreign_buf(win, args.buf, function(w)
          api.nvim_win_set_buf(w, term.buf)
          term:wo()
        end)
      end)
    end,
  })

  -- A right-hand pane opening while the bottom panel is up: the panel moves
  -- beside it (or under it) at once rather than at the next panel change
  local docking = false
  api.nvim_create_autocmd({ "BufWinEnter", "FileType" }, {
    group = group,
    callback = function()
      if docking or not M.is_right_side_win(api.nvim_get_current_win()) then
        return
      end
      docking = true
      vim.schedule(function()
        docking = false
        M.dock()
      end)
    end,
  })

  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(args)
      -- Floats (completion menus, hovers, ...) close all the time and never
      -- hold the editor area
      local win = tonumber(args.match)
      if win and api.nvim_win_is_valid(win) and api.nvim_win_get_config(win).relative ~= "" then
        return
      end
      -- the closing window still counts until the close is done
      vim.schedule(ensure_editor)
    end,
  })
end

return M
