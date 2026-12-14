-- The <leader>u on/off switches, see utils/toggle.lua. Two kinds of row:
--   toggle.flag(key, name, var, default, on_change?)  a remembered vim.g flag
--   { key, name, get, set, persist?, default? }       anything else
-- `get`, and a remembered row's `set` / `on_change`, run at startup and every
-- time <leader>u opens, so none may require() a lazy-loaded plugin.
local toggle = require "utils.toggle"

-- A loaded plugin's module, or nil: never loads it
local function loaded(mod)
  return package.loaded[mod]
end

-- Calls `fn(buf)` for every loaded buffer
local function each_buffer(fn)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      fn(buf)
    end
  end
end

return {
  {
    "h",
    "Inlay Hints (buffer)",
    get = function()
      return vim.lsp.inlay_hint.is_enabled { bufnr = 0 }
    end,
    set = function(on)
      vim.lsp.inlay_hint.enable(on, { bufnr = 0 })
    end,
  },
  {
    "s",
    "Secret Masking",
    get = function()
      local camouflage = loaded "camouflage"
      return camouflage == nil or camouflage.is_enabled()
    end,
    set = function(on)
      require("camouflage")[on and "enable" or "disable"]()
    end,
  },

  -- Formatting is manual (<leader>cf); this formats on every save instead
  toggle.flag("F", "Format on Save", "format_on_save", false, function(on)
    local group = vim.api.nvim_create_augroup("FormatOnSave", { clear = true })
    if on then
      vim.api.nvim_create_autocmd("BufWritePre", {
        group = group,
        callback = function(ev)
          if not vim.b[ev.buf].bigfile then
            require("conform").format { bufnr = ev.buf, lsp_format = "fallback", timeout_ms = 1500 }
          end
        end,
      })
    end
  end),

  -- Error Lens-style messages (plugins/tiny-inline-diagnostic.lua); off =
  -- NvChad's plain virtual text
  toggle.flag("d", "Inline Diagnostics", "inline_diagnostics", true, function(on)
    vim.diagnostic.config { virtual_text = not on and { prefix = "" } or false }
    local diag = loaded "tiny-inline-diagnostic"
    if diag then
      diag[on and "enable" or "disable"]()
    end
  end),

  -- Reference counts, "run test", ... above declarations; <leader>cl runs one
  {
    "l",
    "Code Lens",
    persist = true,
    default = false,
    get = function()
      return vim.lsp.codelens.is_enabled()
    end,
    set = function(on)
      vim.lsp.codelens.enable(on)
    end,
  },

  -- Copilot's next-edit suggestions (plugins/sidekick.lua): sidekick reads the
  -- flag before every request
  toggle.flag("N", "Next Edit Suggestions", "sidekick_nes", true, function(on)
    local nes = loaded "sidekick.nes"
    if nes and not on then
      nes.clear()
    end
  end),

  -- Neovim's message + command-line UI (:h ui2, options.lua turns it on)
  toggle.flag("U", "Native Message UI (ui2)", "ui2", true, function(on)
    require("vim._core.ui2").enable { enable = on }
  end),

  -- Visual aids. The flags are for new buffers (plugins/rainbow-delimiters.lua,
  -- plugins/csvview.lua); on_change catches up the open ones.
  toggle.flag("r", "Rainbow Brackets", "rainbow_brackets", true, function(on)
    local rainbow = loaded "rainbow-delimiters"
    if rainbow then
      each_buffer(function(buf)
        if vim.bo[buf].buftype == "" then
          rainbow[on and "enable" or "disable"](buf)
        end
      end)
    end
  end),
  toggle.flag("v", "CSV Table View", "csv_view", true, function(on)
    local csvview = loaded "csvview"
    if csvview then
      each_buffer(function(buf)
        local ft = vim.bo[buf].filetype
        if (ft == "csv" or ft == "tsv") and csvview.is_enabled(buf) ~= on then
          csvview[on and "enable" or "disable"](buf)
        end
      end)
    end
  end),
  -- Color swatches next to CSS / Tailwind colors (the language server's)
  {
    "C",
    "Color Swatches",
    persist = true,
    default = true,
    get = function()
      return vim.lsp.document_color.is_enabled()
    end,
    set = function(on)
      vim.lsp.document_color.enable(on)
    end,
  },
  -- The current block drawn as an outline (╭─ │ ╰─>) rather than a plain
  -- guide line (plugins/snacks.lua); for this session
  {
    "b",
    "Block Outline",
    get = function()
      return Snacks.config.indent.chunk.enabled
    end,
    set = function(on)
      Snacks.config.indent.chunk.enabled = on
      -- snacks.indent reads its config when enabled
      Snacks.indent.disable()
      Snacks.indent.enable()
    end,
  },
  -- Loads hardtime.nvim the first time it's switched on, and from then on at
  -- startup while it stays on
  toggle.flag("H", "Habit Hints (hardtime)", "hardtime", false, function(on)
    local hardtime = loaded "hardtime"
    if hardtime then
      hardtime[on and "enable" or "disable"]()
    elseif on then
      -- Loading it is enough: its setup (deferred by the plugin) enables it
      -- from opts.enabled. Enabling now would map keys with its defaults,
      -- arrows disabled, before our options are merged in.
      require "hardtime"
    end
  end),

  -- Spelling hints in code, comments and strings (typos-lsp); off by default
  {
    "S",
    "Spelling Suggestions",
    persist = true,
    default = false,
    get = function()
      return vim.lsp.is_enabled "typos_lsp"
    end,
    set = function(on)
      -- (on: attaches to the open buffers too; off: stops its clients)
      vim.lsp.enable("typos_lsp", on)
    end,
  },

  -- Off by default; while on, every file buffer opens it (autocmds.lua).
  -- Switching on re-runs that autocmd for the current buffer, so the map only
  -- opens (and mini.map only loads) over a real file
  toggle.flag("M", "Minimap", "minimap_auto_open", false, function(on)
    if on then
      pcall(vim.api.nvim_exec_autocmds, "BufEnter", { group = "MiniMapAutoOpen", buf = 0 })
    elseif loaded "mini.map" then
      require("mini.map").close()
    end
  end),

  {
    "c",
    "Sticky Scroll",
    get = function()
      local context = loaded "treesitter-context"
      return context ~= nil and context.enabled()
    end,
    set = function(on)
      require("treesitter-context")[on and "enable" or "disable"]()
    end,
  },
}
