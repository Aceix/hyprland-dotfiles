-- Recent projects and the "Switch Project" picker. A project is a directory
-- with a .git that Neovim's working directory has been in; the list is kept
-- in the state directory, most recent first. Picking one drops all buffers
-- and shows a fresh dashboard, like Neovim just restarted inside it.
local M = {}

local fs = require "utils.fs"

local FILE = vim.fn.stdpath "state" .. "/projects.json"
local MAX = 50

-- project.nvim's history (one path per line, oldest first), which this replaced
local function legacy()
  local out = {}
  local text = fs.read(vim.fn.stdpath "data" .. "/project_nvim/project_history") or ""
  for path in text:gmatch "[^\n]+" do
    table.insert(out, 1, path)
  end
  return out
end

local function load()
  local list = fs.read_json(FILE)
  return type(list) == "table" and list or legacy()
end

--- Projects that still exist, most recent first
function M.recent()
  return vim.tbl_filter(function(path)
    return type(path) == "string" and vim.uv.fs_stat(path) ~= nil
  end, load())
end

local function record(dir)
  if not dir or dir == vim.env.HOME or not vim.uv.fs_stat(dir .. "/.git") then
    return
  end
  local list = M.recent()
  if list[1] == dir then
    return
  end
  list = vim.tbl_filter(function(path)
    return path ~= dir
  end, list)
  table.insert(list, 1, dir)
  fs.write_json(FILE, vim.list_slice(list, 1, MAX))
end

-- true when it's fine to drop every buffer: nothing unsaved, or the user chose
local function buffers_settled()
  local unsaved = vim.tbl_filter(function(buf)
    return vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified and vim.bo[buf].buftype == ""
  end, vim.api.nvim_list_bufs())
  if #unsaved == 0 then
    return true
  end
  local choice = vim.fn.confirm(
    ("%d file%s with unsaved changes. Save before switching project?"):format(#unsaved, #unsaved == 1 and "" or "s"),
    "&Save all\n&Discard\n&Cancel",
    3,
    "Question"
  )
  if choice == 1 then
    local ok, err = pcall(vim.cmd.wall)
    if not ok then
      vim.notify("Not switching project: " .. tostring(err), vim.log.levels.ERROR)
    end
    return ok
  end
  return choice == 2
end

function M.open(dir)
  if not buffers_settled() then
    return
  end
  vim.cmd.cd(vim.fn.fnameescape(dir))
  vim.cmd "silent! %bdelete!"
  require("nvchad.nvdash").open()
end

function M.switch_project()
  local pickers = require "telescope.pickers"
  local finders = require "telescope.finders"
  local telescope_config = require("telescope.config").values
  local actions = require "telescope.actions"
  local action_state = require "telescope.actions.state"
  local entry_display = require "telescope.pickers.entry_display"

  local results = M.recent()
  if #results == 0 then
    return vim.notify "No projects yet: open Neovim in a git repository and it will be listed here"
  end

  local displayer = entry_display.create {
    separator = " ",
    items = { { width = 30 }, { remaining = true } },
  }

  pickers
    .new({}, {
      prompt_title = "Switch Project",
      previewer = false,
      finder = finders.new_table {
        results = results,
        entry_maker = function(entry)
          local name = vim.fn.fnamemodify(entry, ":t")
          return {
            display = function(e)
              return displayer { e.name, { vim.fn.fnamemodify(e.value, ":~"), "Comment" } }
            end,
            name = name,
            value = entry,
            ordinal = name .. " " .. entry,
          }
        end,
      },
      sorter = telescope_config.generic_sorter {},
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          local selection = action_state.get_selected_entry()
          actions.close(prompt_bufnr)
          if selection then
            M.open(selection.value)
          end
        end)
        return true
      end,
    })
    :find()
end

function M.setup()
  vim.api.nvim_create_autocmd({ "VimEnter", "DirChanged" }, {
    group = vim.api.nvim_create_augroup("RecentProjects", { clear = true }),
    callback = function()
      -- (off the startup path, and after a burst of :cd's has settled)
      vim.schedule(function()
        record(vim.uv.cwd())
      end)
    end,
  })
end

return M
