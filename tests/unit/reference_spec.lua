local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local reference = require('strdl.reference')
local editor = require('strdl.editor')
local config = require('strdl.config')

local fixture = root .. '/tests/fixtures/reference.json'
local buffers = {}

local function scratch(line)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { line })
  return bufnr
end

test.run('reference data loads lazily and resolves names and synonyms', function()
  reference.setup({ path = fixture })
  test.eq(reference.status().loaded, false, 'not loaded before first lookup')
  local entry = reference.lookup('note')
  test.ok(entry ~= nil, 'function name resolves')
  test.eq(entry.longname, 'note', 'longname comes from the data')
  test.eq(reference.lookup('NT').name, 'note', 'synonyms are case-insensitive')
  test.eq(reference.lookup('missing'), nil, 'unknown word does not resolve')
  test.eq(reference.status().loaded, true, 'loaded after lookup')
  test.eq(reference.status().indexed >= 3, true, 'names and synonyms are indexed')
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

test.run('reference context is bounded and anchored to the word under cursor', function()
  reference.setup({ path = fixture })
  local bufnr = scratch('note("c a f e")')
  test.eq(reference.word_at(bufnr, 0, 2), 'note', 'word under cursor')
  local lines = reference.context(bufnr, 0, 2)
  test.ok(lines ~= nil and #lines >= 3, 'context produced')
  test.ok(lines[1]:find('strdl reference: note', 1, true) ~= nil, 'header uses the function name')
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

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
