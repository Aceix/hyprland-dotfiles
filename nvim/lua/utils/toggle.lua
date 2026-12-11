-- On/off switches under <leader>u, one row each (the list is configs/toggles.lua):
--   { key, name, get = fn() -> bool, set = fn(bool), persist = bool, default = bool }
-- Snacks.toggle supplies the keymap, its which-key label and icon, and the
-- notification. `persist` rows are remembered across restarts (and need
-- `default`: the state the feature is in when nothing was saved).
--
-- which-key calls `get` each time <leader>u opens, and saved states are
-- re-applied at startup: neither may require() a lazy-loaded plugin. Read a
-- vim.g flag or check package.loaded instead.
local M = {}

local fs = require "utils.fs"

local path = vim.fn.stdpath "state" .. "/toggles.json"
local saved

local function load()
  if not saved then
    local data = fs.read_json(path)
    saved = type(data) == "table" and data or {}
  end
  return saved
end

local function save()
  fs.write_json(path, saved)
end

function M.setup(rows)
  for _, row in ipairs(rows) do
    local key, name = row[1], row[2]
    local id = vim.trim(name:lower():gsub("%W+", " ")):gsub(" ", "_")
    local set = row.set
    if row.persist then
      set = function(on)
        row.set(on)
        load()[id] = on
        save()
      end
      local state = load()[id]
      if state ~= nil and state ~= row.default then
        row.set(state)
      end
    end
    Snacks.toggle.new({ id = id, name = name, get = row.get, set = set }):map("<leader>u" .. key)
  end
end

--- Row for a remembered switch kept in the boolean `vim.g[var]`, which is
--- what the feature itself reads (and all a not-yet-loaded plugin needs).
--- `on_change(on)`, optional, applies it to whatever is already running.
function M.flag(key, name, var, default, on_change)
  return {
    key,
    name,
    persist = true,
    default = default,
    get = function()
      local v = vim.g[var]
      if v == nil then
        return default
      end
      return v
    end,
    set = function(on)
      vim.g[var] = on
      if on_change then
        on_change(on)
      end
    end,
  }
end

return M
