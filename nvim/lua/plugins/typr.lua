-- Typing practice (NvChad's typr): drills with live WPM / accuracy, and a
-- stats dashboard (history, weakest keys). Loads on first use.
-- Once a day, the first Nvim to open nudges you to practise, unless you
-- already have today.
local stamp = vim.fn.stdpath "state" .. "/typr_last"

local function mark_today()
  require("utils.fs").write(stamp, os.date "%F")
end

return {
  "nvzone/typr",
  dependencies = { "nvzone/volt" },
  cmd = { "Typr", "TyprStats" },
  keys = {
    { "<leader>Tt", "<cmd>Typr<cr>", desc = "Typing Practice" },
    { "<leader>Ts", "<cmd>TyprStats<cr>", desc = "Typing Stats" },
  },
  init = function()
    -- UIEnter: never in headless runs (tests, scripts)
    vim.api.nvim_create_autocmd("UIEnter", {
      once = true,
      callback = function()
        if require("utils.fs").read(stamp) == os.date "%F" then
          return
        end
        mark_today()
        vim.defer_fn(function()
          vim.notify(
            "Time for today's typing practice.\nPress <leader>Tt (or :Typr) to start.",
            vim.log.levels.INFO,
            { title = "Typing Practice", important = true }
          )
        end, 3000)
      end,
    })
  end,
  config = function(_, opts)
    mark_today() -- practised today: no reminder until tomorrow
    require("typr").setup(opts)
  end,
  opts = {},
}
