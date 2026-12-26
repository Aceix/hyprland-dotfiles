-- Fixes secret masking (camouflage.nvim) in git diff mode and keeps masking
-- strictly restricted to the secret files configured in plugins/camouflage.lua.
local M = {}

local Win = require "utils.win"

local NEOGIT_FTS = {
  NeogitStatus = true,
  NeogitCommitView = true,
  NeogitDiffView = true,
}

local NEOGIT_KINDS = {
  "modified",
  "new file",
  "deleted file",
  "deleted",
  "added",
  "renamed",
  "copied",
  "updated",
  "changed",
  "unmerged",
}

local installed = false
local gitsigns_patched = false
local reveal_wrapped = false

--- Strip virtual git URI prefixes so root-level revision buffers match file
--- patterns (e.g. `gitsigns:///repo/.git//:0:.env.local` -> `.env.local`).
---@param name string|nil
---@return string|nil
function M.real_path(name)
  if not name or name == "" then
    return nil
  end
  local gs = name:match "^gitsigns[^:]*://.-//:?[^/:]*:(.+)$"
  return gs or name
end

--- Re-apply camouflage decorations to a buffer if it is valid and supported.
---@param buf integer
---@param force? boolean re-parse even when unchanged according to camouflage
function M.refresh_buf(buf, force)
  if not (vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf)) then
    return
  end
  local config = require "camouflage.config"
  local parsers = require "camouflage.parsers"
  local name = vim.api.nvim_buf_get_name(buf)
  if not config.is_enabled_for_buffer(buf) or name == "" or not parsers.is_supported(name) then
    return
  end
  local core = require "camouflage.core"
  if not force and core.is_up_to_date(buf) then
    core.refresh_windows(buf)
    return
  end
  require("camouflage.state").init_buffer(buf)
  core.apply_decorations(buf)
end

-- Find a secret value on a single line (also catches `.netrc` `password <val>`).
---@param line string
---@return integer|nil col 0-indexed byte column
---@return string|nil value
local function find_line_value(line)
  local col, val = require("camouflage.linemask").find_value(line)
  if col then
    return col, val
  end
  local pcol, pval = line:match "%f[%w]password%s+()(%S+)"
  if pcol then
    return pcol - 1, pval
  end
  return nil, nil
end

---@param line string
---@param cfg table
---@return string|nil
local function mask_line_text(line, cfg)
  local col, val = find_line_value(line)
  if not col or not val then
    return nil
  end
  local mask = require("camouflage.styles").generate_hidden_text(cfg.style, vim.fn.strdisplaywidth(val), val, cfg)
  return line:sub(1, col) .. mask .. line:sub(col + #val + 1)
end

-- Remove unused built-in parsers and clear file_patterns/filetypes on kept ones
-- so camouflage never falls back to masking JSON/YAML/TOML/shell/etc.
local function restrict_parsers(opts)
  local parsers = require "camouflage.parsers"
  local keep = {}
  for _, pat in ipairs((opts and opts.patterns) or {}) do
    if pat.parser then
      keep[pat.parser] = true
    end
  end
  for _, entry in ipairs(parsers.list()) do
    if not keep[entry.name] then
      parsers.unregister(entry.name)
    else
      entry.file_patterns = nil
      entry.filetypes = nil
    end
  end
  parsers.clear_cache()
  require("camouflage.autocmds").setup()
end

-- Extend camouflage's unified diff integration to handle:
--   * deleted secret files (`+++ /dev/null` must not reset the header state)
--   * Neogit status / commit / diff buffers and their file headers
--   * combined merge diff prefixes (`++`, `--`, `+-`, `-+`, ` +`, ` -`)
--   * `.netrc` `password <val>` rows
local function patch_diff_integration()
  local diff = require "camouflage.integrations.diff"
  local parsers = require "camouflage.parsers"
  local orig_is_diff = diff.is_diff_buffer
  local orig_on_win = diff.on_win
  local active_neogit = false

  diff.is_diff_buffer = function(bufnr)
    return orig_is_diff(bufnr) or NEOGIT_FTS[vim.bo[bufnr].filetype] == true
  end

  diff.on_win = function(bufnr, topline)
    active_neogit = NEOGIT_FTS[vim.bo[bufnr].filetype] == true
    return orig_on_win(bufnr, topline)
  end

  diff.header_file = function(line)
    local git = line:match "^diff %-%-git a/.* b/(.*)$"
    if git then
      return git, true
    end
    if line:match "^diff " then
      return nil, true
    end
    if line:match "^%+%+%+ /dev/null" then
      return nil, false
    end
    local plus = line:match "^%+%+%+ b/(.*)$" or line:match "^%+%+%+ (.*)$"
    if plus then
      return (plus:gsub("\t.*$", "")), true
    end
    if line:match "^%-%-%- /dev/null" then
      return nil, true
    end
    local minus = line:match "^%-%-%- a/(.*)$" or line:match "^%-%-%- (.*)$"
    if minus then
      return (minus:gsub("\t.*$", "")), true
    end
    if active_neogit then
      for _, kind in ipairs(NEOGIT_KINDS) do
        local rest = line:match("^" .. kind .. "%s+(.+)$")
        if rest then
          rest = rest:gsub("%s+$", "")
          local from, to = rest:match "^(.-)%s+%->%s+(.+)$"
          if from and to then
            return (parsers.is_supported(to) and to or from), true
          end
          return rest, true
        end
      end
    end
    return nil, false
  end

  diff.row_value = function(line)
    if line:match "^%+%+%+ " or line:match "^%-%-%- " then
      return nil, nil
    end
    local marker = line:sub(1, 1)
    if marker ~= " " and marker ~= "+" and marker ~= "-" then
      return nil, nil
    end
    local second = line:sub(2, 2)
    local skip = (second == "+" or second == "-") and 2 or 1
    local col, val = find_line_value(line:sub(skip + 1))
    if not col then
      return nil, nil
    end
    return col + skip, val
  end
end

-- Mask gitsigns preview_hunk (<leader>gp) and preview_hunk_inline (<leader>gi)
-- without loading gitsigns eagerly at startup.
local function patch_gitsigns_previews()
  local config = require "camouflage.config"
  local parsers = require "camouflage.parsers"

  local function is_masked_source(bufnr)
    return config.is_enabled_for_buffer(bufnr) and parsers.is_supported(vim.api.nvim_buf_get_name(bufnr))
  end

  require("camouflage.integrations.later").add("gitsigns.hunk_preview", {
    module = "gitsigns.hunk_preview",
    install = function()
      if not package.loaded["gitsigns"] then
        return false
      end
      if gitsigns_patched then
        return true
      end
      local hp = require "gitsigns.hunk_preview"
      local orig_linespec = hp.linespec_for_hunk
      local orig_removed = hp.prepare_removed_hunks

      hp.linespec_for_hunk = function(bufnr, ...)
        local linespec = orig_linespec(bufnr, ...)
        if not is_masked_source(bufnr) then
          return linespec
        end
        local cfg = config.get_for_buffer(bufnr)
        for _, row in ipairs(linespec) do
          for _, chunk in ipairs(row) do
            local text = chunk[1]
            if type(text) == "string" and (text:sub(1, 1) == "-" or text:sub(1, 1) == "+") then
              local masked = mask_line_text(text:sub(2), cfg)
              if masked then
                local new_text = text:sub(1, 1) .. masked
                chunk[1] = new_text
                if type(chunk[2]) == "table" then
                  local clamped = {}
                  for _, m in ipairs(chunk[2]) do
                    if m.end_row == 1 and m.end_col == 0 then
                      clamped[#clamped + 1] = m
                    elseif (m.start_col or 0) < #new_text then
                      local copy = vim.tbl_extend("force", {}, m)
                      if copy.end_col then
                        copy.end_col = math.min(copy.end_col, #new_text)
                      end
                      clamped[#clamped + 1] = copy
                    end
                  end
                  chunk[2] = clamped
                end
              end
            end
          end
        end
        return linespec
      end

      hp.prepare_removed_hunks = function(bufnr, ...)
        local captured = orig_removed(bufnr, ...)
        if not is_masked_source(bufnr) then
          return captured
        end
        local cfg = config.get_for_buffer(bufnr)
        for _, hunk_lines in ipairs(captured) do
          for _, line in ipairs(hunk_lines) do
            local old_len = #line.text
            local masked = mask_line_text(line.text, cfg)
            if masked then
              line.text = masked
              if type(line.layers) == "table" then
                local clamped = {}
                for _, layer in ipairs(line.layers) do
                  if layer.start_col == 0 and layer.end_col > old_len then
                    local copy = vim.tbl_extend("force", {}, layer)
                    copy.end_col = #masked + 1
                    clamped[#clamped + 1] = copy
                  elseif layer.start_col < #masked then
                    local copy = vim.tbl_extend("force", {}, layer)
                    copy.end_col = math.min(copy.end_col, #masked)
                    clamped[#clamped + 1] = copy
                  end
                end
                line.layers = clamped
              end
            end
          end
        end
        return captured
      end

      gitsigns_patched = true
      return true
    end,
  })
end

-- When revealing a secret line (<leader>uR) in a side-by-side diff, reveal
-- the aligned line in the partner diff pane(s) too, and re-mask both on hide.
local function setup_paired_diff_reveal()
  local config = require "camouflage.config"
  local core = require "camouflage.core"
  local state = require "camouflage.state"
  local guard = require "camouflage.guard"
  local reveal = require "camouflage.reveal"

  local partner_bufs = {}

  local function restore_partners()
    if #partner_bufs == 0 then
      return
    end
    local bufs = partner_bufs
    partner_bufs = {}
    for _, pbuf in ipairs(bufs) do
      if vim.api.nvim_buf_is_valid(pbuf) and config.is_enabled_for_buffer(pbuf) then
        core.apply_decorations(pbuf)
      end
    end
  end

  if not reveal_wrapped then
    local orig_hide = reveal.hide
    reveal.hide = function(...)
      orig_hide(...)
      restore_partners()
    end
    reveal_wrapped = true
  end

  require("camouflage").on("after_reveal", function(bufnr, line)
    if not vim.wo[0].diff then
      return
    end
    local cur_win = vim.api.nvim_get_current_win()
    local cur_float = Win.is_float(cur_win)
    local sp = vim.fn.screenpos(cur_win, line, 1)
    if sp.row == 0 then
      return
    end
    local cur_rel = sp.row - vim.api.nvim_win_get_position(cur_win)[1]
    local hl_group = (config.get().reveal or {}).highlight_group or "CamouflageRevealed"
    local seen = {}

    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if w ~= cur_win and vim.wo[w].diff and Win.is_float(w) == cur_float then
        local pbuf = vim.api.nvim_win_get_buf(w)
        if pbuf ~= bufnr and not seen[pbuf] and state.is_buffer_masked(pbuf) then
          local pline = vim.api.nvim_win_get_cursor(w)[1]
          local psp = vim.fn.screenpos(w, pline, 1)
          if psp.row > 0 and (psp.row - vim.api.nvim_win_get_position(w)[1]) == cur_rel then
            local row = pline - 1
            local lines = vim.api.nvim_buf_get_lines(pbuf, 0, -1, false)
            local offsets = core.compute_line_offsets(lines)
            local line_text = lines[row + 1]
            local line_start = offsets[row + 1]
            if line_text and line_start then
              local line_end = line_start + #line_text
              local ranges = {}
              for _, var in ipairs(state.get_variables(pbuf)) do
                if var.start_index then
                  local vend = var.end_index or var.start_index
                  if vend <= var.start_index then
                    vend = var.start_index + #(var.value or "")
                  end
                  local s = math.max(var.start_index, line_start)
                  local e = math.min(vend, line_end)
                  if e > s then
                    local cs, ce = s - line_start, e - line_start
                    if not line_text:sub(cs + 1, ce):match "^%s*$" then
                      ranges[#ranges + 1] = { cs, ce }
                    end
                  end
                end
              end
              if #ranges > 0 then
                pcall(vim.api.nvim_buf_clear_namespace, pbuf, state.namespace, row, row + 1)
                pcall(vim.api.nvim_buf_clear_namespace, pbuf, guard.namespace, row, row + 1)
                for _, r in ipairs(ranges) do
                  pcall(vim.api.nvim_buf_set_extmark, pbuf, state.namespace, row, r[1], {
                    end_row = row,
                    end_col = r[2],
                    hl_group = hl_group,
                    priority = 101,
                  })
                end
                partner_bufs[#partner_bufs + 1] = pbuf
                seen[pbuf] = true
              end
            end
          end
        end
      end
    end
  end)
end

---@param opts? table camouflage opts from lua/plugins/camouflage.lua
function M.setup(opts)
  if installed then
    return
  end
  installed = true

  restrict_parsers(opts)

  local parsers = require "camouflage.parsers"
  local orig_find = parsers.find_parser_for_file
  parsers.find_parser_for_file = function(filename)
    return orig_find(M.real_path(filename) or filename)
  end

  patch_diff_integration()
  patch_gitsigns_previews()
  setup_paired_diff_reveal()

  local group = vim.api.nvim_create_augroup("CamouflageDiff", { clear = true })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "BufReadPost" }, {
    group = group,
    callback = function(ev)
      M.refresh_buf(ev.buf)
    end,
  })
  vim.api.nvim_create_autocmd("OptionSet", {
    group = group,
    pattern = "diff",
    callback = function()
      if vim.wo.diff then
        for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.wo[w].diff then
            M.refresh_buf(vim.api.nvim_win_get_buf(w))
          end
        end
      end
    end,
  })

  -- Catch windows already visible when camouflage finishes loading (e.g. `nvim -d a.env b.env`)
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    M.refresh_buf(vim.api.nvim_win_get_buf(w))
  end
end

return M
