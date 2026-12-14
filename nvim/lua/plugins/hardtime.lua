-- Habit trainer: hints when a motion is repeated where a better one exists
-- (jjjj -> 4j, }), like Key Promoter X. On by default; <leader>uH toggles
-- (vim.g.hardtime, configs/toggles.lua).
return {
  "m4xshen/hardtime.nvim",
  dependencies = { "MunifTanjim/nui.nvim" },
  event = "User FilePost",
  cmd = "Hardtime",
  -- a function: read when it loads, after the saved <leader>uH state
  opts = function()
    return {
      enabled = vim.g.hardtime ~= false,
      -- hint only: never swallow the keys (arrows and the mouse stay usable)
      restriction_mode = "hint",
      disable_mouse = false,
      -- its defaults disable the arrows; `false` per key switches that off
      -- (`{}` would just merge into the defaults)
      disabled_keys = {
        ["<Up>"] = false,
        ["<Down>"] = false,
        ["<Left>"] = false,
        ["<Right>"] = false,
      },
    }
  end,
}
