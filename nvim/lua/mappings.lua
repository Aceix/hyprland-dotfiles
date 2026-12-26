require "nvchad.mappings"

-- NvChad defaults this config doesn't keep: each one either repeats a key
-- defined below or sits inside one of its groups (<leader>r Remote,
-- <leader>d Debugger, <leader>w Windows, <leader>t Terminal). The same goes
-- for the ones NvChad adds per LSP buffer, removed in configs/lspconfig.lua.
-- pcall: a key NvChad itself drops one day must not stop this file.
for _, key in ipairs {
  { "n", "<leader>fo" }, -- <leader>fr
  { "n", "<leader>cm" }, -- <leader>gc
  { "n", "<leader>gt" }, -- <leader>gs
  { { "n", "x" }, "<leader>fm" }, -- <leader>cf
  { "n", "<leader>fw" }, -- <leader>fg
  { "n", "<leader>th" }, -- <leader>ut
  { "n", "<leader>pt" }, -- the terminal pane's tabs
  { "n", "<leader>h" }, -- NvChad's own terminals: utils/term.lua is the terminal here
  { "n", "<leader>v" },
  { { "n", "t" }, "<A-h>" },
  { { "n", "t" }, "<A-v>" },
  { { "n", "t" }, "<A-i>" },
  { "n", "<leader>rn" }, -- relative numbers are always on (autocmds.lua)
  { "n", "<leader>ds" }, -- <leader>cdl
  { { "n", "v" }, "<leader>/" }, -- gcc / gc
  { "n", "<leader>wk" }, -- <leader>wK shows every key
} do
  pcall(vim.keymap.del, key[1], key[2])
end

local map = vim.keymap.set
local call = require "utils.call"

-- <Esc> dismisses the newest important alert (utils/alert.lua), else clears
-- the multi-cursors (:h multicursor) when there are any, else the search
-- highlight. NvChad's <C-l> (window right) hides the native clear key.
local MC = vim.api.nvim_create_namespace "nvim.multicursor"
map("n", "<Esc>", function()
  if package.loaded["utils.alert"] and require("utils.alert").dismiss() then
    return
  elseif #vim.api.nvim_buf_get_extmarks(0, MC, 0, -1, { limit = 1 }) > 0 then
    vim.api.nvim_buf_clear_namespace(0, MC, 0, -1)
  else
    vim.cmd.nohlsearch()
  end
end, { desc = "Clear cursors / search highlight" })

-- NvChad's Explorer keys, through the side bar like <C-b> (utils/git_sidebar.lua),
-- so Explorer and Source Control keep sharing their one slot
map("n", "<C-n>", call("utils.git_sidebar", "toggle"), { desc = "Toggle Sidebar" })
map("n", "<leader>e", call("utils.git_sidebar", "show", "explorer"), { desc = "Show Explorer" })

-- Tab / Shift+Tab as in VS Code: they indent / outdent a selection (and the
-- current line while typing, see plugins/blink.lua) and never switch tabs;
-- that's <C-Tab> / <C-S-Tab> below. In Normal mode they're a no-op, overriding
-- NvChad's next/prev buffer. <Nop> rather than unmapping: most terminals send
-- Tab as <C-i>, which would otherwise jump forward in the jumplist.
-- ... except onto Copilot's next-edit suggestion when one is showing: jump to
-- it, then apply it (plugins/sidekick.lua)
map("n", "<Tab>", function()
  if package.loaded.sidekick and not vim.b.restricted_readonly then
    require("sidekick").nes_jump_or_apply()
  end
end, { desc = "Next Edit Suggestion: Jump / Apply" })
map("n", "<S-Tab>", "<Nop>", { desc = "Nothing (VS Code)" })
map("v", "<Tab>", ">gv", { desc = "Indent selection right" })
map("v", "<S-Tab>", "<gv", { desc = "Indent selection left" })

map("n", "<leader>uz", call("utils.diff_zen", "toggle"), { desc = "Toggle Zen Mode" })

-- === VS Code-style selection & word motion ================================
-- Plain <S-arrow> keys are intentionally NOT mapped here: Neovim's built-in
-- `keymodel=startsel` (set in lua/options.lua) already makes them start a
-- charwise Visual selection and keep extending it while Shift is held, from
-- normal, visual and insert mode. Remapping them would break that.

-- Ctrl+<arrow> = word motion (b / w), matching insert mode, in normal & visual.
map({ "n", "x" }, "<C-Left>", "b", { desc = "Word left" })
map({ "n", "x" }, "<C-Right>", "w", { desc = "Word right" })

-- Ctrl+Shift+<arrow> = extend the selection one word at a time (VS Code).
-- If a selection is already active, just move its active end; otherwise open a
-- charwise Visual selection first. (Needs a terminal that reports C-S-arrow,
-- e.g. the kitty keyboard protocol.)
local function word_extend(motion)
  return function()
    if vim.fn.mode():find "^[vV\22sS\19]" then
      return motion
    end
    return "v" .. motion
  end
end
map({ "n", "x" }, "<C-S-Left>", word_extend "b", { expr = true, desc = "Select word left" })
map({ "n", "x" }, "<C-S-Right>", word_extend "e", { expr = true, desc = "Select word right" })
map("i", "<C-S-Left>", "<Esc>vb", { desc = "Select word left" })
map("i", "<C-S-Right>", "<Esc>lve", { desc = "Select word right" })

-- Only in file buffers: quickfix (editable under quicker.nvim), help, ... keep
-- <CR> (jump to the line)
for key, open in pairs { ["<CR>"] = "o", ["<S-CR>"] = "O" } do
  map("n", key, function()
    return vim.bo.buftype == "" and vim.bo.modifiable and open or key
  end, { expr = true, desc = open == "o" and "New line below" or "New line above" })
end

map("n", ";", ":", { desc = "CMD enter command mode" })
map("i", "jk", "<ESC>", { desc = "Leave insert mode" })

-- Bottom terminal pane with tabbed shells, see lua/utils/term.lua
local function term(fn, ...)
  return call("utils.term", fn, ...)
end
map({ "n", "t" }, "<C-`>", term "toggle", { desc = "Terminal Toggle Pane" })
map({ "n", "t" }, "<C-S-`>", term "new", { desc = "Terminal New Tab" })
map({ "n", "t" }, "<C-A-`>", term "toggle_height", { desc = "Maximize Bottom Panel" })
-- <C-Tab> / <C-S-Tab> in a terminal cycle the pane's tabs; see the unified
-- buf_cycle() maps further down (they also handle code buffers).

map("n", "<leader>ut", call("nvchad.themes", "open"), { desc = "Change Theme" })

-- Switch between recent projects (utils/project_picker.lua). (<C-o> is Vim's
-- "jump back" again.)
map("n", "<leader>fp", call("utils.project_picker", "switch_project"), { desc = "Switch Project" })

-- <C-Tab> / <C-S-Tab>: cycle forward / backward, mode-aware by buffer type.
--   * terminal / Problems -> cycle the bottom panel's tabs (utils.term)
--   * anything else    -> VS Code's tab switcher popup, most recently used first
--                         (utils.buf_mru; required now so it records from startup)
-- The buftype check is what stops a code buffer being loaded into the terminal
-- pane when it's focused in Normal mode.
local buf_mru = require "utils.buf_mru"
local function buf_cycle(dir)
  if require("utils.term").is_panel_win(vim.api.nvim_get_current_win()) then
    require("utils.term").cycle(dir)
  else
    buf_mru.cycle(dir)
  end
end
map({ "n", "t", "i", "v" }, "<C-Tab>", function()
  buf_cycle(1)
end, { desc = "Next buffer / terminal tab" })
map({ "n", "t", "i", "v" }, "<C-S-Tab>", function()
  buf_cycle(-1)
end, { desc = "Prev buffer / terminal tab" })

-- tabufline switches the *current* window's buffer, so clicking a tab (or
-- <C-1..9>, next/prev) from the terminal pane or a panel (nvim-tree, outline,
-- Trouble, ...) opened the file in there. Hop to a code window first.
do
  local tl = require "nvchad.tabufline"
  for _, name in ipairs { "goto_buf", "next", "prev" } do
    local switch = tl[name]
    tl[name] = function(...)
      require("utils.win").focus_code_win { create = true }
      return switch(...)
    end
  end

  -- close_buffer picks its branch from the *current* buffer, so closing a
  -- tab (its ✕, <leader>x) while the Explorer had focus wiped the file and
  -- closed its window instead, the Explorer taking the whole screen. Close
  -- it from the window showing it.
  local close = tl.close_buffer
  tl.close_buffer = function(bufnr)
    bufnr = bufnr or vim.api.nvim_get_current_buf()
    local win = vim.fn.bufwinid(bufnr)
    if win ~= -1 and win ~= vim.api.nvim_get_current_win() then
      return vim.api.nvim_win_call(win, function()
        return close(bufnr)
      end)
    end
    return close(bufnr)
  end
end

-- Right-click on nvim-tree opens VS Code's Explorer context menu
-- (utils/tree_menu.lua); anywhere else keeps the normal right-click. Global
-- rather than buffer-local because it's the clicked window that counts, not
-- the current one. utils/test_gutter.lua replaces this once neotest loads and
-- falls back to it off the gutter.
map("n", "<RightMouse>", call("utils.tree_menu", "right_click"), { expr = true, desc = "Context menu" })

-- The Explorer skips auto-revealing dependency/outside files (configs/nvim-tree.lua);
-- this reveals the current file regardless
map("n", "<leader>E", function()
  require("nvim-tree.api").tree.find_file { open = true, focus = true }
end, { desc = "Reveal file in Explorer" })

-- Open file finder by pressing leader twice
map("n", "<leader><leader>", "<cmd>Telescope find_files<cr>", { desc = "Telescope Find Files" })

-- Window navigation (Ctrl+Alt+arrows)
map("n", "<CA-Left>", "<C-w>h", { desc = "Window move left" })
map("n", "<CA-Down>", "<C-w>j", { desc = "Window move down" })
map("n", "<CA-Up>", "<C-w>k", { desc = "Window move up" })
map("n", "<CA-Right>", "<C-w>l", { desc = "Window move right" })

-- Jump backward/forward in code navigation history (Jump list)
map("n", "<A-Left>", "<C-o>", { desc = "Jump backward in code history" })
map("n", "<A-Right>", "<C-i>", { desc = "Jump forward in code history" })

-- Swap lines with Alt+Up/Down
map("n", "<A-Up>", "<cmd>m .-2<CR>==", { desc = "Swap line up" })
map("n", "<A-Down>", "<cmd>m .+1<CR>==", { desc = "Swap line down" })
map("i", "<A-Up>", "<Esc><cmd>m .-2<CR>==gi", { desc = "Swap line up" })
map("i", "<A-Down>", "<Esc><cmd>m .+1<CR>==gi", { desc = "Swap line down" })

-- Git shortcuts
map("n", "<leader>gs", "<cmd> Telescope git_status <CR>", { desc = "Git status" })

map("n", "<leader>gh", "<cmd> Gitsigns stage_hunk <CR>", { desc = "Stage current hunk" })
-- (gitsigns' stage_hunk on a staged hunk unstages it; undo_stage_hunk is deprecated)
map("n", "<leader>gu", "<cmd>Gitsigns stage_hunk<CR>", { desc = "Unstage hunk (cursor on a staged hunk)" })
map("n", "<leader>gr", "<cmd> Gitsigns reset_hunk <CR>", { desc = "Reset current hunk" })
map("n", "<leader>gp", "<cmd> Gitsigns preview_hunk <CR>", { desc = "Preview hunk float" })

map("n", "<leader>gb", "<cmd> Gitsigns toggle_current_line_blame <CR>", { desc = "Toggle inline line blame" })
map("n", "<leader>gc", "<cmd> Telescope git_commits <CR>", { desc = "Fuzzy view commits" })
map("n", "<leader>gd", "<cmd> DiffviewOpen <CR>", { desc = "Open split branch diff" })
map("n", "<leader>gx", "<cmd> DiffviewClose <CR>", { desc = "Exit split branch diff" })

-- Source Control sidebar (utils/git_sidebar.lua) and GitLens-style extras
local function host(fn, opts)
  return call("utils.git_host", fn, opts)
end

map("n", "<leader>gg", call("utils.git_sidebar", "show", "scm"), { desc = "Source Control sidebar" })
map("n", "<leader>gC", "<cmd>Neogit commit<CR>", { desc = "Commit…" })
map("n", "<leader>gf", "<cmd>DiffviewFileHistory %<CR>", { desc = "File history" })
map("x", "<leader>gf", ":DiffviewFileHistory<CR>", { desc = "Line history (selection)" })
map("n", "<leader>gB", call("gitsigns", "blame_line", { full = true }), { desc = "Blame hover (commit details)" })
map("n", "<leader>gl", "<cmd>Gitsigns blame<CR>", { desc = "Blame panel (whole file)" })
map("n", "<leader>gi", "<cmd>Gitsigns preview_hunk_inline<CR>", { desc = "Peek change inline" })
map("n", "<leader>gw", "<cmd>Gitsigns toggle_word_diff<CR>", { desc = "Toggle word diff" })
map("n", "<leader>gS", host "sync", { desc = "Sync (pull --rebase, push)" })
map("n", "<leader>gF", call("utils.git_autofetch", "fetch"), { desc = "Fetch now" })
map({ "n", "x" }, "<leader>go", host("browse", { what = "file" }), { desc = "Open on remote (file / lines)" })
map({ "n", "x" }, "<leader>gy", host("browse", { what = "permalink", copy = true }), { desc = "Copy permalink" })
map("n", "<leader>gP", host "pull_requests", { desc = "Pull / merge requests" })
map("n", "<leader>gN", host "create_pr", { desc = "Create pull / merge request" })
map("n", "<leader>gR", host "review", { desc = "Review current PR / MR" })
map("n", "<leader>gI", host "issues", { desc = "Issues" })

-- Visual Mode Git Mappings
map("v", "<leader>gh", function()
  require("gitsigns").stage_hunk { vim.fn.line ".", vim.fn.line "v" }
end, { desc = "Stage highlighted lines" })
map("v", "<leader>gr", function()
  require("gitsigns").reset_hunk { vim.fn.line ".", vim.fn.line "v" }
end, { desc = "Reset highlighted lines" })

-- Terminal pane (keyboard fallbacks for <C-`> / <C-S-`>, which need a terminal
-- emulator that speaks the kitty keyboard protocol to distinguish the two)
map("n", "<leader>tt", term "toggle", { desc = "Terminal Toggle Pane" })
map("n", "<leader>tn", term "new", { desc = "Terminal New Tab" })
map("n", "<leader>t]", term("cycle", 1), { desc = "Terminal Next Tab" })
map("n", "<leader>t[", term("cycle", -1), { desc = "Terminal Prev Tab" })
map("n", "<leader>tx", term "close", { desc = "Terminal Close Tab" })
map("n", "<leader>tz", term "toggle_height", { desc = "Maximize Bottom Panel" })

-- Code / LSP Actions (<leader>c)
-- Refactoring & Actions
-- (also F2 and <C-.> in vscode_keys.lua)
local function code_action()
  require("tiny-code-action").code_action()
end
-- Live preview of the rename in every occurrence (inc-rename.nvim)
local function rename()
  require "inc_rename" -- loaded now: the preview needs the real command
  return ":IncRename " .. vim.fn.expand "<cword>"
end
map({ "n", "v" }, "<leader>ca", code_action, { desc = "Code Action" })
map("n", "<leader>cr", rename, { expr = true, desc = "Rename Symbol" })
map("n", "<leader>cl", vim.lsp.codelens.run, { desc = "Run Code Lens" })
map(
  { "n", "v" },
  "<leader>cf",
  require("utils.trust").guard(call("conform", "format", { lsp_format = "fallback" })),
  { desc = "Format Code" }
)

-- Symbols (<leader>co / <leader>cO, the outline, are in plugins/outline.lua)
map("n", "<leader>cs", "<cmd>Telescope lsp_document_symbols<cr>", { desc = "Document Symbols" })
map("n", "<leader>cS", "<cmd>Telescope lsp_dynamic_workspace_symbols<cr>", { desc = "Workspace Symbols" })

-- Navigation, Definitions & References
map("n", "<leader>cp", "<cmd>Telescope lsp_definitions<cr>", { desc = "Go to Definition" })
map("n", "<leader>cD", vim.lsp.buf.declaration, { desc = "Go to Declaration" })
map("n", "<leader>ci", "<cmd>Telescope lsp_implementations<cr>", { desc = "Go to Implementation" })
map("n", "<leader>ct", "<cmd>Telescope lsp_type_definitions<cr>", { desc = "Type Definition" })
map("n", "<leader>cR", "<cmd>Telescope lsp_references<cr>", { desc = "View References" })

-- Type Hierarchy (into the bottom panel's list)
map("n", "<leader>cy", function()
  vim.lsp.buf.typehierarchy "subtypes"
end, { desc = "Type Hierarchy (Subtypes)" })
map("n", "<leader>cY", function()
  vim.lsp.buf.typehierarchy "supertypes"
end, { desc = "Type Hierarchy (Supertypes)" })

-- Call Hierarchy
map("n", "<leader>cc", "<cmd>Telescope lsp_incoming_calls<cr>", { desc = "Call Hierarchy (Incoming)" })
map("n", "<leader>cC", "<cmd>Telescope lsp_outgoing_calls<cr>", { desc = "Caller Hierarchy (Outgoing)" })

-- Hover & Diagnostics
-- The line's diagnostics in a box the cursor moves into, closed by q / <Esc>
-- (utils/float_focus.lua, like the hover)
local function diagnostic_float()
  local _, win = vim.diagnostic.open_float()
  require("utils.float_focus").enter(win)
end

map("n", "<leader>ch", call("utils.float_focus", "hover"), { desc = "Hover Documentation" })
map("n", "K", call("utils.float_focus", "hover"), { desc = "Hover Documentation" })
map("n", "<leader>ck", vim.lsp.buf.signature_help, { desc = "Signature Help" })
map("n", "<leader>ce", diagnostic_float, { desc = "Line Diagnostics Float" })
map("n", "<leader>cq", vim.diagnostic.setqflist, { desc = "Diagnostics Quickfix List" })

-- File & Navigation Pickers (<leader>f)
map("n", "<leader>ff", "<cmd>Telescope find_files<cr>", { desc = "Find Files" })
map("n", "<leader>fg", "<cmd>Telescope live_grep<cr>", { desc = "Live Grep (Text Search)" })
map("n", "<leader>fb", "<cmd>Telescope buffers<cr>", { desc = "Open Buffers" })
map("n", "<leader>fr", "<cmd>Telescope oldfiles<cr>", { desc = "Recent Files" })
map("n", "<leader>fh", "<cmd>Telescope help_tags<cr>", { desc = "Help Tags" })

-- Search & Replace (<leader>s)
map("n", "<leader>sr", "<cmd>GrugFar<cr>", { desc = "Search & Replace Project" })
map("n", "<leader>sw", function()
  require("grug-far").open { prefills = { search = vim.fn.expand "<cword>" } }
end, { desc = "Search Current Word" })

-- Diagnostics & Trouble (<leader>cd & [d / ]d)
map("n", "<leader>cdd", "<cmd>Trouble diagnostics toggle<cr>", { desc = "Diagnostics Panel (Trouble)" })
map("n", "<leader>cdb", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>", { desc = "Buffer Diagnostics (Trouble)" })
map("n", "<leader>cdl", "<cmd>Trouble loclist toggle<cr>", { desc = "Location List (Trouble)" })
map("n", "<leader>cdq", "<cmd>Trouble qflist toggle<cr>", { desc = "Quickfix List (Trouble)" })
map("n", "gl", diagnostic_float, { desc = "Open floating diagnostic message" })
map("n", "[d", function()
  vim.diagnostic.jump { count = -vim.v.count1, float = true }
end, { desc = "Previous Diagnostic" })
map("n", "]d", function()
  vim.diagnostic.jump { count = vim.v.count1, float = true }
end, { desc = "Next Diagnostic" })

-- ]] / [[ jump to the next / previous use of the symbol under the cursor
-- (snacks.words, plugins/snacks.lua), in buffers whose language server finds
-- them. Set again after each ftplugin, as many (lua, python, go, rust, ...)
-- map ]] / [[ themselves.
local function words_keys(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if #vim.lsp.get_clients { bufnr = buf, method = "textDocument/documentHighlight" } == 0 then
    return
  end
  for lhs, dir in pairs { ["]]"] = 1, ["[["] = -1 } do
    map("n", lhs, function()
      require("snacks").words.jump(dir * vim.v.count1)
    end, { buffer = buf, desc = dir > 0 and "Next Reference" or "Previous Reference" })
  end
end
local words_group = vim.api.nvim_create_augroup("WordsKeys", { clear = true })
vim.api.nvim_create_autocmd("LspAttach", {
  group = words_group,
  callback = function(ev)
    words_keys(ev.buf)
  end,
})
vim.api.nvim_create_autocmd("FileType", {
  group = words_group,
  callback = function(ev)
    vim.schedule(function()
      words_keys(ev.buf)
    end)
  end,
})

-- UI Layout & Toggles (<leader>u)
map("n", "<leader>uW", "<cmd>Twilight<cr>", { desc = "Toggle Twilight Dimming" })

-- Bottom panel tabs (<leader>uB): each list, opened (with a tab) if it has
-- none yet, and the terminal (utils/term.lua)
local term = require "utils.term"
for key, mode in pairs {
  p = "diagnostics",
  q = "qflist",
  l = "loclist",
  r = "lsp_references",
  d = "lsp_definitions",
  i = "lsp_implementations",
  y = "lsp_type_definitions",
  c = "lsp_incoming_calls",
  C = "lsp_outgoing_calls",
  t = "todo",
} do
  map("n", "<leader>uB" .. key, function()
    term.open_list(mode)
  end, { desc = term.list_name(mode) })
end
map("n", "<leader>uBT", term.open_terminal, { desc = "Terminal" })
map("n", "<leader>uw", "<cmd>set wrap!<cr>", { desc = "Toggle Line Wrap" })
map("n", "<leader>uT", call("configs.transparency", "toggle"), { desc = "Toggle Transparency/Opaque" })
map("n", "<leader>uf", call("utils.autoresize", "toggle"), { desc = "Toggle Window Auto-Resize" })
map("n", "<leader>um", call("utils.maximize", "toggle"), { desc = "Maximize Split Window" })
map("n", "<leader>ui", call("utils.svg_preview", "toggle"), { desc = "Toggle SVG Code/Preview" })
map("n", "<leader>un", call("utils.messages", "show"), { desc = "Show All Messages" })
map("n", "<leader>uL", call("utils.layout_menu", "open"), { desc = "Customize Layout" })
-- On/off switches (utils/toggle.lua): <leader>u + key
require("utils.toggle").setup(require "configs.toggles")

-- Undo history as a tree (built into Neovim 0.12); per-save snapshots are
-- <leader>fH (plugins/file-history.lua)
map("n", "<leader>uu", function()
  vim.cmd.packadd "nvim.undotree"
  vim.cmd.Undotree()
end, { desc = "Undo Tree" })

-- Scratch buffers, one per project and filetype, kept between sessions
map("n", "<leader>.", function()
  Snacks.scratch()
end, { desc = "Scratch Buffer" })
map("n", "<leader>S", function()
  Snacks.scratch.select()
end, { desc = "Scratch Buffers" })

-- VS Code-style shortcuts on top of everything above (toggle in lua/settings.lua)
if require("settings").vscode_keys then
  require "vscode_keys"
end
