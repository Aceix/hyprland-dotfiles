--- `require "utils.notify" "Git"` -> notify(msg, level?) with that title, so
--- every message says which part of the editor is talking.
return function(title)
  return function(msg, level)
    vim.notify(msg, level or vim.log.levels.INFO, { title = title })
  end
end
