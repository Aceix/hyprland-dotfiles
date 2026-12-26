-- Bytecode cache for every `require` below, including the ones before lazy.nvim
-- (which turns this on itself, but only once it is set up)
vim.loader.enable()

vim.g.base46_cache = vim.fn.stdpath "data" .. "/base46/"
vim.g.mapleader = " "

-- One sticky warning on a Neovim older than settings.lua's min_nvim
require("utils.nvim_version").warn_if_old()

-- No-op unless this is a remote-nvim server; see lua/remote/init.lua
local remote = require "remote"
remote.server_init()
-- Inside a container: its keys and the hand-back to the Neovim it came from
-- (devcontainer/client.lua). Before the theme below, which a brand-new remote
-- doesn't have compiled yet on its first start.
if remote.is_remote then
  require("devcontainer").setup()
end

-- bootstrap lazy and all plugins
local lazypath = vim.fn.stdpath "data" .. "/lazy/lazy.nvim"

if not vim.uv.fs_stat(lazypath) then
  local repo = "https://github.com/folke/lazy.nvim.git"
  local commit
  local lockfile = vim.fn.stdpath "config" .. "/lazy-lock.json"
  local f = io.open(lockfile, "r")
  if f then
    local ok, lock = pcall(vim.json.decode, f:read "*a")
    f:close()
    local c = ok and type(lock) == "table" and lock["lazy.nvim"] and lock["lazy.nvim"].commit
    if type(c) == "string" and #c == 40 and c:match "^%x+$" then
      commit = c
    end
  end
  if commit then
    vim.fn.system { "git", "clone", "--filter=blob:none", "--no-checkout", repo, lazypath }
    vim.fn.system { "git", "-C", lazypath, "checkout", "--quiet", commit }
  else
    vim.fn.system { "git", "clone", "--filter=blob:none", repo, "--branch=stable", lazypath }
  end
end

vim.opt.rtp:prepend(lazypath)

local lazy_config = require "configs.lazy"

-- load plugins
require("lazy").setup({
  {
    "NvChad/NvChad",
    lazy = false,
    branch = "v2.5",
    import = "nvchad.plugins",
  },

  { import = "plugins" },
}, lazy_config)

-- load theme. NvChad compiles it when base46 is installed; on a fresh remote
-- that install step can fail (plugins still arriving), and without the cache
-- this file stops here: no options, autocmds or mappings. So build it now.
-- (also when matugen wrote new colours while Neovim was closed, utils/matugen.lua)
if not vim.uv.fs_stat(vim.g.base46_cache .. "defaults") or require("utils.matugen").stale() then
  pcall(function()
    require("base46").load_all_highlights()
  end)
end
-- A cache that still isn't there must not stop the rest of this file either
for _, part in ipairs { "defaults", "statusline" } do
  local ok, err = pcall(dofile, vim.g.base46_cache .. part)
  if not ok then
    vim.schedule(function()
      vim.notify(
        ("Theme not loaded (%s): %s\nFix: :lua require('base46').load_all_highlights()"):format(part, err),
        vim.log.levels.WARN
      )
    end)
  end
end

require "options"
require "autocmds"

vim.schedule(function()
  require "mappings"
end)
