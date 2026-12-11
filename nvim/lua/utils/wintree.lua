-- Walking vim.fn.winlayout(): { "leaf", winid } | { "row"|"col", { node, ... } }
local M = {}

--- Every window id under `node`, in layout order
function M.leaves(node, out)
  out = out or {}
  if node[1] == "leaf" then
    out[#out + 1] = node[2]
  else
    for _, child in ipairs(node[2]) do
      M.leaves(child, out)
    end
  end
  return out
end

--- Screen cells `node` spans along `axis` (1 = rows, 2 = columns)
function M.extent(node, axis)
  local lo, hi = math.huge, 0
  for _, win in ipairs(M.leaves(node)) do
    local pos = vim.api.nvim_win_get_position(win)[axis]
    local size = axis == 2 and vim.api.nvim_win_get_width(win) or vim.api.nvim_win_get_height(win)
    lo, hi = math.min(lo, pos), math.max(hi, pos + size)
  end
  return hi - lo
end

return M
