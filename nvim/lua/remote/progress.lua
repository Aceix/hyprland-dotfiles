-- remote-nvim's progress window: patches that keep it usable across
-- reconnects, and the relaunch that runs in a fresh one.
local M = {}

-- remote-nvim keeps one progress window per host and reuses it on reconnect.
-- If its buffers get deleted in between (:q makes nui unmount the popup;
-- :bd or a buffer-close mapping wipes it outright), the next connect fails
-- with "Invalid buffer id" until Neovim restarts. So unmount only hides, and
-- a run that finds a dead buffer rebuilds the view first. Session info is
-- re-added on every launch, so nothing is lost.
function M.keep_progress_view()
  local ProgressView = require "remote-nvim.ui.progressview"
  local valid = vim.api.nvim_buf_is_valid

  -- nui ids a node by parent + depth + text, so two identical output lines
  -- (a JSON `},` from devpod, a repeated log line) share an id, which turns
  -- the tree's sibling chain into a cycle: render then loops forever,
  -- allocating until the machine runs out of memory. Every node gets its own
  -- id instead, kept on the node so a re-add (output trimming) reuses it.
  local seq = 0
  local function unique_id(node)
    if not node._rnvim_uid then
      seq = seq + 1
      node._rnvim_uid = seq
    end
    return "-" .. node._rnvim_uid
  end

  local init = ProgressView.init
  function ProgressView:init(...)
    init(self, ...)
    local pv = self.progress_view
    pv.destroy = pv.unmount -- nui's real teardown, used when rebuilding below
    pv.unmount = pv.hide
  end
  -- (the two trees are made here; session info's again on every run)
  for _, name in ipairs { "_setup_progress_view_pane", "_initialize_session_info_tree" } do
    local make = ProgressView[name]
    ProgressView[name] = function(self, ...)
      local ret = make(self, ...)
      for _, tree in pairs { self.progress_view_pane_tree, self.session_info_pane_tree } do
        tree._.get_node_id = unique_id -- (pairs: the second is nil on the first call)
      end
      return ret
    end
  end

  -- Tear the view down fully (windows, border, augroups, any buffer still
  -- alive), so a rebuild doesn't leak the previous one, and build it afresh.
  function ProgressView:rebuild()
    local pv = self.progress_view
    pcall(pv.destroy, pv)
    for _, buf in ipairs { self.help_pane_bufnr, self.session_info_pane_bufnr } do
      if valid(buf) then
        vim.api.nvim_buf_delete(buf, { force = true })
      end
    end
    self:init()
  end

  -- remote-nvim asks its questions (what to clean up, launch the client?,
  -- which Neovim version) with vim.ui.select while its progress popup is up,
  -- and the picker opened underneath it: the options were invisible but
  -- focused, so Enter picked the first one blind. Hide the popup while it
  -- asks; back once answered (a cancelled question ends the run there).
  -- (scheduled: some questions are asked from a libuv callback, where window
  -- calls aren't allowed; the hide still runs before the picker, which the
  -- plugin schedules too)
  local Provider = require "remote-nvim.providers.provider"
  local get_selection = Provider.get_selection
  function Provider:get_selection(...)
    vim.schedule(function()
      self:hide_progress_view_window()
    end)
    local choice = get_selection(self, ...)
    vim.schedule(function()
      self:show_progress_view_window()
    end)
    return choice
  end

  local start_run = ProgressView.start_run
  function ProgressView:start_run(...)
    local pv = self.progress_view
    if not (pv.bufnr and valid(pv.bufnr) and valid(self.help_pane_bufnr) and valid(self.session_info_pane_bufnr)) then
      self:rebuild()
    end
    return start_run(self, ...)
  end
end

-- Runs the server relaunch of a reconnect. In a *fresh* progress view: adding
-- the relaunch's steps to the tree left by the earlier launch corrupts nui's
-- node chain (its render then loops forever and this Neovim hangs, taking the
-- client tab with it). The window stays hidden; :RemoteInfo shows it.
function M.relaunch(s, title)
  s.progress_viewer:rebuild()
  s.progress_viewer:start_run(title)
  s:_run_code_in_coroutine(function()
    s:_launch_remote_neovim_server()
  end, "Reconnecting to " .. s.host)
end

return M
