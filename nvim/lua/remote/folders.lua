-- "Open folder" on an SSH host: the picker over the remote filesystem, the
-- saved "<host>#<folder>" workspace entries, and remote-nvim's client_callback
-- (open_client), which decides what a fresh connection opens.
local M = {}

local util = require "remote.util"
local remote_expr, read_json = util.remote_expr, util.read_json
local open_tab = require("remote.terminal").open_tab

-- Last folder opened per SSH host, used to prefill the next "Open folder" prompt
local dirs_file = vim.fn.stdpath "data" .. "/remote-nvim-dirs.json"

-- cd the remote server into `dir` before the UI attaches. expand() runs on the
-- remote, so ~ is the remote home.
local function remote_cd(server, dir, done)
  local expr = ("execute('cd ' .. fnameescape(expand('%s')))"):format(require("utils.proc").vim_sq(dir))
  remote_expr(server, expr, function(out)
    local err = vim.trim((out.stdout or "") .. (out.stderr or ""))
    if out.code ~= 0 or err ~= "" then
      vim.notify(("Couldn't open %s on the remote: %s"):format(dir, err), vim.log.levels.WARN)
    end
    done()
  end)
end

-- The remote server's working directory, or nil
local function remote_cwd(server, done)
  remote_expr(server, "getcwd()", function(out)
    local dir = out.code == 0 and vim.trim(out.stdout or "") or ""
    done(dir ~= "" and dir or nil)
  end)
end

-- Lists the sub-folders of `dir` on the remote, through the remote server
-- itself, so no extra SSH round trip. Calls back with (absolute path, names).
local function remote_ls(server, dir, done)
  local p = ("fnamemodify(expand('%s'), ':p')"):format(require("utils.proc").vim_sq(dir))
  local expr = (
    "json_encode({'path': %s, 'dirs': map(globpath(%s, '*/', 0, 1) + globpath(%s, '.[^.]*/', 0, 1),"
    .. " {_, d -> fnamemodify(d, ':h:t')})})"
  ):format(p, p, p)
  remote_expr(server, expr, function(out)
    local ok, res = pcall(vim.json.decode, out.stdout or "")
    if out.code ~= 0 or not ok or type(res) ~= "table" or res.path == "" then
      return done(nil, nil, vim.trim((out.stderr or "") .. (out.stdout or "")))
    end
    done(res.path:gsub("(.)/$", "%1"), res.dirs)
  end)
end

-- VS Code's "Open Folder" for a remote: a picker over the remote filesystem.
-- <CR> on a folder goes into it; the top entry opens the folder you're in.
local function browse(server, host, dir, done)
  remote_ls(server, dir, function(path, subdirs, err)
    if not path then
      vim.notify(("Can't list %s on %s: %s"):format(dir, host, err), vim.log.levels.WARN)
      if dir ~= "~" then
        return browse(server, host, "~", done)
      end
      return done(nil)
    end

    local open = { label = "  Open this folder", action = "open" }
    local items = { open, { label = "  Type a path...", action = "type" } }
    if path ~= "/" then
      items[#items + 1] = { label = "  ..", path = vim.fs.dirname(path) }
    end
    table.sort(subdirs)
    for _, name in ipairs(subdirs) do
      items[#items + 1] = { label = "  " .. name, path = vim.fs.joinpath(path, name) }
    end

    vim.ui.select(items, {
      prompt = ("Open folder on %s: %s"):format(host, path),
      format_item = function(item)
        return item.label
      end,
    }, function(item)
      if not item then
        return done(nil) -- cancelled: stay in the remote home
      elseif item.action == "open" then
        return done(path)
      elseif item.action == "type" then
        vim.ui.input({ prompt = "Remote path: ", default = path .. "/" }, function(typed)
          browse(server, host, vim.trim(typed or "") ~= "" and vim.trim(typed) or path, done)
        end)
      else
        browse(server, host, item.path, done)
      end
    end)
  end)
end

-- remote-nvim's client_callback. SSH servers start in the remote home, so ask
-- which folder to open, like VS Code does after connecting. Devcontainers
-- already start in their workspace folder.
--
-- Each folder gets its own server, like separate VS Code windows. The first
-- folder picked on a fresh connect is served by the host's own server (cd'd
-- there); picking another folder while it runs starts a folder session. Every
-- folder opened is also saved as a "<host>#<folder>" workspace entry, so it
-- shows in the :RemoteStart picker. Folder entries copy the host's workspace
-- id, so they share its remote install, config and plugins.

local function store()
  return require("remote-nvim").session_provider:get_config_provider()
end

local function get(id)
  return store():get_workspace_config(id)
end

function M.folder_id(host_id, dir)
  return host_id .. "#" .. dir
end

-- Host fields a folder entry mirrors so it reuses the host's remote workspace
local SHARED = {
  "provider",
  "host",
  "connection_options",
  "os",
  "arch",
  "neovim_version",
  "neovim_install_method",
  "remote_neovim_home",
  "workspace_id",
  "config_copy",
  "client_auto_start",
}

-- Creates or re-syncs the folder entry for `dir` on `host_id`; returns its id
local function save_folder(host_id, dir)
  local host = get(host_id)
  local entry = { parent = host_id, folder = dir, last_used = os.time() }
  for _, key in ipairs(SHARED) do
    entry[key] = host[key]
  end
  local id = M.folder_id(host_id, dir)
  store():update_workspace_config(id, entry)
  return id
end

-- Folder id -> the session whose server is in that folder, so each folder is
-- only ever served once. Stale entries are dropped on lookup.
local serving = {}

local function server_for(id)
  local session = serving[id]
  if session and session:is_remote_server_running() and session:get_local_neovim_server_port() then
    return session
  end
  serving[id] = nil
end

-- Another client window on a session that's already running
local function attach(session)
  local cfg = get(session.unique_host_id)
  open_tab(session:get_local_neovim_server_port(), cfg, session._rnvim_folder or cfg.folder, session)
end

-- The session for saved workspace `id` (SSH host, folder or DevPod), set up
-- as the plugin's own saved-workspace picker does
function M.session_for(id)
  local cfg = get(id)
  return require("remote-nvim").session_provider:get_or_initialize_session {
    host = cfg.host,
    provider_type = cfg.provider,
    unique_host_id = id,
    conn_opts = { cfg.connection_options },
    devpod_opts = require("remote-nvim.providers.devpod.devpod_utils").get_workspace_devpod_opts(cfg),
  }
end

-- Connect to saved workspace `id`
function M.connect(id)
  M.session_for(id):launch_neovim()
end

-- Set by the _launch_local_neovim_client patch (remote/sync.lua) right before
-- the plugin calls client_callback, which only gets the port and the config
M.current = nil

function M.open_client(port, workspace)
  workspace = workspace or {}
  local session = M.current
  M.current = nil
  local server = "localhost:" .. port
  if session then
    -- for :RemoteForward there; DevPods are SSH hosts too (<id>.devpod)
    require("utils.port_forward").link(session, port)
  end
  if workspace.provider == "devpod" and session then
    require("devcontainer.runtime").forward_ports(session, port)
    local ok, client = pcall(require, "devcontainer.client")
    local called, opened
    if ok then
      called, opened = pcall(client.open, port, workspace, session)
    end
    if called and opened then
      return
    end
    vim.notify("Couldn't open the Dev Container in this window; using a remote UI tab.", vim.log.levels.WARN)
  end
  if workspace.provider ~= "ssh" or not session then
    return open_tab(port, workspace, nil, session)
  end

  -- A folder entry's server was launched in its folder
  if workspace.folder then
    session._rnvim_restart = nil
    serving[session.unique_host_id] = session
    return open_tab(port, workspace, workspace.folder, session)
  end

  -- RemoteRefresh restarted this host server: back to the folder it had
  if session._rnvim_restart ~= nil then
    local dir = session._rnvim_restart
    session._rnvim_restart = nil
    if not dir then
      return open_tab(port, workspace, nil, session)
    end
    return remote_cd(server, dir, function()
      open_tab(port, workspace, dir, session)
    end)
  end

  local host_id = session.unique_host_id
  local host = workspace.host or tostring(port)
  -- Connecting again to a host whose server already has a folder open
  local busy = session._rnvim_reconnect and session._rnvim_folder

  -- The server outlived an earlier connection (remote/reconnect.lua reused it):
  -- open it where it is rather than asking for a folder and moving it
  if not busy and session._rnvim_reused then
    return remote_cwd(server, function(dir)
      session._rnvim_folder = dir
      if dir then
        serving[M.folder_id(host_id, dir)] = session
      end
      open_tab(port, workspace, dir, session)
    end)
  end
  local dirs = read_json(dirs_file)
  browse(server, host, dirs[host] or "~", function(dir)
    if not dir then
      return open_tab(port, workspace, busy, session)
    end

    dirs[host] = dir
    util.write_json(dirs_file, dirs)
    local id = save_folder(host_id, dir)

    if busy then
      local running = server_for(id)
      if running then
        return attach(running)
      end
      return M.connect(id)
    end

    remote_cd(server, dir, function()
      session._rnvim_folder = dir
      serving[id] = session
      open_tab(port, workspace, dir, session)
    end)
  end)
end

M.store, M.get = store, get
M.save_folder, M.server_for, M.attach = save_folder, server_for, attach

return M
