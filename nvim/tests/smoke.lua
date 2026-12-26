-- Headless smoke test, run by tests/smoke.sh. Checks that the config starts
-- clean, that nothing beyond `startup` below loads before a file is opened,
-- and that each language's tooling switches on for its files and only then.
local failures, passed = {}, 0

local function check(ok, what)
  if ok then
    passed = passed + 1
  else
    failures[#failures + 1] = what
  end
end

local function loaded_plugins()
  local names = {}
  for _, plugin in pairs(require("lazy").plugins()) do
    if plugin._.loaded then
      names[#names + 1] = plugin.name
    end
  end
  table.sort(names)
  return names
end

local function plugin_loaded(name)
  local plugin = require("lazy.core.config").plugins[name]
  return plugin ~= nil and plugin._.loaded ~= nil
end

-- Plugins allowed to be loaded once startup (including VeryLazy) is done and
-- no file is open. Adding to this list is a decision, not a fix.
local startup = {
  "NvChad",
  "base46",
  "camouflage.nvim",
  "edgy.nvim",
  "fidget.nvim",
  "flash.nvim",
  "lazy.nvim",
  "mason-tool-installer.nvim",
  "mason.nvim",
  "nvim-treesitter",
  "nvim-web-devicons",
  "persistence.nvim",
  "snacks.nvim",
  "ts-comments.nvim",
  "ui",
}

-- Never before a matching file, key or command
local on_demand = {
  "arrow.nvim",
  "mason-nvim-dap.nvim",
  "nvim-dap-ui",
  "outline.nvim",
  "telescope.nvim",
  "which-key.nvim",
  "blink.cmp",
  "coerce.nvim",
  "conform.nvim",
  "crates.nvim",
  "csvview.nvim",
  "file-history.nvim",
  "flutter-tools.nvim",
  "glance.nvim",
  "hardtime.nvim",
  "typr",
  "image.nvim",
  "inc-rename.nvim",
  "mini.ai",
  "mini.map",
  "mini.surround",
  "molten-nvim",
  "neotest",
  "neotest-pest",
  "neotest-phpunit",
  "nvim-coverage",
  "nvim-dap",
  "nvim-lint",
  "nvim-lspconfig",
  "nvim-treesitter-context",
  "nvim-treesitter-textobjects",
  "nvim-ts-autotag",
  "overseer.nvim",
  "rainbow-delimiters.nvim",
  "refactoring.nvim",
  "rustaceanvim",
  "sidekick.nvim",
  "tiny-code-action.nvim",
  "tiny-inline-diagnostic.nvim",
  "vim-dadbod",
  "vim-dadbod-completion",
  "vim-dadbod-ui",
  "zen-mode.nvim",
}

local dir = vim.env.SMOKE_DIR

-- v:errmsg holds the last error, including ones raised under `silent!`
local benign = {
  "Couldn't find a watcher matching key and callback", -- mini.map's setup, by design
  "E31: No such mapping", -- ftplugins undoing their maps (`silent! nunmap`) when FileType re-fires
}
local function no_error(stage)
  local msg = vim.v.errmsg
  vim.v.errmsg = ""
  for _, known in ipairs(benign) do
    if msg:find(known, 1, true) then
      return
    end
  end
  check(msg == "", ("error %s: %s"):format(stage, msg))
end

local function write(name, lines)
  local path = dir .. "/" .. name
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  vim.fn.writefile(lines, path)
  return path
end

local function open(name, lines)
  vim.cmd.edit(vim.fn.fnameescape(write(name, lines)))
  return vim.api.nvim_get_current_buf()
end

local function attaches(buf, client, timeout)
  return vim.wait(timeout or 15000, function()
    return #vim.lsp.get_clients { bufnr = buf, name = client } > 0
  end, 100)
end

local function run()
  -- 1. Startup
  no_error "at startup"
  for _, note in ipairs(Smoke.notes) do
    check(false, "startup warning: " .. note)
  end

  -- Headless has no UI, so lazy.nvim never fires this itself
  vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
  vim.wait(200)
  no_error "on VeryLazy"

  -- 2. Every spec file returns a table, every plugin is installed
  for _, path in ipairs(vim.fn.globpath(vim.fn.stdpath "config" .. "/lua/plugins", "*.lua", false, true)) do
    local ok, spec = pcall(dofile, path)
    check(ok and type(spec) == "table", "bad spec file " .. path .. (ok and "" or ": " .. tostring(spec)))
  end
  for _, plugin in pairs(require("lazy").plugins()) do
    check(plugin._.installed, "not installed: " .. plugin.name .. " (run :Lazy install)")
  end

  -- 3. Nothing extra at startup
  local allowed = {}
  for _, name in ipairs(startup) do
    allowed[name] = true
  end
  for _, name in ipairs(loaded_plugins()) do
    check(allowed[name], "loaded at startup, not in tests/smoke.lua's `startup` list: " .. name)
  end
  for _, name in ipairs(on_demand) do
    check(not plugin_loaded(name), "loaded before it was needed: " .. name)
  end
  for mod in pairs(package.loaded) do
    check(not mod:match "^langs%.", "language spec read at startup: " .. mod)
  end
  check(vim.g.loaded_python3_provider == 0, "the Python provider is enabled at startup")

  -- 4. Built-ins this config relies on
  check(pcall(vim.cmd.packadd, "nvim.undotree") and vim.fn.exists ":Undotree" == 2, "built-in :Undotree missing")

  -- 5. Languages
  write("go.mod", { "module smoke", "", "go 1.22" })
  local go = open("main.go", { "package main", "", "func main() {}" })
  if vim.fn.executable "gopls" == 1 then
    check(attaches(go, "gopls"), "gopls did not attach to a .go file")
  end

  -- Languages set up on first use (lua/langs): nothing of theirs before
  -- their first file, their server after it. Mason is in dry-run mode here
  -- (smoke_pre.lua), so a server not installed on this machine yet counts
  -- as passed when it was queued for install.
  local mason = require "utils.mason_ensure"
  local function starts(buf, client, pkg)
    if vim.tbl_contains(mason.dry, pkg) then
      return true
    end
    return attaches(buf, client)
  end

  check(not vim.lsp.is_enabled "phpantom_lsp", "PHP server enabled before a PHP file was opened")
  write("php/composer.json", { '{ "name": "smoke/smoke" }' })
  local php = open("php/index.php", { "<?php", "", "echo 1;" })
  check(package.loaded["langs.php"] ~= nil, "lua/langs/php.lua not read for a .php file")
  check(starts(php, "phpantom_lsp", "phpantom_lsp"), "phpantom_lsp did not attach to a .php file")
  check(not plugin_loaded "rustaceanvim", "Rust tooling loaded by a PHP file")
  check(vim.filetype.match { filename = "view.blade.php" } == "blade", "*.blade.php is not filetype `blade`")

  write("Cargo.toml", { "[package]", 'name = "smoke"', 'version = "0.1.0"', 'edition = "2021"' })
  local rust = open("src/main.rs", { "fn main() {}" })
  check(plugin_loaded "rustaceanvim", "rustaceanvim not loaded for a .rs file")
  check(not vim.lsp.is_enabled "rust_analyzer", "lspconfig's rust_analyzer enabled next to rustaceanvim")
  check(starts(rust, "rust-analyzer", "rust-analyzer"), "rust-analyzer did not attach to a .rs file")

  local sh = open("run.sh", { "#!/bin/sh", "echo hi" })
  check(starts(sh, "bashls", "shellcheck"), "bashls did not attach to a .sh file")

  open("compose.yaml", { "services: {}" })
  check(vim.bo.filetype == "yaml.docker-compose", "compose.yaml is not filetype yaml.docker-compose")
  check(
    vim.lsp.is_enabled "docker_compose_language_service" or vim.tbl_contains(mason.dry, "hadolint"),
    "Compose language server not enabled for compose.yaml"
  )

  local sql = open("query.sql", { "select 1;" })
  vim.wait(500)
  check(
    #vim.lsp.get_clients { bufnr = sql, name = "postgres_lsp" } == 0,
    "postgres_lsp started without its config file"
  )

  -- Jupyter: a Python file alone must not switch the Python provider on
  open("script.py", { "print(1)" })
  check(not plugin_loaded "molten-nvim", "molten-nvim loaded by opening a .py file")
  check(vim.g.loaded_python3_provider == 0, "the Python provider was enabled by opening a .py file")

  -- On/off switches registered (configs/toggles.lua)
  for _, key in ipairs { "F", "d", "l", "c", "h", "s", "N", "U", "r", "v", "C", "H", "b", "S", "M" } do
    check(vim.fn.maparg("<leader>u" .. key, "n") ~= "", "toggle <leader>u" .. key .. " is not mapped")
  end

  -- A big file: flagged, no treesitter
  local long = open("bundle.min.js", { ("x=1;"):rep(2000) })
  vim.wait(200)
  check(vim.b[long].bigfile == true, "minified file not flagged as a big file")
  check(vim.treesitter.highlighter.active[long] == nil, "treesitter still running in a big file")

  no_error "after opening files"

  -- 5b. Remote (lua/remote): only init.lua at startup, every public name resolves
  for mod in pairs(package.loaded) do
    check(not mod:match "^remote%.", "remote submodule loaded at startup: " .. mod)
  end
  local remote = require "remote"
  for name, sub in pairs(remote.lazy) do
    local ok, value = pcall(function()
      return remote[name]
    end)
    local want = (name == "READY" or name == "REUSED") and "string" or "function"
    check(ok and type(value) == want, "remote." .. name .. " does not resolve")
    check(package.loaded["remote." .. sub] ~= nil, "remote." .. name .. " did not load remote." .. sub)
  end

  -- 6. Keys: NvChad leftovers gone, Vim's own back, this config's in place
  for _, lhs in ipairs { "<leader>fm", "<leader>fw", "<leader>th", "<leader>h", "<leader>v", "<leader>rn", "<C-o>" } do
    check(vim.fn.maparg(lhs, "n") == "", lhs .. " is mapped again (NvChad leftover, or over a Vim default)")
  end
  for _, lhs in ipairs { "<leader>fp", "<leader>cf", "<leader>gg", "<leader>tt", "<C-n>" } do
    check(vim.fn.maparg(lhs, "n") ~= "", lhs .. " is not mapped")
  end

  -- 7. Shared helpers (lua/utils)
  local fs = require "utils.fs"
  local json = dir .. "/helpers/data.json"
  check(fs.write_json(json, { a = 1 }) and fs.read_json(json).a == 1, "utils.fs: JSON did not round-trip")
  check(fs.read_json(dir .. "/helpers/missing.json") == nil, "utils.fs: a missing file is not nil")

  local win = require "utils.win"
  check(not win.is_float(vim.api.nvim_get_current_win()), "utils.win: the current window reads as a float")
  check(#win.tab_wins() >= 1, "utils.win: no layout windows found")
  check(#require("utils.wintree").leaves(vim.fn.winlayout()) == #win.tab_wins(), "utils.wintree: leaves ~= windows")
  check(win.is_code_win(vim.api.nvim_get_current_win()), "utils.win: current file window is not a code window")

  -- Agent pane guard, editor placement, and right-pane full-height docking
  do
    local layout = require "utils.layout"
    local orig_win = vim.api.nvim_get_current_win()
    local agent_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(agent_buf, "term://smoke//1:agent")
    vim.bo[agent_buf].filetype = "sidekick_terminal"
    vim.cmd "botright 30vsplit"
    local agent_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(agent_win, agent_buf)
    vim.w[agent_win].sidekick_session_id = "smoke"
    local stub_term = {
      win = agent_win,
      buf = agent_buf,
      buf_valid = function()
        return vim.api.nvim_buf_is_valid(agent_buf)
      end,
      wo = function() end,
    }
    package.loaded["sidekick.cli.terminal"] = {
      get = function(id)
        return id == "smoke" and stub_term or nil
      end,
    }
    check(layout.is_agent_win(agent_win), "utils.layout: simulated agent window not detected")
    check(not win.is_code_win(agent_win), "utils.win: agent window read as a code window")
    check(win.pick_code_win { exclude = agent_win } == orig_win, "utils.win: pick_code_win skipped code window")

    local foreign = write("agent_redirect.txt", { "hello" })
    vim.cmd.edit(vim.fn.fnameescape(foreign))
    vim.wait(200, function()
      return vim.api.nvim_win_get_buf(agent_win) == agent_buf
    end, 20)
    check(
      vim.api.nvim_win_get_buf(agent_win) == agent_buf,
      "utils.layout: foreign file replaced agent pane instead of redirecting"
    )
    check(
      vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(orig_win)) == foreign,
      "utils.layout: redirected file did not land in the code window"
    )

    -- new_editor() opens left of the agent window
    local ed_win = layout.new_editor()
    check(
      vim.api.nvim_win_get_position(ed_win)[2] < vim.api.nvim_win_get_position(agent_win)[2],
      "utils.layout: new_editor opened right of the agent pane"
    )
    pcall(vim.api.nvim_win_close, ed_win, true)

    -- right_full_height() defaults true; bottom panel stays beside when true and spans under when false
    check(layout.right_full_height() == true, "utils.layout: right_full_height did not default to true")
    local term = require "utils.term"
    local pbuf = vim.api.nvim_create_buf(false, true)
    vim.cmd "botright 8split"
    local pwin = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(pwin, pbuf)
    vim.w[pwin].trouble = { type = "split", position = "bottom", mode = "diagnostics" }
    layout.dock()
    vim.wait(100)
    check(
      vim.api.nvim_win_get_position(agent_win)[1] + vim.api.nvim_win_get_height(agent_win)
        >= vim.api.nvim_win_get_position(pwin)[1] + vim.api.nvim_win_get_height(pwin),
      "utils.layout: agent pane did not keep full height beside bottom panel"
    )
    layout.set_right_full_height(false)
    vim.wait(100)
    check(
      vim.api.nvim_win_get_width(pwin) == vim.o.columns,
      "utils.layout: bottom panel did not span under agent pane when right_full_height is false"
    )
    vim.g.PANEL_ALIGN = nil
    pcall(vim.api.nvim_win_close, pwin, true)
    pcall(vim.api.nvim_buf_delete, pbuf, { force = true })
    pcall(vim.api.nvim_win_close, agent_win, true)
    pcall(vim.api.nvim_buf_delete, agent_buf, { force = true })
    package.loaded["sidekick.cli.terminal"] = nil
    if vim.api.nvim_win_is_valid(orig_win) then
      vim.api.nvim_set_current_win(orig_win)
    end
  end

  -- Customize Layout popup (<leader>uL)
  check(vim.fn.maparg("<leader>uL", "n") ~= "", "<leader>uL is not mapped")
  local sk_before = plugin_loaded "sidekick.nvim"
  local ol_before = plugin_loaded "outline.nvim"
  local layout_menu = require "utils.layout_menu"
  layout_menu.open()
  check(win.is_float(vim.api.nvim_get_current_win()), "utils.layout_menu: did not open a floating window")
  check(plugin_loaded "sidekick.nvim" == sk_before, "utils.layout_menu: opening menu loaded sidekick.nvim")
  check(plugin_loaded "outline.nvim" == ol_before, "utils.layout_menu: opening menu loaded outline.nvim")
  layout_menu.close()
  check(not win.is_float(vim.api.nvim_get_current_win()), "utils.layout_menu: did not close floating window")

  local git = require "utils.git"
  check(git.dir_root(dir .. "/helpers") == nil, "utils.git: a plain directory reads as a repository")
  local missing, listed
  require("utils.proc").run({ "no-such-binary-smoke" }, function(out)
    missing = out.code
  end)
  git.run({ "--version" }, function(out)
    listed = out.code == 0 and #git.lines(out) == 1
  end)
  vim.wait(5000, function()
    return missing ~= nil and listed ~= nil
  end, 20)
  check(missing == -1, "utils.proc: a missing binary did not call back with code -1")
  check(listed == true, "utils.git: `git --version` did not run")

  -- 7b. Secret masking in git diff mode (utils/camouflage_diff.lua)
  do
    local cam = require "camouflage"
    local parsers = require "camouflage.parsers"
    local state = require "camouflage.state"
    local diff_int = require "camouflage.integrations.diff"
    local sidebar = require "utils.git_sidebar"
    local cam_diff = require "utils.camouflage_diff"

    -- Strict secret-files-only pattern restriction
    for _, secret_name in ipairs { ".env", ".env.local", "foo.env", ".envrc", "credentials", ".netrc", "prod.tfvars" } do
      check(parsers.is_supported(secret_name), "camouflage: expected secret file supported: " .. secret_name)
    end
    for _, plain_name in ipairs {
      "package.json",
      "compose.yaml",
      "script.sh",
      "main.tf",
      "Dockerfile",
      "app.properties",
    } do
      check(not parsers.is_supported(plain_name), "camouflage: non-secret file must not be masked: " .. plain_name)
    end

    -- Virtual git URI matching
    local uri_cases = {
      { "gitsigns:///repo/.git//:0:.env.local", "env" },
      { "gitsigns:///repo/.git//:0:credentials", "properties" },
      { "gitsigns:///repo/.git//:0:.netrc", "netrc" },
      { "gitsigns-index:///repo/.git//5:prod.tfvars", "hcl" },
      { "git:///repo/(Index)/credentials", "properties" },
    }
    for _, case in ipairs(uri_cases) do
      local _, pname = parsers.find_parser_for_file(case[1])
      check(pname == case[2], ("camouflage: URI %s resolved to %s, expected %s"):format(case[1], tostring(pname), case[2]))
    end

    -- Temp git repo for git_sidebar, foldtext, gitsigns, and paired reveal tests
    local repo = dir .. "/cam_repo"
    vim.fn.mkdir(repo, "p")
    local function g(cmd)
      local out = vim.system(cmd, { cwd = repo }):wait()
      assert(out.code == 0, "git failed: " .. table.concat(cmd, " "))
    end
    g { "git", "init", "-q" }
    g { "git", "config", "user.email", "smoke@test" }
    g { "git", "config", "user.name", "Smoke" }
    vim.fn.writefile({ "KEY=old_foo_secret" }, repo .. "/foo.env")
    vim.fn.writefile({ "aws_secret_access_key = old_aws_secret" }, repo .. "/credentials")
    vim.fn.writefile({ 'db_password = "old_tf_secret"' }, repo .. "/prod.tfvars")
    vim.fn.writefile({ "SECRET_01=old_secret_111", "SECRET_02=old_secret_222", "SECRET_03=old_secret_333" }, repo .. "/.env")
    g { "git", "add", "." }
    g { "git", "commit", "-q", "-m", "init" }
    vim.fn.writefile({ "KEY=new_foo_secret" }, repo .. "/foo.env")
    vim.fn.writefile({ "aws_secret_access_key = new_aws_secret" }, repo .. "/credentials")
    vim.fn.writefile({ 'db_password = "new_tf_secret"' }, repo .. "/prod.tfvars")
    vim.fn.writefile({ "SECRET_01=new_secret_111", "SECRET_02=new_secret_222", "SECRET_03=new_secret_333" }, repo .. "/.env")

    -- git_sidebar.open_diff masks both panes on foo.env, credentials, prod.tfvars
    for _, fname in ipairs { "foo.env", "credentials", "prod.tfvars" } do
      sidebar.open_diff(repo .. "/" .. fname, "unstaged")
      vim.wait(100)
      local diff_count = 0
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if vim.wo[w].diff then
          diff_count = diff_count + 1
          local b = vim.api.nvim_win_get_buf(w)
          check(
            state.is_buffer_masked(b) and #vim.api.nvim_buf_get_extmarks(b, state.namespace, 0, -1, {}) > 0,
            "camouflage: git_sidebar pane unmasked for " .. fname .. " (" .. vim.api.nvim_buf_get_name(b) .. ")"
          )
        end
      end
      check(diff_count == 2, "camouflage: expected 2 diff panes for " .. fname)
      sidebar.close_diff()
    end

    -- git_sidebar.refresh_diff updates extmarks & variables after index changes
    sidebar.open_diff(repo .. "/.env", "unstaged")
    vim.wait(100)
    vim.fn.writefile({ "SECRET_01=staged_secret_9999999", "SECRET_02=old_secret_222", "SECRET_03=old_secret_333" }, repo .. "/.env")
    g { "git", "add", ".env" }
    vim.fn.writefile({ "SECRET_01=work_secret_8888888", "SECRET_02=new_secret_222", "SECRET_03=new_secret_333" }, repo .. "/.env")
    sidebar.refresh_diff()
    vim.wait(100)
    local refreshed_left
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local b = vim.api.nvim_win_get_buf(w)
      if vim.wo[w].diff and vim.api.nvim_buf_get_name(b):find("(Index)", 1, true) then
        refreshed_left = b
      end
    end
    check(refreshed_left ~= nil, "camouflage: could not find Index diff pane for refresh_diff")
    if refreshed_left then
      local vars = state.get_variables(refreshed_left)
      check(
        vars[1] and vars[1].value == "staged_secret_9999999",
        "camouflage: refresh_diff did not re-parse updated Index buffer"
      )
      local marks = vim.api.nvim_buf_get_extmarks(refreshed_left, state.namespace, { 0, 0 }, { 0, -1 }, { details = true })
      local guard = require "camouflage.guard"
      local gmarks = vim.api.nvim_buf_get_extmarks(refreshed_left, guard.namespace, 0, -1, {})
      check(
        #marks > 0 and marks[1][4].end_col == 10 + #"staged_secret_9999999",
        "camouflage: refresh_diff did not update mask range on Index buffer"
      )
      check(#gmarks == 0, "camouflage: refresh_diff left stale guard extmarks")
    end

    -- Paired diff reveal (<leader>uR) reveals aligned line in both panes and hides both
    local diff_wins = {}
    for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if vim.wo[w].diff then
        diff_wins[#diff_wins + 1] = w
      end
    end
    if #diff_wins == 2 then
      for _, w in ipairs(diff_wins) do
        vim.api.nvim_win_set_cursor(w, { 1, 0 })
      end
      vim.api.nvim_set_current_win(diff_wins[2])
      cam.reveal.toggle()
      for _, w in ipairs(diff_wins) do
        local b = vim.api.nvim_win_get_buf(w)
        local rmarks = vim.api.nvim_buf_get_extmarks(b, state.namespace, { 0, 0 }, { 0, -1 }, { details = true })
        local has_reveal, has_overlay = false, false
        for _, m in ipairs(rmarks) do
          if m[4].hl_group == "CamouflageRevealed" then
            has_reveal = true
          end
          if m[4].virt_text_pos == "overlay" then
            has_overlay = true
          end
        end
        check(
          has_reveal and not has_overlay,
          "camouflage: paired reveal failed for diff pane " .. vim.api.nvim_buf_get_name(b)
        )
      end
      cam.reveal.hide()
      for _, w in ipairs(diff_wins) do
        local b = vim.api.nvim_win_get_buf(w)
        local rmarks = vim.api.nvim_buf_get_extmarks(b, state.namespace, { 0, 0 }, { 0, -1 }, { details = true })
        local has_overlay = false
        for _, m in ipairs(rmarks) do
          if m[4].virt_text_pos == "overlay" then
            has_overlay = true
          end
        end
        check(has_overlay, "camouflage: paired hide did not re-mask diff pane " .. vim.api.nvim_buf_get_name(b))
      end
    end
    sidebar.close_diff()

    -- fold_gutter.foldtext masks closed folds in .env and follows camouflage disable/enable
    vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/.env"))
    cam_diff.refresh_buf(vim.api.nvim_get_current_buf(), true)
    vim.wo.foldmethod = "manual"
    vim.wo.foldenable = true
    vim.cmd "1,2fold"
    vim.cmd "redraw!"
    local ftext_masked = vim.fn.foldtextresult(1)
    check(
      not ftext_masked:find("work_secret_8888888", 1, true) and ftext_masked:find("*", 1, true) ~= nil,
      "camouflage: foldtext leaked secret while enabled: " .. ftext_masked
    )
    cam.disable()
    vim.cmd "redraw!"
    local ftext_off = vim.fn.foldtextresult(1)
    check(
      ftext_off:find("work_secret_8888888", 1, true) ~= nil,
      "camouflage: foldtext did not reveal secret when disabled: " .. ftext_off
    )
    cam.enable()
    vim.cmd "redraw!"
    local ftext_on = vim.fn.foldtextresult(1)
    check(
      not ftext_on:find("work_secret_8888888", 1, true) and ftext_on:find("*", 1, true) ~= nil,
      "camouflage: foldtext did not re-mask secret when re-enabled: " .. ftext_on
    )

    -- Unified diff keeps deleted .env masked, and Neogit buffers mask secret hunks only
    local ubuf = vim.api.nvim_create_buf(false, true)
    vim.bo[ubuf].filetype = "diff"
    local ulines = {
      "diff --git a/.env b/.env",
      "deleted file mode 100644",
      "index 1111111..0000000",
      "--- a/.env",
      "+++ /dev/null",
      "@@ -1,1 +0,0 @@",
      "-API_KEY=deleted_secret_leaked",
    }
    vim.api.nvim_buf_set_lines(ubuf, 0, -1, false, ulines)
    diff_int.on_win(ubuf, 0)
    local dcol, dval
    for r = 0, #ulines - 1 do
      local c, v = diff_int.on_line(ubuf, r)
      if r == 6 then
        dcol, dval = c, v
      end
    end
    diff_int._reset()
    check(
      dcol == 9 and dval == "deleted_secret_leaked",
      "camouflage: deleted .env line in unified diff was not masked"
    )
    vim.api.nvim_buf_delete(ubuf, { force = true })

    for _, nft in ipairs { "NeogitStatus", "NeogitCommitView" } do
      local nbuf = vim.api.nvim_create_buf(false, true)
      vim.bo[nbuf].filetype = nft
      local nlines = {
        "modified   .env",
        "@@ -1,1 +1,1 @@",
        "-API_KEY=neo_old_secret",
        "renamed   old.txt -> .env",
        "@@ -1,1 +1,1 @@",
        "+TOKEN=neo_renamed_secret",
        "modified   lua/app.lua",
        "@@ -1,1 +1,1 @@",
        "+local foo = 1",
      }
      vim.api.nvim_buf_set_lines(nbuf, 0, -1, false, nlines)
      check(diff_int.is_diff_buffer(nbuf), "camouflage: " .. nft .. " not treated as diff buffer")
      diff_int.on_win(nbuf, 0)
      local got = {}
      for r = 0, #nlines - 1 do
        got[r] = select(2, diff_int.on_line(nbuf, r))
      end
      diff_int._reset()
      check(got[2] == "neo_old_secret", "camouflage: " .. nft .. " did not mask modified .env")
      check(got[5] == "neo_renamed_secret", "camouflage: " .. nft .. " did not mask renamed -> .env")
      check(got[8] == nil, "camouflage: " .. nft .. " masked non-secret lua file")
      vim.api.nvim_buf_delete(nbuf, { force = true })
    end

    -- Gitsigns hunk previews mask .env and leave non-secret buffers untouched
    require "gitsigns"
    require("camouflage.integrations.later").try_all()
    local env_buf = vim.api.nvim_get_current_buf()
    if not require("gitsigns.cache").cache[env_buf] then
      require("gitsigns").attach(env_buf)
    end
    vim.wait(3000, function()
      local c = require("gitsigns.cache").cache[env_buf]
      return c ~= nil and c.compare_text ~= nil
    end, 20)
    local gs_cache = require("gitsigns.cache").cache[env_buf]
    check(gs_cache ~= nil and gs_cache.compare_text ~= nil, "camouflage: gitsigns failed to attach to test .env buffer")
    local hp = require "gitsigns.hunk_preview"
    local fake_hunk = {
      type = "change",
      removed = { start = 1, count = 1, lines = { "SECRET_01=gs_old_secret" }, no_nl_at_eof = false },
      added = { start = 1, count = 1, lines = { "SECRET_01=gs_new_secret" }, no_nl_at_eof = false },
    }
    local lspec = hp.linespec_for_hunk(
      env_buf,
      fake_hunk,
      { "SECRET_01=gs_old_secret" },
      { "SECRET_01=gs_new_secret" },
      fake_hunk.added
    )
    local ltext = vim.inspect(lspec)
    check(
      not ltext:find("gs_old_secret", 1, true) and not ltext:find("gs_new_secret", 1, true),
      "camouflage: gitsigns linespec_for_hunk leaked secret for .env"
    )
    local plain_buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(plain_buf, repo .. "/plain.lua")
    vim.api.nvim_buf_set_lines(plain_buf, 0, -1, false, { "x=plain_value" })
    local plain_hunk = {
      type = "change",
      removed = { start = 1, count = 1, lines = { "x=plain_old" }, no_nl_at_eof = false },
      added = { start = 1, count = 1, lines = { "x=plain_new" }, no_nl_at_eof = false },
    }
    local pspec = hp.linespec_for_hunk(plain_buf, plain_hunk, { "x=plain_old" }, { "x=plain_new" }, plain_hunk.added)
    check(
      vim.inspect(pspec):find("plain_new", 1, true) ~= nil,
      "camouflage: gitsigns linespec_for_hunk masked non-secret file"
    )
    vim.api.nvim_buf_delete(plain_buf, { force = true })

    if gs_cache and gs_cache.compare_text then
      local removed_hunks = hp.prepare_removed_hunks(env_buf, { fake_hunk }, false, {
        line_hl = "GitSignsDeleteVirtLn",
        word_diff = false,
        word_diff_hl = "GitSignsDeleteVirtLnInLine",
      })
      local rtext = vim.inspect(removed_hunks)
      check(
        not rtext:find("old_secret_111", 1, true)
          and not rtext:find("staged_secret_9999999", 1, true)
          and rtext:find("*", 1, true) ~= nil,
        "camouflage: gitsigns prepare_removed_hunks leaked secret for .env"
      )
    end
  end

  -- 7c. SCM -> close all -> Explorer (<leader>e) -> open file stays in one editor pane
  do
    local sidebar = require "utils.git_sidebar"
    local tl = require "nvchad.tabufline"
    local open_file = require "nvim-tree.actions.node.open-file"
    local win_util = require "utils.win"
    local repo = dir .. "/sidebar_repo"
    vim.fn.mkdir(repo, "p")
    local function g(...)
      vim.system({ "git", "-C", repo, ... }):wait()
    end
    write("sidebar_repo/a.txt", { "a1" })
    write("sidebar_repo/b.txt", { "b1" })
    g("init")
    g("config", "user.email", "smoke@test")
    g("config", "user.name", "smoke")
    g("add", ".")
    g("commit", "-m", "init")
    write("sidebar_repo/a.txt", { "a2" })

    local orig_cwd = vim.fn.getcwd()
    vim.cmd.cd(vim.fn.fnameescape(repo))
    vim.cmd "enew"
    local empty_buf = vim.api.nvim_get_current_buf()
    vim.cmd "only"

    local orig_getchar = vim.fn.getchar
    local picker_triggered = false
    vim.fn.getchar = function()
      picker_triggered = true
      return string.byte "A"
    end

    -- Case 1: empty buffer -> SCM -> unstaged diff -> close all -> Explorer -> open b.txt
    sidebar.show "scm"
    vim.wait(300)
    sidebar.open_diff(repo .. "/a.txt", "unstaged")
    vim.wait(200)
    tl.close_buffer()
    vim.wait(200)
    sidebar.show "explorer"
    vim.wait(300)
    local wins = win_util.tab_wins()
    check(
      #wins == 2 and vim.bo.filetype == "NvimTree",
      ("sidebar: empty->SCM->close->Explorer left %d wins, focused ft=%q"):format(#wins, vim.bo.filetype)
    )
    open_file.fn("edit", repo .. "/b.txt")
    vim.wait(200)
    wins = win_util.tab_wins()
    check(not picker_triggered, "sidebar: window picker triggered after empty->SCM->close->Explorer")
    check(
      #wins == 2 and vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t") == "b.txt",
      ("sidebar: opening b.txt after empty->SCM->close->Explorer left %d wins (buf=%s)"):format(
        #wins,
        vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t")
      )
    )

    -- Case 2: nvdash -> SCM (NeogitStatus & gitpanel focused) -> Explorer -> open b.txt
    for _, focus_ft in ipairs { "NeogitStatus", "gitpanel" } do
      picker_triggered = false
      sidebar.close()
      vim.wait(100)
      vim.cmd "only"
      require("nvchad.nvdash").open()
      local nvdash_win = vim.api.nvim_get_current_win()
      vim.wait(100)
      sidebar.show "scm"
      vim.wait(300)
      local fwin = win_util.find_by_ft(focus_ft)[1]
      if fwin then
        vim.api.nvim_set_current_win(fwin)
      end
      sidebar.show "explorer"
      vim.wait(300)
      local lib = require "nvim-tree.lib"
      check(
        lib.target_winid == nvdash_win,
        ("sidebar: target_winid not synced to nvdash from %s (got %s, want %s)"):format(
          focus_ft,
          tostring(lib.target_winid),
          tostring(nvdash_win)
        )
      )
      open_file.fn("edit", repo .. "/b.txt")
      vim.wait(200)
      wins = win_util.tab_wins()
      check(not picker_triggered, "sidebar: window picker triggered from nvdash via " .. focus_ft)
      check(
        #wins == 2 and vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t") == "b.txt",
        ("sidebar: opening b.txt from nvdash via %s left %d wins (buf=%s)"):format(
          focus_ft,
          #wins,
          vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":t")
        )
      )
    end

    vim.fn.getchar = orig_getchar
    sidebar.close()
    vim.wait(100)
    vim.cmd "only"
    vim.cmd.cd(vim.fn.fnameescape(orig_cwd))
    if vim.api.nvim_buf_is_valid(empty_buf) then
      pcall(vim.api.nvim_buf_delete, empty_buf, { force = true })
    end
  end

  -- 7d. Security hardening
  do
    -- Modeline disabled
    check(vim.o.modeline == false, "security: vim.o.modeline should be false")
    check(vim.o.exrc == false, "security: vim.o.exrc should be false (delegated to utils/exrc.lua)")

    -- Restricted Mode & Workspace Trust lifecycle
    local trust = require "utils.trust"
    local untrusted_dir = vim.fn.tempname()
    vim.fn.mkdir(untrusted_dir, "p")
    local untrusted_file = untrusted_dir .. "/sample.lua"
    vim.fn.writefile({ "local x = 1" }, untrusted_file)
    check(not trust.is_trusted(untrusted_dir), "trust: temp dir unexpectedly trusted")
    vim.cmd.edit(vim.fn.fnameescape(untrusted_file))
    local ubuf = vim.api.nvim_get_current_buf()
    check(vim.bo[ubuf].readonly == true, "trust: untrusted buffer is not readonly")
    check(vim.bo[ubuf].modifiable == false, "trust: untrusted buffer is modifiable")
    check(vim.b[ubuf].restricted_readonly == true, "trust: restricted_readonly flag not set")
    check(vim.b[ubuf].completion == false, "trust: completion not disabled in untrusted buffer")
    check(
      vim.lsp.start { name = "smoke-blocked", cmd = { "true" }, root_dir = untrusted_dir } == nil,
      "trust: vim.lsp.start was not blocked in untrusted workspace"
    )
    trust.trust(untrusted_dir)
    check(trust.is_trusted(untrusted_dir), "trust: dir not trusted after trust.trust()")
    check(vim.bo[ubuf].readonly == false, "trust: buffer stayed readonly after trusting")
    check(vim.bo[ubuf].modifiable == true, "trust: buffer stayed nomodifiable after trusting")
    check(vim.b[ubuf].restricted_readonly == nil, "trust: restricted_readonly not cleared after trusting")
    trust.untrust(untrusted_dir)
    check(not trust.is_trusted(untrusted_dir), "trust: dir stayed trusted after trust.untrust()")
    pcall(vim.api.nvim_buf_delete, ubuf, { force = true })
    vim.fn.delete(untrusted_dir, "rf")

    -- Unified utils/sensitive.lua + camouflage.nvim
    local sensitive = require "utils.sensitive"
    for _, p in ipairs {
      "/repo/prod.env",
      "/repo/.envrc",
      "/repo/prod.tfvars",
      "/home/u/.npmrc",
      "/repo/.gitlab.nvim",
      "/repo/credentials",
      "/repo/server.pem",
      "/home/u/.local/share/nvim/db_ui/connections.json",
    } do
      check(sensitive.is(p), "sensitive: expected match for " .. p)
    end
    for _, p in ipairs { "/repo/app.lua", "/repo/package.json" } do
      check(not sensitive.is(p), "sensitive: unexpected match for " .. p)
    end
    check(
      vim.tbl_contains(sensitive.camouflage_files(), ".envrc"),
      "sensitive: camouflage_files() missing .envrc"
    )

    -- Escaping helpers (utils/proc.lua & remote/util.lua)
    local proc = require "utils.proc"
    check(proc.vim_sq("a'b") == "a''b", "proc.vim_sq: failed to double single quote")
    check(proc.applescript_str('a\\b"c') == 'a\\\\b\\"c', "proc.applescript_str: failed to escape")
    check(
      proc.gvariant_uri_list { "/tmp/it's.txt" }:find("%27", 1, true) ~= nil,
      "proc.gvariant_uri_list: failed to encode apostrophe"
    )
    local sj = proc.shell_join { "cmd", "it's $(id)" }
    check(sj:find("cmd", 1, true) ~= nil and sj:find("$(id)", 1, true) ~= nil, "proc.shell_join: unexpected output")
    local ssh_cmd = require("remote.util").ssh_command({ host = "-oProxyCommand=bad" }, "-N", "true")
    check(ssh_cmd:find(" -- ", 1, true) ~= nil, "remote.util.ssh_command: missing -- before host")

    -- DevContainer wizard path safety & JSON escaping
    local wizard = require "devcontainer.wizard"
    local targets = wizard.targets({ files = { "../escape.txt", "/etc/passwd", ".devcontainer/devcontainer.json" } }, "/proj")
    check(#targets == 1 and targets[1].to == ".devcontainer/devcontainer.json", "wizard: unsafe target not rejected")
    local sub = wizard.substitute('{"a":"${templateOption:x}"}', { x = 'hi"\\there' }, true)
    check(sub == '{"a":"hi\\"\\\\there"}', "wizard: JSON substitution not escaped: " .. sub)

    -- image.nvim disables remote downloads
    local img_cfg = require "configs.image"
    check(img_cfg.integrations.markdown.download_remote_images == false, "image: markdown remote download enabled")
    check(img_cfg.integrations.neorg.download_remote_images == false, "image: neorg remote download enabled")

    -- remote-nvim scopes synced config dirs
    local rn_cfg = require "configs.remote-nvim"
    local dirs = rn_cfg.remote.copy_dirs.config.dirs
    check(
      type(dirs) == "table"
        and vim.tbl_contains(dirs, "init.lua")
        and vim.tbl_contains(dirs, "lazy-lock.json")
        and vim.tbl_contains(dirs, "lua"),
      "remote-nvim: copy_dirs.config.dirs not scoped to { init.lua, lazy-lock.json, lua }"
    )
  end

  -- 8. Plain Vim keys: mappings.lua also loads with the VS Code layer off
  package.loaded.settings.vscode_keys = false
  package.loaded.mappings = nil
  local ok, err = pcall(require, "mappings")
  check(ok, "mappings.lua fails with settings.vscode_keys = false: " .. tostring(err))
  no_error "with settings.vscode_keys = false"
end

vim.api.nvim_create_autocmd("VimEnter", {
  once = true,
  callback = function()
    vim.schedule(function()
      local ok, err = xpcall(run, debug.traceback)
      if not ok then
        failures[#failures + 1] = "smoke test crashed: " .. err
      end
      local out = { ("smoke: %d passed, %d failed"):format(passed, #failures) }
      for _, failure in ipairs(failures) do
        out[#out + 1] = "  FAIL " .. failure
      end
      io.stdout:write(table.concat(out, "\n") .. "\n")
      vim.cmd(#failures == 0 and "qall!" or "cquit 1")
    end)
  end,
})
