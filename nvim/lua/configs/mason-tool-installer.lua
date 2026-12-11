return {
  -- Everything the LSP/format/debug configs expect, so a fresh machine
  -- reproduces this one instead of relying on ~/.local/share/nvim/mason.
  ensure_installed = {
    -- Go
    "gopls",
    "golangci-lint",
    "golangci-lint-langserver",
    "gofumpt",
    "goimports",
    "delve",
    "go-debug-adapter",
    -- TS/JS, Vue/Nuxt, React/Next, Svelte, Angular
    "vtsls",
    "vue-language-server", -- also provides @vue/typescript-plugin for vtsls
    "svelte-language-server",
    "angular-language-server",
    "eslint-lsp",
    "js-debug-adapter",
    -- Web
    "html-lsp",
    "css-lsp",
    "tailwindcss-language-server",
    "emmet-language-server",
    "prettierd",
    "prettier",
    -- Data / config / markup
    "json-lsp",
    "yaml-language-server",
    "lemminx",
    "dockerfile-language-server",
    -- (the Compose and Bash servers come with their first file: lua/langs)
    "shfmt",
    "stylua",
    "lua-language-server", -- NvChad enables lua_ls for this config
    -- WebAssembly text
    "wasm-language-tools",
    -- Java: the LSP plus the debug/test bundles configs/jdtls.lua loads
    "jdtls",
    "java-debug-adapter",
    "java-test",
    -- Python: types/IntelliSense, plus lint + format + import sorting
    "basedpyright",
    "ruff",
    -- Python / Dart debuggers
    "debugpy",
    "dart-debug-adapter",
    -- Every filetype
    "typos-lsp",
    -- Copilot: ghost text and next-edit suggestions (plugins/sidekick.lua)
    {
      "copilot-language-server",
      condition = function()
        return not require("remote").is_remote
      end,
    },
  },
  -- Every name above is Mason's own, so the name-translating integrations
  -- (which load mason-nvim-dap and friends at startup) have nothing to do
  integrations = { ["mason-lspconfig"] = false, ["mason-null-ls"] = false, ["mason-nvim-dap"] = false },
  -- don't compete with first paint
  start_delay = 3000,
}
