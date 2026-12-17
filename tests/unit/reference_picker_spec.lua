--- Deterministic unit spec for the Strudel reference picker.
--
-- Exercises catalogue listing and filtering, row formatting and previews,
-- action validation, example insertion without evaluation, the Telescope
-- extension export, and the built-in fuzzy picker with its floats and
-- `<C-i>` insert action. Uses a local reference fixture only.
---@module 'tests.unit.reference_picker_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local reference = require('strdl.reference')
local picker = require('strdl.reference_picker')
local telescope = require('strdl.telescope')

reference.setup({ path = root .. '/tests/fixtures/reference.json' })

test.run('reference picker lists entries and formats rows', function()
  local entries = picker.available({})
  test.ok(#entries > 0, 'reference entries are available')
  test.eq(type(entries[1].path), 'string', 'picker rows have a stable path')
  test.ok(#picker.format_item(entries[1]) > 0, 'rows are formatted')
  local filtered = picker.available({ filter = 'note' })
  test.ok(#filtered > 0 and #filtered < #entries, 'filter narrows the catalogue')
end)

test.run('reference picker preview omits the strdl reference prefix', function()
  local entry = picker.available({ filter = 'note' })[1]
  local lines = picker.preview_lines(entry)
  test.ok(type(lines) == 'table' and #lines > 0, 'preview lines exist')
  lines = assert(lines, 'lines is available')
  test.eq(lines[1]:find('strdl reference', 1, true), nil, 'title is plain')
  lines = assert(lines, 'lines is available')
  test.eq(lines[1], entry.longname, 'title uses the long name')
end)

test.run('reference picker actions are validated', function()
  test.eq(picker.normalize_action('show'), 'show', 'default show action')
  test.eq(picker.normalize_action('insert_example'), 'insert_example', 'insert action')
  test.eq(picker.normalize_action('bogus'), nil, 'unknown action is rejected')
  test.ok(picker.format_action({ action = 'insert_example' }):find('<C-i>', 1, true) ~= nil,
    'insert action advertises its binding')
end)

test.run('reference picker inserts an example without evaluating', function()
  local bufnr = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'line one' })
  local entry = { name = 'note', examples = { 'note("c4 e4")' } }
  test.eq(picker.load(entry, { action = 'insert_example', bufnr = bufnr }), true,
    'example inserted')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[2], 'note("c4 e4")', 'example text is inserted at the cursor row')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('reference picker is exported through the telescope extension', function()
  local extension = telescope.extension()
  test.eq(type(extension.exports.reference), 'function', 'reference picker export exists')
end)

test.run('built-in fuzzy picker filters as you type and inserts with <C-i>', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf }), true, 'fuzzy picker opens')
  local windows = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == win then seen = true end
    end
    if not seen then windows[#windows + 1] = win end
  end
  test.eq(#windows, 2, 'picker and preview floats open')
  local picker_buf
  for _, win in ipairs(windows) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(buf) == 'strdl://reference/picker' then
      picker_buf = buf
    end
  end
  test.ok(picker_buf ~= nil, 'picker buffer is named')

  vim.api.nvim_buf_set_lines(picker_buf, 0, 1, false, { '> nt' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = picker_buf })
  local lines = vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)
  local has_gain, has_note = false, false
  for _, line in ipairs(lines) do
    if line:find('gain', 1, true) then has_gain = true end
    if line:find('note', 1, true) then has_note = true end
  end
  test.eq(has_note, true, 'fuzzy query matches the note synonym')
  test.eq(has_gain, false, 'non-matching gain is hidden')

  local commit
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      commit = mapping.callback
      break
    end
  end
  test.ok(commit ~= nil, 'Enter finishes filtering')
  commit()
  test.eq(vim.api.nvim_win_is_valid(windows[1]), true, 'picker stays open after Enter')
  test.eq(vim.api.nvim_buf_is_valid(picker_buf), true, 'picker buffer stays open after Enter')
  local insert
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if mapping.lhs == '<C-I>' and type(mapping.callback) == 'function' then
      insert = mapping.callback
      break
    end
  end
  test.ok(insert ~= nil, '<C-i> is mapped in normal mode')
  insert()
  local inserted = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  local found = false
  for _, line in ipairs(inserted) do
    if line:find('note("c a f e")', 1, true) then found = true end
  end
  test.eq(found, true, '<C-i> inserts the selected example at the code buffer')
  for _, win in ipairs(windows) do
    test.eq(vim.api.nvim_win_is_valid(win), false, 'picker floats close after the action')
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('fuzzy picker accepts call-form queries and selects after filtering', function()
  test.eq(picker.matches_query({ name = 'gain', synonyms = {}, tags = {} }, 'gain()'), true,
    'a method call form matches the bare method name')

  local code_buf = vim.api.nvim_create_buf(false, true)
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf }), true, 'fuzzy picker opens')
  local picker_win, picker_buf
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == win then seen = true end
    end
    if not seen and vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
        == 'strdl://reference/picker' then
      picker_win, picker_buf = win, vim.api.nvim_win_get_buf(win)
    end
  end
  test.ok(picker_buf ~= nil, 'picker buffer is available')

  vim.api.nvim_buf_set_lines(picker_buf, 0, 1, false, { '> gain()' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = picker_buf })
  local found = false
  for _, line in ipairs(vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)) do
    if line:find('gain', 1, true) then found = true end
  end
  test.eq(found, true, 'call-form query keeps matching rows visible')
  test.eq(vim.api.nvim_win_get_cursor(picker_win)[2], #('> gain()') - 1,
    'typing stays at the end of the query line')

  local commit
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      commit = mapping.callback
      break
    end
  end
  test.ok(commit ~= nil, 'Enter finishes filtering')
  commit()
  test.eq(vim.api.nvim_win_is_valid(picker_win), true, 'Enter does not close the picker')
  local confirm
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      confirm = mapping.callback
      break
    end
  end
  test.ok(confirm ~= nil, 'Enter in normal mode confirms the selection')
  confirm()
  test.eq(vim.api.nvim_win_is_valid(picker_win), false, 'Enter selects after filtering')
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('reference picker preview colours key labels like float docs', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf, filter = 'note' }), true, 'picker opens')
  local preview_buf, picker_buf
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == win then
        seen = true
      end
    end
    if not seen then
      local buf = vim.api.nvim_win_get_buf(win)
      local name = vim.api.nvim_buf_get_name(buf)
      if name == 'strdl://reference/picker-preview' then
        preview_buf = buf
      elseif name == 'strdl://reference/picker' then
        picker_buf = buf
      end
    end
  end
  test.ok(preview_buf ~= nil, 'preview float exists')
  if preview_buf then
    local lines = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
    local row
    for index, line in ipairs(lines) do
      if line:find('source:', 1, true) then
        row = index
        break
      end
    end
    test.ok(row ~= nil, 'preview shows the source field')
    if row then
      local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
      test.ok(ns ~= nil, 'field namespace exists')
      local marked = false
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(preview_buf, ns,
        { row - 1, 0 }, { row, 0 }, { details = true })) do
        if mark[4].hl_group == 'StrdlConsoleKey' then
          test.eq(lines[row]:sub(mark[3] + 1, mark[4].end_col), 'source',
            'preview key mark covers only the label')
          marked = true
        end
      end
      test.eq(marked, true, 'preview key label is highlighted')
    end
  end
  if picker_buf then
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
      if mapping.lhs == '<Esc>' and type(mapping.callback) == 'function' then
        mapping.callback()
        break
      end
    end
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('fuzzy picker ignores its own buffer writes while filtering', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf }), true, 'picker opens')
  local picker_buf
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == win then seen = true end
    end
    if not seen and vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win))
        == 'strdl://reference/picker' then
      picker_buf = vim.api.nvim_win_get_buf(win)
    end
  end
  test.ok(picker_buf ~= nil, 'picker buffer is available')

  -- Rendering writes the picker buffer, which itself fires TextChanged events.
  -- The callback must ignore those self-inflicted events instead of rendering
  -- again and clearing the query the user typed.
  local tick = vim.api.nvim_buf_get_changedtick(picker_buf)
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = picker_buf })
  test.eq(vim.api.nvim_buf_get_changedtick(picker_buf), tick,
    'a self-triggered insert change does not rewrite the picker')
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = picker_buf })
  test.eq(vim.api.nvim_buf_get_changedtick(picker_buf), tick,
    'a self-triggered change does not rewrite the picker')

  -- The first keystroke can land before the prompt prefix; it still filters.
  vim.api.nvim_buf_set_lines(picker_buf, 0, 1, false, { '>nt' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = picker_buf })
  local found = false
  for _, line in ipairs(vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)) do
    if line:find('note', 1, true) then found = true end
  end
  test.eq(found, true, 'a query without the prompt space still matches note')
  test.eq(vim.api.nvim_buf_get_lines(picker_buf, 0, 1, false)[1], '>nt',
    'redraw leaves the editable prompt line untouched')

  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs == '<Esc>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('reference picker highlights example code in its preview', function()
  local sidebar = require('strdl.sidebar')
  local original = sidebar.highlight_examples
  local calls = {}
  rawset(sidebar, 'highlight_examples', function(bufnr, lines)
    calls[#calls + 1] = { bufnr = bufnr, lines = lines }
  end)

  local code_buf = vim.api.nvim_create_buf(false, true)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf, filter = 'note' }), true, 'picker opens')
  test.ok(#calls > 0, 'preview examples are highlighted on open')
  local preview_buf = vim.fn.bufnr('strdl://reference/picker-preview')
  test.eq(calls[1].bufnr, preview_buf, 'highlight targets the preview buffer')
  local has_examples = false
  for _, line in ipairs(calls[1].lines) do
    if line == 'Examples' or line == 'examples:' then has_examples = true end
  end
  test.eq(has_examples, true, 'preview carries an examples block')

  sidebar.highlight_examples = original
  local picker_buf = vim.fn.bufnr('strdl://reference/picker')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs == '<Esc>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('fuzzy picker marks the selected result after committing the query', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  test.eq(picker.fuzzy_pick({ bufnr = code_buf, filter = 'note' }), true, 'picker opens')
  local picker_buf = vim.fn.bufnr('strdl://reference/picker')
  test.ok(vim.api.nvim_buf_is_valid(picker_buf), 'picker buffer exists')

  -- Enter leaves insert mode; navigation must still show which row is selected.
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local next_result
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if mapping.lhs == 'j' and type(mapping.callback) == 'function' then
      next_result = mapping.callback
      break
    end
  end
  test.ok(next_result ~= nil, 'j moves the selection after commit')
  next_result()

  test.eq(vim.fn.hlexists('StrdlPickerSelected'), 1, 'selection highlight group is defined')
  local ns = vim.api.nvim_get_namespaces()['strdl_reference_picker']
  test.ok(ns ~= nil, 'picker namespace exists')
  local selected
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(picker_buf, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlPickerSelected' then selected = mark break end
  end
  test.ok(selected ~= nil, 'selected row uses the visible picker group')
  test.ok(type(selected[2]) == 'number' and selected[2] >= 1,
    'a result row, not the prompt, is highlighted')

  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('fuzzy picker inserts with <C-i> before the query is committed', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  test.eq(picker.fuzzy_pick({ bufnr = code_buf, filter = 'nt' }), true, 'picker opens')
  local picker_buf = vim.fn.bufnr('strdl://reference/picker')
  local insert
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if mapping.lhs:upper() == '<C-I>' and type(mapping.callback) == 'function' then
      insert = mapping.callback
      break
    end
  end
  test.ok(insert ~= nil, '<C-i> is mapped while the prompt has focus')
  insert()
  local inserted = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  local found = false
  for _, line in ipairs(inserted) do
    if line:find('note("c a f e")', 1, true) then found = true end
  end
  test.eq(found, true, '<C-i> inserts the selected example without committing first')
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.run('reference picker rows carry params for the chain fallback', function()
  local row = picker.available({ filter = 'note' })[1]
  test.ok(row ~= nil, 'note is in the catalogue')
  test.ok(type(row.params) == 'table', 'available rows keep declared parameters')
  local fuzzy = picker.fuzzy_entries('note')[1]
  test.ok(fuzzy ~= nil, 'note is in the fuzzy catalogue')
  test.ok(type(fuzzy.params) == 'table', 'fuzzy rows keep declared parameters')
end)

test.run('reference picker inserts a chain call when the entry has no example', function()
  local bufnr = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")' })
  local entry = {
    name = 'wtattack', examples = {},
    params = { { name = 'time', type = 'number | Pattern' } },
  }
  test.eq(picker.load(entry, { action = 'insert_example', bufnr = bufnr }), true,
    'a method without a documented example still inserts')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[#lines], '.wtattack(1)', 'the generated chain is inserted')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('fuzzy picker <C-i> inserts a chain for a row without examples', function()
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  test.eq(picker.fuzzy_pick({ bufnr = code_buf, filter = 'gain' }), true, 'picker opens')
  local picker_buf = vim.fn.bufnr('strdl://reference/picker')
  local insert
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'n')) do
    if mapping.lhs:upper() == '<C-I>' and type(mapping.callback) == 'function' then
      insert = mapping.callback
      break
    end
  end
  test.ok(insert ~= nil, '<C-i> is mapped in normal mode')
  insert()
  local lines = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  local found = false
  for _, line in ipairs(lines) do
    if line:find('.gain()', 1, true) then found = true end
  end
  test.eq(found, true, '<C-i> inserts the generated chain at the code buffer')
  vim.api.nvim_buf_delete(code_buf, { force = true })
end)

test.finish()
