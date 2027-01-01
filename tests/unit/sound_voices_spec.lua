--- Deterministic unit specs for the offline sound voice catalogue.
---
--- Covers dataset integrity, source-derived categories, map-disabled gating,
--- filtering and provenance metadata without network or audio.
---@module 'tests.unit.sound_voices_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local voices = require('strdl.sound_voices')
local config = require('strdl.config')

test.run('sound voice catalogue is complete and attributed', function()
  test.eq(voices.load(), true, 'the bundled dataset loads')
  local entries = voices.entries({ all = true })
  test.eq(#entries, 1059, 'all 1059 name-only voices are present')
  local categories = voices.categories({ all = true })
  test.eq(#categories, 11, 'seven map sources plus four offline groups')
  test.eq(voices.is_voice('bd'), true, 'a known drum handle is present')
  test.eq(voices.is_voice('zzfx'), true, 'a zzfx synth handle is present')
  test.eq(voices.is_voice('no_such_voice'), false, 'unknown handle is rejected')
  test.eq(voices.is_voice(nil), false, 'nil handle is rejected')
  local source = voices.source()
  test.eq(type(source), 'table', 'provenance metadata is present')
  test.eq(source.snapshot_id, 'strudel-samples-2026-12-25',
    'snapshot id is recorded')
  test.eq(#source.sources, 7, 'seven upstream map sources are recorded')
end)

test.run('map-derived voice folders follow runtime.network.sample_maps', function()
  config.setup({})
  local enabled = voices.categories()
  test.eq(#enabled, 11, 'all eleven categories shown with maps enabled')
  config.setup({ runtime = { network = { sample_maps = false } } })
  local offline = voices.categories()
  test.eq(#offline, 4, 'only four offline groups remain when maps are disabled')
  for _, category in ipairs(offline) do
    test.eq(category.network, false,
      'offline category ' .. category.id .. ' has no map gate')
  end
  test.eq(#voices.entries({ category = 'dough-tidal-drum-machines' }), 0,
    'map-derived entries are hidden when sample_maps=false')
  config.setup({})
  test.eq(#voices.entries({ category = 'dough-tidal-drum-machines' }), 683,
    'map-derived entries return when sample_maps=true')
end)

test.run('voice catalogue filters by name, category and source', function()
  local by_name = voices.entries({ filter = 'AJKPercusyn' })
  test.eq(#by_name, 5, 'substring filter finds the alias and its four variants')
  test.eq(by_name[1].name, 'AJKPercusyn', 'exact handle sorts first')
  test.eq(by_name[1].category, 'todepond-bank-aliases',
    'handle resolves to its source-derived category')
  local by_category = voices.entries({ category = 'dough-piano' })
  test.eq(#by_category, 1, 'category filter narrows to its voices')
  local by_source = voices.entries({ filter = 'uzu-drumkit' })
  test.ok(#by_source > 0, 'source substring filter finds map entries')
  test.eq(voices.get('AJKPercusyn').origin, 'bank-alias',
    'get returns the entry metadata')
  test.eq(voices.get('no_such_voice'), nil, 'unknown get returns nil')
end)

test.finish()
