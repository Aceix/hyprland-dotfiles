-- Quitting this Neovim while remote sessions run: keep them going in their
-- tabs (handoff) or stop them.
local M = {}

local reconnect = require "remote.reconnect"
local sessions = require "remote.sessions"
local log = require("remote.util").log
local kept_mark, stop_server = reconnect.kept_mark, reconnect.stop_server

-- A socket session's tunnel is an ssh job of this Neovim, so quitting ends it
-- and its tab closes. To keep the tab connected, the same launch runs again
-- detached from this Neovim: once this one's ssh is gone (the local port frees
-- up; until then ExitOnForwardFailure makes ssh give up at once, and it's
-- retried) it reuses the server and holds the tunnel until the server quits.
-- It has no tty to answer prompts on, so it needs key/agent auth, and nothing
-- reconnects it after a drop: kept_mark disappears and the tab closes, with
-- the server still running for :RemoteStart.
local function handoff(s)
  local mark = kept_mark(s._rnvim_key)
  vim.fn.mkdir(vim.fs.dirname(mark), "p")
  if not pcall(vim.fn.writefile, {}, mark) then
    return false
  end
  local opts = s._rnvim_launch.opts:gsub("^%-t ", "-T -n -o BatchMode=yes -o ExitOnForwardFailure=yes ")
  local ssh = s.executor:_build_run_command(s._rnvim_launch.cmd, { additional_conn_opts = opts })
  local script = table.concat({
    "m=" .. vim.fn.shellescape(mark) .. "; i=0",
    'while [ -f "$m" ] && [ $i -lt 50 ]; do',
    "  t=$(date +%s); " .. ssh .. " </dev/null >/dev/null 2>&1",
    "  [ $? -eq 255 ] && [ $(( $(date +%s) - t )) -lt 5 ] || break",
    "  sleep 0.2; i=$((i + 1))",
    "done",
    'rm -f "$m"',
  }, "\n")
  log("keeping %s after quit", s.unique_host_id)
  return pcall(vim.system, { "sh", "-c", script }, { detach = true, stdout = false, stderr = false })
end

-- Quitting this Neovim with remote sessions running asks whether to close
-- them all (N) or keep them running in their tabs (Y) (SSH socket sessions only;
-- devpod and TCP-fallback servers end with their SSH connection regardless).
-- Cancel aborts the quit, except a forced one (:qa!), which keeps them.
function M.ask_on_quit()
  local choice
  local group = vim.api.nvim_create_augroup("RemoteAskOnQuit", { clear = true })

  local function running()
    local keep, close = {}, {}
    for _, s in pairs(sessions.live()) do
      if s:is_remote_server_running() then
        local ok = s.provider_type == "ssh" and s._rnvim_key and s._rnvim_launch and s._rnvim_ready
        table.insert(ok and keep or close, s)
      end
    end
    return keep, close
  end

  local function names(list)
    return table.concat(
      vim.tbl_map(function(s)
        return s.host or s.unique_host_id
      end, list),
      ", "
    )
  end

  vim.api.nvim_create_autocmd("ExitPre", {
    group = group,
    callback = function()
      choice = nil
      local keep, close = running()
      if #keep + #close == 0 or #vim.api.nvim_list_uis() == 0 then
        return
      end
      local msg = "Remote sessions running: " .. names(vim.list_extend(vim.list_slice(keep), close))
      if #close > 0 then
        msg = msg .. ("\n(%s can't outlive this Neovim and will close either way)"):format(names(close))
      end
      msg = msg .. "\nKeep them running? (Y: keep, N: stop them, C: cancel quit)"
      local n = vim.fn.confirm(msg, "&Yes\n&No\n&Cancel", 1, "Question")
      choice = ({ "keep", "close" })[n] or "cancel"
      if choice ~= "cancel" then
        return
      end
      -- ExitPre can't abort; a modified buffer can (E37). Gone right after.
      local blocker = vim.api.nvim_create_buf(false, true)
      vim.bo[blocker].buftype = ""
      vim.bo[blocker].modified = true
      vim.schedule(function()
        pcall(vim.api.nvim_buf_delete, blocker, { force = true })
        vim.api.nvim_echo({ { "Quit cancelled" } }, false, {})
      end)
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      if not choice then
        return
      end
      local keep, close = running()
      if choice == "close" then
        -- Socket servers outlive their tunnel, so ask each to quit and wait
        -- for its ssh to end on its own (the launcher exits with the server);
        -- stop_neovim would kill the tunnel before the message gets through
        for _, s in ipairs(keep) do
          s._rnvim_stopping = true
          stop_server(s:get_local_neovim_server_port())
        end
        vim.wait(5000, function()
          for _, s in ipairs(keep) do
            if s:is_remote_server_running() then
              return false
            end
          end
          return true
        end, 50)
        for _, s in ipairs(vim.list_extend(keep, close)) do
          pcall(s.stop_neovim, s)
        end
        return
      end
      reconnect.kept = true
      for _, s in ipairs(keep) do
        handoff(s)
      end
    end,
  })
end

return M
