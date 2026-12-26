-- Background git calls and "which repo is this" for everything that asks:
-- statusline, sidebar, git panel, autofetch, git host, autoreload.
local M = {}

-- A missing credential must fail, not wait on a prompt nobody can see, and a
-- background `status` must not take the index lock from the user's own git
M.env = { GIT_TERMINAL_PROMPT = "0", GIT_OPTIONAL_LOCKS = "0" }

--- `git <args>` off the main loop; `cb(out)` runs on it. `opts`: cwd, timeout
--- (ms), stdin. See utils/proc.lua for how failures are reported.
function M.run(args, opts, cb)
  if type(opts) == "function" then
    cb, opts = opts, nil
  end
  opts = vim.tbl_extend("keep", { env = M.env }, opts or {})
  local cmd = { "git", "--no-pager", "-c", "core.fsmonitor=false" }
  vim.list_extend(cmd, args)
  return require("utils.proc").run(cmd, opts, cb)
end

--- stdout split into lines; {} when the command failed
function M.lines(out)
  if out.code ~= 0 or not out.stdout then
    return {}
  end
  return vim.split(vim.trim(out.stdout), "\n", { trimempty = true })
end

-- vim.fs.root walks up the filesystem, so answers are remembered: per buffer
-- in b:git_root ("" = no repo), per directory below. A "no repo" answer for a
-- directory expires, so `git init` is noticed.
local dirs = {}
local MISS_TTL_MS = 5000

--- The repo containing directory `dir` (default: the cwd), or nil
function M.dir_root(dir)
  dir = dir or vim.uv.cwd()
  local hit = dirs[dir]
  local now = vim.uv.now()
  if hit and (hit.root or now - hit.at < MISS_TTL_MS) then
    return hit.root
  end
  local root = vim.fs.root(dir, ".git")
  dirs[dir] = { root = root, at = now }
  return root
end

--- The repo containing buffer `buf`'s file, or nil
function M.buf_root(buf)
  buf = buf ~= 0 and buf or vim.api.nvim_get_current_buf()
  local cached = vim.b[buf].git_root
  if cached then
    return cached ~= "" and cached or nil
  end
  local root = vim.api.nvim_buf_get_name(buf) ~= "" and vim.fs.root(buf, ".git") or nil
  vim.b[buf].git_root = root or ""
  return root
end

--- The repo containing `path` (a file or directory), or nil
function M.path_root(path)
  local stat = vim.uv.fs_stat(path)
  return M.dir_root(stat and stat.type == "directory" and path or vim.fs.dirname(path))
end

return M
