return {
  "HakonHarnes/img-clip.nvim",
  cmd = "PasteImage",
  -- nvim-tree's `p` (configs/nvim-tree.lua) require()s it on demand
  opts = {
    default = {
      dir_path = "assets/img",
      extension = "png",
    },
  },
}
