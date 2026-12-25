# Neovim config

A VS Code-like Neovim setup built on NvChad: language servers, debugging, tests, git, Copilot suggestions, remote work.

Setup takes about 5 minutes and three commands.

## 1. Install the requirements

macOS:

```sh
brew install neovim git ripgrep fd node
brew install --cask font-jetbrains-mono-nerd-font
```

Linux: install the same tools with your package manager, plus a C compiler (`gcc` or `clang`).

Then check:

```sh
nvim --version    # must be 0.13.0 or newer
```

The minimum is `min_nvim` in `lua/settings.lua`. An older Neovim still starts, but shows a warning and some features fail. Remote hosts are offered your local Neovim version when you connect to them.

Set your terminal's font to the Nerd Font you installed, or icons will show as boxes. Kitty or Ghostty is recommended; the VS Code-style shortcuts need one of them.

## 2. Put this folder in place

If you already have a Neovim config, move it out of the way first:

```sh
mv ~/.config/nvim ~/.config/nvim.backup
mv ~/.local/share/nvim ~/.local/share/nvim.backup
```

Copy this folder to `~/.config/nvim`. When you are done, `~/.config/nvim/init.lua` must exist.

## 3. Install everything

Run these two commands and wait for each to finish:

```sh
nvim --headless "+Lazy! restore" +qa
nvim --headless -c "Lazy! load mason-tool-installer.nvim" -c "MasonToolsInstallSync" -c qa
```

The first installs the plugins (about 1 minute). The second installs the language servers, formatters and debuggers (about 1 minute). Both print a lot of text; that is normal. Expect about 2.5 GB of downloads in `~/.local/share/nvim`.

## 4. Check that it works

```sh
~/.config/nvim/tests/smoke.sh
```

It must end with `0 failed`. It never touches your sessions or settings.

Then open Neovim (`nvim`) and run:

```
:checkhealth utils
```

Errors (red) must be fixed. Warnings (yellow) only tell you which optional tools are missing and what each one is for.

You are done.

## Optional extras

Do these only if you want the feature.

| Feature | What to do |
|---|---|
| Copilot ghost text and next-edit suggestions | Run `:LspCopilotSignIn` once |
| Jupyter REPL (`<leader>N`) | Run `:MoltenSetup` once (needs `python3`) |
| Go, Python, Java, Flutter, PHP, Rust tests and debugging | Install that language's toolchain; `:checkhealth utils` lists what is missing |
| Image previews | `brew install imagemagick` |
| GitHub pull requests and issues | `brew install gh` |
| Colours that follow your wallpaper | See "Wallpaper colours (matugen)" below |

PHP, Rust, shell, Docker and SQL tooling installs itself the first time you open a file of that type. The first open takes up to a minute; after that it is instant.

## First keys to know

The leader key is `Space`. Press it and wait: a menu shows every shortcut.

| Keys | Action |
|---|---|
| `Space Space` | Find a file |
| `Space f g` | Search text in the project |
| `Space f p` | Switch to another project |
| `Ctrl+b` | Toggle the file explorer |
| ``Ctrl+` `` | Toggle the terminal |
| `Space c a` | Code actions |
| `Space c r` | Rename a symbol |
| `Space c f` | Format the file |
| `Space g g` | Source control |
| `Space w` | Window commands (split, move, resize); `Ctrl+w` closes the editor |
| `Space u` | On/off switches (format on save, inline diagnostics, and so on) |

In the Problems panel (`Space c d d`), select a problem, a file or a severity and press `f` to pick a code action for each problem (`Ctrl+s` skips one; closing the picker, `Esc` `Esc`, stops), or `F` to have an AI agent fix them.

## Changing the config

- Personal on/off flags: `lua/settings.lua`.
- Add a plugin: one file in `lua/plugins/`.
- Add a language: one file in `lua/langs/` plus one line in `lua/langs/init.lua`.
- Add an on/off switch: one entry in `lua/configs/toggles.lua`.
- Name a key group in the `Space` menu: one line in `lua/plugins/which-key.lua`.
- After any change, run `tests/smoke.sh`.

Shared helpers live in `lua/utils/`. Use them instead of writing the same thing again:

| Need | Use |
|---|---|
| Run a command in the background | `utils/proc.lua` (`run`) |
| Run git, find a file's repository | `utils/git.lua` (`run`, `buf_root`, `dir_root`) |
| Read or write a file or JSON | `utils/fs.lua` |
| Show a message with a title | `utils/notify.lua` |
| List windows, find one by filetype, close one safely | `utils/win.lua` |
| A key that loads its module only when pressed | `utils/call.lua` |

Remote work (SSH and Dev Containers) is in `lua/remote/` and `lua/devcontainer/`.

## Wallpaper colours (matugen)

Optional. [matugen](https://github.com/InioX/matugen) can generate the editor's colours from your wallpaper.

1. Install `matugen`.
2. Add this to `~/.config/matugen/config.toml`:

   ```toml
   [templates.nvim]
   input_path = "~/.config/nvim/extras/matugen/nvim-base46.lua"
   output_path = "~/.config/nvim/lua/themes/matugen.lua"
   post_hook = "pkill -USR1 nvim"
   ```

3. Run matugen as usual (for example `matugen image <wallpaper>`).

Every open Neovim repaints at once. While `lua/themes/matugen.lua` exists it is the theme; delete that file to go back to the theme set in `lua/chadrc.lua`.

## If something goes wrong

| Problem | Fix |
|---|---|
| Icons show as boxes | Set the terminal font to a Nerd Font |
| A plugin is missing or broken | `:Lazy restore` |
| A language server does not start | `:Mason`, then check the server is installed; `:checkhealth vim.lsp` |
| No syntax colours in a file | `:TSInstallAll` |
| Start over completely | Delete `~/.local/share/nvim` and `~/.local/state/nvim`, then repeat step 3 |

## Credits

Built on [NvChad](https://github.com/NvChad/NvChad), whose starter was inspired by the [LazyVim starter](https://github.com/LazyVim/starter).
