-- LSP progress and notifications in the corner. Notifications sent with
-- `important = true` open a centred box that stays until dismissed instead
-- (utils/alert.lua).
return {
  "j-hui/fidget.nvim",
  -- at startup, so notifications before any LSP attaches go there too
  event = "VeryLazy",
  init = function()
    -- Set here rather than fidget's override_vim_notify, so it's in place
    -- from the start; require() loads fidget on the first notification.
    vim.notify = function(msg, level, opts)
      if opts and opts.important then
        return require("utils.alert").show(msg, level, opts)
      end
      return require("fidget").notify(msg, level, opts)
    end
  end,
  opts = {},
}
