--- Deterministic unit spec for the local Strudel reference data layer.
--
-- Covers lazy loading, name/synonym/tag matching, read-only entries and
-- category counts, bounded detail and hover context, missing-data safety and
-- the opt-in editor hover provider. Uses a local JSON fixture.
---@module 'tests.unit.reference_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local reference = require('strdl.reference')
local editor = require('strdl.editor')
local config = require('strdl.config')

local fixture = root .. '/tests/fixtures/reference.json'
local buffers = {}

--- Create a scratch buffer holding one line and track it for later cleanup.
---@param line string Single line to place in the new buffer.
---@return bufnr The new buffer number.
---@private
local function scratch(line)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, type(line) == 'table' and line or { line })
  return bufnr
end

test.run('reference data loads lazily and resolves names and synonyms', function()
  reference.setup({ path = fixture })
  test.eq(reference.status().loaded, false, 'not loaded before first lookup')
  local entry = reference.lookup('note')
  test.ok(entry ~= nil, 'function name resolves')
  entry = assert(entry, 'entry is available')
  test.eq(entry.longname, 'note', 'longname comes from the data')
  test.eq(reference.lookup('NT').name, 'note', 'synonyms are case-insensitive')
  test.eq(reference.lookup('missing'), nil, 'unknown word does not resolve')
  test.eq(reference.status().loaded, true, 'loaded after lookup')
  test.eq(reference.status().indexed >= 3, true, 'names and synonyms are indexed')
end)

test.run('reference matches names, synonyms and fuzzy subsequences', function()
  reference.setup({ path = fixture })
  test.eq(reference.matches({ name = 'gain', synonyms = {} }, 'gain'), true,
    'exact name matches')
  test.eq(reference.matches({ name = 'gain', synonyms = {} }, 'GN'), true,
    'matching ignores case')
  test.eq(reference.matches({ name = 'gain', synonyms = {} }, 'gn'), true,
    'fuzzy subsequence matches the name')
  test.eq(reference.matches({ name = 'gain', synonyms = {} }, 'gx'), false,
    'a missing query character does not match')
  test.eq(reference.matches({ name = 'gain', synonyms = { 'volume' } }, 'vol'), true,
    'a synonym is a search key even when the name has no matching letters')
  test.eq(reference.matches({ name = 'note', synonyms = { 'nt' } }, 'note'), true,
    'the name still matches when synonyms exist')
  test.eq(reference.matches({ name = 'note', synonyms = { 'nt' } }, 'gain'), false,
    'an unrelated query does not match')
  test.eq(reference.matches({ name = 'note', synonyms = {} }, ''), true,
    'an empty query matches every entry')
end)

test.run('reference matches tags as first-class fuzzy keys', function()
  reference.setup({ path = fixture })
  local tagged = { name = 's', synonyms = { 'sound' }, tags = { 'superdough', 'samples' } }
  test.eq(reference.matches(tagged, 'samples'), true,
    'an exact tag matches even when the name and synonyms do not')
  test.eq(reference.matches(tagged, 'SUPERDOUGH'), true,
    'tag matching ignores case')
  test.eq(reference.matches(tagged, 'sdo'), true,
    'a fuzzy subsequence matches a tag')
  test.eq(reference.matches(tagged, 'zzz'), false,
    'an unrelated query does not match a tag')
  test.eq(reference.matches({ name = 'note', synonyms = {}, tags = {} }, 'samples'), false,
    'an empty tag list does not match')
  test.eq(reference.matches({ name = 'note', synonyms = {} }, 'samples'), false,
    'an entry without tags does not match a tag query')
end)

test.run('reference exposes read-only entries and category counts', function()
  reference.setup({ path = fixture })
  local entries = reference.entries()
  test.eq(#entries, 2, 'all entries are available')
  test.eq(entries[1].name, 'note', 'entry order follows the data')
  local categories = reference.categories()
  test.eq(#categories, 1, 'fixture has one category')
  test.eq(categories[1].name, 'Controls', 'category name')
  test.eq(categories[1].count, 2, 'category count')
  local detail = reference.detail('note')
  test.ok(detail ~= nil and #detail >= 5, 'full detail is produced')
  test.eq(reference.detail('missing'), nil, 'unknown function has no detail')
end)

test.run('v2 reference detail includes web REPL tags, types, returns and examples', function()
  reference.setup({})
  local detail = reference.detail('s')
  test.ok(detail ~= nil, 'v2 detail is produced')
  detail = assert(detail, 'detail is available')
  test.eq(detail[1], 's', 'title is the entry name')
  local joined = table.concat(detail, '\n')
  test.ok(joined:find('superdough, samples', 1, true) ~= nil, 'tags are shown')
  test.ok(joined:find('Synonyms: sound', 1, true) ~= nil, 'synonyms are shown')
  test.ok(joined:find('sound : string | Pattern', 1, true) ~= nil, 'argument types are shown')
  test.ok(joined:find('Returns Pattern', 1, true) ~= nil, 'return type is shown')
  test.ok(joined:find('s("bd hh")', 1, true) ~= nil, 'first example is shown')
  test.ok(joined:find('s("bd:0 bd:1 bd:0:0.3 bd:1:1.4")', 1, true) ~= nil,
    'second example is shown')
  test.eq(#detail <= 60, true, 'detail stays bounded')
  reference.setup({ path = fixture })
end)

test.run('offline reference documents the inline visual widget methods', function()
  reference.setup({})
  local names = {
    '_pianoroll', '_punchcard', '_spiral', '_scope', '_spectrum', '_pitchwheel', '_animate',
  }
  local visual_found = false
  for _, category in ipairs(reference.categories()) do
    if category.name == 'Visual' then
      visual_found = true
      test.eq(category.count, #names + 4,
        'Visual category lists the widgets and four upstream draw methods')
    end
  end
  test.eq(visual_found, true, 'Visual category exists')
  for _, name in ipairs(names) do
    local entry = reference.lookup(name)
    test.ok(entry ~= nil, name .. ' resolves offline')
    entry = assert(entry, 'entry is available')
    test.eq(entry.category, 'Visual', name .. ' is in the Visual category')
    local detail = reference.detail(name)
    test.ok(detail ~= nil and #detail > 1, name .. ' has detail')
    test.eq(reference.matches(entry, 'visualization'), true,
      name .. ' matches the visualization tag')
  end
  reference.setup({ path = fixture })
end)

test.run('offline reference documents upstream draw visual methods', function()
  reference.setup({})
  local names = { 'pianoroll', 'pitchwheel', 'spiral', 'wordfall' }
  for _, name in ipairs(names) do
    local entry = reference.lookup(name)
    test.ok(entry ~= nil, name .. ' resolves offline')
    entry = assert(entry, 'entry is available')
    test.eq(entry.category, 'Visual', name .. ' is in the Visual category')
    entry = assert(entry, 'entry is available')
    test.ok(entry.source:match('^draw/') ~= nil, name .. ' keeps draw provenance')
    test.eq(reference.matches(entry, 'visualization'), true,
      name .. ' matches the visualization tag')
    local detail = reference.detail(name)
    test.ok(detail ~= nil and #detail > 1, name .. ' has detail')
  end
  local print_entry = reference.lookup('print')
  test.ok(print_entry ~= nil, 'print is available as a :StrdlLogs bridge (R-132)')
  test.ok(print_entry.description:find('strdl_print', 1, true) ~= nil,
    'print documents its bounded log code')
  reference.setup({ path = fixture })
end)

test.run('offline reference documents LSP runtime and Hydra facts', function()
  reference.setup({})
  for _, name in ipairs({ 'initHydra', 'clearHydra', 'H', 'o0', 'o1', 'o2', 'o3' }) do
    local entry = reference.lookup(name)
    test.ok(entry ~= nil, name .. ' resolves offline')
    entry = assert(entry, 'entry is available')
    test.eq(entry.category, 'Hydra', name .. ' is in the Hydra category')
    test.ok(entry.source:find('strudel-lsp-server@1.5.0 languageDatabase/hydra.js', 1, true) ~= nil,
      name .. ' records LSP hydra provenance')
    test.eq(reference.matches(entry, 'runtime-injected'), true,
      name .. ' is marked as runtime injected')
  end
  for _, name in ipairs({ 'setCps', 's_polymeter' }) do
    local entry = reference.lookup(name)
    test.ok(entry ~= nil, name .. ' resolves offline')
    entry = assert(entry, 'entry is available')
    test.eq(entry.category, 'Runtime', name .. ' is in the Runtime category')
    test.ok(entry.source:find('strudel-lsp-server@1.5.0 languageDatabase/strudelRuntime.js',
      1, true) ~= nil, name .. ' records LSP runtime provenance')
    test.eq(reference.matches(entry, 'runtime-injected'), true,
      name .. ' is marked as runtime injected')
  end
  reference.setup({ path = fixture })
end)

test.run('reference rendering keeps structured descriptions and code examples', function()
  reference.setup({})
  local detail = reference.detail('note')
  test.ok(detail ~= nil, 'v2 detail is produced')
  local joined = table.concat(detail, '\n')
  test.ok(joined:find('A note name consists of\n\na letter', 1, true) ~= nil,
    'paragraph break is preserved')
  test.ok(joined:find('(a-g or A-G)\noptional accidentals', 1, true) ~= nil,
    'list items stay on separate lines')
  test.ok(joined:find('Examples of valid note names: c, bb, Bb', 1, true) ~= nil,
    'inline code and commas render cleanly')
  test.eq(joined:find('c , bb', 1, true), nil, 'no stray spaces before commas')

  local n_detail = reference.detail('n')
  test.ok(n_detail ~= nil
    and table.concat(n_detail, '\n'):find('.n("<0 1>")', 1, true) ~= nil,
  'Strudel alternation syntax survives in examples')
  reference.setup({ path = fixture })
end)

test.run('reference detail does not insert a fixed-width break inside a sentence', function()
  reference.setup({})
  local detail = reference.detail('fmdecay')
  test.ok(detail ~= nil, 'fmdecay detail is available')
  local joined = table.concat(detail, '\n')
  test.ok(joined:find('level is reached after the attack phase.', 1, true) ~= nil,
    'the first sentence stays contiguous before float wrapping')
  reference.setup({ path = fixture })
end)

test.run('word_at finds chained methods around dots and parentheses', function()
  reference.setup({ path = fixture })
  local bufnr = scratch('note("c4").gain(0.5)')
  test.eq(reference.word_at(bufnr, 0, 10), 'gain', 'cursor on the chain dot finds gain')
  test.eq(reference.word_at(bufnr, 0, 11), 'gain', 'cursor on the method name finds gain')
  test.eq(reference.word_at(bufnr, 0, 14), 'gain', 'cursor at the end of the name finds gain')
  test.eq(reference.word_at(bufnr, 0, 15), 'gain', 'cursor on the opening paren keeps gain')
end)

test.run('word_at keeps UTF-8 identifier bytes and $ labels', function()
  reference.setup({ path = fixture })
  local bufnr = scratch({ 'const café = note("e4")', '$: café' })
  test.eq(reference.word_at(bufnr, 0, 7), 'café', 'cursor inside multibyte identifier returns it whole')
  test.eq(reference.word_at(bufnr, 1, 0), '$', 'label marker is an identifier character')
end)

test.run('reference context is bounded and anchored to the word under cursor', function()
  reference.setup({ path = fixture })
  local bufnr = scratch('note("c a f e")')
  test.eq(reference.word_at(bufnr, 0, 2), 'note', 'word under cursor')
  local lines = reference.context(bufnr, 0, 2)
  test.ok(lines ~= nil and #lines >= 3, 'context produced')
  lines = assert(lines, 'lines is available')
  test.ok(lines[1]:find('strdl reference: note', 1, true) ~= nil, 'header uses the function name')
  lines = assert(lines, 'lines is available')
  test.ok(lines[2]:find('note name', 1, true) ~= nil, 'description is present')
  test.eq(#lines <= 10, true, 'output is bounded')
  test.eq(reference.context(bufnr, 0, 8), nil, 'unrelated word has no context')
end)

test.run('missing data is a safe no-op with a diagnostic status', function()
  reference.setup({ path = root .. '/tests/fixtures/reference-missing.json' })
  test.eq(reference.lookup('note'), nil, 'no entry without data')
  test.eq(reference.status().error, 'cannot open data file', 'error reason is recorded')
  local bufnr = scratch('note("c a f e")')
  test.eq(reference.context(bufnr, 0, 2), nil, 'hover context is unavailable')
end)

test.run('reference provider is opt-in and appends to hover context', function()
  test.eq(config.setup({ config_version = 1, editor = { providers = { reference = true } } }), true,
    'reference provider flag is valid')
  test.eq(config.get().editor.providers.reference, true, 'flag is retained')
  test.eq(config.setup({ config_version = 1, editor = { providers = {
    lsp = false, treesitter = false, reference = 'yes',
  } } }), false, 'non-boolean flag is rejected')
  config.setup({ config_version = 1 })

  reference.setup({ path = fixture })
  editor.shutdown()
  editor.setup({ enable = true, providers = { lsp = false, treesitter = false, reference = true } })
  local bufnr = scratch('note("c a f e")')
  local sections
  editor.interactions.collect(bufnr, 0, 2, function(value) sections = value end)
  local found = false
  for _, section in ipairs(sections or {}) do
    if section.title == 'reference' then
      found = true
      test.ok(#section.lines >= 3, 'provider lines reach hover')
    end
  end
  test.eq(found, true, 'reference section is present when enabled')
  editor.shutdown()
  reference.shutdown()
end)

test.run('reference hover resolves an upstream draw method', function()
  reference.setup({})
  editor.shutdown()
  editor.setup({ enable = true, providers = { lsp = false, treesitter = false, reference = true } })
  local bufnr = scratch('pianoroll()')
  local sections
  editor.interactions.collect(bufnr, 0, 2, function(value) sections = value end)
  local found = false
  for _, section in ipairs(sections or {}) do
    if section.title == 'reference' then
      found = true
      test.ok(#section.lines > 1, 'draw method detail reaches hover')
    end
  end
  test.eq(found, true, 'reference section is present for pianoroll')
  editor.shutdown()
  reference.shutdown()
  reference.setup({ path = fixture })
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
