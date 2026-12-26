-- External commands, off the main loop. One place for the rules every caller
-- wants: never throw when the binary is missing, call back on the main loop
-- (so the callback may touch buffers and windows), text output.
local M = {}

--- Runs `cmd` (a list). `opts` are vim.system's (cwd, env, timeout, stdin...);
--- `cb(out)` gets vim.system's result. A command that can't be started calls
--- back with `code = -1` and the reason in `stderr`; a timeout gives code 124.
--- Returns the vim.SystemObj, or nil when it couldn't start.
function M.run(cmd, opts, cb)
  if type(opts) == "function" then
    cb, opts = opts, nil
  end
  cb = cb or function() end
  opts = vim.tbl_extend("keep", opts or {}, { text = true })
  local ok, handle = pcall(vim.system, cmd, opts, vim.schedule_wrap(cb))
  if ok then
    return handle
  end
  vim.schedule(function()
    cb { code = -1, signal = 0, stdout = "", stderr = "couldn't run " .. tostring(cmd[1]) }
  end)
end

--- What a failed command said, for an error message
function M.error_text(out)
  local text = vim.trim((out.stderr or "") .. "\n" .. (out.stdout or ""))
  return text ~= "" and text or ("exit code " .. tostring(out.code))
end

--- Shell-escapes every element of `argv` and joins them with spaces.
function M.shell_join(argv)
  return table.concat(vim.tbl_map(vim.fn.shellescape, argv), " ")
end

--- Escapes single quotes for a single-quoted Vimscript string literal.
function M.vim_sq(str)
  return (tostring(str):gsub("'", "''"))
end

--- Escapes backslashes and double quotes for an AppleScript string literal.
function M.applescript_str(str)
  return (tostring(str):gsub("\\", "\\\\"):gsub('"', '\\"'))
end

--- Builds a GVariant string-array literal of file:// URIs with `'` encoded.
function M.gvariant_uri_list(paths)
  local items = vim.tbl_map(function(p)
    local uri = vim.uri.from_fname(p):gsub("'", "%%27")
    return "'" .. uri .. "'"
  end, paths)
  return "[" .. table.concat(items, ", ") .. "]"
end

return M
