-- Group names for the key menu, in one place. They live in the spec, not in
-- mappings.lua, so which-key still loads on its first key rather than at startup.
return {
  "folke/which-key.nvim",
  opts = function(_, opts)
    opts.spec = {
      { "<leader>a", group = "AI Agents" },
      { "<leader>c", group = "Code / LSP" },
      { "<leader>cd", group = "Diagnostics / Trouble" },
      { "<leader>cT", group = "Test (Neotest)" },
      { "<leader>cj", group = "Language (Java / Rust)" },
      { "<leader>cx", group = "Refactor" },
      { "<leader>f", group = "Find / Telescope" },
      { "<leader>s", group = "Search & Replace" },
      { "<leader>d", group = "Debugger" },
      { "<leader>u", group = "UI Toggles" },
      { "<leader>uB", group = "Bottom Panel Tabs" },
      { "<leader>t", group = "Terminal" },
      { "<leader>T", group = "Tools" },
      { "<leader>g", group = "Git" },
      { "<leader>gk", group = "Merge Conflict" },
      { "<leader>r", group = "Remote (SSH / Devcontainer)" },
      { "<leader>o", group = "Tasks" },
      { "<leader>N", group = "Notebook (Jupyter)" },
      { "<leader>w", group = "Windows" },
      { "gs", group = "Surround" },
    }
    return opts
  end,
}
