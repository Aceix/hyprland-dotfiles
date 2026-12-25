-- Fixes for the row selected in the Problems panel (plugins/trouble.lua): one
-- problem, or every one under a file / severity row.
local M = {}

local ns = vim.api.nvim_create_namespace "problem_fix"

-- The diagnostics of the row's problems
local function selected(ctx)
  return ctx.node and vim.tbl_map(function(item)
    return item.item
  end, ctx.node:flatten()) or {}
end

-- A problem as it is now: earlier fixes move it, or solve it (nil)
local function refind(p)
  local d = p.d
  local row = vim.api.nvim_buf_get_extmark_by_id(d.bufnr, ns, p.mark, {})[1]
  local best
  for _, c in ipairs(vim.diagnostic.get(d.bufnr)) do
    if c.message == d.message and c.source == d.source and c.code == d.code then
      if not best or math.abs(c.lnum - row) < math.abs(best.lnum - row) then
        best = c
      end
    end
  end
  return best
end

-- Calls `done` once the buffer's diagnostics have caught up with an edit
local function after_update(buf, done)
  local au
  local function go()
    if au then
      pcall(vim.api.nvim_del_autocmd, au)
      au = nil
      vim.schedule(done)
    end
  end
  au = vim.api.nvim_create_autocmd("DiagnosticChanged", { buffer = buf, callback = go })
  vim.defer_fn(go, 2000) -- a fix that changes no diagnostic
end

-- Opens the code action picker, then calls `done` with what became of it:
-- "fixed", "skipped" (<C-s>) or "stopped" (<Esc>)
local function pick(opts, done)
  local picker = require "tiny-code-action.pickers.telescope"
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("ProblemFix", {}),
    pattern = "TelescopePrompt",
    once = true,
    callback = function(ev)
      local result = "stopped"
      local apply = picker.apply_action
      picker.apply_action = function(...)
        result = "fixed"
        return apply(...)
      end
      vim.keymap.set({ "n", "i" }, "<C-s>", function()
        result = "skipped"
        require("telescope.actions").close(ev.buf)
      end, { buffer = ev.buf, desc = "Skip this problem" })
      vim.api.nvim_create_autocmd("BufWipeout", {
        buffer = ev.buf,
        once = true,
        -- scheduled: the picker closes before it applies the choice
        callback = vim.schedule_wrap(function()
          picker.apply_action = apply
          done(result)
        end),
      })
    end,
  })
  require("tiny-code-action").code_action(opts)
end

--- Offers each problem's code actions in turn
function M.code_action(view, ctx)
  local problems = {}
  for _, d in ipairs(selected(ctx)) do
    vim.fn.bufload(d.bufnr)
    local row = math.min(d.lnum, vim.api.nvim_buf_line_count(d.bufnr) - 1)
    local mark = vim.api.nvim_buf_set_extmark(d.bufnr, ns, row, 0, {})
    problems[#problems + 1] = { d = d, mark = mark }
  end

  local i, count = 0, { fixed = 0, skipped = 0, ["without actions"] = 0 }

  local function finish()
    pcall(vim.api.nvim_del_augroup_by_name, "ProblemFix")
    for _, p in ipairs(problems) do
      pcall(vim.api.nvim_buf_del_extmark, p.d.bufnr, ns, p.mark)
    end
    if #problems > 1 or count["without actions"] > 0 then
      vim.notify(
        ("Code actions: %d fixed, %d skipped, %d without actions"):format(
          count.fixed,
          count.skipped,
          count["without actions"]
        )
      )
    end
  end

  local function step()
    i = i + 1
    local p = problems[i]
    if not p then
      return finish()
    end
    local d = refind(p)
    if not d then
      return step()
    end
    view:jump { buf = d.bufnr, pos = { d.lnum + 1, d.col } }
    -- after the jump, which view:jump() does at once
    vim.schedule(function()
      local range = {
        start = { d.lnum + 1, d.col },
        ["end"] = { (d.end_lnum or d.lnum) + 1, d.end_col or d.col },
      }
      local context = { diagnostics = { d.user_data and d.user_data.lsp } }
      local function none()
        count["without actions"] = count["without actions"] + 1
        step()
      end
      if #vim.lsp.get_clients { bufnr = d.bufnr, method = "textDocument/codeAction" } == 0 then
        return none()
      end
      -- tiny-code-action says nothing back when it finds none, so ask first
      vim.lsp.buf_request_all(d.bufnr, "textDocument/codeAction", function(client)
        local params = vim.lsp.util.make_given_range_params(range.start, range["end"], d.bufnr, client.offset_encoding)
        params.context = context
        return params
      end, function(responses)
        if not vim.iter(vim.tbl_values(responses)):any(function(r)
          return r.result and #r.result > 0
        end) then
          return none()
        end
        pick({ context = context, range = range }, function(result)
          if result == "stopped" then
            return finish()
          end
          count[result] = count[result] + 1
          if result == "fixed" and problems[i + 1] then
            after_update(d.bufnr, step)
          else
            step()
          end
        end)
      end)
    end)
  end

  step()
end

--- Hands the problems to an agent in the side pane (plugins/sidekick.lua)
function M.ai(_, ctx)
  local diagnostics = selected(ctx)
  if #diagnostics == 0 then
    return
  end
  -- Ready-made text rather than `msg`, which would expand any {...} in the
  -- messages as sidekick templates
  local text = { { { "Fix these problems:\n" } } }
  for _, d in ipairs(diagnostics) do
    local origin = vim.trim(("%s %s"):format(d.source or "", d.code or ""))
    local line = ("- %s:%d:%d %s: %s%s"):format(
      vim.fn.fnamemodify(vim.api.nvim_buf_get_name(d.bufnr), ":."),
      d.lnum + 1,
      d.col + 1,
      vim.diagnostic.severity[d.severity]:lower(),
      (d.message:gsub("%s*\n%s*", " ")),
      origin ~= "" and (" (" .. origin .. ")") or ""
    )
    text[#text + 1] = { { line } }
  end
  require("sidekick.cli").send { text = text, submit = true }
end

return M
