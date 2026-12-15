-- Keeps a remote host's Neovim in step with this one. remote-nvim asks which
-- version to install only on a host's first connect and keeps that answer
-- for good, so a host fell further behind with every local upgrade. Each
-- fresh connect now compares the two; when the host's is older, it asks
-- whether to install this machine's version there. That version is
-- installed next to the old one, which stays until :RemoteCleanup. Saying
-- no (or <Esc>) connects with the old version for this time only; the next
-- connect asks again. A host that uses its own system Neovim is left alone,
-- and gets the startup warning instead (utils/nvim_version.lua).
local M = {}

local nv = require "utils.nvim_version"

-- The release to install: this version's tag, or "nightly" on a nightly
local function wanted()
  local v = vim.version()
  return v.prerelease and "nightly" or ("v%d.%d.%d"):format(v.major, v.minor, v.patch)
end

---@param tag string
local function published(tag)
  local ok, versions = pcall(require("remote-nvim.providers.utils").get_valid_neovim_versions)
  return ok and vim.iter(versions):any(function(v)
    return v.tag == tag
  end)
end

--- Runs in remote-nvim's launch coroutine, once the host's saved settings
--- are in `p` (the _setup_workspace_variables patch in remote/sync.lua), so
--- it can wait for an answer and the install step that follows uses the
--- version chosen here.
function M.check(p)
  local cfg = p._host_config
  local have = cfg.neovim_version
  -- "system" installs aren't ours to replace; "stable"/"nightly" can't be compared
  if cfg.neovim_install_method == "system" or type(have) ~= "string" or not have:match "^v%d" then
    return
  end
  local ok, theirs = pcall(vim.version.parse, have)
  if not ok or not theirs or not vim.version.lt(theirs, nv.plain()) then
    return
  end

  local want = wanted()
  local warn = require "utils.notify" "Remote"
  if not published(want) then
    warn(
      ("%s has Neovim %s, older than this one, but %s isn't a published release to install."):format(p.host, have, want),
      vim.log.levels.WARN
    )
    return
  end

  local yes = ("Install Neovim %s there (about a minute, once)"):format(want)
  local choice = require("remote-nvim.providers.utils").get_selection({ yes, ("Keep %s this time"):format(have) }, {
    prompt = ("%s has Neovim %s; this machine has %s"):format(p.host, have, want),
  })
  if choice ~= yes then
    return
  end

  -- Every saved entry on this remote install (the host and its folders,
  -- remote/folders.lua) shares one Neovim
  local store = p._config_provider
  for id, entry in pairs(store:get_workspace_config()) do
    if id == p.unique_host_id or (entry.workspace_id and entry.workspace_id == cfg.workspace_id) then
      store:update_workspace_config(id, { neovim_version = want })
    end
  end
  cfg.neovim_version = want
  p._remote_neovim_version = want
end

return M
