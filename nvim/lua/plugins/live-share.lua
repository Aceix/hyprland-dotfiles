-- The display name peers see is kept in Neovim's state, not here: it's asked
-- for the first time a session is hosted or joined, and :LiveShareName
-- changes it. The plugin reads vim.g.live_share_username whenever it sends it.
local file = vim.fn.stdpath "state" .. "/live-share-name"

local function save(name)
  name = vim.trim(name or "")
  if name == "" then
    return
  end
  vim.fn.writefile({ name }, file)
  vim.g.live_share_username = name
  vim.notify("Live Share name: " .. name, vim.log.levels.INFO, { title = "Live Share" })
  return name
end

-- Offers the git name and the login name, or one typed in; then `done(name)`
local function pick(done)
  local current = vim.g.live_share_username
  local choices = {}
  for _, name in ipairs {
    current or "", -- nil would end the list early
    vim.trim(vim.fn.system { "git", "config", "--global", "user.name" }),
    vim.uv.os_get_passwd().username,
  } do
    if name and name ~= "" and not vim.tbl_contains(choices, name) then
      choices[#choices + 1] = name
    end
  end
  choices[#choices + 1] = "Other…"
  vim.ui.select(choices, { prompt = "Live Share name (shown to peers)" }, function(choice)
    if choice == "Other…" then
      vim.ui.input({ prompt = "Live Share name: ", default = current }, function(name)
        done(save(name))
      end)
    elseif choice then
      done(save(choice))
    else
      done()
    end
  end)
end

local live_active = false
local watch_group = vim.api.nvim_create_augroup("LiveShareSensitiveGuard", { clear = true })

local function open_sensitive_buffers()
  local sensitive = require "utils.sensitive"
  local found = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" then
      local name = vim.api.nvim_buf_get_name(buf)
      if name ~= "" and sensitive.is(name) then
        found[#found + 1] = { buf = buf, name = name }
      end
    end
  end
  return found
end

local function set_active(on)
  live_active = on
  vim.api.nvim_clear_autocmds { group = watch_group }
  if not on then
    return
  end
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
    group = watch_group,
    callback = function(ev)
      if not live_active or vim.bo[ev.buf].buftype ~= "" then
        return
      end
      local name = vim.api.nvim_buf_get_name(ev.buf)
      if name ~= "" and require("utils.sensitive").is(name) then
        vim.notify(
          ("Sensitive file opened during Live Share:\n%s\n\nPeers receive raw unmasked text (camouflage.nvim only masks visually on your screen)."):format(
            vim.fn.fnamemodify(name, ":~")
          ),
          vim.log.levels.WARN,
          { title = "Live Share", important = true }
        )
      end
    end,
  })
end

local function guard_sensitive(proceed)
  local hits = open_sensitive_buffers()
  if #hits == 0 then
    return proceed()
  end
  local names = vim.tbl_map(function(h)
    return "  " .. vim.fn.fnamemodify(h.name, ":~")
  end, hits)
  local msg = table.concat({
    "Live Share Warning: sensitive file(s) are open:",
    table.concat(names, "\n"),
    "",
    "Live Share transmits raw unmasked text to peers (camouflage.nvim only masks visually on your screen).",
  }, "\n")
  local choice = vim.fn.confirm(msg, "&Cancel\n&Wipe sensitive buffers and continue\nContinue &anyway", 1, "Warning")
  if choice == 2 then
    for _, h in ipairs(hits) do
      pcall(vim.api.nvim_buf_delete, h.buf, { force = true })
    end
    proceed()
  elseif choice == 3 then
    proceed()
  end
end

return {
  "azratul/live-share.nvim",
  cmd = {
    "LiveShareHostStart",
    "LiveShareJoin",
    "LiveShareStop",
    "LiveShareServer",
    "LiveShareOpen",
    "LiveShareFollow",
    "LiveShareUnfollow",
    "LiveSharePeers",
    "LiveShareTerminal",
    "LiveShareWorkspace",
    "LiveShareDebugInfo",
  },
  init = function()
    local saved = vim.fn.filereadable(file) == 1 and vim.fn.readfile(file)[1]
    if saved and saved ~= "" then
      vim.g.live_share_username = saved
    end
    vim.api.nvim_create_user_command("LiveShareName", function(opts)
      if opts.args ~= "" then
        save(opts.args)
      else
        pick(function() end)
      end
    end, { nargs = "?", desc = "Set the name Live Share peers see" })
  end,
  config = function(_, opts)
    require("live-share").setup(opts)
    -- No name yet: ask before hosting or joining, then check sensitive buffers
    local commands = require "live-share.commands"
    for _, key in ipairs { "host_start", "join" } do
      local run = commands[key]
      commands[key] = function(...)
        local args = { ... }
        local function go()
          guard_sensitive(function()
            set_active(true)
            run(unpack(args))
          end)
        end
        if vim.g.live_share_username then
          return go()
        end
        pick(function(name)
          if name then
            go()
          end
        end)
      end
    end
    if commands.stop then
      local stop = commands.stop
      commands.stop = function(...)
        set_active(false)
        return stop(...)
      end
    end
  end,
}
