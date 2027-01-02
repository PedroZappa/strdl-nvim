--- Colorscheme-aware highlight definitions for strdl.nvim UI groups.
--
-- Every `Strdl*` editor UI group links to a standard Neovim highlight group
-- instead of hardcoding RGB colors, so the sidebar, floats, picker, dashboard
-- and per-effect mixer slider bars follow the active colorscheme. Definitions
-- use `default = true` and skip groups the user or a colorscheme already
-- defines. Canvas painter colors in `visualization/` are pattern data, not
-- editor UI, and are unaffected.
---@module 'strdl.highlights'

local effects = require('strdl.effects')

local M = {}

--- Map of plugin UI group names to standard Neovim highlight links.
---@type table<string, table>
M.GROUPS = {
  StrdlSlider = { link = 'Special' },
  StrdlMixerEffect = { link = 'Comment' },
  StrdlGitModified = { link = 'DiagnosticWarn', bold = true },
  StrdlGitAdded = { link = 'DiagnosticOk', bold = true },
  StrdlGitUntracked = { link = 'DiagnosticInfo', bold = true },
  -- Section and document headers use Statement so they stay visually distinct
  -- from Identifier-based setting and console keys in themes where Title,
  -- Directory and Identifier share a foreground colour.
  StrdlHoverTitle = { link = 'Statement', bold = true },
  StrdlFloatComment = { link = 'Comment' },
  StrdlFloatHeader = { link = 'Statement', bold = true },
  StrdlFloatArgKey = { link = 'Identifier', bold = true },
  StrdlFloatArgType = { link = 'Type', italic = true },
  StrdlFloatTag = { link = 'Special', italic = true },
  StrdlConsoleKey = { link = 'Identifier', bold = true },
  StrdlConsoleSubKey = { link = 'Special' },
  StrdlSidebarHeader = { link = 'Statement', bold = true },
  StrdlSidebarTab = { link = 'Statement', bold = true, underline = true },
  StrdlSidebarTabInactive = { link = 'Comment' },
  StrdlSidebarFolder = { link = 'Directory' },
  StrdlSidebarFamily = { link = 'Type', bold = true },
  StrdlSidebarVoice = { link = 'String' },
  StrdlSidebarFilter = { link = 'WarningMsg' },
  StrdlSidebarFold = { link = 'WarningMsg', bold = true, underline = true },
  StrdlSidebarAction = { link = 'PmenuSel', bold = true },
  StrdlSidebarReset = { link = 'ErrorMsg', bold = true },
  StrdlSidebarFooter = { link = 'Comment' },
  StrdlSidebarSeparator = { link = 'WinSeparator' },
  StrdlPickerSelected = { link = 'PmenuSel', bold = true },
  StrdlDashboardTitle = { link = 'Statement', bold = true },
  StrdlDashboardSection = { link = 'Statement', bold = true },
  StrdlDashboardKey = { link = 'Identifier', bold = true },
  StrdlDashboardValue = { link = 'Normal' },
  StrdlDashboardGood = { link = 'DiagnosticOk' },
  StrdlDashboardWarn = { link = 'DiagnosticWarn' },
  StrdlDashboardBad = { link = 'DiagnosticError' },
  StrdlDashboardOff = { link = 'Comment' },
  StrdlDashboardCommand = { link = 'Function' },
  StrdlDashboardNote = { link = 'Comment', italic = true },
}

for group, spec in pairs(effects.slider_highlights()) do
  M.GROUPS[group] = spec
end

--- Define plugin UI highlight groups as theme-linked defaults.
--
-- With no argument, defines every group in `M.GROUPS`; a list restricts the
-- definition to those names. Existing user or colorscheme definitions are
-- never overwritten.
---@param names string[]|nil Optional subset of group names to define.
---@return nil Nothing; the function acts through side effects.
function M.ensure(names)
  local wanted = names or vim.tbl_keys(M.GROUPS)
  for _, name in ipairs(wanted) do
    local spec = M.GROUPS[name]
    if spec and vim.fn.hlexists(name) == 0 then
      local hl = vim.deepcopy(spec)
      hl.default = true
      vim.api.nvim_set_hl(0, name, hl)
    end
  end
end

return M
