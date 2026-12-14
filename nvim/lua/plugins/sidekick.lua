-- The editor's only AI.
-- * Next-edit suggestions from Copilot: after a change, the edit it predicts
--   next (anywhere in the file) shows as a diff; <Tab> jumps to it, <Tab>
--   again applies it (plugins/blink.lua, mappings.lua). <leader>uN toggles.
--   Copilot's language server is enabled in configs/lspconfig.lua (local
--   only, so a remote has no suggestions).
-- * TUI coding agents (claude, codex, opencode, ...) in a split on the right,
--   with the file / selection / cursor position sent to them (<leader>a).
local function cli(fn, opts)
  return require "utils.call"("sidekick.cli", fn, opts)
end

return {
  "folke/sidekick.nvim",
  event = "User FilePost",
  keys = {
    { "<leader>aa", cli "toggle", desc = "Toggle Agent" },
    { "<leader>as", cli("select", { filter = { installed = true } }), desc = "Select Agent" },
    { "<leader>ac", cli("toggle", { name = "claude", focus = true }), desc = "Claude" },
    { "<leader>ad", cli "close", desc = "Detach Agent Session" },
    { "<leader>at", cli("send", { msg = "{this}" }), mode = { "n", "x" }, desc = "Send This (cursor / selection)" },
    { "<leader>af", cli("send", { msg = "{file}" }), desc = "Send File" },
    { "<leader>av", cli("send", { msg = "{selection}" }), mode = "x", desc = "Send Selection" },
    { "<leader>ap", cli "prompt", mode = { "n", "x" }, desc = "Send a Prompt" },
  },
  opts = {
    -- Agents' edits already reload through 'autoread' (utils/autoreload.lua)
    cli = { watch = false },
  },
}
