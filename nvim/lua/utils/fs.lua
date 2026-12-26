-- Whole-file reads and writes, plain and JSON. Nothing here throws: a missing
-- or broken file reads as nil.
local M = {}

function M.read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local text = f:read "*a"
  f:close()
  return text
end

--- Creates `dir` (and parents) with owner-only permissions (0700).
function M.mkdir_private(dir)
  vim.fn.mkdir(dir, "p", tonumber("700", 8))
  pcall(vim.uv.fs_chmod, dir, tonumber("700", 8))
end

--- Returns true, or false and the reason. Creates the parent directory.
--- When `opts.private` is true, creates the parent with mode 0700 and chmods
--- the written file to 0600.
function M.write(path, text, opts)
  local parent = vim.fs.dirname(path)
  if opts and opts.private then
    M.mkdir_private(parent)
  else
    vim.fn.mkdir(parent, "p")
  end
  local f, err = io.open(path, "w")
  if not f then
    return false, err
  end
  f:write(text)
  f:close()
  if opts and opts.private then
    pcall(vim.uv.fs_chmod, path, tonumber("600", 8))
  end
  return true
end

function M.read_json(path)
  local text = M.read(path)
  if not text or text == "" then
    return nil
  end
  local ok, value = pcall(vim.json.decode, text)
  if ok then
    return value
  end
  return nil
end

function M.write_json(path, value, opts)
  return M.write(path, vim.json.encode(value), opts)
end

return M
