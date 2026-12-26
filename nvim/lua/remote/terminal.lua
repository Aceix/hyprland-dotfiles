-- The client side's window onto a session: a new tab in whichever terminal
-- this Neovim runs in, or a floating terminal when that can't be done.
local M = {}

local fs = require "utils.fs"
local remote = require "remote"
local kept_mark = require("remote.reconnect").kept_mark

-- The client tab's command: attaches, and when the connection ends asks this
-- Neovim (reattach, remote/reconnect.lua) whether to wait for a new tunnel or
-- close. While waiting it draws a status screen (spinner, time since the
-- drop, attempt, what's happening); c checks right away instead of waiting
-- out the backoff, q closes the tab. bash: `read -t` for the key polling.
local SCRIPT = table.concat({
  "# Remote Neovim client tab (remote/terminal.lua): reattaches after a dropped connection",
  "nv=$1 here=$2 port=$3 key=$4 gen=$5 host=$6 mark=$7",
  -- headless with no tty on stdin, or it starts a UI and its escape codes end up in $r
  'ask() { "$nv" --clean --headless --server "$here" --remote-expr '
    .. "\"v:lua.require'remote'.reattach('$key', $gen, ${1:-0})\" </dev/null 2>/dev/null; }",
  "# The Neovim you connected from quit and kept this session ($mark exists while the",
  "# detached tunnel runs): wait up to 20s for the port to answer again. Kept tabs",
  "# don't ask that Neovim again; a later :RemoteStart there would answer for its own tabs.",
  "kept=",
  "attach_kept() {",
  '  [ -f "$mark" ] || return 1',
  '  kept=1; printf \'%s[H%s[2J%sKeeping the session to %s running…%s\' "$esc" "$esc" "$D" "$host" "$R"',
  '  i=0; while [ -f "$mark" ] && [ $i -lt 100 ]; do',
  '    "$nv" --clean --headless --server "localhost:$port" --remote-expr 1 </dev/null >/dev/null 2>&1 && return 0',
  "    sleep 0.2; i=$((i + 1))",
  "  done; return 1",
  "}",
  'spin="⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏"',
  "esc=$(printf '\\033')",
  'B="$esc[1m" D="$esc[2m" Y="$esc[33m" R="$esc[0m"',
  'trap \'printf "%s[?25h%s" "$esc" "$R"\' EXIT',
  "# center <text> on <row>; <width> is its visible width (escape codes don't count)",
  'at() { printf \'%s[%d;%dH%s\' "$esc" "$1" $(( (cols - $2) / 2 + 1 )) "$3"; }',
  "draw() {",
  '  set -- $(stty size 2>/dev/null); rows=${1:-24}; cols=${2:-80}; [ "$cols" -lt 60 ] && cols=60',
  "  e=$(( $(date +%s) - lost_at ))",
  "  t=$(printf '%d:%02d' $((e / 60)) $((e % 60)))",
  '  f=$(( tick % 10 + 1 )); set -- $spin; eval "c=\\${$f}"',
  '  top=$(( rows / 2 - 4 )); [ "$top" -lt 1 ] && top=1',
  '  printf \'%s[?25l%s[H%s[2J\' "$esc" "$esc" "$esc"',
  '  title="Reconnecting to $host"',
  '  at $top $(( ${#title} + 3 )) "$B$c  $title$R"',
  '  line="Connection lost $t ago"; [ "${attempt:-0}" -gt 1 ] && line="$line  ·  attempt $attempt"',
  '  at $(( top + 2 )) ${#line} "$D$line$R"',
  '  if [ -n "$need" ]; then',
  '    l1="The host asks for $need."; l2="Run :RemoteReconnect in the Neovim you connected from."',
  '    at $(( top + 3 )) ${#l1} "$Y$l1$R"; at $(( top + 4 )) ${#l2} "$Y$l2$R"',
  "  else",
  '    at $(( top + 3 )) ${#what} "$what"',
  "  fi",
  '  l="Your session is still running on the host; nothing is lost."',
  '  at $(( top + 6 )) ${#l} "$D$l$R"',
  '  l="q  close this tab"; case "$what" in *"next check in"*) l="c  check now    $l" ;; esac',
  '  at $(( top + 8 )) ${#l} "$D$l$R"',
  "}",
  "while :; do",
  '  "$nv" --server "localhost:$port" --remote-ui',
  "  lost_at=$(date +%s); tick=0; need=; attempt=; what=",
  "  sleep 1",
  '  if [ -n "$kept" ]; then attach_kept && continue; exit 0; fi',
  "  r=$(ask) || { attach_kept && continue; exit 0; }",
  "  while :; do",
  '    case "$r" in',
  "      gone) exit 0 ;;",
  "      kept) attach_kept && continue 2; exit 0 ;;",
  "      input*) need=${r#input }; what= ;;",
  '      wait*) need=; i=${r#wait}; i=${i# }; attempt=${i%% *}; what=${i#* }; [ "$what" = "$i" ] && what= ;;',
  '      "") ;;',
  "      *) port=$r; break ;;",
  "    esac",
  "    # redraw for the spinner (5fps; bash 3 only has whole-second timeouts: 1fps), ask again every 2s",
  '    if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then dt=0.2 n=10; else dt=1 n=2; fi',
  "    while [ $n -gt 0 ]; do",
  "      draw; tick=$((tick + 1)); n=$((n - 1))",
  "      k=; read -r -s -n 1 -t $dt k 2>/dev/null </dev/tty",
  '      case "$k" in q) exit 0 ;; c) break ;; esac',
  "    done",
  '    now=0; [ "$k" = c ] && now=1',
  "    r=$(ask $now) || exit 0",
  "  done",
  '  printf \'%s[H%s[2J\' "$esc" "$esc"',
  "done",
}, "\n") .. "\n"

-- Written out only when it isn't already there as it should be, not on
-- every tab
local function client_script()
  local path = vim.fn.stdpath "cache" .. "/remote-nvim-client.sh"
  if fs.read(path) ~= SCRIPT then
    fs.write(path, SCRIPT)
  end
  return path
end

local function float_client(client)
  require("remote-nvim.ui").float_term(require("utils.proc").shell_join(client), function(code)
    if code ~= 0 then
      vim.notify(("Remote client exited with code %s"):format(code), vim.log.levels.ERROR)
    end
  end)
end

-- Runs `cmd` and falls back to a floating terminal if it fails, so a session
-- always comes up even when the terminal refuses remote control.
local function launch(term, cmd, client, on_ok)
  -- vim.system throws (rather than calling back) when the CLI isn't on PATH
  local ok, err = pcall(vim.system, cmd, { text = true }, function(out)
    vim.schedule(function()
      if out.code == 0 then
        if on_ok then
          on_ok(out.stdout)
        end
        return
      end

      local err = vim.trim(out.stderr or "")
      if term == "kitty" then
        err = err .. "\nAdd `allow_remote_control socket-only` and `listen_on unix:/tmp/kitty` to kitty.conf"
      end
      vim.notify(
        ("Couldn't open a %s tab for the remote session, using a floating window.\n%s"):format(term, err),
        vim.log.levels.WARN
      )
      float_client(client)
    end)
  end)
  if not ok then
    vim.notify(
      ("Couldn't run %s, using a floating window for the remote session.\n%s"):format(cmd[1], err),
      vim.log.levels.WARN
    )
    float_client(client)
  end
end

local function concat(...)
  local out = {}
  for _, list in ipairs { ... } do
    vim.list_extend(out, list)
  end
  return out
end

-- The terminal is detected each time a session opens, not at startup, because
-- the same config runs in kitty, WezTerm and Ghostty. tmux comes first since
-- it runs inside any of them.
function M.open_tab(port, workspace, folder, session)
  -- progpath, not "nvim": the new tab's shell may not have Homebrew on PATH yet
  local client = { vim.v.progpath, "--server", "localhost:" .. port, "--remote-ui" }
  if session and session._rnvim_key then
    -- a server that survives dropped connections gets a tab that reattaches
    client = {
      "bash",
      client_script(),
      vim.v.progpath,
      vim.v.servername,
      tostring(port),
      session._rnvim_key,
      tostring(session._rnvim_gen),
      session.host or "the host",
      kept_mark(session._rnvim_key),
    }
  end

  local title = (workspace.provider == "devpod" and "Container: " or "SSH: ") .. (workspace.host or port)
  if folder then
    title = title .. " · " .. vim.fs.basename(folder)
  end

  if vim.env.TMUX then
    launch("tmux", concat({ "tmux", "new-window", "-n", title }, client), client)
  elseif vim.env.KITTY_WINDOW_ID then
    local kitty = remote.bin("kitty", "/Applications/kitty.app/Contents/MacOS/kitty")
    launch("kitty", concat({ kitty, "@", "launch", "--type=tab", "--tab-title", title }, client), client)
  elseif vim.env.WEZTERM_PANE then
    local wezterm = remote.bin("wezterm", "/Applications/WezTerm.app/Contents/MacOS/wezterm")
    launch("WezTerm", concat({ wezterm, "cli", "spawn", "--" }, client), client, function(pane)
      vim.system { wezterm, "cli", "set-tab-title", "--pane-id", vim.trim(pane), title }
    end)
  elseif vim.env.TERM_PROGRAM == "ghostty" and vim.fn.has "mac" == 0 then
    -- Linux Ghostty has no tab API, so a new window running the client.
    -- Detached: its exit code is the session's, not whether the launch worked.
    if not pcall(vim.system, concat({ "ghostty", "-e" }, client), { detach = true }) then
      vim.notify("Couldn't run ghostty, using a floating window for the remote session.", vim.log.levels.WARN)
      float_client(client)
    end
  elseif vim.env.TERM_PROGRAM == "ghostty" then
    -- Ghostty >= 1.3 AppleScript; the first run may ask for Automation access
    local proc = require "utils.proc"
    local script = ([[
      tell application "Ghostty"
        set cfg to new surface configuration
        set command of cfg to "%s"
        new tab in front window with configuration cfg
      end tell]]):format(proc.applescript_str(proc.shell_join(client)))
    launch("Ghostty", { "osascript", "-e", script }, client)
  else
    float_client(client)
  end
end

M.float_client, M.launch = float_client, launch

return M
