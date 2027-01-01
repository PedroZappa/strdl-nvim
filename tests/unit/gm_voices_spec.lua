--- Deterministic unit specs for the generated GM voice catalogue.
---
--- Verifies dataset schema, provenance metadata, name lookup, bank lookup and
--- the `network_required` derivation used by the scaffold preset catalogue.
--- No file in this spec opens a network connection.
---@module 'tests.unit.gm_voices_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local gm = require('strdl.gm_voices')

test.run('generated GM voice catalogue is valid and bounded', function()
  test.eq(gm.load(), true, 'the bundled catalogue loads')
  local names = gm.names()
  test.eq(#names, 21, 'all 21 registered GM_FONTS keys are present')
  local sorted = true
  for index = 2, #names do
    if names[index] <= names[index - 1] then sorted = false end
  end
  test.eq(sorted, true, 'names are stored in deterministic order')
  test.eq(gm.is_known('gm_tenor_sax'), true, 'existing preset voice is known')
  test.eq(gm.is_known('gm_synth_bass_1'), true, 'unused registered voice is known')
  test.eq(gm.is_known('sine'), false, 'offline built-in synth is not a GM voice')
  test.eq(gm.is_known('gm_nonexistent'), false, 'unknown voice is rejected')
  test.eq(gm.is_known(nil), false, 'nil input is rejected')
end)

test.run('network requirement and bank provenance are derived from data', function()
  test.eq(gm.network_required('gm_piano'), true, 'GM voice needs on-demand fetch')
  test.eq(gm.network_required('sine'), false, 'offline synth needs no fetch')
  local banks = gm.presets('gm_piano')
  test.eq(type(banks), 'table', 'candidate banks are available')
  test.ok(#banks >= 1, 'at least one candidate bank is listed')
  test.eq(gm.presets('gm_nonexistent'), nil, 'unknown voice has no banks')
  local source = gm.source()
  test.eq(type(source), 'table', 'provenance metadata is present')
  test.eq(source.export, 'GM_FONTS', 'source export is recorded')
  test.ok(source.license_note:find('MIT', 1, true) ~= nil,
    'upstream license note is preserved')
end)

test.finish()
