-- blink.cmp: base spec from NvChad, plus a VS Code-style behaviour layer

-- Only run in real code buffers (no terminal / pickers / trees / dashboards)
local blocked_buftype = { terminal = true, nofile = true, prompt = true, quickfix = true }

return {
  "saghen/blink.cmp",
  -- A function replaces NvChad's list (a table is added to it), which also
  -- has CmdlineEnter: no use, with completion off there
  event = function()
    return { "InsertEnter" }
  end,
  dependencies = {
    -- blink reads friendly-snippets itself and expands with vim.snippet
    { "L3MON4D3/LuaSnip", enabled = false },
    "rafamadriz/friendly-snippets",
  },
  -- opts is a table -> lazy deep-merges it on top of NvChad's blink config
  opts = {
    -- (`vim.b.completion = false` still switches single buffers off)
    enabled = function()
      return not blocked_buftype[vim.bo.buftype] and not vim.b.restricted_readonly
    end,

    snippets = { preset = "default" },

    -- Parameter hints while typing a call; replaces NvChad's (chadrc.lua)
    signature = { enabled = true, window = { border = "single" } },

    -- No completion on the `:` command line either
    cmdline = { enabled = false },

    -- Tables and columns of the connected database (plugins/dadbod.lua)
    sources = {
      per_filetype = { sql = { "snippets", "dadbod", "buffer" } },
      providers = { dadbod = { name = "Dadbod", module = "vim_dadbod_completion.blink" } },
    },

    completion = {
      list = {
        selection = {
          -- VS Code: show the menu but never auto-highlight the first item
          preselect = false,
          -- don't insert text while cycling; only <CR> commits (SelectBehavior.Select)
          auto_insert = false,
        },
      },
    },

    keymap = {
      -- On top of blink's default preset and NvChad's <CR> (accept)

      -- The preset's <C-y> (accept) would make Ctrl+Y mean two things with
      -- VS Code keys on, where it is redo (vscode_keys.lua); <CR> accepts
      ["<C-y>"] = not require("settings").vscode_keys and { "select_and_accept" } or false,

      -- Stays "cursor up" (NvChad) instead of toggling the signature window
      ["<C-k>"] = false,

      -- Tab / Down cycle forward, Shift-Tab / Up cycle backward. With no
      -- menu or snippet, Tab indents and Shift-Tab outdents the current line
      -- (insert-mode <C-d>), as in VS Code.
      --
      -- Tab, in order: the next menu item once one is highlighted; the
      -- next snippet field; Copilot's next-edit suggestion (jump to it,
      -- then apply it); the menu's first item; indent.
      ["<Tab>"] = {
        function(cmp)
          if cmp.is_menu_visible() and cmp.get_selected_item() then
            return cmp.select_next()
          end
        end,
        "snippet_forward",
        function()
          return package.loaded.sidekick ~= nil and require("sidekick").nes_jump_or_apply()
        end,
        "select_next",
        "fallback",
      },
      ["<S-Tab>"] = {
        "select_prev",
        "snippet_backward",
        function()
          -- "i": ahead of any typeahead, so it's still in Insert mode
          vim.api.nvim_feedkeys(vim.keycode "<C-d>", "ni", false)
          return true
        end,
      },
    },
  },
}
