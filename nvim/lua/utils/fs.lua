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

--- Returns true, or false and the reason. Creates the parent directory.
function M.write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f, err = io.open(path, "w")
  if not f then
    return false, err
  end
  f:write(text)
  f:close()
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

function M.write_json(path, value)
  return M.write(path, vim.json.encode(value))
end

return M
