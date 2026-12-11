-- The parsers every machine gets. nvim-treesitter is on its `main` branch,
-- which has no setup() options: plugins/treesitter.lua builds whatever is
-- listed here and missing (utils/ts_parsers.lua), at startup, in the
-- background. NvChad's `:TSInstallAll` reads the same list. Building needs a
-- C compiler; the `tree-sitter` CLI is fetched when it isn't on $PATH.
-- Languages set up on first use add theirs in lua/langs.
return {
  ensure_installed = {
    "bash",
    "angular",
    "css",
    "scss",
    "dart",
    "dockerfile",
    "go",
    "gomod",
    "gowork",
    "gosum",
    "gotmpl",
    "graphql",
    "html",
    "java",
    "javascript",
    "jsdoc",
    "json",
    "jsonc",
    "lua",
    "markdown",
    "markdown_inline",
    "python",
    "regex",
    "rust",
    "svelte",
    "toml",
    "tsx",
    "typescript",
    "vue",
    "yaml",
    "xml",
    "vim",
    "vimdoc",
    "astro",
  },
}
