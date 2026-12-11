-- Wallpaper colours from matugen, as an NvChad theme. matugen renders
-- extras/matugen/nvim-base46.lua to lua/themes/matugen.lua; while that file
-- exists it is the theme (chadrc.lua). After each run matugen sends SIGUSR1
-- and every open Neovim repaints. Nothing here runs matugen itself.
local M = {}

M.file = vim.fn.stdpath "config" .. "/lua/themes/matugen.lua"

function M.present()
  return vim.uv.fs_stat(M.file) ~= nil
end

--- True when matugen ran while no Neovim was open to hear about it: the theme
--- file is newer than the compiled highlights (init.lua then rebuilds them).
function M.stale()
  local theme = vim.uv.fs_stat(M.file)
  local cache = vim.uv.fs_stat(vim.g.base46_cache .. "defaults")
  return theme ~= nil and cache ~= nil and theme.mtime.sec > cache.mtime.sec
end

function M.reload()
  if not M.present() then
    return
  end
  package.loaded["themes.matugen"] = nil
  require("nvconfig").base46.theme = "matugen"
  local ok, err = pcall(function()
    require("base46").load_all_highlights()
  end)
  if not ok then
    vim.notify("Couldn't apply the matugen theme: " .. tostring(err), vim.log.levels.WARN)
  end
end

local signal

function M.setup()
  if signal then
    return
  end
  signal = vim.uv.new_signal()
  if signal then
    signal:start("sigusr1", vim.schedule_wrap(M.reload))
  end
end

return M
