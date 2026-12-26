-- Socket servers that survive their SSH connection, and getting back to them:
-- the rewritten launch, the reconnect status, the wake watchdog and the
-- answers the client tab (remote/terminal.lua) acts on.
local M = {}

local util = require "remote.util"
local log, duration, read_json, SSH_OPTS = util.log, util.duration, util.read_json, util.SSH_OPTS
local rpc_notify, relaunch = util.rpc_notify, require("remote.progress").relaunch

-- remote-nvim always starts the remote server on TCP, which has no auth: any
-- user on that host can connect to the port and run commands as you. So on
-- SSH hosts, rewrite the launch to listen on a Unix socket in a 0700 folder
-- of your own and tunnel to that instead; only you (and root) can reach it.
-- Windows hosts, hosts that refuse socket forwarding (remembered in
-- tcp_hosts_file), and launch commands this doesn't recognise keep TCP.
--
-- These socket servers also survive the connection: when SSH drops (laptop
-- sleep, network change) the server keeps running, and the client tab
-- (remote/terminal.lua) reattaches through a fresh tunnel. The folder is
-- fixed per workspace (~/.remote-nvim/run/<id>), which is how a relaunch finds
-- the server that is still running and reuses it instead of starting another.
local tcp_hosts_file = vim.fn.stdpath "data" .. "/remote-nvim-tcp-hosts.json"
local LAUNCH_DESC = "Launching Neovim server on the remote machine"
M.READY = "rnvim-socket-ready"
M.REUSED = "rnvim-reused"

-- Rewrites remote-nvim's launch command and ssh options to serve from the
-- socket in `dir` (an absolute path on the remote). Returns nil when the
-- command isn't the shape this expects (e.g. after a plugin update), in which
-- case the caller leaves it alone.
function M.socket_launch(cmd, conn_opts, dir)
  local lport = conn_opts:match "^%-t %-L (%d+):localhost:%d+$"
  if not lport or not cmd:find "%-%-listen 0%.0%.0%.0:%d+ " or dir:find "[^%w/._-]" then
    return nil
  end
  local sock = dir .. "/s"

  local inner = cmd:gsub("%-%-listen 0%.0%.0%.0:%d+ ", "--listen " .. sock .. " ")
  -- The whole thing goes inside sh -c '...', so the only single quotes allowed
  -- are remote-nvim's optional --cmd ':cd <dir>', turned into double quotes.
  inner = inner:gsub("%-%-cmd ':cd ([^'\"$`\\]*)'$", '--cmd ":cd %1"')
  if inner:find("'", 1, true) then
    return nil
  end

  -- sh, not the login shell (which may be fish), runs it:
  --  * the folder must be ours and not a symlink, so nobody can plant it;
  --  * a server already running there (its pid is alive, see keep_alive) is
  --    reused; otherwise one starts in a session of its own (setsid, or perl
  --    where there's none), so the hangup when SSH drops never reaches it;
  --  * READY tells secure_launch the socket is up; then the script stays
  --    until the server exits, keeping the tunnel open, and exits 0 then.
  local script = table.concat({
    "umask 077",
    ("d=%s; s=$d/s"):format(dir),
    'mkdir -p "$d" && chmod 700 "$d" && [ -O "$d" ] && [ ! -L "$d" ] || exit 1',
    'alive() { [ -S "$s" ] && [ -f "$d/pid" ] && kill -0 "$(cat "$d/pid")" 2>/dev/null; }',
    -- After a silent drop sshd may not notice for hours, leaving the previous
    -- launcher and its connection behind, and that connection's tunnel keeps
    -- the dead client attached to the server, which then buffers screen
    -- updates for it. If that pid is still our launcher, end the sshd it runs
    -- under (the per-connection one, ours; this closes its tunnel) and it.
    'o=$(cat "$d/launcher" 2>/dev/null); if [ -n "$o" ] && ps -o args= -p "$o" 2>/dev/null | grep -qF "$d"; then '
      .. 'p=$o; for i in 1 2 3 4; do p=$(ps -o ppid= -p "$p" 2>/dev/null | tr -d " "); '
      .. '{ [ -z "$p" ] || [ "$p" -le 1 ]; } && break; '
      .. 'case "$(ps -o comm= -p "$p" 2>/dev/null)" in *sshd*) kill "$p" 2>/dev/null; break;; esac; done; '
      .. 'kill "$o" 2>/dev/null; fi',
    'echo $$ > "$d/launcher"',
    'if command -v setsid >/dev/null 2>&1; then ds() { setsid "$@"; }; '
      .. 'else ds() { perl -MPOSIX -e "POSIX::setsid(); exec @ARGV" "$@"; }; fi',
    ("if alive; then echo %s; else "):format(M.REUSED)
      .. 'rm -f "$s" "$d/pid"; '
      .. ('ds env RNVIM_DIR="$d" %s </dev/null >/dev/null 2>&1 & '):format(inner)
      .. "i=0; while ! alive && [ $i -lt 300 ]; do sleep 0.1; i=$((i+1)); done; fi",
    "alive || exit 1",
    "echo " .. M.READY,
    "while alive; do sleep 2; done",
  }, "; ")

  return ("sh -c '%s'"):format(script), ("-t %s -L %s:%s"):format(SSH_OPTS, lport, sock)
end

-- Socket sessions by short id (a hash of the workspace id), for reattach()
local sessions = {}

-- Exists while a session's tunnel runs detached from any Neovim, after you
-- quit and chose to keep it (remote/quit.lua); its client tab watches for it
local function kept_mark(key)
  return vim.fn.stdpath "cache" .. "/remote-nvim-kept-" .. key
end

M.sessions = sessions
M.kept_mark = kept_mark

-- Set when this Neovim is quitting and handed its tunnels off (remote/quit.lua)
M.kept = false

-- Asks the server on the local end of the tunnel to quit the way the old
-- hangup did (SIGTERM, so unsaved changes stay in swap files).
local function stop_server(port)
  rpc_notify("localhost:" .. port, "vim.schedule(function() vim.uv.kill(vim.fn.getpid(), 'sigterm') end)")
end

M.stop_server = stop_server

-- Reconnection status in this Neovim: a fidget progress item under the host's
-- name ("Reconnecting · 0:42 · attempt 2") that ends as "Reconnected after
-- 42s" or "Session ended". Plain notifications when fidget isn't available.
-- The client tab drives the attempts (reattach), so a tab that stops asking
-- (closed) ends the status instead of leaving it spinning.
local status = {}

function status.finish(s, title, message, level)
  local st = s._rnvim_status
  if not st then
    return
  end
  s._rnvim_status = nil
  st.timer:stop()
  st.timer:close()
  if st.handle then
    st.handle:report { title = title, message = message }
    st.handle:finish()
  else
    vim.notify(("%s: %s %s"):format(s.host, title, message), level or vim.log.levels.INFO)
  end
end

-- A reconnect that needs something typed (password, passphrase, 2FA code)
function status.needs_input(s, what)
  local st = s._rnvim_status
  if st and st.handle then
    st.handle:report { title = "Needs you", message = ("%s; run :RemoteReconnect here"):format(what) }
  else
    vim.notify(("%s asks for %s. Run :RemoteReconnect to answer it."):format(s.host, what), vim.log.levels.WARN)
  end
end

function status.update(s)
  local st = s._rnvim_status
  if not st then
    return
  end
  if vim.uv.now() - st.last_ask > 15000 then
    return status.finish(s, "Not reconnecting", "its tab is closed; :RemoteStart to reattach", vim.log.levels.WARN)
  end
  local r = s._rnvim_reattach
  if st.handle and not (r and r.needs_input) then
    local msg = ("lost %s ago"):format(duration(vim.uv.now() - st.started))
    if st.attempts > 1 then
      msg = msg .. " · attempt " .. st.attempts
    end
    st.handle:report { message = msg }
  end
end

function status.start(s)
  if s._rnvim_status then
    return -- dropped again mid-reconnect: same status carries on
  end
  local st = { started = vim.uv.now(), last_ask = vim.uv.now(), attempts = 0, timer = assert(vim.uv.new_timer()) }
  local ok, progress = pcall(require, "fidget.progress")
  if ok then
    st.handle = progress.handle.create {
      title = "Reconnecting",
      message = "connection lost",
      lsp_client = { name = s.host },
    }
  else
    vim.notify(
      ("Lost the connection to %s; reconnecting. The session is still running there."):format(s.host),
      vim.log.levels.WARN
    )
  end
  s._rnvim_status = st
  st.timer:start(
    1000,
    1000,
    vim.schedule_wrap(function()
      status.update(s)
    end)
  )
end

-- After the laptop wakes, a tunnel the network dropped while it slept only
-- shows as dead once ssh's keepalives run out (~30s), and until then the tab
-- just hangs. This notices the wake (the wall clock jumped between ticks),
-- pings each server through its tunnel, and ends the SSH job of any that
-- doesn't answer within 4s, so the reconnect starts right away.
local watchdog = { timer = nil, last = nil }

local function ping(s)
  local job, port = s._remote_server_process_id, s:get_local_neovim_server_port()
  if s._rnvim_pinging or not job or not port then
    return
  end
  s._rnvim_pinging = true
  util.remote_expr("localhost:" .. port, "1", function(out)
    s._rnvim_pinging = nil
    local alive = out.code == 0 and vim.trim(out.stdout or "") == "1"
    log("wake: %s tunnel %s", s.host, alive and "still works" or "is dead, dropping it now")
    if not alive and s._remote_server_process_id == job and s:is_remote_server_running() then
      pcall(vim.fn.jobstop, job)
    end
  end, 4000)
end

-- Ticks already queued by vim.schedule_wrap still run after the timer is
-- stopped (they pile up while Neovim is blocked, e.g. on wake), so each tick
-- only acts if its own timer is still the current one
local function watchdog_tick(timer)
  if watchdog.timer ~= timer then
    return
  end
  local now = os.time()
  local woke = watchdog.last and now - watchdog.last > 20
  watchdog.last = now
  local active = false
  for _, s in pairs(sessions) do
    if s._rnvim_ready and s:is_remote_server_running() then
      active = true
      if woke then
        ping(s)
      end
    end
  end
  if not active then
    watchdog.timer:stop()
    watchdog.timer:close()
    watchdog.timer, watchdog.last = nil, nil
  end
end

local function watchdog_start()
  if not watchdog.timer then
    local timer = assert(vim.uv.new_timer())
    watchdog.timer, watchdog.last = timer, os.time()
    timer:start(
      5000,
      5000,
      vim.schedule_wrap(function()
        watchdog_tick(timer)
      end)
    )
  end
end

local function confirm_tcp_fallback(host_label, reason)
  if #vim.api.nvim_list_uis() == 0 then
    return false
  end
  local msg = table.concat({
    ("%s: %s."):format(host_label, reason),
    "",
    ("Falling back to TCP exposes an UNAUTHENTICATED loopback port (127.0.0.1) on %s"):format(host_label),
    "that ANY local user on that host can connect to and execute commands as you.",
    ("Use TCP fallback for %s?"):format(host_label),
  }, "\n")
  return vim.fn.confirm(msg, "&Cancel (recommended)\n&Use TCP for this host", 1, "Warning") == 2
end

function M.secure_launch()
  local Provider = require "remote-nvim.providers.provider"
  local run_command = Provider.run_command

  -- remote-nvim answers ssh prompts with a blocking input() in this Neovim.
  -- On an automatic reconnect nobody is looking at it (you're in the client
  -- tab), and the tab waits on this Neovim, so both would hang. Answers it
  -- already has (prompts are remembered per session) still go through; a
  -- prompt it can't answer stops the attempt and waits for :RemoteReconnect,
  -- which asks right here.
  local SSHExecutor = require "remote-nvim.providers.ssh.ssh_executor"
  local process_prompt = SSHExecutor._process_prompt
  function SSHExecutor:_process_prompt(prompt)
    local s = self._rnvim_owner
    local r = s and s._rnvim_reattach
    local cached = prompt.value_type == "static" and prompt.value ~= nil and prompt.value ~= ""
    if r and not (r.interactive_until and vim.uv.now() < r.interactive_until) and not cached then
      self._job_stdout_processed_idx = #self._job_stdout -- this prompt is handled
      if r.needs_input then
        return
      end
      local what = prompt.type == "secret" and "a password / passphrase" or ("an answer to %q"):format(prompt.match)
      r.needs_input = what
      log("reconnect to %s stopped: ssh asks for %s", s.host, what)
      pcall(vim.fn.jobstop, self._job_id)
      vim.schedule(function()
        status.needs_input(s, what)
      end)
      return
    end
    return process_prompt(self, prompt)
  end

  function Provider:run_command(cmd, desc, extra_opts, exit_cb, ...)
    if self.executor then
      self.executor._rnvim_owner = self
    end
    if self._rnvim_reattach and desc ~= LAUNCH_DESC then
      -- reattach's helper commands give up quickly on a network that's still
      -- down (the launch gets SSH_OPTS from socket_launch)
      extra_opts = extra_opts and (extra_opts .. " " .. SSH_OPTS) or SSH_OPTS
    end
    if desc ~= LAUNCH_DESC or self.provider_type ~= "ssh" or self._remote_is_windows then
      return run_command(self, cmd, desc, extra_opts, exit_cb, ...)
    end

    local host = self.unique_host_id
    if read_json(tcp_hosts_file)[host] then
      return run_command(self, cmd, desc, extra_opts, exit_cb, ...)
    end

    local key = vim.fn.sha256(host):sub(1, 16)
    local new_cmd, new_opts = M.socket_launch(cmd, extra_opts or "", self._remote_neovim_home .. "/run/" .. key)
    if not new_cmd then
      if confirm_tcp_fallback(self.host or host, "remote-nvim's launch command changed shape") then
        return run_command(self, cmd, desc, extra_opts, exit_cb, ...)
      end
      vim.notify(
        "Aborted remote launch to avoid unauthenticated TCP fallback.\nCheck remote/reconnect.lua socket_launch.",
        vim.log.levels.WARN
      )
      return
    end

    sessions[key] = self
    -- tabs kept from an earlier Neovim close once this launch takes over
    os.remove(kept_mark(key))
    self._rnvim_launch = { cmd = new_cmd, opts = new_opts }
    self._rnvim_key, self._rnvim_ready, self._rnvim_reused = key, false, false
    self._rnvim_gone, self._rnvim_stopping = nil, nil
    -- A launch that isn't a reconnect gets its own client tab; tabs of an
    -- earlier launch close instead of reattaching (see reattach)
    if not self._rnvim_reattach then
      self._rnvim_gen = (self._rnvim_gen or 0) + 1
    end

    -- sshd decides on socket forwarding per connection, not at setup, so a
    -- host that forbids it (AllowStreamLocalForwarding no) only shows up as
    -- "open failed" in the ssh output once the client tries to connect. The
    -- same line appears when the client simply connects before the socket
    -- exists, so only count it after the remote's READY marker. Then remember
    -- the host and say to reconnect.
    local timer = vim.uv.new_timer()
    local ticks = 0
    timer:start(
      500,
      500,
      vim.schedule_wrap(function()
        ticks = ticks + 1
        local out = table.concat(self.executor:job_stdout(), "\n")
        local ready = out:find(M.READY, 1, true)
        local refused = ready and out:find("open failed", ready, true)
        if ready and not self._rnvim_ready and self:is_remote_server_running() then
          self._rnvim_ready = true
          self._rnvim_reused = out:find(M.REUSED, 1, true) ~= nil
          log(
            "connected %s (port %s, %s)",
            host,
            tostring(self:get_local_neovim_server_port()),
            self._rnvim_reused and "server was still running" or "new server"
          )
          watchdog_start()
        end
        -- (the job id is only set once the launch is under way, hence ticks > 10)
        if refused or ticks >= 60 or (ticks > 10 and not self:is_remote_server_running()) then
          timer:stop()
          timer:close()
        end
        if refused then
          self:stop_neovim()
          if confirm_tcp_fallback(self.host or host, "does not allow forwarding to a Unix socket") then
            local hosts = read_json(tcp_hosts_file)
            hosts[host] = true
            util.write_json(tcp_hosts_file, hosts)
            vim.notify(
              ("%s will use TCP fallback from now on; run :RemoteStart again."):format(self.host),
              vim.log.levels.WARN
            )
          else
            vim.notify(
              ("Cancelled TCP fallback for %s. Enable AllowStreamLocalForwarding on the host to connect safely."):format(
                self.host
              ),
              vim.log.levels.WARN
            )
          end
        end
      end)
    )

    -- The SSH job ending is either the server quitting (exit 0, or our own
    -- stop) or the connection dropping while the server lives on. A drop
    -- isn't a failure: no error window, and the client tab reattaches.
    local function on_exit(node)
      local inner = exit_cb and exit_cb(node)
      return function(code)
        local dropped = code ~= 0 and self._rnvim_ready and not self._rnvim_stopping
        log(
          "ssh ended %s: exit %d -> %s",
          host,
          code,
          dropped and "connection lost"
            or self._rnvim_stopping and "stopped"
            or code == 0 and "session ended"
            or "launch failed"
        )
        self._rnvim_ready = false
        if not dropped then
          self._rnvim_gone = code == 0 or self._rnvim_stopping or nil
          if self._rnvim_gone then
            vim.schedule(function()
              status.finish(self, "Session ended", "")
            end)
          end
        else
          self._provider_stopped_neovim = true
          vim.schedule(function()
            status.start(self)
          end)
        end
        if inner then
          inner(code)
        end
      end
    end

    return run_command(self, new_cmd, desc, new_opts, on_exit, ...)
  end

  -- RemoteStop / RemoteCleanup / RemoteRefresh's restart: with the server no
  -- longer tied to the SSH job, ending the job alone would leave it running
  local stop = Provider.stop_neovim
  function Provider:stop_neovim(...)
    if self._rnvim_key and self:is_remote_server_running() and self:get_local_neovim_server_port() then
      self._rnvim_stopping = true
      log("stopping %s", self.unique_host_id)
      stop_server(self:get_local_neovim_server_port())
    end
    return stop(self, ...)
  end
end

-- Whether the host answers SSH again: one short-lived `ssh <host> true` with
-- the session's own binary and options. An auth refusal (password hosts,
-- with no tty here) still means the host is back; the relaunch then prompts.
local function probe(s, done)
  local cmd = util.ssh_command(s, "-o BatchMode=yes -o ConnectTimeout=8", "true")
  local ok = pcall(vim.system, { "sh", "-c", cmd }, { text = true, stdin = false, timeout = 15000 }, function(out)
    local err = out.stderr or ""
    local reachable = out.code == 0
      or err:find("Permission denied", 1, true) ~= nil
      or err:lower():find("password", 1, true) ~= nil
    vim.schedule(function()
      done(reachable)
    end)
  end)
  if not ok then
    vim.schedule(function()
      done(false)
    end)
  end
end

-- Called by the client tab (remote/terminal.lua) after its connection ended, with
-- the session's id and the launch it belongs to. Answers:
--   "gone"  the session ended, was relaunched in another tab, or the client
--           left on purpose (:detach) while the connection is fine: close
--   "wait"  reconnecting: ask again shortly
--   <port>  the tunnel is back: attach to localhost:<port>
--   "kept"  this Neovim is quitting and a detached tunnel takes over the
--           port: attach to it on your own from now on
-- now == 1 (c on the tab's screen): skip the wait before the next check.
function M.reattach(key, gen, now)
  -- this Neovim is quitting and handed the tunnels off (see ask_on_quit)
  if M.kept then
    return "kept"
  end
  local s = sessions[key]
  if not s or s._rnvim_gone or gen ~= s._rnvim_gen then
    if s then
      log("tab for %s closes: %s", s.host, s._rnvim_gone and "session ended" or "replaced by a newer launch")
      status.finish(s, "Session ended", "")
    end
    return "gone"
  end
  local running = s:is_remote_server_running()
  local r = s._rnvim_reattach
  if not r then
    if running then
      return "gone"
    end
    r = { next_try = 0 }
    s._rnvim_reattach = r
    log("tab asks to reconnect to %s", s.host)
  end
  local st = s._rnvim_status
  if st then
    st.last_ask = vim.uv.now()
  end
  if r.needs_input and not running then
    return "input " .. r.needs_input
  end
  -- Only while backing off between failed checks: during a relaunch
  -- (r.delay is nil) a check now would start a second one alongside it.
  if now == 1 and r.delay and not r.probing and not running then
    log("check of %s brought forward from the tab", s.host)
    r.next_try, r.manual = 0, true
  end
  if running and s._rnvim_ready then
    s._rnvim_reattach = nil
    log("tab reattached to %s on port %s", s.host, tostring(s:get_local_neovim_server_port()))
    require("utils.port_forward").link(s, s:get_local_neovim_server_port())
    if st then
      status.finish(s, "Reconnected", "after " .. duration(vim.uv.now() - st.started))
    end
    return tostring(s:get_local_neovim_server_port())
  end
  -- While the network is down, only a cheap probe runs (backing off to once a
  -- minute): a full relaunch through remote-nvim adds to its progress window
  -- and log every time, which would grow for as long as the outage lasts.
  if not running and not r.probing and vim.uv.now() >= r.next_try then
    r.probing = true
    if st then
      st.attempts = st.attempts + 1
      status.update(s)
    end
    probe(s, function(reachable)
      r.probing = false
      log("probe %s: %s", s.host, reachable and "reachable, reconnecting" or "unreachable")
      if not reachable then
        -- a check you asked for doesn't lengthen the wait before the next one
        r.delay = r.manual and r.delay or math.min((r.delay or 2500) * 2, 60000)
        r.manual = nil
        r.next_try = vim.uv.now() + r.delay
        return
      end
      r.delay, r.manual = nil, nil
      r.next_try = vim.uv.now() + 20000 -- the relaunch's own time to come up
      relaunch(s, ("Reconnect %s"):format(os.date "%H:%M:%S"))
    end)
  end
  -- "wait <attempt> <what's happening>", for the tab's screen
  local what
  if r.probing then
    what = "checking whether the host answers"
  elseif running then
    what = "host is back, reconnecting"
  elseif r.delay then
    what = ("host unreachable, next check in %ds"):format(math.max(math.ceil((r.next_try - vim.uv.now()) / 1000), 1))
  else
    what = "checking whether the host answers"
  end
  return ("wait %d %s"):format(st and st.attempts or 0, what)
end

-- :RemoteReconnect: retry a reconnect that's waiting for you to type
-- something (see SSHExecutor:_process_prompt), with prompts allowed for the
-- next minute, here, where you can see them
function M.reconnect()
  local waiting = {}
  for _, s in pairs(sessions) do
    if s._rnvim_reattach and not s:is_remote_server_running() then
      waiting[#waiting + 1] = s
    end
  end
  local function go(s)
    local r = s._rnvim_reattach
    r.needs_input, r.interactive_until = nil, vim.uv.now() + 60000
    r.next_try = vim.uv.now() + 60000
    log("reconnect to %s retried by hand", s.host)
    local st = s._rnvim_status
    if st and st.handle then
      st.handle:report { title = "Reconnecting", message = "answer ssh's prompt below" }
    end
    relaunch(s, ("Reconnect %s (manual)"):format(os.date "%H:%M:%S"))
  end
  if #waiting == 0 then
    vim.notify("No remote session is waiting to reconnect", vim.log.levels.INFO)
  elseif #waiting == 1 then
    go(waiting[1])
  else
    vim.ui.select(waiting, {
      prompt = "Reconnect which session?",
      format_item = function(s)
        return s.unique_host_id
      end,
    }, function(s)
      if s then
        go(s)
      end
    end)
  end
end

return M
