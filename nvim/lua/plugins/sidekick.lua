-- The editor's only AI.
-- * Next-edit suggestions from Copilot: after a change, the edit it predicts
--   next (anywhere in the file) shows as a diff; <Tab> jumps to it, <Tab>
--   again applies it (plugins/blink.lua, mappings.lua). <leader>uN toggles.
--   Copilot's language server is enabled in configs/lspconfig.lua (local
--   only, so a remote has no suggestions).
-- * TUI coding agents (claude, codex, opencode, agy, ...) in a split on the right,
--   with the file / selection / cursor position sent to them (<leader>a).
--   Where Docker Sandboxes (`sbx`) is installed, each agent it supports also
--   has a sandboxed "[sbx] <agent>" variant, listed first in the picker
--   (<leader>as), plus
--   <leader>aC for Claude. `sbx run` reuses the sandbox named
--   <agent>-<workdir>, so each project keeps its own sandbox.
--   Antigravity (`agy`, <leader>ag) is not built into sidekick or sbx: its
--   sandbox (<leader>aG) comes from Docker's sbx/antigravity kit.
local function cli(fn, opts)
  return require "utils.call"("sidekick.cli", fn, opts)
end

-- Antigravity: not one of sidekick's built-ins
local agy = { cmd = { "agy" }, is_proc = "\\<agy\\>", url = "https://antigravity.google/docs/cli/using" }

-- Agents known to both sidekick and sbx. Each variant inherits the built-in
-- spec (Claude's file-reference format, ...) and only swaps the command.
-- Sidekick lists a tool as installed only if cmd[1] is executable, so these
-- are hidden where sbx is missing. The picker breaks ties by name, and "["
-- sorts before lowercase letters, so these come first.
local function sbx_tools()
  local tools = {}
  for _, name in ipairs { "claude", "codex", "copilot", "cursor", "opencode" } do
    local spec = dofile(vim.api.nvim_get_runtime_file("sk/cli/" .. name .. ".lua", false)[1])
    tools["[sbx] " .. name] = vim.tbl_extend("force", spec, {
      cmd = { "sbx", "run", name },
      is_proc = "\\<sbx run " .. name .. "\\>",
      url = "https://docs.docker.com/ai/sandboxes/",
    })
  end
  -- No `sbx run agy`, and no built-in spec to inherit from
  tools["[sbx] agy"] = vim.tbl_extend("force", agy, {
    cmd = { "sbx", "run", "sbx/antigravity:latest" },
    is_proc = "\\<sbx run sbx/antigravity\\>",
    url = "https://hub.docker.com/r/sbx/antigravity",
  })
  return tools
end

return {
  "folke/sidekick.nvim",
  event = "User FilePost",
  keys = {
    { "<leader>aa", cli "toggle", desc = "Toggle Agent" },
    { "<leader>as", cli("select", { filter = { installed = true } }), desc = "Select Agent" },
    { "<leader>ac", cli("toggle", { name = "claude", focus = true }), desc = "Claude" },
    { "<leader>aC", cli("toggle", { name = "[sbx] claude", focus = true }), desc = "Claude (sandboxed)" },
    { "<leader>ag", cli("toggle", { name = "agy", focus = true }), desc = "Antigravity" },
    { "<leader>aG", cli("toggle", { name = "[sbx] agy", focus = true }), desc = "Antigravity (sandboxed)" },
    { "<leader>ad", cli "close", desc = "Detach Agent Session" },
    { "<leader>at", cli("send", { msg = "{this}" }), mode = { "n", "x" }, desc = "Send This (cursor / selection)" },
    { "<leader>af", cli("send", { msg = "{file}" }), desc = "Send File" },
    { "<leader>av", cli("send", { msg = "{selection}" }), mode = "x", desc = "Send Selection" },
    { "<leader>ap", cli "prompt", mode = { "n", "x" }, desc = "Send a Prompt" },
  },
  opts = function()
    return {
      -- Agents' edits already reload through 'autoread' (utils/autoreload.lua).
      -- winpinned keeps the pane on :only (<leader>wo), like the sidebar and
      -- bottom terminal; utils/layout.lua redirects foreign buffers out of it.
      cli = {
        watch = false,
        win = { wo = { winpinned = true } },
        tools = vim.tbl_extend("error", { agy = agy }, sbx_tools()),
      },
    }
  end,
}
