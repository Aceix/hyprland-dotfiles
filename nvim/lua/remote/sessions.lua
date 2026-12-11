-- remote-nvim's sessions and saved workspaces, for everything that walks
-- them (the launcher, Dev Container targets, :RemoteRefresh, quitting).
local M = {}

-- nil on the remote side, where the plugin is off
local function rn()
  local ok, plugin = pcall(require, "remote-nvim")
  return ok and plugin or nil
end

-- id -> session, for every session started in this Neovim, running or not.
-- The plugin's own table: removing an entry forgets that session.
function M.live()
  local plugin = rn()
  return plugin and plugin.session_provider:get_all_sessions() or {}
end

-- id -> saved workspace config; kind: "ssh" | "devpod" | nil for both
function M.saved(kind)
  local plugin = rn()
  return plugin and plugin.session_provider:get_config_provider():get_workspace_config(nil, kind) or {}
end

return M
