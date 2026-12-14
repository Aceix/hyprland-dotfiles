-- edgy.nvim layout: VS Code's side bar. The left area holds either the
-- Explorer (nvim-tree, with the symbol outline below it when docked there)
-- or Source Control (Neogit status + the GitLens-style
-- panel); utils/git_sidebar.lua keeps the two mutually exclusive and draws
-- the clickable "Explorer | Source Control" tab strip in the top winbar.

-- edgy only sets a string winbar verbatim; the tabs are rendered per redraw
local tabs = "%!v:lua.require'utils.git_sidebar'.winbar()"

return {
  animate = { enabled = false },
  exit_when_last = false,
  close_when_all_hidden = true,

  -- Resizable (mouse or keys below), kept across view switches and restarts
  options = {
    left = {
      size = function()
        return require("utils.git_sidebar").width()
      end,
    },
  },

  wo = {
    winbar = true,
    winfixwidth = true,
    winfixheight = false,
    winpinned = true, -- :only (<leader>wo) keeps the side bar
    -- a heavy accent right edge, like the terminal pane's top rule
    winhighlight = "WinBar:EdgyWinBar,WinBarNC:EdgyWinBarNC,WinSeparator:NvimTreeWinSeparator",
    fillchars = "vert:┃,vertleft:┨,vertright:┠,verthoriz:╂,eob: ",
    spell = false,
    signcolumn = "no",
  },

  -- edgy's default q/<c-q>/Q would shadow Neogit's own keys
  keys = {
    ["q"] = false,
    ["<c-q>"] = false,
    ["Q"] = false,
    -- edgy's <c-w> resize keys are off: its width keys only size the current
    -- window (lost on the next view switch), and any buffer-local <c-w>… key
    -- makes <C-w> (close, vscode_keys.lua) wait 'timeoutlen' in the side bar.
    -- <leader>w> / <leader>w< resize the shared side bar width instead.
    ["<c-w>>"] = false,
    ["<c-w><lt>"] = false,
    ["<c-w>+"] = false,
    ["<c-w>-"] = false,
    ["<c-w>="] = false,
  },

  left = {
    {
      ft = "NvimTree",
      title = "Explorer",
      -- takes whatever the outline below leaves
      wo = { winbar = tabs },
    },
    {
      -- utils/outline_dock.lua: only when docked in the side bar, where it
      -- comes and goes with the Explorer (height resizable, kept across restarts)
      ft = "Outline",
      title = function()
        return "Outline" .. require("utils.outline_dock").button()
      end,
      size = {
        height = function()
          return require("utils.sidebar_split").height "Outline"
        end,
      },
      filter = function()
        return require("utils.outline_dock").dock() == "left"
      end,
    },
    {
      ft = "NeogitStatus",
      title = "Source Control",
      -- takes whatever the panel below leaves
      wo = { winbar = tabs },
    },
    {
      ft = "gitpanel",
      title = function()
        return require("utils.git_panel").title()
      end,
      -- height resizable, kept across restarts (utils/sidebar_split.lua)
      size = {
        height = function()
          return require("utils.sidebar_split").height "gitpanel"
        end,
      },
    },
  },
}
