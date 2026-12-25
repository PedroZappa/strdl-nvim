--- Unit specs for snippet discovery, validation and pick actions.
--
-- Covers deterministic discovery from the snippet fixture directory, metadata
-- names and tags, directory registration and action normalization, plus the
-- invariant that snippet picks never evaluate: `new_buffer`,
-- `insert_at_cursor` (one undo block) and `preview_only` are checked with
-- stubbed LSP and runtime methods. The spec is deterministic and local: it
-- reads only fixture and shipped files and uses in-memory stubs.
---@module 'tests.unit.snippets_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local filetype = require('strdl.filetype')
local runtime = require('strdl.runtime')
local snippets = require('strdl.snippets')

local fixture_dir = vim.fs.joinpath(root, 'tests/fixtures/snippets')

--- Replace a table field and record a closure that restores it.
--
-- Pushes the restore closure onto `restores` so callers can unwind stacked
-- stubs in reverse order, even after a failed assertion.
---@param tbl table Table whose field is replaced.
---@param key string Field name to stub.
---@param value any Replacement value.
---@param restores callback[] Accumulator receiving the restore closure.
---@private
---@return nil Nothing; the function acts through side effects.
local function stub(tbl, key, value, restores)
  local original = tbl[key]
  restores[#restores + 1] = function()
    tbl[key] = original
  end
  tbl[key] = value
end

test.run('snippet discovery is deterministic and reports bad files', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } }), 'config setup succeeds')

  local entries = snippets.available({})
  test.eq(#entries, 3, 'only valid snippets are listed')
  test.eq(entries[1].name, 'Alpha kick', 'metadata title is used')
  test.eq(entries[2].name, 'Beta hat', 'second snippet is sorted by path')
  test.eq(entries[3].name, 'gamma', 'plain filename is the fallback name')
  test.ok(entries[1].lines[4] == 'note("bd")', 'snippet lines are captured')

  local errors = snippets.errors()
  test.eq(#errors, 2, 'malformed and unreadable paths are reported')
  test.ok(errors[1].message:find('malformed', 1, true), 'malformed metadata has a clear reason')
  test.ok(errors[2].message:find('not readable', 1, true), 'unreadable path has a clear reason')

  local hats = snippets.available({ filter = 'hats' })
  test.eq(#hats, 1, 'filter narrows by metadata tag')
  test.eq(hats[1].name, 'Beta hat', 'filtered entry is the tagged snippet')
end)

test.run('registered dirs, filters, and actions are validated', function()
  snippets._reset()
  config.setup({ config_version = 1, snippets = { builtin = false } })
  local ok, err = snippets.register_dirs({ fixture_dir })
  test.eq(ok, true, 'directory registration succeeds')
  test.eq(err, nil, 'no registration error')
  test.eq(#snippets.available({}), 3, 'registered dirs are discovered')

  ok, err = snippets.register_dirs({ '' })
  test.eq(ok, false, 'empty path is rejected')
  err = assert(err, 'err is available')
  test.eq(err.code, 'invalid_dirs', 'invalid dir error has a stable code')
  test.eq(snippets.normalize_action('insert'), 'insert_at_cursor', 'action aliases normalize')
  test.eq(snippets.normalize_action('bogus'), nil, 'unknown actions are rejected')
end)

test.run('snippet actions never evaluate and insert is one undo block', function()
  snippets._reset()
  config.setup({ config_version = 1, snippets = { dirs = { fixture_dir }, builtin = false } })
  local entries = snippets.available({})
  local source = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(source, 'source.strudel')
  vim.api.nvim_buf_set_lines(source, 0, -1, false, { 'before', 'after' })
  vim.api.nvim_set_current_buf(source)
  vim.bo[source].undolevels = vim.bo[source].undolevels

  local restores = {}
  local attached = {}
  local attached_clients = {}
  local eval_calls = 0

  stub(filetype, 'on_attach', function(bufnr)
    attached[#attached + 1] = bufnr
  end, restores)
  stub(vim.lsp, 'get_clients', function()
    return { { id = 42, config = { filetypes = { 'strudel' } } } }
  end, restores)
  stub(vim.lsp, 'buf_attach_client', function(bufnr, client_id)
    attached_clients[#attached_clients + 1] = { bufnr = bufnr, id = client_id }
  end, restores)
  stub(runtime, 'instance', function()
    return { evaluate = function()
      eval_calls = eval_calls + 1
    end }
  end, restores)

  local new_bufnr = snippets.load(entries[1], { action = 'new_buffer', bufnr = source })
  test.ok(vim.api.nvim_buf_is_valid(new_bufnr), 'new_buffer creates a valid buffer')
  test.eq(vim.api.nvim_buf_get_name(new_bufnr), entries[1].path, 'new buffer is named for the snippet path')
  test.eq(vim.bo[new_bufnr].filetype, 'strudel', 'new buffer has the strudel filetype')
  test.eq(vim.api.nvim_buf_get_lines(new_bufnr, 0, -1, true)[4], 'note("bd")', 'snippet content is loaded')
  test.eq(attached[#attached], new_bufnr, 'filetype setup runs on the new buffer')
  test.eq(attached_clients[1].bufnr, new_bufnr, 'matching LSP client attaches to the new buffer')

  local win = vim.fn.win_findbuf(source)[1]
  vim.api.nvim_win_set_cursor(win, { 2, 0 })
  local inserted = snippets.load(entries[1], { action = 'insert_at_cursor', bufnr = source })
  test.eq(inserted, true, 'insert action succeeds')
  local lines = vim.api.nvim_buf_get_lines(source, 0, -1, true)
  test.eq(lines[1], 'before', 'unrelated lines are preserved')
  test.eq(lines[2], '// @strdl title: Alpha kick', 'snippet is inserted at the cursor')
  test.eq(lines[#lines], 'after', 'trailing buffer line is preserved')
  vim.cmd('normal! u')
  lines = vim.api.nvim_buf_get_lines(source, 0, -1, true)
  test.eq(#lines, 2, 'one undo restores the original line count')
  test.eq(lines[1] .. '|' .. lines[2], 'before|after', 'one undo restores the original content')

  local changedtick = vim.api.nvim_buf_get_changedtick(source)
  local preview = snippets.load(entries[2], { action = 'preview_only', bufnr = source })
  test.eq(vim.api.nvim_buf_get_changedtick(source), changedtick, 'preview-only does not change the source buffer')
  test.eq(vim.bo[preview.bufnr].filetype, 'strudel', 'preview buffer is syntax highlighted')
  test.eq(vim.api.nvim_buf_get_lines(preview.bufnr, 0, -1, true)[4], 'note("hh").gain(0.4)', 'preview shows snippet content')

  test.eq(eval_calls, 0, 'no snippet action evaluates')
  for i = #restores, 1, -1 do
    restores[i]()
  end
  test.eq(type(vim.lsp.get_clients), 'function', 'stub restore keeps the LSP API intact')
  snippets._reset()
end)

test.run('shipped drum snippets use sample syntax, not note syntax', function()
  for path, sample in pairs({
    ['snippets/hat.strdl'] = 'hh',
    ['snippets/kick.strudel'] = 'bd',
  }) do
    local file = assert(io.open(root .. '/' .. path, 'r'), 'missing ' .. path)
    local text = file:read('*a')
    file:close()
    test.ok(text:find('s("' .. sample .. '")', 1, true) ~= nil,
      path .. ' selects the sample with s()')
    test.eq(text:find('note("' .. sample .. '")', 1, true), nil,
      path .. ' does not treat the sample name as a pitch')
  end
end)

--- Shipped snippets are plugin data: discovered by default, no trust grant.
test.run('built-in snippets from the official docs are discovered by default', function()
  snippets._reset()
  test.ok(config.setup({ config_version = 1 }), 'default config setup succeeds')

  local entries = snippets.available({})
  test.ok(#entries >= 16, 'shipped snippets are listed without extra dirs')
  local by_name, files = {}, 0
  for _, entry in ipairs(entries) do
    by_name[entry.name] = entry
    test.ok(vim.startswith(entry.id, 'snippet:builtin/') or vim.startswith(entry.id, 'snippet:reference/'),
      'built-in id is portable and namespaced')
    test.ok(#entry.lines > 0, 'built-in entry carries source lines')
    if vim.startswith(entry.id, 'snippet:builtin/') then
      files = files + 1
    end
  end
  test.ok(files >= 16, 'shipped file snippets are listed by default')

  local first = by_name['Getting Started - first beat']
  test.ok(first ~= nil, 'the official getting-started snippet is available')
  local has_source = false
  for _, line in ipairs(first.lines) do
    if line:find('https://strudel.cc/', 1, true) then
      has_source = true
    end
  end
  test.ok(has_source, 'the built-in snippet records its official docs source')

  local sample_map = by_name['GitHub sample map - breakbeat slices']
  test.ok(sample_map ~= nil, 'the official sample-map snippet is available')
  test.ok(vim.tbl_contains(sample_map.tags, 'network'), 'the sample-map snippet is tagged as network')
  test.ok(sample_map.description:lower():find('network', 1, true) ~= nil,
    'the sample-map description warns about network access')

  local result, err = snippets.load(first, { action = 'preview_only' })
  test.ok(result ~= false, 'a built-in snippet loads without an external trust grant')
  test.eq(err, nil, 'built-in load has no trust error')
  test.eq(snippets.errors()[1], nil, 'discovering shipped snippets produces no errors')

  snippets._reset()
  test.ok(config.setup({ config_version = 1, snippets = { builtin = false } }), 'opt-out config setup succeeds')
  test.eq(#snippets.available({}), 0, 'shipped snippets can be disabled')
end)

--- Shipped Hydra starter snippets carry upstream provenance and consent-safe init.
test.run('shipped Hydra starter snippets record provenance and skip audio capture', function()
  local dir = vim.fs.joinpath(root, 'snippets')
  local found = vim.fn.glob(dir .. '/2[3-9]-*.strdl', true, true)
  local extra = vim.fn.glob(dir .. '/30-*.strdl', true, true)
  for _, path in ipairs(extra) do found[#found + 1] = path end
  test.eq(#found, 8, 'eight Hydra starter snippets ship in snippets/23-30')
  for _, path in ipairs(found) do
    local fh = assert(io.open(path, 'r'))
    local text = fh:read('*a')
    fh:close()
    test.ok(text:find('// Source: https?://', 1, false) ~= nil,
      vim.fn.fnamemodify(path, ':t') .. ' cites its official upstream source')
    test.ok(text:find('await initHydra({ detectAudio: false });', 1, true) ~= nil,
      vim.fn.fnamemodify(path, ':t') .. ' avoids implicit audio capture')
  end
  local readme = assert(io.open(vim.fs.joinpath(dir, 'README.md'), 'r'))
  local provenance = readme:read('*a')
  readme:close()
  test.ok(provenance:find('23.*30', 1, false) ~= nil
    and provenance:find('AGPL', 1, true) ~= nil,
    'snippets/README.md records the Hydra starter provenance table and license')
end)

test.finish()
