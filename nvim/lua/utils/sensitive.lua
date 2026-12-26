-- Files whose contents shouldn't leave the buffer: no swap, undo or backup
-- copies (options.lua), no local-history snapshots (utils/local_history.lua)
-- and no completion, which would offer their words in other buffers.
-- Single source of truth shared with plugins/camouflage.lua and plugins/live-share.lua.
local M = {}

-- Entries with a `parser` are also visually masked by camouflage.nvim.
M.specs = {
  { patterns = { ".env", ".env.*", "*.env", ".envrc" }, parser = "env" },
  { patterns = { "credentials" }, parser = "properties" },
  { patterns = { ".netrc" }, parser = "netrc" },
  { patterns = { "*.tfvars" }, parser = "hcl" },
  {
    patterns = {
      "*.tfvars.json",
      "*.pem",
      "*.key",
      "*/.ssh/*",
      "*/.aws/credentials",
      "*/.npmrc",
      "*/.pypirc",
      "*/.git-credentials",
      "*/.kube/config",
      "*/.docker/config.json",
      "*/.gitlab.nvim",
      "*/db_ui/connections.json",
    },
  },
}

-- Derive deduplicated autocmd / backupskip / matching patterns.
-- Bare filenames (no `/` and no leading `*`) are prefixed with `*/`.
local patterns, seen = {}, {}
for _, spec in ipairs(M.specs) do
  for _, p in ipairs(spec.patterns) do
    local glob = (p:find("/", 1, true) or p:sub(1, 1) == "*") and p or ("*/" .. p)
    if not seen[glob] then
      seen[glob] = true
      patterns[#patterns + 1] = glob
    end
  end
end
M.patterns = patterns

--- Flat list of file globs masked by camouflage.nvim (for lazy event triggers).
function M.camouflage_files()
  local out = {}
  for _, spec in ipairs(M.specs) do
    if spec.parser then
      vim.list_extend(out, spec.patterns)
    end
  end
  return out
end

--- Pattern table for camouflage.nvim `opts.patterns`.
function M.camouflage_patterns()
  local out = {}
  for _, spec in ipairs(M.specs) do
    if spec.parser then
      out[#out + 1] = { file_pattern = vim.deepcopy(spec.patterns), parser = spec.parser }
    end
  end
  return out
end

local regexes
function M.is(path)
  if not path or path == "" then
    return false
  end
  regexes = regexes or vim.tbl_map(function(glob)
    return vim.regex(vim.fn.glob2regpat(glob))
  end, M.patterns)
  local norm = vim.fs.normalize(path)
  local rooted = norm:sub(1, 1) == "/" and norm or ("/" .. norm)
  for _, re in ipairs(regexes) do
    if re:match_str(norm) or re:match_str(rooted) then
      return true
    end
  end
  return false
end

local temp_dirs
--- Scratch files of other tools (git's COMMIT_EDITMSG aside): query buffers,
--- `$EDITOR` round-trips, ...
function M.is_temp(path)
  if not temp_dirs then
    temp_dirs = { "/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/" }
    local tmp = vim.uv.os_tmpdir()
    if tmp then
      temp_dirs[#temp_dirs + 1] = vim.fs.normalize(tmp) .. "/"
    end
  end
  for _, dir in ipairs(temp_dirs) do
    if vim.startswith(path, dir) then
      return true
    end
  end
  return false
end

function M.setup()
  vim.opt.backupskip:append(M.patterns)
  vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
    group = vim.api.nvim_create_augroup("SensitiveFiles", { clear = true }),
    pattern = M.patterns,
    callback = function(ev)
      vim.bo[ev.buf].swapfile = false
      vim.bo[ev.buf].undofile = false
      vim.b[ev.buf].completion = false -- blink.cmp
    end,
  })
end

return M
