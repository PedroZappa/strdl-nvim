--- Deterministic specs for colorscheme-aware UI highlights.
--
-- Verifies that every Strdl* UI group links to a standard Neovim highlight
-- instead of hardcoding colors, that user/colorscheme definitions win, and
-- that changing a core theme group propagates to the plugin UI.
---@module 'tests.unit.highlights_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local highlights = require('strdl.highlights')

test.run('all UI groups link to core Neovim highlights without fixed colors', function()
  local count = 0
  for name, spec in pairs(highlights.GROUPS) do
    count = count + 1
    test.eq(type(spec.link), 'string', name .. ' links to a core group')
    test.eq(spec.fg, nil, name .. ' has no hardcoded foreground')
    test.eq(spec.bg, nil, name .. ' has no hardcoded background')
    local target = vim.api.nvim_get_hl(0, { name = spec.link })
    test.ok(next(target) ~= nil, spec.link .. ' exists in the core theme')
  end
  test.ok(count >= 25, 'sidebar, float, picker and dashboard groups are covered')
end)

test.run('ensure defines theme-linked defaults and preserves user highlights', function()
  vim.api.nvim_set_hl(0, 'StrdlSidebarHeader', { fg = 0x123456, bold = true })
  highlights.ensure()
  local custom = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarHeader' })
  test.eq(custom.fg, 0x123456, 'existing user highlight is not overwritten')
  test.eq(custom.link, nil, 'user definition keeps precedence over links')

  highlights.ensure({ 'StrdlHoverTitle' })
  local linked = vim.api.nvim_get_hl(0, { name = 'StrdlHoverTitle' })
  test.eq(linked.link, 'Statement', 'missing group links to Statement')
  test.eq(linked.default, true, 'definition is a default so themes win')

  local first = 0x112233
  local second = 0x445566
  vim.api.nvim_set_hl(0, 'Statement', { fg = first })
  test.eq(vim.api.nvim_get_hl(0, { name = linked.link }).fg, first,
    'sidebar header follows the active Statement foreground')
  vim.api.nvim_set_hl(0, 'Statement', { fg = second })
  test.eq(vim.api.nvim_get_hl(0, { name = linked.link }).fg, second,
    'changing the colorscheme propagates without re-defining Strdl groups')

  vim.api.nvim_set_hl(0, 'StrdlSidebarHeader', {})
  vim.api.nvim_set_hl(0, 'Statement', {})
end)

test.run('section headers and console keys use distinct core highlight links', function()
  for _, name in ipairs({
    'StrdlSidebarHeader', 'StrdlSidebarTab', 'StrdlFloatHeader',
    'StrdlHoverTitle', 'StrdlDashboardTitle', 'StrdlDashboardSection',
  }) do
    test.eq(highlights.GROUPS[name].link, 'Statement',
      name .. ' uses a header colour distinct from keys')
  end
  for _, name in ipairs({
    'StrdlConsoleKey', 'StrdlFloatArgKey', 'StrdlDashboardKey',
  }) do
    test.eq(highlights.GROUPS[name].link, 'Identifier',
      name .. ' keeps the key colour')
  end
end)

test.finish()
