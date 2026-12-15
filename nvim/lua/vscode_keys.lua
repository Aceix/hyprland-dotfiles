-- VS Code-style shortcuts layered on top of the Vim/NvChad keys. Only loaded
-- when settings.vscode_keys is true (see lua/mappings.lua). Vim modes stay;
-- where a VS Code key clashes with a Vim/NvChad default, VS Code wins, except
-- clipboard/undo keys, which only apply in insert and visual mode (normal-mode
-- <C-v>/<C-a>/<C-r> keep their Vim meaning; <C-q> is visual block too).
-- Multi-cursor is Neovim's own (:h multicursor), see its section below; debug
-- F-keys are in plugins/dap.lua.

local map = vim.keymap.set
local call = require "utils.call"
local niv = { "n", "i", "x" }

local function tele(picker, opts)
  return call("telescope.builtin", picker, opts)
end

local function selection()
  return table.concat(vim.fn.getregion(vim.fn.getpos "v", vim.fn.getpos ".", { type = vim.fn.mode() }), "\n")
end

-- NvChad maps normal <C-k> to "window up"; it would make the <C-k><C-i>
-- chord below wait 'timeoutlen'. Ctrl+Alt+Up still moves up a window.
pcall(vim.keymap.del, "n", "<C-k>")

-- === Navigation & LSP =======================================================
map({ "n", "i" }, "<C-p>", tele "find_files", { desc = "Quick Open (files)" })
map(niv, "<C-S-p>", tele "commands", { desc = "Command Palette" })
map(niv, "<F1>", tele "commands", { desc = "Command Palette" })
map("n", "<C-S-f>", tele "live_grep", { desc = "Search in files" })
map("x", "<C-S-f>", function()
  require("telescope.builtin").live_grep { default_text = selection() }
end, { desc = "Search selection in files" })

map("n", "<C-f>", "/", { desc = "Find in file" })
map("i", "<C-f>", "<Esc>/", { desc = "Find in file" })
map("x", "<C-f>", [["zy/\V<C-r>=escape(@z, '/\')<CR><CR>]], { desc = "Find selection in file" })

map("n", "<C-h>", function()
  require("grug-far").open { prefills = { search = vim.fn.expand "<cword>" } }
end, { desc = "Find & Replace" })
map("x", "<C-h>", call("grug-far", "with_visual_selection"), { desc = "Find & Replace selection" })

map({ "n", "i" }, "<C-g>", function()
  vim.ui.input({ prompt = "Go to line[:col]: " }, function(input)
    local line, col = (input or ""):match "^%s*(%d+)%s*:?%s*(%d*)"
    if line then
      line = math.min(tonumber(line), vim.api.nvim_buf_line_count(0))
      vim.api.nvim_win_set_cursor(0, { math.max(line, 1), math.max((tonumber(col) or 1) - 1, 0) })
      vim.cmd "normal! zz"
    end
  end)
end, { desc = "Go to Line" })

map({ "n", "i" }, "<C-S-o>", tele "lsp_document_symbols", { desc = "Go to Symbol in File" })
map("n", "<C-t>", tele "lsp_dynamic_workspace_symbols", { desc = "Go to Symbol in Workspace" })

map(niv, "<F12>", vim.lsp.buf.definition, { desc = "Go to Definition" })
map(niv, "<S-F12>", tele "lsp_references", { desc = "Find All References" })
map(niv, "<C-F12>", tele "lsp_implementations", { desc = "Go to Implementation" })
map("n", "<C-S-b>", "<Cmd>OverseerRun<CR>", { desc = "Run (Build) Task" })
map(niv, "<A-F12>", "<Cmd>Glance definitions<CR>", { desc = "Peek Definition" })
map(niv, "<S-A-F12>", "<Cmd>Glance references<CR>", { desc = "Peek References" })
map("n", "<F2>", "<leader>cr", { remap = true, desc = "Rename Symbol" })
map({ "i", "v" }, "<F2>", "<Esc><leader>cr", { remap = true, desc = "Rename Symbol" })
map(niv, "<C-.>", call("tiny-code-action", "code_action"), { desc = "Quick Fix / Code Action" })
map("n", "<C-k><C-i>", call("utils.float_focus", "hover"), { desc = "Show Hover" })

map("n", "<F8>", function()
  vim.diagnostic.jump { count = 1, float = true }
end, { desc = "Next Problem" })
map("n", "<S-F8>", function()
  vim.diagnostic.jump { count = -1, float = true }
end, { desc = "Previous Problem" })

-- === Editing ================================================================
-- <C-/> under the kitty keyboard protocol (kitty, Ghostty), <C-_> in legacy terminals
local comment = { "<C-/>", "<C-_>" }
map("n", comment, "gcc", { remap = true, desc = "Toggle Line Comment" })
map("x", comment, "gcgv", { remap = true, desc = "Toggle Line Comment" })
map("i", comment, "<Cmd>normal gcc<CR>", { desc = "Toggle Line Comment" })

map("n", "<C-S-k>", '"_dd', { desc = "Delete Line" })
map("i", "<C-S-k>", '<Cmd>normal! "_dd<CR>', { desc = "Delete Line" })
map("x", "<C-S-k>", "<Esc><Cmd>'<,'>delete _<CR>", { desc = "Delete Lines" })

map({ "n", "i" }, "<S-A-Down>", "<Cmd>t.<CR>", { desc = "Copy Line Down" })
map({ "n", "i" }, "<S-A-Up>", "<Cmd>t-1<CR>", { desc = "Copy Line Up" })
map("x", "<S-A-Down>", ":<C-u>'<,'>t'><CR>'[V']", { silent = true, desc = "Copy Lines Down" })
map("x", "<S-A-Up>", ":<C-u>'<,'>t'<-1<CR>'[V']", { silent = true, desc = "Copy Lines Up" })

map("n", "<C-]>", ">>", { desc = "Indent Line" })
map("x", "<C-]>", ">gv", { desc = "Indent Lines" })
map("i", "<C-]>", "<C-t>", { desc = "Indent Line" })

map(niv, "<S-A-f>", call("conform", "format", { lsp_format = "fallback" }), { desc = "Format Document" })

map("n", "<C-CR>", "o", { desc = "Insert Line Below" })
map("i", "<C-CR>", "<C-o>o", { desc = "Insert Line Below" })
map("n", "<C-S-CR>", "O", { desc = "Insert Line Above" })
map("i", "<C-S-CR>", "<C-o>O", { desc = "Insert Line Above" })

-- Clipboard / undo: insert + visual only
map("x", "<C-c>", '"+y', { desc = "Copy" })
map("x", "<C-x>", '"+d', { desc = "Cut" })
map("x", "<C-v>", '"+P', { desc = "Paste" }) -- visual P: replace without yanking
map("i", "<C-c>", function()
  vim.fn.setreg("+", vim.api.nvim_get_current_line(), "l")
end, { desc = "Copy Line" })
map("i", "<C-x>", '<Cmd>normal! "+dd<CR>', { desc = "Cut Line" })
map("i", "<C-v>", "<C-r><C-o>+", { desc = "Paste" })
map("i", "<C-z>", "<Cmd>undo<CR>", { desc = "Undo" })
map("i", "<C-y>", "<Cmd>redo<CR>", { desc = "Redo" })
map({ "i", "x" }, "<C-a>", "<Esc>ggVG", { desc = "Select All" })
-- <C-w> now closes the tab (below); keep a word-delete key while typing
map("i", "<C-BS>", "<C-w>", { desc = "Delete Word Left" })

-- === Multi-cursor (native, :h multicursor) ==================================
-- Cursors are extmarks in the "nvim.multicursor" namespace. A selection is
-- per cursor: `c` (or <BS>) replays the primary's `gn` at every cursor, so
-- Ctrl+D ... then `c` edits every match. Ctrl+Click toggles a cursor, <Esc>
-- clears them (mappings.lua), `u` undoes the edit at all of them at once.
-- Each key works on the primary cursor only: when Neovim replays it at the
-- other cursors (v:cascading), it does nothing.
local MC = vim.api.nvim_create_namespace "nvim.multicursor"

---@param fn fun(): string?
local function primary(fn)
  return function()
    return not vim.v.cascading and fn() or ""
  end
end

-- Search for the word under the cursor (normal) or the selection (visual),
-- unless the search already finds exactly the selection (a repeated Ctrl+D)
local function search_selection()
  if vim.fn.mode() == "n" then
    vim.fn.setreg("/", [[\V\<]] .. vim.fn.escape(vim.fn.expand "<cword>", [[\]]) .. [[\>]])
    return
  end
  local text = selection()
  if vim.fn.match(text, [[^\%(]] .. vim.fn.getreg "/" .. [[\)$]]) ~= 0 then
    vim.fn.setreg("/", [[\V]] .. vim.fn.escape(text, [[\]]):gsub("\n", [[\n]]))
  end
end

map(
  "n",
  "<C-d>",
  primary(function()
    search_selection()
    return "viw"
  end),
  { expr = true, desc = "Select word (again: add next match)" }
)
map(
  "x",
  "<C-d>",
  primary(function()
    search_selection()
    local v, c = vim.fn.getpos "v", vim.fn.getpos "."
    local start = (v[2] < c[2] or v[2] == c[2] and v[3] < c[3]) and v or c
    vim.api.nvim_buf_set_extmark(0, MC, start[2] - 1, start[3] - 1, {})
    return "<Esc>ngn"
  end),
  { expr = true, desc = "Add cursor at next match" }
)
map(
  "x",
  "<C-S-d>",
  primary(function()
    return "<Esc>ngn"
  end),
  { expr = true, desc = "Skip match" }
)
map(
  { "n", "x" },
  "<C-S-l>",
  primary(function()
    search_selection()
    return (vim.fn.mode() == "n" and "" or "<Esc>") .. "zqngv"
  end),
  { expr = true, desc = "Select all matches" }
)
for key, dir in pairs { ["<C-S-Up>"] = "k", ["<C-S-Down>"] = "j" } do
  map(
    "n",
    key,
    primary(function()
      return "1Q" .. dir
    end),
    { expr = true, desc = "Add cursor " .. (dir == "k" and "above" or "below") }
  )
end

-- Cursor undo: drop the newest cursor and go back to it (reselecting its
-- match). Without cursors it is the smooth half-page scroll
-- (plugins/neoscroll.lua leaves <C-u> to this).
map(
  { "n", "x" },
  "<C-u>",
  primary(function()
    local newest
    for _, m in ipairs(vim.api.nvim_buf_get_extmarks(0, MC, 0, -1, {})) do
      newest = (not newest or m[1] > newest[1]) and m or newest
    end
    if not newest then
      return "<Cmd>lua require('neoscroll').ctrl_u { duration = 250 }<CR>"
    end
    vim.api.nvim_buf_del_extmark(0, MC, newest[1])
    local go = ("<Cmd>call cursor(%d, %d)<CR>"):format(newest[2] + 1, newest[3] + 1)
    return vim.fn.mode() == "n" and go or "<Esc>" .. go .. "gn"
  end),
  { expr = true, desc = "Cursor undo / scroll up" }
)

-- (`c`, not `d`: a Visual `d` isn't replayed at the other cursors)
map("x", "<BS>", '"_c<Esc>', { desc = "Delete selection" })

-- === Layout & tabs ==========================================================
-- One sidebar slot, Explorer or Source Control, as in VS Code's activity bar
-- (utils/git_sidebar.lua). <C-S-g> reaches Neovim because neither kitty nor
-- Ghostty binds ctrl+shift+g by default; the other Ctrl+Shift keys are
-- unbound in ~/.config/kitty/vscode-keys.conf and ~/.config/ghostty/vscode-keys.ghostty.
map(niv, "<C-b>", call("utils.git_sidebar", "toggle"), { desc = "Toggle Sidebar" })
map(niv, "<C-S-e>", call("utils.git_sidebar", "show", "explorer"), { desc = "Show Explorer" })
map(niv, "<C-S-g>", call("utils.git_sidebar", "show", "scm"), { desc = "Show Source Control" })
map(niv, "<C-\\>", "<Cmd>vsplit<CR>", { desc = "Split Editor" })
map(niv, "<C-S-m>", "<Cmd>Trouble diagnostics toggle<CR>", { desc = "Problems Panel" })
map({ "n", "i", "t" }, "<C-j>", call("utils.term", "toggle"), { desc = "Toggle Panel (terminal)" })

map(niv, "<C-w>", function()
  if vim.bo.buflisted then
    require("nvchad.tabufline").close_buffer()
  else
    pcall(vim.cmd.close) -- tree, Trouble, help, ...
  end
end, { desc = "Close Editor" })

for i = 1, 9 do
  map(niv, ("<C-%d>"):format(i), function()
    local buf = (vim.t.bufs or {})[i]
    if buf then
      require("nvchad.tabufline").goto_buf(buf)
    end
  end, { desc = ("Go to Editor %d"):format(i) })
end

-- Vim's <C-w> window commands, moved to <leader>w: <C-w> closes the editor
-- here. (<leader>wK lists every key.)
for key, desc in pairs {
  v = "Split vertical",
  s = "Split horizontal",
  o = "Close other windows",
  q = "Close window",
  ["="] = "Equalize sizes",
  x = "Swap with next",
  h = "Go left",
  j = "Go down",
  k = "Go up",
  l = "Go right",
} do
  map("n", "<leader>w" .. key, "<Cmd>wincmd " .. key .. "<CR>", { desc = "Window: " .. desc })
end

-- Resizing. In the side bar, wider / narrower sizes the whole bar (its views
-- share one width, utils/git_sidebar.lua).
local STEP = 4
for lhs, r in pairs {
  ["+"] = { "+", "Taller" },
  ["-"] = { "-", "Shorter" },
  [">"] = { ">", "Wider", 1 },
  ["<lt>"] = { "<", "Narrower", -1 },
} do
  map("n", "<leader>w" .. lhs, function()
    local sidebar = require "utils.git_sidebar"
    if r[3] and sidebar.is_sidebar_win(vim.api.nvim_get_current_win()) then
      return sidebar.set_width(sidebar.width() + r[3] * STEP)
    end
    vim.cmd((vim.v.count1 * STEP) .. "wincmd " .. r[1])
  end, { desc = "Window: " .. r[2] })
end
