-- Template for matugen (https://github.com/InioX/matugen): rendered to
-- ~/.config/nvim/lua/themes/matugen.lua, a normal NvChad (base46) theme, so
-- the statusline, tabs, side bar and every plugin follow the wallpaper.
-- Setup: see "Wallpaper colours (matugen)" in the README.
local M = {}

M.base_30 = {
  white = "{{colors.on_surface.default.hex}}",
  darker_black = "{{colors.surface_container_lowest.default.hex}}",
  black = "{{colors.surface.default.hex}}", -- the editor background
  black2 = "{{colors.surface_container_low.default.hex}}",
  one_bg = "{{colors.surface_container.default.hex}}",
  one_bg2 = "{{colors.surface_container_high.default.hex}}",
  one_bg3 = "{{colors.surface_container_highest.default.hex}}",
  grey = "{{colors.outline_variant.default.hex}}",
  grey_fg = "{{colors.outline.default.hex}}",
  grey_fg2 = "{{colors.outline.default.hex}}",
  light_grey = "{{colors.on_surface_variant.default.hex}}",
  line = "{{colors.surface_container_high.default.hex}}", -- window separators
  statusline_bg = "{{colors.surface_container_low.default.hex}}",
  lightbg = "{{colors.surface_container_high.default.hex}}",
  lightbg2 = "{{colors.surface_container.default.hex}}",
  pmenu_bg = "{{colors.primary.default.hex}}",
  folder_bg = "{{colors.primary.default.hex}}",

  -- Accents from the wallpaper
  blue = "{{colors.primary.default.hex}}",
  nord_blue = "{{colors.primary_fixed_dim.default.hex}}",
  purple = "{{colors.secondary.default.hex}}",
  dark_purple = "{{colors.secondary_fixed_dim.default.hex}}",
  pink = "{{colors.tertiary.default.hex}}",
  baby_pink = "{{colors.tertiary_fixed_dim.default.hex}}",
  teal = "{{colors.tertiary.default.hex}}",
  cyan = "{{colors.tertiary_fixed_dim.default.hex}}",
  red = "{{colors.error.default.hex}}",

  -- Colours with a fixed meaning (added lines, warnings): Material palettes
  -- have no green or yellow, so these don't follow the wallpaper
  green = "#9ece6a",
  vibrant_green = "#b5e48c",
  yellow = "#e0af68",
  sun = "#ecc48d",
  orange = "#e59866",
}

M.base_16 = {
  base00 = "{{colors.surface.default.hex}}",
  base01 = "{{colors.surface_container.default.hex}}",
  base02 = "{{colors.surface_container_high.default.hex}}",
  base03 = "{{colors.outline.default.hex}}",
  base04 = "{{colors.on_surface_variant.default.hex}}",
  base05 = "{{colors.on_surface.default.hex}}",
  base06 = "{{colors.on_surface.default.hex}}",
  base07 = "{{colors.on_surface.default.hex}}",
  base08 = "{{colors.error.default.hex}}",
  base09 = "{{colors.tertiary.default.hex}}",
  base0A = "{{colors.secondary.default.hex}}",
  base0B = "{{colors.primary.default.hex}}",
  base0C = "{{colors.tertiary.default.hex}}",
  base0D = "{{colors.primary.default.hex}}",
  base0E = "{{colors.secondary.default.hex}}",
  base0F = "{{colors.on_surface_variant.default.hex}}",
}

M.type = "{{mode}}"

M = require("base46").override_theme(M, "matugen")

return M
