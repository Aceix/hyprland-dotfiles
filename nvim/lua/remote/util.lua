-- Shared by the remote/ files: the reconnect log, notifications, JSON state
-- files, ssh options and the two ways of talking to a Neovim server.
local M = {}

local fs = require "utils.fs"

-- "42s", "3m 05s", "2h 14m"
function M.duration(ms)
  local s = math.floor(ms / 1000)
  if s < 60 then
    return s .. "s"
  elseif s < 3600 then
    return ("%dm %02ds"):format(math.floor(s / 60), s % 60)
  end
  return ("%dh %02dm"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
end

-- Timeline of drops and reconnects, to see what happened when one goes wrong:
-- :e ~/.local/state/nvim/logs/remote-reconnect.log (kept under ~256 KB)
local log_path = vim.fn.stdpath "log" .. "/remote-reconnect.log"
function M.log(fmt, ...)
  local line = os.date "%Y-%m-%d %H:%M:%S " .. fmt:format(...)
  local stat = vim.uv.fs_stat(log_path)
  if stat and stat.size > 256 * 1024 then
    pcall(vim.uv.fs_rename, log_path, log_path .. ".1")
  end
  pcall(vim.fn.writefile, { line }, log_path, "a")
end

-- Through fidget when it's there (lazy-loads it), else a plain notification
function M.notify(msg, level, annote)
  local ok, fidget = pcall(require, "fidget")
  if ok and fidget.notify then
    fidget.notify(msg, level, { annote = annote, key = "remote-nvim" })
  else
    vim.notify(msg, level)
  end
end

-- A JSON state file as a table; {} when it's missing or broken
function M.read_json(path)
  local data = fs.read_json(path)
  return type(data) == "table" and data or {}
end

M.write_json = fs.write_json

-- Notice a dead connection within ~30s of waking up, and don't hang on a
-- network that isn't back yet
M.SSH_OPTS = "-o ServerAliveInterval=10 -o ServerAliveCountMax=3 -o ConnectTimeout=10"

-- `ssh <opts> <host> <cmd>` as a shell string, with session `s`'s own binary
-- and connection options
function M.ssh_command(s, opts, cmd)
  local ex = s.executor or {}
  local parts = {
    vim.fn.shellescape(ex.ssh_binary or "ssh"),
  }
  if ex.ssh_conn_opts and ex.ssh_conn_opts ~= "" then
    parts[#parts + 1] = ex.ssh_conn_opts
  end
  if opts and opts ~= "" then
    parts[#parts + 1] = opts
  end
  parts[#parts + 1] = "--"
  parts[#parts + 1] = vim.fn.shellescape(s.host)
  if cmd and cmd ~= "" then
    parts[#parts + 1] = cmd
  end
  return table.concat(parts, " ")
end

-- Runs `code` (with `args` as ...) on the server at `addr`, fire-and-forget.
-- Never a request: one through a tunnel that died silently would wait for an
-- answer forever and hang this Neovim. Connecting is instant either way (ssh
-- owns the local port); the channel closes once the message has gone out.
function M.rpc_notify(addr, code, args)
  local ok, ch = pcall(vim.fn.sockconnect, "tcp", addr, { rpc = true })
  if not ok or not ch or ch <= 0 then
    return false
  end
  pcall(vim.rpcnotify, ch, "nvim_exec_lua", code, args or {})
  vim.defer_fn(function()
    pcall(vim.fn.chanclose, ch)
  end, 1000)
  return true
end

-- Evaluates `expr` in the Neovim server at `server`; `cb(out)` runs on the main
-- loop. A tunnel that died without closing never answers, hence the timeout
-- (`out.code` is then non-zero, like any other failure).
function M.remote_expr(server, expr, cb, timeout)
  local cmd = { vim.v.progpath, "--clean", "--headless", "--server", server, "--remote-expr", expr }
  return require("utils.proc").run(cmd, { timeout = timeout or 10000 }, cb)
end

return M
