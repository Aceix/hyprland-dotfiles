-- Keeping a host's copy of this config current: the mirror on every fresh
-- connect, the plugin hooks folder sessions need, and :RemoteRefresh.
local M = {}

local folders = require "remote.folders"
local sessions = require "remote.sessions"
local get, save_folder, server_for, attach = folders.get, folders.save_folder, folders.server_for, folders.attach

-- Makes the host's remote config an exact copy of this one, so files deleted
-- or renamed here go there too (the plugin's own copy only adds and
-- overwrites). The copy goes to a staging dir that's then swapped in, so a
-- server already running from that config (another folder on the host) never
-- sees it half there, and a failed copy leaves the old one in place.
local function mirror_config(p)
  local dir = p._remote_neovim_config_path
  -- Never rm -rf anything but this workspace's config dir
  assert(
    not dir:find("[%c]") and dir:find("/workspaces/" .. p._remote_workspace_id .. "/.config/", 1, true),
    "Unexpected config path " .. dir
  )
  local new, old = dir .. ".new", dir .. ".old"
  local qdir, qnew, qold = vim.fn.shellescape(dir), vim.fn.shellescape(new), vim.fn.shellescape(old)
  p:run_command(("rm -rf %s %s && mkdir -p %s"):format(qnew, qold, qnew), "Preparing a clean copy of the config")
  p:upload(
    p._local_path_to_remote_neovim_config,
    new,
    "Copying your Neovim configuration onto remote",
    require("remote-nvim").config.remote.copy_dirs.config.compression
  )
  p:run_command(
    ("if [ -e %s ]; then mv %s %s; fi && mv %s %s && rm -rf %s"):format(qdir, qdir, qold, qnew, qdir, qold),
    "Replacing the old config"
  )
end

-- Hooks that make folder sessions work (remote/folders.lua) and keep the remote
-- config current.
function M.track_sessions()
  local Provider = require "remote-nvim.providers.provider"
  -- Mirror the config on every fresh connect, in place of the plugin's copy.
  -- The plugin remembers a per-host "No (never)", which left hosts running a
  -- stale copy indefinitely. RemoteRefresh restarts skip it, having just
  -- mirrored it.
  function Provider:_get_neovim_config_upload_preference()
    if self._rnvim_skip_copy then
      self._rnvim_skip_copy = nil
      return false
    end
    if self._host_config.config_copy ~= true then
      self._host_config.config_copy = true
      self._config_provider:update_workspace_config(self.unique_host_id, { config_copy = true })
    end
    mirror_config(self)
    return false
  end

  -- Folder entries pick up the host's current workspace (it changes after a
  -- RemoteCleanup + reconnect) and launch their server in their folder.
  local setup_vars = Provider._setup_workspace_variables
  function Provider:_setup_workspace_variables(...)
    local cfg = get(self.unique_host_id)
    if cfg.parent and not vim.tbl_isempty(get(cfg.parent)) then
      save_folder(cfg.parent, cfg.folder)
    end
    setup_vars(self, ...)
    -- On a fresh connect, offer this machine's Neovim when the host's is older
    if self._rnvim_check_version then
      self._rnvim_check_version = nil
      require("remote.version").check(self)
    end
    -- Treesitter parsers copied from here (data/site, configs/remote-nvim.lua)
    -- only load on the same OS and CPU; other remotes build their own
    local ts = require "utils.ts_parsers"
    local copy = self._local_path_copy_dirs
    if copy and copy.data and ts.platform() ~= ts.platform(self._host_config.os, self._host_config.arch) then
      copy.data = vim.tbl_filter(function(path)
        return vim.fs.basename(path) ~= "site"
      end, copy.data)
    end
    if cfg.folder then
      self._remote_working_dir = cfg.folder
    end
  end

  local launch = Provider._launch_neovim
  function Provider:_launch_neovim(...)
    local running = self:is_remote_server_running()
    -- A folder entry the host's own server already has open: add a window
    -- to that server rather than starting a second one in the same folder
    local other = not running and get(self.unique_host_id).folder and server_for(self.unique_host_id)
    if other and other ~= self then
      return attach(other)
    end
    self._rnvim_reconnect = running
    -- (only a server that isn't running yet can still change version)
    self._rnvim_check_version = not running
    if not vim.tbl_isempty(get(self.unique_host_id)) then -- a new host is saved later, by the plugin
      self._config_provider:update_workspace_config(self.unique_host_id, { last_used = os.time() })
    end
    return launch(self, ...)
  end

  local launch_client = Provider._launch_local_neovim_client
  function Provider:_launch_local_neovim_client(...)
    folders.current = self
    return launch_client(self, ...)
  end

  -- RemoteCleanup on a folder entry only forgets it: the remote workspace is
  -- the host's and shared. Cleaning up the host removes that workspace, so
  -- its folder entries go too.
  local cleanup = Provider._cleanup_remote_host
  function Provider:_cleanup_remote_host(...)
    local cfg = get(self.unique_host_id)
    if cfg.parent then
      self:stop_neovim()
      self._config_provider:remove_workspace_config(self.unique_host_id)
      self:hide_progress_view_window()
      vim.notify(("Forgot %s. Its remote install is shared with %s and was kept."):format(cfg.folder, cfg.parent))
      return
    end
    cleanup(self, ...)
    for id, entry in pairs(get()) do
      if entry.parent == self.unique_host_id then
        self._config_provider:remove_workspace_config(id)
      end
    end
  end
end

-- Stops a running session and starts it again once its server has exited,
-- back in the same folder
local function restart(session)
  local folder = session._rnvim_folder
  session:stop_neovim()
  local timer, ticks = vim.uv.new_timer(), 0
  timer:start(
    200,
    200,
    vim.schedule_wrap(function()
      ticks = ticks + 1
      -- the server job's exit callback clears the process id (Provider:_reset)
      if session._remote_server_process_id ~= nil and ticks < 50 then
        return
      end
      timer:stop()
      timer:close()
      session._rnvim_skip_copy = true
      session._rnvim_restart = folder or false
      session:launch_neovim()
    end)
  )
end

local function offer_restart(host_id)
  local running = {}
  for id, session in pairs(sessions.live()) do
    local cfg = get(id)
    if (id == host_id or cfg.parent == host_id) and session:is_remote_server_running() then
      running[#running + 1] = session
    end
  end
  if #running == 0 then
    return vim.notify(("Config refreshed on %s. The next connect uses it."):format(host_id))
  end

  vim.ui.select({ "Restart now", "Later" }, {
    prompt = ("Config refreshed. Restart the %d running session(s) on %s?"):format(#running, host_id),
  }, function(choice)
    if choice == "Restart now" then
      for _, session in ipairs(running) do
        restart(session)
      end
    end
  end)
end

-- Saved SSH hosts, without their folder entries
function M.hosts()
  local ids = {}
  for id, cfg in pairs(sessions.saved "ssh") do
    if not cfg.parent then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  return ids
end

-- :RemoteRefresh. Mirrors this config to the host without connecting, syncs
-- plugins to lazy-lock.json, then offers to restart running sessions.
-- Runs on its own provider so it never touches a running session's jobs.
function M.refresh(host_id)
  local cfg = get(host_id)
  if cfg.parent then
    host_id, cfg = cfg.parent, get(cfg.parent)
  end
  if cfg.provider ~= "ssh" or not cfg.workspace_id or not cfg.remote_neovim_home then
    return vim.notify(("%s isn't a saved SSH host that's been connected to"):format(host_id), vim.log.levels.ERROR)
  end

  local remote_nvim = require "remote-nvim"
  local p = require "remote-nvim.providers.ssh.ssh_provider" {
    host = cfg.host,
    provider_type = "ssh",
    unique_host_id = host_id,
    conn_opts = { cfg.connection_options },
    progress_view = require "remote-nvim.ui.progressview"(),
  }

  p:_run_code_in_coroutine(function()
    p:start_progress_view_run "Refresh config"
    p:show_progress_view_window()
    p:_setup_workspace_variables()

    mirror_config(p)

    -- Same environment the server runs in (see _launch_remote_neovim_server)
    local sync = table.concat({
      ("XDG_CONFIG_HOME=%s XDG_DATA_HOME=%s XDG_STATE_HOME=%s XDG_CACHE_HOME=%s NVIM_APPNAME=%s"):format(
        vim.fn.shellescape(p._remote_xdg_config_path),
        vim.fn.shellescape(p._remote_xdg_data_path),
        vim.fn.shellescape(p._remote_xdg_state_path),
        vim.fn.shellescape(p._remote_xdg_cache_path),
        vim.fn.shellescape(remote_nvim.config.remote.app_name)
      ),
      vim.fn.shellescape(p:_remote_neovim_binary_path()),
      "--headless",
      '"+Lazy! install"',
      '"+Lazy! restore"',
      '"+Lazy! clean"',
      -- NvChad's theme cache, in case a base46 update changed it
      [["+lua pcall(function() require('base46').load_all_highlights() end)"]],
      "+qa",
    }, " ")
    p:run_command(sync, "Syncing plugins to lazy-lock.json")

    p:hide_progress_view_window()
    vim.schedule(function()
      offer_restart(host_id)
    end)
  end, ("Refreshing config on %s"):format(host_id))
end

return M
