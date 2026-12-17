--- Deterministic specs for virtual snippet rows from the offline Strudel reference.
--
-- Checks that reference examples become stable, deduplicated picker entries
-- with searchable source lines, that they are merged after shipped file rows,
-- and that picking them needs no external trust grant. No network, browser or
-- real LSP is used; the bundled JSON dataset is the only input.
---@module 'tests.unit.snippets_examples_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local snippets = require('strdl.snippets')
local examples = require('strdl.snippets_examples')
local reference = require('strdl.reference')

--- Count examples in the raw dataset for a lower-bound assertion.
---@return number Total example strings across all reference entries.
---@private
local function dataset_examples()
  local total = 0
  for _, entry in ipairs(reference.entries()) do
    if type(entry.examples) == 'table' then
      for _, example in ipairs(entry.examples) do
        if type(example) == 'string' and example ~= '' then
          total = total + 1
        end
      end
    end
  end
  return total
end

--- Reference examples become stable, deduplicated, searchable rows.
test.run('offline reference examples become virtual snippet entries', function()
  local raw = dataset_examples()
  test.ok(raw > 400, 'the bundled dataset carries a large example library')
  local entries = examples.available({})
  test.ok(#entries > 400, 'reference examples are exposed as picker rows')
  test.ok(#entries <= raw, 'repeated example text is deduplicated')

  local seen = {}
  for index, entry in ipairs(entries) do
    test.eq(entry.virtual, true, 'row is marked virtual')
    test.ok(vim.startswith(entry.id, 'snippet:reference/'), 'reference id is namespaced')
    test.eq(seen[entry.id], nil, 'reference ids are unique')
    seen[entry.id] = true
    test.ok(#entry.lines > 0, 'row carries prepared source lines')
    test.ok(vim.tbl_contains(entry.tags, 'reference'), 'row carries the reference tag')
    if index > 1 then
      test.ok(entries[index - 1].id < entry.id, 'rows are sorted by id')
    end
  end
end)

--- Filtering searches metadata and the example source itself.
test.run('reference snippet filtering searches code and metadata', function()
  local code_hits = examples.available({ filter = '_pianoroll' })
  test.ok(#code_hits > 0, 'a filter can find examples by code content')
  local with_code = 0
  for _, entry in ipairs(code_hits) do
    if table.concat(entry.lines, '\n'):find('_pianoroll', 1, true) then
      with_code = with_code + 1
    end
  end
  test.ok(with_code > 0, 'at least one hit contains the filter text in its code')

  local method_hits = examples.available({ filter = 'gain' })
  test.ok(#method_hits > 0, 'a filter can find examples by method name or tags')
  test.eq(#examples.available({ filter = 'no-such-strudel-method-xyz' }), 0,
    'a missing filter matches nothing')
end)

--- Merged picker keeps curated rows first and loads virtual rows trust-free.
test.run('the snippet picker merges virtual rows and loads them without trust', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1 }), 'default config setup succeeds')
  local entries = snippets.available({})
  local files, virtual = 0, 0
  for index, entry in ipairs(entries) do
    if entry.virtual then
      virtual = virtual + 1
    else
      files = files + 1
      test.ok(index <= files, 'shipped file rows come before virtual rows')
      test.ok(vim.startswith(entry.id, 'snippet:builtin/'), 'file row keeps its portable id')
    end
  end
  test.ok(files >= 19, 'shipped files are present')
  test.ok(virtual > 400, 'reference rows are present in the picker')
  test.eq(snippets.errors()[1], nil, 'virtual discovery produces no errors')

  local first
  for _, entry in ipairs(entries) do
    if entry.virtual then
      first = entry
      break
    end
  end
  local result, err = snippets.load(first, { action = 'preview_only' })
  test.ok(result ~= false, 'a virtual entry loads without an external trust grant')
  test.eq(err, nil, 'virtual load has no error')
  test.eq(table.concat(vim.api.nvim_buf_get_lines(result.bufnr, 0, -1, false), '\n'),
    table.concat(first.lines, '\n'), 'preview shows the dataset example lines')

  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { builtin = false } }), 'opt-out setup succeeds')
  local disabled = snippets.available({})
  test.eq(#disabled, 0, 'the builtin opt-out hides reference rows too')
end)

test.finish()
