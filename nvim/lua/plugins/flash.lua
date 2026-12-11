return {
  "folke/flash.nvim",
  -- Loaded early, not just on `s`, so its labelled f / t / F / T are on from the start
  event = "VeryLazy",
  -- `;` is command mode here (mappings.lua): flash's f/t repeat keeps `,` only,
  -- whichever of the two files happens to load first
  opts = { modes = { char = { keys = { "f", "F", "t", "T", "," } } } },
  keys = {
    {
      "s",
      mode = { "n", "x", "o" },
      function()
        require("flash").jump()
      end,
      desc = "Flash Jump",
    },
    {
      "S",
      mode = { "n", "x", "o" },
      function()
        require("flash").treesitter()
      end,
      desc = "Flash Treesitter",
    },
    {
      "r",
      mode = "o",
      function()
        require("flash").remote()
      end,
      desc = "Remote Flash",
    },
    {
      "R",
      mode = { "o", "x" },
      function()
        require("flash").treesitter_search()
      end,
      desc = "Treesitter Search",
    },
    {
      "<c-s>",
      mode = { "c" },
      function()
        require("flash").toggle()
      end,
      desc = "Toggle Flash Search",
    },
  },
}
