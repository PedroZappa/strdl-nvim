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
local effects = require('strdl.effects')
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

  local original_statement = vim.api.nvim_get_hl(0, { name = 'Statement' })
  local first = 0x112233
  local second = 0x445566
  vim.api.nvim_set_hl(0, 'Statement', { fg = first })
  test.eq(vim.api.nvim_get_hl(0, { name = linked.link }).fg, first,
    'sidebar header follows the active Statement foreground')
  vim.api.nvim_set_hl(0, 'Statement', { fg = second })
  test.eq(vim.api.nvim_get_hl(0, { name = linked.link }).fg, second,
    'changing the colorscheme propagates without re-defining Strdl groups')

  vim.api.nvim_set_hl(0, 'StrdlSidebarHeader', {})
  vim.api.nvim_set_hl(0, 'Statement', original_statement)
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

--- Every vetted effect owns a theme-linked slider highlight group; distortion
--- and modulation effects share the purple link while other categories stay
--- distinct (ADR-0097).
test.run('mixer bus slider colours are dedicated and theme-linked', function()
  highlights.ensure()
  local links = {}
  local purple_count = 0
  for _, name in ipairs(effects.names()) do
    local group = effects.highlight(name)
    test.ok(group:find('StrdlSlider', 1, true) ~= nil,
      name .. ' resolves to a dedicated slider group')
    local spec = highlights.GROUPS[group]
    test.ok(spec ~= nil, group .. ' is registered in the highlight palette')
    test.eq(type(spec.link), 'string', group .. ' links to a core group')
    test.eq(spec.fg, nil, group .. ' has no hardcoded foreground')
    test.eq(spec.bg, nil, group .. ' has no hardcoded background')
    test.ok(next(vim.api.nvim_get_hl(0, { name = spec.link })) ~= nil,
      spec.link .. ' exists in the core theme')
    if effects.PURPLE_EFFECTS[name] then
      test.eq(spec.link, effects.PURPLE_LINK,
        group .. ' uses the purple distortion/modulation colour')
      purple_count = purple_count + 1
    else
      test.eq(links[spec.link], nil,
        group .. ' uses a distinct core colour link outside the purple category')
      links[spec.link] = group
    end
  end
  test.eq(purple_count, 4, 'acid, lofi, pulse and tape share the purple link')
  test.eq(effects.PURPLE_LINK, 'Statement', 'purple link stays theme-linked')
  for link in pairs(links) do
    test.ok(link ~= effects.PURPLE_LINK,
      link .. ' does not collide with the purple category')
  end
  test.eq(highlights.GROUPS[effects.highlight('warm')].link, 'DiagnosticWarn',
    'warm gain colour stays linked to DiagnosticWarn')
  test.eq(effects.highlight(nil), 'StrdlSlider', 'unknown effect keeps default slider')
  test.eq(effects.highlight('not_a_chain'), 'StrdlSlider',
    'unvetted effect keeps default slider')
  test.eq(highlights.GROUPS.StrdlSlider.link, 'Special',
    'default slider group stays linked to Special')
end)

test.finish()
