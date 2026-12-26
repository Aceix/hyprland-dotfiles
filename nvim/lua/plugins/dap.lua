local call = require "utils.call"

local function dap(fn)
  return call("dap", fn)
end

local guard = require("utils.trust").guard

-- Breakpoint edits go through persistent-breakpoints so they survive restarts
local function bp(fn)
  return call("persistent-breakpoints.api", fn)
end

local spec = {
  "mfussenegger/nvim-dap",
  -- Loads on its keys. Before that, only in a project that has saved
  -- breakpoints (persistent-breakpoints' file for the cwd), so they show in
  -- the gutter from the first file on.
  init = function()
    vim.api.nvim_create_autocmd("BufReadPost", {
      group = vim.api.nvim_create_augroup("DapSavedBreakpoints", { clear = true }),
      callback = function()
        if package.loaded.dap or not require("utils.trust").is_trusted(vim.fn.getcwd()) then
          return true
        end
        local name = vim.fn.getcwd():gsub("/", "_") .. ".json"
        local stat = vim.uv.fs_stat(vim.fn.stdpath "data" .. "/nvim_checkpoints/" .. name)
        if not stat or stat.size <= 2 then -- none saved, or an empty list
          return
        end
        vim.schedule(function()
          require("lazy").load { plugins = { "nvim-dap" } }
          -- (for the buffers read before its own BufReadPost hook existed)
          require("persistent-breakpoints.api").load_breakpoints()
        end)
        return true
      end,
    })
  end,
  dependencies = {
    -- Provides a nice graphical user interface for debugging
    "rcarriga/nvim-dap-ui",
    -- Required dependency for nvim-dap-ui
    "nvim-neotest/nvim-nio",
    -- Bridges mason.nvim with nvim-dap to easily install debuggers
    "jay-babu/mason-nvim-dap.nvim",
    -- Variable values inline while stepping, <leader>dv toggles
    "theHamsta/nvim-dap-virtual-text",
    -- Saves breakpoints per file across restarts
    "Weissle/persistent-breakpoints.nvim",
  },
  keys = {
    -- Breakpoints
    { "<leader>db", bp "toggle_breakpoint", desc = "Toggle Breakpoint" },
    { "<leader>dB", bp "set_conditional_breakpoint", desc = "Conditional Breakpoint" },
    { "<leader>dL", bp "set_log_point", desc = "Log Point" },
    { "<leader>dX", bp "clear_all_breakpoints", desc = "Clear All Breakpoints" },

    -- Session
    { "<leader>dc", guard(dap "continue"), desc = "Continue/Start Debugging" },
    { "<leader>dl", guard(dap "run_last"), desc = "Run Last" },
    { "<leader>dR", guard(dap "restart"), desc = "Restart" },
    { "<leader>dp", dap "pause", desc = "Pause" },
    { "<leader>dx", dap "terminate", desc = "Terminate" },

    -- Stepping
    { "<leader>do", dap "step_over", desc = "Step Over" },
    { "<leader>di", dap "step_into", desc = "Step Into" },
    { "<leader>dO", dap "step_out", desc = "Step Out" },
    { "<leader>dC", dap "run_to_cursor", desc = "Run to Cursor" },
    { "<leader>dk", dap "up", desc = "Stack Frame Up" },
    { "<leader>dj", dap "down", desc = "Stack Frame Down" },

    -- Inspecting
    { "<leader>de", call("dapui", "eval"), mode = { "n", "v" }, desc = "Eval Expression" },
    {
      "<leader>dw",
      function()
        require("dapui").elements.watches.add(vim.fn.expand "<cexpr>")
      end,
      desc = "Watch Expression",
    },
    { "<leader>dv", "<cmd>DapVirtualTextToggle<cr>", desc = "Toggle Inline Values" },
    {
      "<leader>dr",
      function()
        require("dap").repl.open()
      end,
      desc = "Open REPL",
    },
    { "<leader>dt", call("utils.dap_ui", "toggle"), desc = "Toggle Debugger UI" },
  },
  config = require "configs.dap",
}

-- VS Code debug keys, only with settings.vscode_keys (lazy-load dap on press)
if require("settings").vscode_keys then
  vim.list_extend(spec.keys, {
    { "<F5>", guard(dap "continue"), desc = "Debug: Start/Continue" },
    { "<S-F5>", dap "terminate", desc = "Debug: Stop" },
    { "<C-S-F5>", guard(dap "restart"), desc = "Debug: Restart" },
    { "<F6>", dap "pause", desc = "Debug: Pause" },
    { "<F9>", bp "toggle_breakpoint", desc = "Debug: Toggle Breakpoint" },
    { "<F10>", dap "step_over", desc = "Debug: Step Over" },
    { "<F11>", dap "step_into", desc = "Debug: Step Into" },
    { "<S-F11>", dap "step_out", desc = "Debug: Step Out" },
  })
end

return spec
