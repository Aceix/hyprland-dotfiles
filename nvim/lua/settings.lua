-- Personal feature flags. Restart Neovim after changing one.
return {
  -- true: VS Code shortcuts (lua/vscode_keys.lua), including multi-cursor keys
  -- on Neovim's native cursors, and the key reshuffles they need in neoscroll
  -- and dap. false: plain Vim/NvChad keys only. The terminal's side of this lives
  -- in ~/.config/kitty/vscode-keys.conf and ~/.config/ghostty/vscode-keys.ghostty
  -- (comment the include / config-file line out to undo).
  vscode_keys = true,

  -- true: fetch the current repo in the background every 3 minutes, like
  -- VS Code's git.autofetch (lua/utils/git_autofetch.lua).
  git_autofetch = true,

  -- The oldest Neovim this config is written for. An older one starts anyway
  -- but shows one sticky warning (utils/nvim_version.lua); remotes are
  -- offered this machine's version on connect (remote/version.lua). Raise it
  -- when the config starts using a newer Neovim's features.
  min_nvim = "0.13.0",
}
