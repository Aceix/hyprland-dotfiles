-- Important notifications: a box in the middle of the screen, bordered in
-- the level's colour, that stays until you dismiss it. <Esc> in Normal mode
-- closes the newest (mappings.lua), and clicking one closes it. It never
-- takes the cursor, so typing carries on.
--
-- Opt in per call; everything else stays in fidget's corner:
--   vim.notify(msg, vim.log.levels.WARN, { important = true, title = "Build" })
-- (the routing is in plugins/fidget.lua). Alerts are logged in fidget's
-- history too, so <leader>un lists them.
local M = {}

local api = vim.api
local L = vim.log.levels
local style = {
  [L.ERROR] = { "DiagnosticError", " " },
  [L.WARN] = { "DiagnosticWarn", " " },
  [L.INFO] = { "DiagnosticInfo", " " },
}
local stack = {} -- open alert windows, oldest first

-- Centre the stack, newest on top, one blank row between boxes
local function layout()
  stack = vim.tbl_filter(api.nvim_win_is_valid, stack)
  local total = 0
  for _, win in ipairs(stack) do
    total = total + api.nvim_win_get_height(win) + 3
  end
  local row = math.max(math.floor((vim.o.lines - total) / 2), 0)
  for i = #stack, 1, -1 do
    local win = stack[i]
    local width, height = api.nvim_win_get_width(win), api.nvim_win_get_height(win)
    api.nvim_win_set_config(win, {
      relative = "editor",
      row = row,
      col = math.floor((vim.o.columns - width - 2) / 2),
    })
    row = row + height + 3
  end
end

local function close(win)
  pcall(api.nvim_win_close, win, true)
  layout()
end

api.nvim_create_autocmd("VimResized", {
  group = api.nvim_create_augroup("Alert", { clear = true }),
  callback = layout,
})

function M.show(msg, level, opts)
  opts = opts or {}
  local hl, icon = unpack(style[level] or { "DiagnosticHint", "󰌶 " })
  local lines = vim.tbl_map(function(line)
    return " " .. line
  end, vim.split(vim.trim(tostring(msg)), "\n"))

  local width = 30
  for _, line in ipairs(lines) do
    width = math.max(width, api.nvim_strwidth(line) + 1)
  end
  width = math.min(width, math.floor(vim.o.columns * 0.6))
  local height = 0
  for _, line in ipairs(lines) do
    height = height + math.max(math.ceil(api.nvim_strwidth(line) / width), 1)
  end

  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"
  local win = api.nvim_open_win(buf, false, {
    relative = "editor",
    row = 0,
    col = 0,
    width = width,
    height = math.min(height, math.max(vim.o.lines - 6, 1)),
    style = "minimal",
    border = "rounded",
    zindex = 300,
    title = { { " " .. icon .. (opts.title or "Notice") .. " ", hl } },
    title_pos = "center",
    footer = { { " esc to dismiss ", "Comment" } },
    footer_pos = "center",
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].winhighlight = "FloatBorder:" .. hl

  -- A click focuses it: close it instead
  api.nvim_create_autocmd("WinEnter", {
    buf = buf,
    once = true,
    callback = function()
      vim.schedule(function()
        close(win)
      end)
    end,
  })

  stack[#stack + 1] = win
  layout()

  -- Log it in fidget's history without a corner popup as well
  pcall(function()
    require("fidget").notify(msg, level, vim.tbl_extend("force", opts, { ttl = 0.001 }))
  end)
  return win
end

--- Close the newest alert; false when none is open.
function M.dismiss()
  layout()
  local win = stack[#stack]
  if not win then
    return false
  end
  close(win)
  return true
end

return M
