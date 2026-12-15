-- The Neovim version this config is written for (settings.lua min_nvim). An
-- older Neovim gets one sticky warning at startup, rather than finding out
-- from whichever feature breaks first. Remote hosts are offered this
-- machine's version on connect (remote/version.lua).
local M = {}

M.min = require("settings").min_nvim

--- This Neovim's version without its "-dev" part, so a 0.13 nightly counts
--- as 0.13.0
---@param v vim.Version?
function M.plain(v)
  v = v or vim.version()
  return vim.version.parse(("%d.%d.%d"):format(v.major, v.minor, v.patch))
end

function M.ok()
  return not vim.version.lt(M.plain(), M.min)
end

-- Call before lazy.nvim's setup: the warning has to be queued even when an
-- error from an unsupported feature stops init.lua further down. It shows
-- once a UI attaches (UIEnter also fires when you attach to a remote server).
function M.warn_if_old()
  if M.ok() then
    return
  end
  vim.api.nvim_create_autocmd("UIEnter", {
    once = true,
    callback = vim.schedule_wrap(function()
      vim.notify(
        ("Neovim %s is older than %s, the version this config is written for: some features will fail.\n"):format(
          tostring(M.plain()),
          M.min
        ) .. "Upgrade Neovim. On a remote, reconnect and accept the upgrade.",
        vim.log.levels.WARN,
        { important = true, title = "Neovim version" }
      )
    end),
  })
end

return M
