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

--- Count every entry exposed by one family view.
---
---@param view table Result from `M.family_view`.
---@return integer Total handle count.
---@private
local function view_count(view)
  local total = #view.flat
  for _, group in ipairs(view.groups) do
    total = total + #group.entries
  end
  return total
end

test.run('source descriptors expose upstream provenance for info floats', function()
  local descriptor = voices.source_for('uzu-drumkit')
  test.eq(type(descriptor), 'table', 'map source descriptor resolves')
  test.eq(descriptor.repo, 'tidalcycles/uzu-drumkit', 'upstream repo is recorded')
  test.eq(descriptor.commit, '2f3e05c70ab4d73ad053a1467adec89bd27377a0',
    'pinned commit is recorded')
  test.ok(type(descriptor.digest) == 'string' and descriptor.digest ~= '',
    'corpus digest is recorded')
  test.ok(descriptor.licenseNote:find('Unlicense', 1, true) ~= nil,
    'verbatim license note is available')
  test.eq(voices.source_for('soundfont'), nil,
    'package-derived soundfont has no map source descriptor')
  test.eq(voices.source_for('no_such_category'), nil,
    'unknown category has no descriptor')
end)

test.run('derived family subfolders split large prefix-structured categories', function()
  config.setup({})
  test.eq(voices.SUBFOLDER_THRESHOLD, 60, 'subfolder threshold is 60 entries')
  local drums = voices.family_view('dough-tidal-drum-machines')
  test.eq(drums.grouped, true, 'the 683-handle drum map groups by machine family')
  test.ok(#drums.groups >= 69, 'machine family groups are derived')
  test.eq(view_count(drums), 683, 'no drum handle is lost by grouping')
  local first = drums.groups[1]
  test.eq(first.id, 'AJKPercusyn', 'family ids sort deterministically')
  for _, member in ipairs(first.entries) do
    test.ok(member.name:sub(1, #first.id + 1) == first.id .. '_',
      'family groups contain only their prefixed handles')
  end

  local vcsl = voices.family_view('dough-vcsl')
  test.eq(vcsl.grouped, true, 'the 128-handle vcsl map groups by prefix')
  test.eq(view_count(vcsl), 128, 'flat and grouped vcsl handles are all kept')
  test.ok(#vcsl.flat > 0, 'unprefixed vcsl handles stay flat')

  local soundfonts = voices.family_view('soundfont')
  test.eq(soundfonts.grouped, true, 'General MIDI soundfont gets family folders')
  test.eq(#soundfonts.groups, 16, 'all 16 GM program families are offered')
  test.eq(view_count(soundfonts), 125, 'all GM handles remain reachable')
  local aliases = voices.family_view('todepond-bank-aliases')
  test.eq(aliases.grouped, true, 'bank aliases group by manufacturer prefix')
  test.eq(view_count(aliases), 67, 'all 67 aliases remain reachable')
  local gm_detail = voices.family_detail('Brass', 'soundfont')
  test.eq(gm_detail.count, 8, 'GM Brass family resolves its eight handles')
  test.eq(gm_detail.example, 'gm_trumpet', 'GM family example is a real handle')
  test.ok(gm_detail.note:find('GM programs 57-64', 1, true),
    'GM family hover carries a cited family description')
  local small = voices.family_view('uzu-drumkit')
  test.eq(small.grouped, false, 'categories at or below the threshold stay flat')

  local filtered = voices.family_view('dough-tidal-drum-machines',
    { filter = 'AkaiXR10' })
  test.eq(view_count(filtered), 16, 'filter narrows derived family groups')
end)

test.run('family detail derives instrument context from offline names', function()
  config.setup({})
  local detail = voices.family_detail('AkaiXR10', 'dough-tidal-drum-machines')
  test.eq(type(detail), 'table', 'known drum family resolves')
  test.eq(detail.count, 16, 'member handle count is exact')
  test.eq(detail.origin, 'sample-map', 'origin comes from the entries')
  test.eq(detail.network, true, 'network gating is recorded')
  test.ok(vim.tbl_contains(detail.suffixes, 'bd'), 'bd voice role is derived')
  test.ok(vim.tbl_contains(detail.suffixes, 'sd'), 'sd voice role is derived')
  test.eq(detail.source_descriptor.repo, 'felixroos/dough-samples',
    'upstream source descriptor is attached')
  test.eq(voices.family_detail('NoSuchMachine', 'dough-tidal-drum-machines'),
    nil, 'unknown family returns nil')
  test.eq(voices.family_detail('AkaiXR10', 'soundfont'), nil,
    'family scoped to its category')
end)

test.run('cited drum-machine history notes are complete and attributable', function()
  config.setup({})
  local note = voices.family_note('RolandTR808', 'dough-tidal-drum-machines')
  test.eq(type(note), 'string', 'verified drum machine has a historical note')
  test.ok(note:find('1980', 1, true) ~= nil, 'note carries historical context')
  test.eq(voices.family_note('AJKPercusyn', 'dough-tidal-drum-machines'),
    nil, 'unverified family falls back without inventing history')
  test.eq(voices.family_note('gm', 'soundfont'), nil,
    'non-drum-machine categories have no history notes')
end)

--- Load the curated history notes through Neovim's runtime path.
---
---@return table Parsed `drum-machine-notes.json`.
---@private
local function load_history_notes()
  local path = vim.api.nvim_get_runtime_file(
    'lua/strdl/data/drum-machine-notes.json', false)[1]
  local file = assert(io.open(path, 'r'))
  local content = file:read('*a')
  file:close()
  return vim.json.decode(content)
end

test.run('history notes map to real families and cited sources', function()
  config.setup({})
  local notes = load_history_notes()
  test.eq(notes.version, 'strdl/drum-machine-notes/1', 'version is recorded')
  local families = {}
  for _, entry in ipairs(voices.entries({
    category = 'dough-tidal-drum-machines', all = true,
  })) do
    families[entry.name:match('^([^_]+)_')] = true
  end
  local count = 0
  for family, item in pairs(notes.notes) do
    count = count + 1
    test.eq(families[family], true, 'note family exists: ' .. family)
    test.eq(type(item.note), 'string', family .. ' has a description')
    test.ok(#item.note <= 145, family .. ' description stays compact')
    test.eq(type(notes.sources[item.source]), 'string',
      family .. ' cites a source URL')
    test.ok(notes.sources[item.source]:match('^https?://') ~= nil,
      family .. ' citation is a URL')
  end
  test.ok(count >= 60, 'broad machine coverage is documented')
end)

test.run('voice category notes cover categories, families and handles', function()
  config.setup({})
  test.ok(voices.category_note('dough-vcsl'):find('VCSL', 1, true),
    'VCSL category context resolves')
  test.ok(voices.category_note('soundfont'):find('GM Level 1', 1, true),
    'General MIDI category context resolves')
  test.ok(voices.family_note('recorder', 'dough-vcsl'):find('Fipple flute', 1, true),
    'VCSL derived family note resolves')
  test.ok(voices.instrument_note('gm_trumpet', 'soundfont')
    :find('General MIDI program 57', 1, true),
    'GM handle resolves its program and family')
  test.ok(voices.instrument_note('sine', 'synth-waveform')
    :find('sine oscillator', 1, true),
    'offline synth handle resolves its waveform context')
  test.ok(voices.instrument_note('RolandTR808', 'todepond-bank-aliases')
    :find('Bank alias', 1, true),
    'bank alias reuses the cited drum-machine history')
  local path = vim.api.nvim_get_runtime_file(
    'lua/strdl/data/voice-category-notes.json', false)[1]
  local file = assert(io.open(path, 'r'))
  local data = vim.json.decode(file:read('*a'))
  file:close()
  local categories = {}
  local handles = {}
  for _, entry in ipairs(voices.entries({ all = true })) do
    categories[entry.category] = true
    handles[entry.name] = true
  end
  local count = 0
  for _, section in ipairs({ 'category_notes', 'family_notes', 'instrument_notes' }) do
    for key, item in pairs(data[section] or {}) do
      count = count + 1
      test.ok(#item.note <= 145, section .. ' note stays compact: ' .. key)
      test.eq(type(data.sources[item.source]), 'string',
        section .. ' cites a URL: ' .. key)
      if section == 'category_notes' then
        test.eq(categories[key], true, 'category exists: ' .. key)
      elseif section == 'instrument_notes' then
        test.eq(handles[key], true, 'handle exists: ' .. key)
      else
        local cat, family = key:match('^(.+)/(.+)$')
        local found = false
        for _, group in ipairs(voices.family_view(cat).groups) do
          if group.id == family then found = true break end
        end
        test.eq(found, true, 'family exists: ' .. key)
      end
    end
  end
  test.ok(count >= 200, 'broad sourced coverage is documented')
end)

test.finish()
