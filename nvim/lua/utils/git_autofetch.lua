-- VS Code's git.autofetch: fetch the current repo in the background every few
-- minutes so the statusline's ↑/↓ counts and the sidebar stay current.
-- Switched on/off by settings.git_autofetch. Fires `User GitAutoFetch` after
-- every successful fetch. Skipped while Neovim isn't the focused window.

local M = {}

local INTERVAL_MS = 180 * 1000
local TIMEOUT_MS = 60 * 1000

local notify = require "utils.notify" "Git"
local timer
local running = {}
local focused = true

--- `manual`: asked for by the user (<leader>gF), so say what happened
local function fetch(manual)
  local root = require("utils.git_sidebar").root()
  if not root then
    return manual and notify("Not inside a git repository", vim.log.levels.WARN)
  end
  if not require("utils.trust").is_trusted(root) then
    if manual then
      require("utils.trust").require_trusted(root, function()
        fetch(true)
      end)
    end
    return
  end
  if running[root] then
    return manual and notify "Already fetching…"
  end

  running[root] = true
  require("utils.git").run(
    { "fetch", "--all", "--prune", "--quiet", "--no-write-fetch-head" },
    { cwd = root, timeout = TIMEOUT_MS },
    function(out)
      running[root] = nil
      if out.code == 0 then
        require("configs.statusline").refresh_upstream(nil, true)
        vim.api.nvim_exec_autocmds("User", { pattern = "GitAutoFetch", modeline = false })
        if manual then
          notify "Fetched"
        end
      elseif manual then
        notify("Fetch failed:\n" .. require("utils.proc").error_text(out), vim.log.levels.ERROR)
      end
    end
  )
end

function M.start()
  if timer then
    return
  end
  local group = vim.api.nvim_create_augroup("GitAutoFetch", { clear = true })
  vim.api.nvim_create_autocmd({ "FocusGained", "FocusLost" }, {
    group = group,
    callback = function(ev)
      focused = ev.event == "FocusGained"
    end,
  })
  timer = vim.uv.new_timer()
  -- First run shortly after startup, off the startup path
  timer:start(
    10 * 1000,
    INTERVAL_MS,
    vim.schedule_wrap(function()
      if focused then
        fetch()
      end
    end)
  )
end

function M.fetch()
  fetch(true)
end

return M
