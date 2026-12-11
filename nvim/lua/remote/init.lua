-- Helpers for remote-nvim.nvim (plugins/remote-nvim.lua).
--
-- Two sides to this:
-- * Server side: remote-nvim copies this config to the remote host and runs
--   it there. `is_remote` lets the statusline badge and configs/lazy.lua (which
--   switches off local-only plugins) know they're running on that remote.
-- * Client side: `open_client` opens the local `nvim --remote-ui` in a new tab
--   for SSH, and in the current window for DevPods (devcontainer/client.lua).
--
-- This file is all that loads at startup (init.lua): what the server side
-- needs, and what both sides ask on every start. The client side lives in the
-- files next to it, each read the first time one of its functions is used:
--   util       log, notifications, JSON state, the two ways to reach a server
--   progress   remote-nvim's progress window, kept alive across reconnects
--   reconnect  socket servers that survive a dropped connection, reattaching
--   terminal   the client tab (tmux / kitty / WezTerm / Ghostty / float)
--   folders    "Open folder" on a host, one server per folder
--   sync       mirroring this config to the host, :RemoteRefresh
--   quit       keep or stop the sessions when this Neovim quits
--   sessions   the plugin's sessions and saved workspaces

local M = {}

-- remote-nvim starts the server with
-- XDG_CONFIG_HOME=~/.remote-nvim/workspaces/<id>/.config
M.is_remote = (vim.env.XDG_CONFIG_HOME or ""):find("/.remote-nvim/", 1, true) ~= nil

-- Where the rest of the old single module went: require("remote").<name>
-- still works for each, and reads that file only then.
M.lazy = {
  rpc_notify = "util",
  remote_expr = "util",
  keep_progress_view = "progress",
  READY = "reconnect",
  REUSED = "reconnect",
  socket_launch = "reconnect",
  secure_launch = "reconnect",
  reattach = "reconnect",
  reconnect = "reconnect",
  folder_id = "folders",
  session_for = "folders",
  connect = "folders",
  open_client = "folders",
  track_sessions = "sync",
  hosts = "sync",
  refresh = "sync",
  ask_on_quit = "quit",
}

setmetatable(M, {
  __index = function(_, name)
    local sub = M.lazy[name]
    if sub then
      return require("remote." .. sub)[name]
    end
  end,
})

-- remote-nvim starts the server with `--listen 0.0.0.0:<port>`, so anyone who
-- can reach the remote host could connect to it, and an nvim server runs any
-- command it's sent. The SSH tunnel only needs loopback, so rebind there.
local function listen_local_only()
  local addr = vim.v.servername
  local port = M.is_remote and addr:match "^0%.0%.0%.0:(%d+)$"
  if port and vim.fn.serverstop(addr) == 1 then
    vim.fn.serverstart("127.0.0.1:" .. port)
  end
end

-- A server with no client for this long shuts itself down, so ones nobody
-- comes back to don't pile up on the host (see keep_alive below).
M.idle_shutdown_hours = 3

-- Ends this Neovim: cleanly when nothing is unsaved, otherwise by SIGTERM,
-- which leaves swap files to recover the unsaved changes from (:qa! would
-- delete them). `files_only` leaves modified scratch buffers out of
-- "unsaved". Shared by keep_alive below and the Neovim a Dev Container was
-- opened from (devcontainer/client.lua); both call it with no UI attached.
function M.shut_down(files_only)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].modified and not (files_only and vim.bo[buf].buftype ~= "") then
      pcall(vim.cmd, "silent! preserve")
      vim.uv.kill(vim.fn.getpid(), "sigterm")
      return
    end
  end
  vim.cmd "qa!"
end

-- Servers launched by socket_launch outlive their SSH connection (laptop
-- sleep, network change) so the client can reattach. Such a server records
-- its pid for the launch script, and quits once it has had no client for
-- idle_shutdown_hours (shut_down above).
local function keep_alive(dir)
  vim.fn.writefile({ tostring(vim.fn.getpid()) }, dir .. "/pid")

  local timer = assert(vim.uv.new_timer())
  local function arm()
    timer:stop()
    if #vim.api.nvim_list_uis() == 0 then
      timer:start(
        M.idle_shutdown_hours * 3600 * 1000,
        0,
        vim.schedule_wrap(function()
          if #vim.api.nvim_list_uis() == 0 then
            M.shut_down()
          end
        end)
      )
    end
  end
  -- Coming back to the session (reconnect after a drop, or a later
  -- :RemoteStart) says how long it ran without you
  local away_since
  local group = vim.api.nvim_create_augroup("RemoteKeepAlive", { clear = true })
  vim.api.nvim_create_autocmd("UIEnter", {
    group = group,
    callback = function()
      arm()
      local away = away_since and vim.uv.now() - away_since
      away_since = nil
      if away and away > 3000 then
        -- once the client has drawn its first screen
        vim.defer_fn(function()
          local util = require "remote.util"
          util.notify(
            ("Reconnected · the session kept running for %s"):format(util.duration(away)),
            vim.log.levels.INFO,
            M.label()
          )
        end, 800)
      end
    end,
  })
  vim.api.nvim_create_autocmd("UILeave", {
    group = group,
    callback = vim.schedule_wrap(function()
      if #vim.api.nvim_list_uis() == 0 then
        away_since = vim.uv.now()
      end
      arm()
    end),
  })
  arm()
end

-- Yanks go to this machine's clipboard as OSC 52 escape sequences, through
-- the terminal the client runs in, so the host needs no clipboard tool (and a
-- broken one there, e.g. xclip with no X display, can't fail every yank).
-- Neovim only picks OSC 52 itself when 'clipboard' is empty, and NvChad sets
-- it to unnamedplus. Pasting asks the terminal for nothing (slow, and many
-- terminals prompt each time): p gives back the last yank here, and Cmd+V
-- pastes the local clipboard.
local function copy_over_osc52()
  local osc52 = require "vim.ui.clipboard.osc52"
  local last = { {}, "v" }
  local function copy(reg)
    local send = osc52.copy(reg)
    return function(lines, regtype)
      last = { lines, regtype }
      send(lines)
    end
  end
  local function paste()
    return last
  end
  vim.g.clipboard = {
    name = "OSC 52 (copy only)",
    copy = { ["+"] = copy "+", ["*"] = copy "*" },
    paste = { ["+"] = paste, ["*"] = paste },
  }
end

-- Called first thing from init.lua, before the plugin's tunnel connects.
-- No-op unless this is a remote-nvim server.
function M.server_init()
  listen_local_only()
  if M.is_remote then
    copy_over_osc52()
  end
  if M.is_remote and vim.env.RNVIM_DIR then
    keep_alive(vim.env.RNVIM_DIR)
  end
end

-- Docker leaves /.dockerenv, Podman /run/.containerenv
function M.in_container()
  return vim.uv.fs_stat "/.dockerenv" ~= nil or vim.uv.fs_stat "/run/.containerenv" ~= nil
end
local in_container = M.in_container

-- "SSH: host" / "Dev Container: project", as VS Code's remote indicator reads.
-- Worked out once: the statusline calls this on every redraw.
local label
function M.label()
  if label == nil then
    if not M.is_remote then
      label = ""
    elseif in_container() then
      label = "Dev Container: " .. vim.fs.basename(vim.uv.cwd())
    else
      label = "SSH: " .. vim.uv.os_gethostname()
    end
  end
  return label
end

-- Use the binary on PATH if there is one, otherwise the copy inside the .app
-- bundle (DevPod.app, kitty.app, ... don't put their CLIs on PATH).
function M.bin(name, app_path)
  local path = vim.fn.exepath(name)
  if path ~= "" then
    return path
  end
  return vim.uv.fs_stat(app_path) and app_path or name
end

return M
