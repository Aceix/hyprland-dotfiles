-- Project-local config. 'exrc' is disabled in options.lua so this module
-- handles both startup and mid-session directory changes, gating every
-- `.nvim.lua` behind Workspace Trust (utils/trust.lua) and vim.secure.read().
local M = {}

local seen = {}

--- Check and load `<dir>/.nvim.lua` if the directory is trusted and the file
--- passes `vim.secure.read()`. Safe to call again after trust is granted.
---@param dir? string
function M.check(dir)
  local cwd = dir or vim.fn.getcwd()
  local path = cwd .. "/.nvim.lua"
  if seen[cwd] or not vim.uv.fs_stat(path) then
    return
  end
  if not require("utils.trust").is_trusted(cwd) then
    return
  end
  seen[cwd] = true
  local code = vim.secure.read(path)
  if type(code) ~= "string" then
    return
  end
  local chunk, err = load(code, "@" .. path)
  local ok, run_err = pcall(chunk or error, err)
  if not ok then
    vim.notify(("%s: %s"):format(path, run_err), vim.log.levels.ERROR)
  end
end

function M.setup()
  M.check(vim.fn.getcwd())
  vim.api.nvim_create_autocmd("DirChanged", {
    group = vim.api.nvim_create_augroup("ProjectExrc", { clear = true }),
    pattern = "global",
    callback = function()
      M.check(vim.fn.getcwd())
    end,
  })
end

return M
