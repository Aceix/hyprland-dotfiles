-- VS Code-style Workspace Trust & Restricted Mode.
--
-- Files outside trusted workspace roots open read-only (`modifiable = false`,
-- `readonly = true`), with LSPs, linters, completion, exrc, autofetch,
-- devcontainers, task runners, tests, and debuggers disabled until the user
-- explicitly trusts the folder (via the prompt or `:TrustWorkspace`).
--
-- Zero plugin `require`s at load or setup time so startup invariants hold.
local M = {}

local fs = require "utils.fs"
local state_file = vim.fn.stdpath "state" .. "/trusted_workspaces.json"

local ROOT_MARKERS = {
  ".git",
  ".devcontainer",
  ".devcontainer.json",
  "package.json",
  "Cargo.toml",
  "go.mod",
  "pyproject.toml",
  "composer.json",
  "pom.xml",
  "build.gradle",
  "build.gradle.kts",
  "pubspec.yaml",
}

local trusted_set -- persisted realpaths -> true
local declined = {} -- roots declined this session -> true
local prompting = false
local installed = false

--- Normalize path and resolve symlinks (including parent dir for new files).
---@param path string
---@return string
function M.realpath(path)
  if not path or path == "" then
    return ""
  end
  local abs = vim.fn.fnamemodify(path, ":p")
  local real = vim.uv.fs_realpath(abs)
  if real then
    real = vim.fs.normalize(real)
    return real == "/" and real or (real:gsub("/+$", ""))
  end
  -- New file / non-existent path: walk up to deepest existing parent.
  local tail = {}
  local cur = vim.fs.normalize(abs):gsub("/+$", "")
  while cur ~= "" and cur ~= "/" do
    local resolved = vim.uv.fs_realpath(cur)
    if resolved then
      resolved = vim.fs.normalize(resolved):gsub("/+$", "")
      for i = #tail, 1, -1 do
        resolved = (resolved == "/" and "" or resolved) .. "/" .. tail[i]
      end
      return resolved == "" and "/" or resolved
    end
    tail[#tail + 1] = vim.fs.basename(cur)
    local parent = vim.fs.dirname(cur)
    if parent == cur then
      break
    end
    cur = parent
  end
  local norm = vim.fs.normalize(abs)
  return norm == "/" and norm or (norm:gsub("/+$", ""))
end

local function load_trusted()
  if not trusted_set then
    trusted_set = {}
    local data = fs.read_json(state_file)
    if type(data) == "table" then
      for _, dir in ipairs(data) do
        if type(dir) == "string" and dir ~= "" then
          trusted_set[M.realpath(dir)] = true
        end
      end
    end
  end
  return trusted_set
end

local function save_trusted()
  local list = vim.tbl_keys(load_trusted())
  table.sort(list)
  fs.write_json(state_file, list, { private = true })
end

local function path_from(path_or_buf)
  if type(path_or_buf) == "number" then
    if not vim.api.nvim_buf_is_valid(path_or_buf) then
      return nil, true -- treat invalid buffer as non-applicable
    end
    if vim.bo[path_or_buf].buftype ~= "" then
      return nil, true -- special/scratch buffer
    end
    local name = vim.api.nvim_buf_get_name(path_or_buf)
    if name == "" or name:match "^%a[%w+.%-]*://" then
      return vim.fn.getcwd(), false
    end
    return name, false
  elseif type(path_or_buf) == "string" and path_or_buf ~= "" then
    return path_or_buf, false
  end
  return vim.fn.getcwd(), false
end

--- Return the workspace root for a buffer, path, or cwd.
---@param path_or_buf? integer|string
---@return string
function M.root(path_or_buf)
  local path = path_from(path_or_buf)
  if not path or path == "" then
    path = vim.fn.getcwd()
  end
  local real = M.realpath(path)
  local stat = vim.uv.fs_stat(real)
  local start = (stat and stat.type == "directory") and real or vim.fs.dirname(real)
  local found = vim.fs.root(start, ROOT_MARKERS)
  if found then
    return M.realpath(found)
  end
  return start ~= "" and start or real
end

local function matches_root(real, root)
  return real == root or vim.startswith(real, root == "/" and "/" or (root .. "/"))
end

--- True if the buffer, path, or cwd is inside a trusted workspace.
---@param path_or_buf? integer|string
---@return boolean
function M.is_trusted(path_or_buf)
  local path, skip = path_from(path_or_buf)
  if skip then
    return true
  end
  local real = M.realpath(path)
  if real == "" then
    return false
  end
  for root in pairs(load_trusted()) do
    if matches_root(real, root) then
      return true
    end
  end
  -- In-memory test override (e.g. tests/smoke_pre.lua).
  local extra = vim.g.trusted_dirs
  if type(extra) == "table" then
    for _, dir in ipairs(extra) do
      if type(dir) == "string" and dir ~= "" and matches_root(real, M.realpath(dir)) then
        return true
      end
    end
  end
  return false
end

--- Sorted list of persisted trusted workspace roots.
---@return string[]
function M.list()
  local list = vim.tbl_keys(load_trusted())
  table.sort(list)
  return list
end

local function apply_restriction(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if vim.bo[buf].buftype ~= "" then
    return
  end
  local name = vim.api.nvim_buf_get_name(buf)
  if name == "" or name:match "^%a[%w+.%-]*://" then
    return
  end
  if M.is_trusted(buf) then
    return
  end
  vim.bo[buf].modifiable = false
  vim.bo[buf].readonly = true
  vim.b[buf].restricted_readonly = true
  vim.b[buf].completion = false
end

local function unlock_buffer(buf)
  if not vim.api.nvim_buf_is_valid(buf) or not vim.b[buf].restricted_readonly then
    return
  end
  if not M.is_trusted(buf) then
    return
  end
  local path = vim.api.nvim_buf_get_name(buf)
  vim.b[buf].restricted_readonly = nil
  local exists = path ~= "" and vim.uv.fs_stat(path) ~= nil
  if not exists or vim.uv.fs_access(path, "W") then
    vim.bo[buf].readonly = false
    vim.bo[buf].modifiable = true
  end
  if not require("utils.sensitive").is(path) then
    vim.b[buf].completion = nil
  end
  pcall(vim.api.nvim_exec_autocmds, "FileType", { buffer = buf, modeline = false })
  if package.loaded["gitsigns"] then
    pcall(require("gitsigns").attach, buf)
  end
end

--- Trust `dir` persistently and live-unlock/activate matching buffers.
---@param dir? string
function M.trust(dir)
  local real = M.realpath(dir and dir ~= "" and dir or vim.fn.getcwd())
  if real == "" then
    return
  end
  load_trusted()[real] = true
  save_trusted()
  for root in pairs(declined) do
    if matches_root(root, real) then
      declined[root] = nil
    end
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    unlock_buffer(buf)
  end
  local cwd = vim.fn.getcwd()
  if M.is_trusted(cwd) then
    pcall(function()
      require("utils.exrc").check(cwd)
    end)
    if package.loaded["devcontainer"] and require("devcontainer").suggest then
      pcall(require("devcontainer").suggest)
    end
  end
  pcall(vim.cmd.redrawstatus)
  vim.notify("Trusted workspace: " .. vim.fn.fnamemodify(real, ":~"), vim.log.levels.INFO, {
    title = "Workspace Trust",
  })
end

--- Remove `dir` from trusted workspaces and restrict open buffers under it.
---@param dir? string
function M.untrust(dir)
  local real = M.realpath(dir and dir ~= "" and dir or vim.fn.getcwd())
  if real == "" then
    return
  end
  load_trusted()[real] = nil
  save_trusted()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" and not M.is_trusted(buf) then
      apply_restriction(buf)
    end
  end
  if rawget(vim, "lsp") then
    for _, client in ipairs(vim.lsp.get_clients()) do
      if client.root_dir and not M.is_trusted(client.root_dir) then
        pcall(vim.lsp.stop_client, client.id)
      end
    end
  end
  pcall(vim.cmd.redrawstatus)
  vim.notify("Untrusted workspace: " .. vim.fn.fnamemodify(real, ":~"), vim.log.levels.INFO, {
    title = "Workspace Trust",
  })
end

--- Prompt the user to trust `dir` (default: workspace root).
---@param dir? string
---@param cb? fun(trusted: boolean)
function M.prompt(dir, cb)
  if prompting or #vim.api.nvim_list_uis() == 0 then
    if cb then
      cb(false)
    end
    return
  end
  local root = M.root(dir)
  local parent = vim.fs.dirname(root)
  local home = vim.uv.os_homedir()
  local offer_parent = parent ~= root and parent ~= "/" and parent ~= home
  local msg = table.concat({
    "Restricted Mode — Untrusted workspace:",
    "  " .. root,
    "",
    "Files open read-only and all LSPs, linters, tasks, and workspace tools are disabled.",
    "Do you trust the authors of files in this folder?",
  }, "\n")

  prompting = true
  local choice
  if offer_parent then
    local label = vim.fn.fnamemodify(parent, ":~")
    choice = vim.fn.confirm(
      msg,
      ("&Trust this folder\nTrust &parent (%s)\n&Stay in Restricted Mode"):format(label),
      3,
      "Question"
    )
  else
    choice = vim.fn.confirm(msg, "&Trust this folder\n&Stay in Restricted Mode", 2, "Question")
  end
  prompting = false

  if choice == 1 then
    M.trust(root)
    if cb then
      cb(true)
    end
  elseif offer_parent and choice == 2 then
    M.trust(parent)
    if cb then
      cb(true)
    end
  else
    declined[root] = true
    if cb then
      cb(false)
    end
  end
end

--- Prompt once per session when entering an untrusted workspace interactively.
---@param path_or_buf? integer|string
function M.maybe_prompt(path_or_buf)
  if #vim.api.nvim_list_uis() == 0 or prompting then
    return
  end
  local path, skip = path_from(path_or_buf)
  if skip or not path or M.is_trusted(path) then
    return
  end
  local root = M.root(path)
  if declined[root] then
    return
  end
  M.prompt(root)
end

--- Run `on_trusted` if trusted, otherwise prompt first (interactive UI only).
---@param path_or_buf? integer|string
---@param on_trusted fun()
function M.require_trusted(path_or_buf, on_trusted)
  if M.is_trusted(path_or_buf) then
    return on_trusted()
  end
  if #vim.api.nvim_list_uis() == 0 then
    return vim.notify(
      "Restricted Mode: run :TrustWorkspace to enable this action.",
      vim.log.levels.WARN,
      { title = "Workspace Trust" }
    )
  end
  M.prompt(M.root(path_or_buf), function(trusted)
    if trusted then
      on_trusted()
    end
  end)
end

--- Wraps a callback (or Ex command string) so it runs only when the current
--- buffer/workspace is trusted (prompting first if interactive).
---@param fn fun()|string
---@return fun()
function M.guard(fn)
  return function()
    M.require_trusted(0, type(fn) == "string" and function()
      vim.cmd(fn)
    end or fn)
  end
end

function M.setup()
  if installed then
    return
  end
  installed = true

  -- Central gate: block every LSP server from starting in untrusted workspaces.
  local orig_start = vim.lsp.start
  vim.lsp.start = function(config, opts)
    local target = (config and config.root_dir)
      or (opts and opts.bufnr)
      or vim.api.nvim_get_current_buf()
    if not M.is_trusted(target) then
      return nil
    end
    return orig_start(config, opts)
  end

  local group = vim.api.nvim_create_augroup("WorkspaceTrust", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPre", "BufReadPost", "BufNewFile" }, {
    group = group,
    callback = function(ev)
      apply_restriction(ev.buf)
      if ev.event ~= "BufReadPre" then
        vim.schedule(function()
          if vim.api.nvim_buf_is_valid(ev.buf) then
            M.maybe_prompt(ev.buf)
          end
        end)
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "VimEnter", "DirChanged" }, {
    group = group,
    callback = function()
      vim.schedule(function()
        M.maybe_prompt(vim.fn.getcwd())
      end)
    end,
  })

  vim.api.nvim_create_user_command("TrustWorkspace", function(cmd)
    M.trust(cmd.args ~= "" and cmd.args or M.root(vim.fn.getcwd()))
  end, { nargs = "?", complete = "dir", desc = "Trust a workspace folder and enable extensions" })

  vim.api.nvim_create_user_command("UntrustWorkspace", function(cmd)
    M.untrust(cmd.args ~= "" and cmd.args or M.root(vim.fn.getcwd()))
  end, { nargs = "?", complete = "dir", desc = "Remove a folder from trusted workspaces" })

  vim.api.nvim_create_user_command("TrustList", function()
    local list = M.list()
    local msg = #list == 0 and "No trusted workspaces." or ("Trusted workspaces:\n  " .. table.concat(list, "\n  "))
    vim.notify(msg, vim.log.levels.INFO, { title = "Workspace Trust" })
  end, { desc = "List trusted workspace folders" })
end

return M
