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
}
