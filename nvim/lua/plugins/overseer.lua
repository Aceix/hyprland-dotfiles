-- Task runner, like VS Code's Tasks: output goes to a tab in the bottom panel
-- (lua/overseer/component/panel_tab.lua)
local guard = require("utils.trust").guard

local function rerun_last()
  local overseer = require "overseer"
  local task = overseer.list_tasks()[1] -- most recent first
  if task then
    overseer.run_action(task, "restart")
  else
    vim.cmd "OverseerRun"
  end
end

return {
  "stevearc/overseer.nvim",
  cmd = { "OverseerRun", "OverseerToggle", "OverseerOpen", "OverseerClose", "OverseerShell", "OverseerTaskAction" },
  keys = {
    { "<leader>or", guard "OverseerRun", desc = "Run Task…" },
    { "<leader>ol", guard(rerun_last), desc = "Rerun Last Task" },
    { "<leader>os", guard "OverseerShell", desc = "Run Shell Command as Task" },
    { "<leader>ot", "<cmd>OverseerToggle<cr>", desc = "Task List" },
    { "<leader>oa", "<cmd>OverseerTaskAction<cr>", desc = "Task Action (stop, restart, …)" },
  },
  opts = require "configs.overseer",
}
