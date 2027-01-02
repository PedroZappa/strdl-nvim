--- Unit specs for the reference sidebar UI and its sections.
--
-- Covers configuration validation, bounded section building, filtering,
-- column layout and folds, tab/arrow/hover/preview behaviour, extmark
-- highlighting and float rendering using the `tests/fixtures/reference.json`
-- fixture and injected stubs. The spec is deterministic and local: it stubs
-- file discovery, Tree-sitter and LSP in memory and opens only Neovim scratch
-- buffers and floats, with no file, browser or network side effects.
---@module 'tests.unit.sidebar_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local reference = require('strdl.reference')
local sidebar = require('strdl.sidebar')

local fixture = root .. '/tests/fixtures/reference.json'

--- Set a window height without the deprecated option helper.
---@param winid integer Window handle to resize.
---@param height integer Height in rows.
---@return nil Nothing; the function acts through side effects.
---@private
local function set_win_height(winid, height)
  if vim.api.nvim_win_resize then
    vim.api.nvim_win_resize(winid, -1, height)
  else
    vim.fn.win_execute(winid, 'resize ' .. height)
  end
end

--- Report whether any line contains a literal substring.
---@param lines table|nil Lines to scan; nil is treated as empty.
---@param needle string Literal substring to find.
---@return boolean True when a line contains `needle`.
---@private
local function contains(lines, needle)
  for _, line in ipairs(lines or {}) do
    if line:find(needle, 1, true) then
      return true
    end
  end
  return false
end

--- Report whether a settings row renders `label` and `value` with alignment padding.
---@param lines table|nil Lines to scan; nil is treated as empty.
---@param label string Setting label.
---@param value string Display value.
---@return boolean True when a row matches the aligned `label: value` form.
---@private
local function contains_setting(lines, label, value)
  local pattern = '^%s*' .. vim.pesc(label) .. '%s*: ' .. vim.pesc(value) .. '$'
  for _, line in ipairs(lines or {}) do
    if line:match(pattern) then
      return true
    end
  end
  return false
end

-- A method sits in the left column ("    <icon> <name>") or, when the sidebar
-- is wide enough, in the right column ("<padding><icon> <name>").
--- Report whether a rendered line is a method row for `name`.
--
-- Matches the left column form ("    <icon> <name>") and the padded right
-- column form used when the sidebar is wide enough.
---@param line any Candidate line; non-strings are rejected.
---@param name string Method name to match literally.
---@return boolean True when the line is a row for `name`.
---@private
local function is_row(line, name)
  if type(line) ~= 'string' then
    return false
  end
  local escaped = vim.pesc(name)
  if line:find('^    %S+ ' .. escaped .. '$') ~= nil
    or line:find('^    %S+ ' .. escaped .. '%s') ~= nil then
    return true
  end
  return line:find('%s%s+%S+ ' .. escaped .. '%s*$') ~= nil
end

--- Report whether any rendered line is a method row for `name`.
---@param lines table|nil Lines to scan; nil is treated as empty.
---@param name string Method name to match.
---@return boolean True when a matching row exists.
---@private
local function has_row(lines, name)
  for _, line in ipairs(lines or {}) do
    if is_row(line, name) then
      return true
    end
  end
  return false
end

--- Expand every offline reference category for tests that need method rows.
--
-- Categories now start closed; callers that exercise columns, filter, hover or
-- entry actions expand them after setup. The closed default has its own test.
---@private
---@return nil Nothing; the function acts through sidebar fold state.
local function expand_reference_categories()
  for _, category in ipairs(reference.categories()) do
    sidebar.expand_node('reference/' .. category.name)
  end
end

--- Count method glyphs on a rendered row.
---@param line string Row to inspect.
---@return number The number of `🌀` icons in the row.
---@private
local function method_icon_count(line)
  local glyph = '🌀'
  local count, from = 0, 1
  while true do
    local at = line:find(glyph, from, true)
    if not at then
      return count
    end
    count = count + 1
    from = at + #glyph
  end
end

-- Restore the lookup stub even when an assertion fails so later specs stay
-- independent of this one.
--- Run a callback with `reference.lookup` stubbed to one example.
--
-- Restores the lookup and closes the sidebar even when `fn` raises, keeping
-- later cases independent of the stub.
---@param example string Example text returned by the stub.
---@param fn callback Callback to run under the stub.
---@throws Re-raises any error from `fn` at the caller's level.
---@private
---@return nil Nothing; the function acts through side effects.
local function with_example(example, fn)
  local original = reference.lookup
  rawset(reference, 'lookup', function(word)
    return { name = word, examples = { example } }
  end)
  local ok, err = pcall(fn)
  reference.lookup = original
  sidebar.close()
  if not ok then
    error(err, 0)
  end
end

test.run('sidebar config is enabled by default and validated', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().reference.sidebar.enable, true, 'sidebar on by default')
  test.eq(config.get().reference.sidebar.width, 54, 'default width')
  test.eq(config.get().reference.sidebar.follow_cursor, true, 'cursor follow on by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { follow_cursor = false },
  } }), true, 'cursor follow can be disabled')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 36, follow_cursor = true },
  } }), true, 'sidebar config is accepted')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 4 },
  } }), false, 'out-of-range width is rejected')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = 'yes' },
  } }), false, 'non-boolean enable is rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar file icons are enabled by default and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().reference.sidebar.icons, true, 'file icons on by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { icons = false },
  } }), true, 'icons can be disabled')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { icons = 'yes' },
  } }), false, 'non-boolean icons are rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar relative numbers are on by default and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().reference.sidebar.relative_numbers, true, 'relative numbers on by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { relative_numbers = false },
  } }), true, 'relative numbers can be disabled')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { relative_numbers = 'yes' },
  } }), false, 'non-boolean relative_numbers is rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar build renders bounded sections from real data', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local lines, entry_at, resource_at = sidebar.build()
  test.eq(contains(lines, '## Current'), true, 'current section is present')
  local separator_row
  for index, line in ipairs(lines) do
    if line:match('^[─-]+$') then
      separator_row = index
      break
    end
  end
  test.ok(separator_row ~= nil, 'header separator is present')
  test.eq(lines[separator_row + 1], '## Current',
    'Current follows the tab separator without a blank line')
  test.eq(contains(lines, '## Reference'), true, 'reference section')
  test.eq(contains(lines, '## Resources'), true, 'resources section')
  test.eq(contains(lines, '## Runtime Status'), false, 'runtime status is not in the reference tab')
  test.eq(contains(lines, ':StrdlTutorial'), true, 'resource links are present')
  test.eq(contains(lines, 'Image backend setup'), true, 'image setup guidance is reachable')
  test.eq(sidebar.set_section('settings'), true, 'settings tab opens')
  test.eq(contains(sidebar.build(), '## Runtime Status'), true, 'runtime status is in settings')
  local found = false
  for _, entry in pairs(entry_at or {}) do
    if entry.name == 'note' then
      found = true
    end
  end
  test.eq(found, true, 'reference rows map to entries')
  test.eq(next(resource_at) ~= nil, true, 'resource rows map to commands')
  test.eq(#lines < 120, true, 'output is bounded')
end)

test.run('sidebar lists inline visual widget methods in the Visual category', function()
  reference.setup({})
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local lines = sidebar.build()
  test.eq(contains(lines, 'Visual (11)'), true,
    'Visual header counts seven widgets and four upstream draw methods')
  test.eq(has_row(lines, '_pianoroll'), true, '_pianoroll row is rendered')
  test.eq(has_row(lines, '_animate'), true, '_animate row is rendered')
  test.eq(has_row(lines, 'wordfall'), true, 'upstream wordfall row is rendered')
  test.eq(has_row(lines, 'pitchwheel'), true, 'upstream pitchwheel row is rendered')
  test.eq(reference.lookup('_pianoroll') ~= nil, true, 'row maps to an offline entry')
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('sidebar filter changes the rendered data', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  local lines = sidebar.build()
  sidebar.filter('gain')
  lines = sidebar.build()
  test.eq(contains(lines, 'filter: gain'), true, 'filter is shown')
  test.eq(has_row(lines, 'note'), false, 'non-matching entry is hidden')
  sidebar.filter('')
end)

test.run('sidebar pin renders the word under the cursor in Current', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  test.eq(sidebar.pin('note'), 'note', 'pin stores a word')
  test.eq(sidebar.status().pinned, 'note', 'pin is reported in status')
  test.eq(contains(sidebar.build(), '## Current'), true, 'current section is present')
  test.eq(contains(sidebar.build(), 'note'), true, 'pinned word is shown in Current')
  sidebar.pin(nil)
  test.eq(sidebar.status().pinned, nil, 'pin clears')
  test.eq(contains(sidebar.build(), '## Current'), true, 'Current stays visible without a pin')
end)

test.run('sidebar filter accepts a Strudel method call form', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  for _, query in ipairs({ 'gain()', ' .gain() ', 'gain(', 'gain(0.2)' }) do
    sidebar.filter(query)
    local lines = sidebar.build()
    test.eq(contains(lines, 'filter: gain'), true, 'normalized filter is shown for ' .. query)
    test.eq(has_row(lines, 'gain'), true, 'gain matches ' .. query)
    test.eq(has_row(lines, 'note'), false, 'non-matching entry is hidden for ' .. query)
  end
  sidebar.filter('')
  test.eq(contains(sidebar.build(), 'filter:'), false, 'empty input clears the filter')
end)

test.run('sidebar filter matches synonyms and fuzzy subsequences', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  sidebar.filter('nt')
  local lines = sidebar.build()
  test.eq(has_row(lines, 'note'), true, 'synonym nt finds note')
  test.eq(has_row(lines, 'gain'), false, 'gain does not match nt')
  sidebar.filter('gn')
  lines = sidebar.build()
  test.eq(has_row(lines, 'gain'), true, 'fuzzy query gn finds gain')
  test.eq(has_row(lines, 'note'), false, 'note does not match gn')
  sidebar.filter('')
end)

test.run('sidebar filter matches tags and fuzzy tag subsequences', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  sidebar.filter('melodic')
  local lines = sidebar.build()
  test.eq(has_row(lines, 'note'), true, 'tag melodic finds note by tag, not name')
  test.eq(has_row(lines, 'gain'), false, 'gain has no melodic tag')
  sidebar.filter('dyn')
  lines = sidebar.build()
  test.eq(has_row(lines, 'gain'), true, 'fuzzy tag subsequence dyn finds gain')
  test.eq(has_row(lines, 'note'), false, 'note has no matching tag')
  sidebar.filter('')
end)

test.run('/ opens a live filter prompt that updates the sidebar as text changes', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  -- The old vim.ui.input path blocks a headless spec; stub it so the missing
  -- live prompt fails an assertion instead of hanging the runner.
  local original_input = vim.ui.input
  rawset(vim.ui, 'input', function(_, callback)
    if callback then callback(nil) end
  end)
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local before_prompt = vim.api.nvim_tabpage_list_wins(0)
  local filter_callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '/' and type(mapping.callback) == 'function' then
      filter_callback = mapping.callback
    end
  end
  test.ok(filter_callback ~= nil, '/ is mapped')

  --- Return the window opened by the filter prompt.
  --
  -- Compares against a baseline window list so the prompt is found without
  -- depending on window ids.
  ---@param existing table[] Window ids captured before opening the prompt.
  ---@return number|nil The new prompt window, or nil when none appeared.
  ---@private
  local function open_prompt(existing)
    local windows = vim.api.nvim_tabpage_list_wins(0)
    local prompt
    for _, candidate in ipairs(windows) do
      local seen = false
      for _, win in ipairs(existing) do
        if win == candidate then seen = true end
      end
      if not seen then prompt = candidate end
    end
    test.ok(prompt ~= nil, 'filter prompt opens')
    return prompt
  end

  --- Simulate typing a filter query into the prompt buffer.
  --
  -- Replaces the prompt line and fires `TextChangedI` so the live callback
  -- updates the sidebar immediately, as it does for real typing.
  ---@param bufnr bufnr Prompt buffer.
  ---@param query string New filter text.
  ---@private
  local function type_query(bufnr, query)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { query })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  end

  sidebar.filter('gain')
  rawset(vim.ui, 'input', function(_, callback)
    if callback then callback(nil) end
  end)
  filter_callback = assert(filter_callback, 'filter_callback is available')
  filter_callback()
  vim.ui.input = original_input
  local prompt = open_prompt(before_prompt)
  local prompt_buf = vim.api.nvim_win_get_buf(prompt)
  test.eq(vim.api.nvim_buf_get_name(prompt_buf), 'strdl://sidebar/filter',
    'prompt uses the filter buffer')
  test.eq(vim.api.nvim_buf_get_lines(prompt_buf, 0, 1, false)[1], 'gain',
    'prompt starts with the active filter')

  type_query(prompt_buf, 'nt')
  test.eq(contains(sidebar.build(), 'filter: nt'), true, 'filter updates while typing')
  test.eq(has_row(sidebar.build(), 'note'), true, 'note appears as soon as it matches')
  test.eq(has_row(sidebar.build(), 'gain'), false, 'gain disappears as soon as it stops matching')

  type_query(prompt_buf, 'gn')
  test.eq(has_row(sidebar.build(), 'gain'), true, 'retyping narrows to gain live')
  test.eq(has_row(sidebar.build(), 'note'), false, 'retyping hides note live')

  local enter_callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(prompt_buf, 'i')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      enter_callback = mapping.callback
    end
  end
  test.ok(enter_callback ~= nil, 'Enter applies and closes the prompt')
  enter_callback = assert(enter_callback, 'enter_callback is available')
  enter_callback()
  test.eq(vim.api.nvim_win_is_valid(prompt), false, 'Enter closes the prompt')
  test.eq(sidebar.status().filter, 'gn', 'Enter keeps the last live filter')

  local before_second = vim.api.nvim_tabpage_list_wins(0)
  filter_callback = assert(filter_callback, 'filter_callback is available')
  filter_callback()
  local prompt2 = open_prompt(before_second)
  local prompt2_buf = vim.api.nvim_win_get_buf(prompt2)
  type_query(prompt2_buf, 'nt')
  test.eq(sidebar.status().filter, 'nt', 'second prompt changes the filter live')
  local esc_callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(prompt2_buf, 'i')) do
    if mapping.lhs == '<Esc>' and type(mapping.callback) == 'function' then
      esc_callback = mapping.callback
    end
  end
  test.ok(esc_callback ~= nil, 'Esc cancels the prompt')
  esc_callback = assert(esc_callback, 'esc_callback is available')
  esc_callback()
  test.eq(vim.api.nvim_win_is_valid(prompt2), false, 'Esc closes the prompt')
  test.eq(sidebar.status().filter, 'gn', 'Esc restores the filter active before the prompt')

  local before_third = vim.api.nvim_tabpage_list_wins(0)
  filter_callback = assert(filter_callback, 'filter_callback is available')
  filter_callback()
  local prompt3 = open_prompt(before_third)
  test.ok(vim.api.nvim_win_is_valid(prompt3), 'a third prompt can be opened after cancel')
  -- A deferred TextChanged from the prompt's own prefill must not count as an
  -- edit: '/' then <CR> still clears the active filter.
  local third_buf = vim.api.nvim_win_get_buf(prompt3)
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = third_buf })
  test.eq(sidebar.status().filter, 'gn', 'prefill event leaves the filter intact')
  local third_enter
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(third_buf, 'i')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      third_enter = mapping.callback
    end
  end
  third_enter = assert(third_enter, 'third_enter is available')
  third_enter()
  test.eq(sidebar.status().filter, '', 'Enter without edits clears the filter')
  test.eq(contains(sidebar.build(), 'filter:'), false, 'cleared filter is no longer shown')
  sidebar.close_filter(false)
  sidebar.filter('')
  sidebar.close()
end)

test.run('cancel after a clear restores the last applied filter', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local sidebar_buf = vim.api.nvim_win_get_buf(winid)

  --- Open the filter prompt through the sidebar's `/` mapping.
  --
  -- Compares window ids before and after the mapping so the new float is found
  -- without depending on a particular id.
  ---@return number Prompt window id.
  ---@private
  local function open_prompt()
    local before = vim.api.nvim_tabpage_list_wins(0)
    local slash
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(sidebar_buf, 'n')) do
      if mapping.lhs == '/' and type(mapping.callback) == 'function' then
        slash = mapping.callback
      end
    end
    test.ok(slash ~= nil, '/ is mapped')
    slash = assert(slash, 'slash is available')
    slash()
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, win in ipairs(before) do
        if win == candidate then seen = true end
      end
      if not seen then return candidate end
    end
    test.ok(false, 'filter prompt opens')
    return -1
  end

  --- Replace the prompt line and fire the live TextChangedI callback.
  ---@param bufnr bufnr Prompt buffer.
  ---@param query string New filter text.
  ---@private
  local function type_query(bufnr, query)
    vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { query })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  end

  --- Invoke an insert-mode mapping in the prompt buffer by its lhs.
  ---@param bufnr bufnr Prompt buffer.
  ---@param lhs string Mapping lhs to press.
  ---@private
  local function press(bufnr, lhs)
    -- Neovim normalizes control-key lhs values (`<C-c>` is returned as
    -- `<C-C>`), so compare case-insensitively as well as against the termcode.
    local termcode = vim.api.nvim_replace_termcodes(lhs, true, false, true)
    local wanted = lhs:lower()
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'i')) do
      if (mapping.lhs:lower() == wanted or mapping.lhs == termcode)
          and type(mapping.callback) == 'function' then
        mapping.callback()
        return
      end
    end
    test.ok(false, lhs .. ' is mapped in the prompt')
  end

  -- Apply a query, then clear it with '/' and <CR> without typing.
  local prompt = open_prompt()
  local bufnr = vim.api.nvim_win_get_buf(prompt)
  type_query(bufnr, 'superdough')
  press(bufnr, '<CR>')
  test.eq(sidebar.status().filter, 'superdough', 'Enter keeps the applied query')

  prompt = open_prompt()
  bufnr = vim.api.nvim_win_get_buf(prompt)
  press(bufnr, '<CR>')
  test.eq(sidebar.status().filter, '', 'Enter without edits clears the filter')

  -- Cancelling the next prompt must restore the query that was just cleared.
  prompt = open_prompt()
  bufnr = vim.api.nvim_win_get_buf(prompt)
  type_query(bufnr, 'gain')
  press(bufnr, '<C-c>')
  test.eq(sidebar.status().filter, 'superdough', '<C-c> restores the last query after a clear')

  -- The same holds for <Esc>, and for a second applied/cleared query.
  prompt = open_prompt()
  bufnr = vim.api.nvim_win_get_buf(prompt)
  type_query(bufnr, 'gn')
  press(bufnr, '<CR>')
  test.eq(sidebar.status().filter, 'gn', 'second query is applied')
  prompt = open_prompt()
  bufnr = vim.api.nvim_win_get_buf(prompt)
  press(bufnr, '<CR>')
  test.eq(sidebar.status().filter, '', 'second query is cleared')
  prompt = open_prompt()
  bufnr = vim.api.nvim_win_get_buf(prompt)
  press(bufnr, '<Esc>')
  test.eq(sidebar.status().filter, 'gn', '<Esc> restores the last query after a clear')

  sidebar.close()
end)

test.run('sidebar opens right without taking focus and cleans up', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local before = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil and sidebar.is_open(), 'sidebar window opens')
  test.eq(vim.api.nvim_get_current_win(), before, 'focus stays in the code window')
  local config = vim.api.nvim_win_get_config(winid)
  test.eq(config.relative, '', 'window is a normal split')
  local sidebar_col = vim.fn.win_screenpos(winid)[2]
  local code_col = vim.fn.win_screenpos(before)[2]
  test.ok(sidebar_col > code_col, 'window is positioned on the right')
  test.ok(vim.api.nvim_win_get_width(winid) >= 20, 'window has a resizable width')
  test.eq(sidebar.close(), true, 'close succeeds')
  test.eq(sidebar.is_open(), false, 'window is gone')
end)

test.run('sidebar.focus moves the cursor to the active tab in the sidebar', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40, default_section = 'settings' })
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  test.eq(vim.api.nvim_get_current_win(), code, 'open() keeps the cursor in code')
  test.eq(sidebar.focus(), true, 'focus succeeds')
  test.eq(vim.api.nvim_get_current_win(), winid, 'cursor moves into the sidebar')
  local cursor = vim.api.nvim_win_get_cursor(winid)
  local active_row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(winid), 0, -1, false)) do
    if line:find('[Settings]', 1, true) then
      active_row = index
      break
    end
  end
  test.eq(cursor[1], active_row, 'cursor lands on the active tab row')
  test.ok(cursor[2] > 0, 'cursor lands on the active tab')
  sidebar.close()
  test.eq(sidebar.focus(), false, 'focus fails when the sidebar is closed')
end)

test.run('sidebar.focus skips headings to the first reference folder', function()
  reference.setup({ path = fixture })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local first_category = reference.categories()[1].name
  local header, folder = nil, nil
  for row, line in ipairs(lines) do
    if line == '## Reference' then
      header = row
    end
    if not folder and line:sub(1, 2) == '  '
      and line:find(first_category .. ' (', 1, true) then
      folder = row
    end
  end
  test.ok(header ~= nil and folder ~= nil and folder > header,
    'first folder sits below the Reference heading')
  test.eq(sidebar.focus(), true, 'focus succeeds')
  local cursor = vim.api.nvim_win_get_cursor(winid)
  test.eq(cursor[1], folder, 'cursor lands on the first folder, not the tab row or a heading')
  local text = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(winid), folder - 1, folder, false)[1]
  test.eq(text:find(first_category .. ' (', 1, true) ~= nil, true,
    'cursor line is the first category folder')
  sidebar.close()
end)

test.run(':StrdlSidebar leaves the cursor in the sidebar', function()
  local commands = require('strdl.commands')
  pcall(vim.api.nvim_del_user_command, 'StrdlSidebar')
  commands.setup({ sidebar = sidebar })
  sidebar.shutdown()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local code = vim.api.nvim_get_current_win()
  vim.cmd('StrdlSidebar')
  test.eq(vim.bo[vim.api.nvim_get_current_buf()].filetype, 'strdl-sidebar', 'bare command focuses the sidebar')
  vim.cmd('StrdlSidebar')
  test.eq(vim.api.nvim_get_current_win(), code, 'closing returns the cursor to code')
  vim.cmd('StrdlSidebar sounds')
  test.eq(vim.bo[vim.api.nvim_get_current_buf()].filetype, 'strdl-sidebar', 'section command focuses the sidebar')
  test.eq(sidebar.status().section, 'sounds', 'section command still switches tabs')
  sidebar.close()
  pcall(vim.api.nvim_del_user_command, 'StrdlSidebar')
end)

test.run('sidebar uses current image-only guidance and bounded recent evals', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local lines = sidebar.build()
  test.eq(contains(lines, ':StrdlVisual'), false, 'no retired visual command in resources')
  test.eq(contains(lines, 'Inline visuals'), true, 'current visuals entry is present')
  test.eq(contains(lines, '## Runtime Status'), false, 'runtime status is not in the reference tab')
  sidebar.set_section('settings')
  local settings_lines = sidebar.build()
  test.eq(contains(settings_lines, 'recent evaluations:'), true, 'runtime status shows recent evals')
  test.eq(contains(settings_lines, '    none'), true, 'empty history stays bounded')
  test.ok(#lines < 130, 'reference output stays bounded')

  local handle = io.open(root .. '/lua/strdl/sidebar.lua')
  local source = handle and handle:read('*a') or ''
  if handle then
    handle:close()
  end
  test.eq(source:find('Native text remains the default', 1, true), nil, 'no native fallback claim')
  test.eq(source:find('Kitty >= 28', 1, true), nil, 'no stale backend guidance')
end)

test.run('runtime status reports saved eval success from the history contract', function()
  local eval_module = require('strdl.eval')
  local original_history = eval_module.history
  rawset(eval_module, 'history', function()
    return { { scope = 'buffer', bufnr = 7, success = true } }
  end)
  sidebar.set_section('settings')
  local lines = sidebar.build()
  test.eq(contains(lines, '    buffer buf=7 ok'), true,
    'a successful eval is shown as ok, not error')
  eval_module.history = original_history
end)

test.run('runtime status shows engine, consent and evaluation values without duplication', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local lines = sidebar.build()
  for _, key in ipairs({
    'state:', 'consent:', 'session:', 'attached:', 'evaluating:',
    'pending:', 'auto-eval:', 'muted:', 'logs:', 'recent evaluations:',
  }) do
    test.eq(contains(lines, '  ' .. key), true, key .. ' is shown in runtime status')
  end
  local runtime_status_start
  for index, line in ipairs(lines) do
    if line == '## Runtime Status' then runtime_status_start = index end
  end
  test.ok(runtime_status_start ~= nil, 'runtime status section is rendered')
  local duplicated = 0
  for index = runtime_status_start, #lines do
    if lines[index]:find('  provider: ', 1, true)
      or lines[index]:find('  visuals: ', 1, true) then
      duplicated = duplicated + 1
    end
  end
  test.eq(duplicated, 0, 'config rows already in Settings are not duplicated')
  sidebar.shutdown()
end)

test.run('runtime status changes refresh the settings panel without changing section', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local eval_module = require('strdl.eval')
  local original_history = eval_module.history
  rawset(eval_module, 'history', function()
    return { { scope = 'buffer', bufnr = 9, success = true } }
  end)
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlStatusChanged', data = { state = 'ready' },
  })
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(contains(lines, '    buffer buf=9 ok'), true, 'status change refreshes the panel')
  test.eq(sidebar.status().section, 'settings', 'refresh keeps the active section')
  eval_module.history = original_history
  sidebar.close()
end)

test.run('toggling auto-eval refreshes the runtime status value', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local api = require('strdl.api')
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(contains(before, '  auto-eval: false'), true, 'auto-eval starts off')
  local enabled = api.toggle_auto_eval()
  local after = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(enabled, true, 'toggle enables auto-eval')
  test.eq(contains(after, '  auto-eval: true'), true, 'the panel shows the new value')
  api.toggle_auto_eval()
  sidebar.close()
  require('strdl.eval')._reset()
end)

test.run('sidebar refuses to open when disabled and actions reject unknown words', function()
  sidebar.setup({ enable = false })
  test.eq(sidebar.open(), false, 'disabled sidebar does not open')
  test.eq(sidebar.detail('missing'), false, 'unknown word has no detail')
  test.eq(sidebar.example('missing'), false, 'unknown word has no example')
end)

test.run('sidebar default_section is validated', function()
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 40, follow_cursor = false, default_section = 'settings' },
  } }), true, 'known section is accepted')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 40, follow_cursor = false, default_section = 'bogus' },
  } }), false, 'unknown section is rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar tab row switches between five sections', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local lines = sidebar.build()
  test.eq(contains(lines, '[Reference]'), true, 'active tab is marked')
  test.eq(contains(lines, 'Patterns'), true, 'Patterns tab is rendered')
  test.eq(contains(lines, 'Sounds'), true, 'Sounds tab is rendered')
  test.eq(contains(lines, 'Settings'), true, 'Settings tab is rendered')
  test.eq(contains(lines, 'Export'), true, 'Export tab is rendered')
  test.eq(contains(lines, 'Console'), false, 'console tab is removed from the sidebar')
  test.eq(sidebar.set_section('console'), false, 'console section is refused')
  test.eq(sidebar.set_section('unknown'), false, 'unknown section is refused')
  test.eq(sidebar.status().section, 'reference', 'invalid switch leaves the section unchanged')

  test.eq(sidebar.set_section('patterns'), true, 'patterns section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Patterns'), true, 'patterns section is rendered')
  test.eq(#lines <= 80, true, 'patterns output stays bounded')
  test.eq(sidebar.status().section, 'patterns', 'status reports the active section')

  test.eq(sidebar.set_section('sounds'), true, 'sounds section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Sounds'), true, 'local samples are listed')
  test.eq(contains(lines, 'Offline Synths'), true, 'offline synth group is listed')
  test.eq(contains(lines, '    sine'), true, 'curated synth names are listed')
  test.eq(contains(lines, 'Network Sample Maps'), true, 'network maps are listed')
  test.eq(contains(lines, 'uzu-drumkit'), true, 'registered sample maps are shown')

  test.eq(sidebar.set_section('settings'), true, 'settings section opens')
  local before = config.get().reference.sidebar.follow_cursor
  lines = sidebar.build()
  test.eq(contains(lines, '## Settings'), true, 'settings section is rendered')
  test.eq(contains(lines, '## Editable Settings (Enter to Change)'), true, 'editable settings are rendered')
  test.eq(contains_setting(lines, 'sidebar width', '54'), true,
    'editable values show current config')
  test.eq(contains(lines, '## Runtime Status'), true, 'live runtime status is in settings')
  test.eq(contains(lines, '## Advisory Counters'), true, 'advisory counters are in settings')
  test.eq(contains(lines, '## Event Schemas'), true, 'event schemas are in settings')
  test.eq(contains(lines, ':StrdlConsole streams live output'), true,
    'settings points to the console float for live output')
  test.eq(contains(lines, '## Actions (Enter to Apply)'), true, 'safe actions are rendered')
  test.eq(config.get().reference.sidebar.follow_cursor, before, 'rendering settings does not mutate config')

  test.eq(sidebar.set_section('export'), true, 'export section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Export'), true, 'export section is rendered')
  test.eq(contains(lines, '## Actions (Enter to Apply)'), true, 'export actions are rendered')
  sidebar.shutdown()
end)

--- Collect callable normal-mode mappings for a buffer by lhs.
---@param bufnr bufnr Buffer whose keymaps are read.
---@return table<string,callback> Mapping callbacks keyed by lhs.
---@private
local function sidebar_keymap(bufnr)
  local result = {}
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if type(mapping.callback) == 'function' then
      result[mapping.lhs] = mapping.callback
    end
  end
  return result
end

test.run('sidebar ## headers and the selected tab are highlighted', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'icon namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local headers, tabs = 0, 0
  for _, mark in ipairs(marks) do
    local row = mark[2]
    local text = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
    if mark[4].hl_group == 'StrdlSidebarHeader' then
      headers = headers + 1
      test.eq(text:find('^## ', 1, false) ~= nil, true, 'header mark sits on a ## row')
    elseif mark[4].hl_group == 'StrdlSidebarTab' then
      tabs = tabs + 1
    end
  end
  test.eq(headers, 3, 'Current, Reference and Resources headers are highlighted')
  test.eq(tabs, 1, 'the selected tab is highlighted')
  local header = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarHeader' })
  test.eq(header.bold, true, 'header highlight is bold')
  test.eq(header.link, 'Statement', 'header follows the theme Statement highlight')
  sidebar.close()
end)

test.run('rules use the split edge colour and unselected tabs are subdued', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local separators, inactive, selected = 0, 0, 0
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    local text = lines[mark[2] + 1] or ''
    if mark[4].hl_group == 'StrdlSidebarSeparator' then
      separators = separators + 1
      test.ok(text:match('^[─-]+$') ~= nil, 'separator mark sits on a rule row')
    elseif mark[4].hl_group == 'StrdlSidebarTabInactive' then
      inactive = inactive + 1
      test.ok(text:find('Patterns', 1, true) or text:find('Sounds', 1, true)
        or text:find('Settings', 1, true) or text:find('Export', 1, true),
        'inactive mark sits on a tab title')
    elseif mark[4].hl_group == 'StrdlSidebarTab' then
      selected = selected + 1
    end
  end
  test.eq(separators >= 2, true, 'tab and Current rules are coloured')
  test.eq(inactive, 4, 'four unselected tab titles are subdued')
  test.eq(selected, 1, 'one tab stays selected')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlSidebarSeparator' }).link, 'WinSeparator',
    'rules follow the split-edge highlight')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlSidebarTabInactive' }).link, 'Comment',
    'unselected titles use a muted highlight')

  sidebar.set_section('patterns')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, 2, false)
  local active_text
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, 1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarTab' then
      active_text = lines[1]:sub(mark[3] + 1, mark[4].end_col)
    end
  end
  test.eq(active_text, '[Patterns]', 'the selected highlight moves with the tab')
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

--- Return the first window that was not present before a float opened.
---@param before table[] Window ids captured before opening a float.
---@return number|nil The new window, or nil when no float opened.
---@private
local function new_float(before)
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      return candidate
    end
  end
  return nil
end

--- Count title and sub-heading extmarks in a hover/detail float.
---@param bufnr bufnr Float buffer whose marks are read.
---@return table Counts under `title` (`StrdlHoverTitle`) and `sub`
--   (`StrdlFloatHeader`).
---@private
local function float_header_marks(bufnr)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_hover']
  test.ok(ns ~= nil, 'hover namespace exists')
  local found = { title = 0, sub = 0 }
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlHoverTitle' then
      found.title = found.title + 1
    elseif mark[4].hl_group == 'StrdlFloatHeader' then
      found.sub = found.sub + 1
    end
  end
  return found
end

test.run('sidebar floats colour both titles and sub headings', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  local header = vim.api.nvim_get_hl(0, { name = 'StrdlFloatHeader' })
  test.eq(header.bold, true, 'float sub heading highlight is bold')
  test.eq(header.link, 'Statement', 'float sub heading follows the theme Statement')

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.detail('s'), true, 'detail float opens')
  local winid = new_float(before)
  test.ok(winid ~= nil, 'detail float exists')
  local detail_buf = vim.api.nvim_win_get_buf(winid)
  local marks = float_header_marks(detail_buf)
  test.ok(marks.title >= 1, '# title is coloured in a detail float')
  test.ok(marks.sub >= 2, '## Arguments and ## Examples are coloured in a detail float')
  vim.api.nvim_win_close(winid, true)
  if vim.api.nvim_buf_is_valid(detail_buf) then
    vim.api.nvim_buf_delete(detail_buf, { force = true })
  end

  -- The deterministic gate has no parser in its isolated data dir, so stub
  -- the canonical starter to assert the example float requests highlighting.
  local ts = require('strdl.ts')
  local original_start = ts.start
  local started
  rawset(ts, 'start', function(bufnr)
    started = bufnr
    return true, nil
  end)
  before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.example('note'), true, 'example float opens')
  winid = new_float(before)
  test.ok(winid ~= nil, 'example float exists')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(vim.bo[bufnr].filetype, 'strudel', 'example float uses the strudel filetype')
  test.eq(started, bufnr, 'Tree-sitter starts on the example float buffer')
  ts.start = original_start
  vim.api.nvim_win_close(winid, true)
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end

  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

-- The deterministic gate has no parser, so inject one query capture to assert
-- that examples inside a prose float are highlighted as Strudel code.
--- Run a callback with a single injected Strudel code capture.
--
-- Stubs `ts.start`, `get_parser` and `query.get` so examples inside a prose
-- float are highlighted without a real parser in the deterministic gate.
-- All three stubs are restored even when `fn` raises.
---@param fn callback Callback to run under the stubs.
---@throws Re-raises any error from `fn` at the caller's level.
---@private
---@return nil Nothing; the function acts through side effects.
local function with_code_capture(fn)
  local ts = require('strdl.ts')
  local original_start = ts.start
  local original_get_parser = vim.treesitter.get_parser
  local original_query_get = vim.treesitter.query.get
  rawset(ts, 'start', function() return true end)
  rawset(vim.treesitter, 'get_parser', function()
    return {
      parse = function()
        return { { root = function() return {} end } }
      end,
    }
  end)
  vim.treesitter.query.get = function()
    return {
      captures = { [1] = 'string' },
      iter_captures = function()
        local emitted = false
        return function()
          if emitted then
            return nil
          end
          emitted = true
          return 1, { range = function() return 0, 2, 0, 7 end }, { priority = 100 }
        end
      end,
    }
  end
  local ok, err = pcall(fn)
  ts.start = original_start
  vim.treesitter.get_parser = original_get_parser
  vim.treesitter.query.get = original_query_get
  if not ok then
    error(err, 0)
  end
end

--- Collect code extmarks on a 1-based row of a float.
---@param bufnr bufnr Float buffer whose marks are read.
---@param row number 1-based row to filter marks by.
---@return table[] Extmarks on that row.
---@private
local function code_marks_at(bufnr, row)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_code']
  test.ok(ns ~= nil, 'code namespace exists')
  local found = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == row then
      found[#found + 1] = mark
    end
  end
  return found
end

test.run('examples in prose floats are highlighted with Strudel captures', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  with_code_capture(function()
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.detail('s'), true, 'detail float opens')
    local winid = new_float(before)
    test.ok(winid ~= nil, 'detail float exists')
    local bufnr = vim.api.nvim_win_get_buf(winid)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local example_row
    for index, line in ipairs(lines) do
      if line == '## Examples' then
        example_row = index
        break
      end
    end
    test.ok(example_row ~= nil, 'detail float has an Examples section')
    local marks = code_marks_at(bufnr, example_row)
    test.ok(#marks >= 1, 'example line receives a Strudel capture')
    test.eq(marks[1][4].hl_group, '@string', 'capture uses the Strudel query group')
    vim.api.nvim_win_close(winid, true)
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_delete(bufnr, { force = true })
    end

    before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.show_word('s'), true, 'reference popup opens')
    local popup = new_float(before)
    test.ok(popup ~= nil, 'reference popup exists')
    local popup_buf = vim.api.nvim_win_get_buf(popup)
    local popup_lines = vim.api.nvim_buf_get_lines(popup_buf, 0, -1, false)
    local popup_row
    for index, line in ipairs(popup_lines) do
      if line == '## Examples' then
        popup_row = index
        break
      end
    end
    test.ok(popup_row ~= nil, 'reference popup has an Examples section')
    test.ok(#code_marks_at(popup_buf, popup_row) >= 1,
      'example line in the markdown popup receives a Strudel capture')
    sidebar.close_word()
  end)

  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('hover floats keep relative line numbers off', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local original = vim.api.nvim_get_current_win()
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local winid = sidebar.open()
  local row
  for index, line in ipairs(sidebar.build()) do
    if is_row(line, 'note') then row = index break end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens for the reference row')
  local hover = new_float(before)
  test.ok(hover ~= nil, 'hover float exists')
  test.eq(vim.wo[hover].number, false, 'hover float has no absolute numbers')
  test.eq(vim.wo[hover].relativenumber, false, 'hover float has no relative numbers')
  test.eq(vim.wo[hover].statuscolumn, '',
    'hover float clears the sidebar relative-number statuscolumn')
  vim.api.nvim_win_close(hover, true)
  vim.api.nvim_set_current_win(original)
  sidebar.close()
end)

--- Collect field extmarks on a 1-based row of a float.
---@param bufnr bufnr Float buffer whose marks are read.
---@param row number 1-based row to filter marks by.
---@return table[] Extmarks on that row.
---@private
local function field_marks_at(bufnr, row)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  test.ok(ns ~= nil, 'field namespace exists')
  local found = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == row then
      found[#found + 1] = mark
    end
  end
  return found
end

--- Collect title and token extmarks from a plain-text guide float.
--
---@param bufnr bufnr Guide float buffer whose marks are read.
---@return table[] Marks as `{ row, text, group }` (zero-based row, exact text).
---@private
local function guide_marks(bufnr)
  local found = {}
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  for _, name in ipairs({ 'strdl_sidebar_hover', 'strdl_sidebar_fields' }) do
    local ns = vim.api.nvim_get_namespaces()[name]
    test.ok(ns ~= nil, name .. ' namespace exists')
    if ns then
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
        local line = lines[mark[2] + 1] or ''
        found[#found + 1] = {
          row = mark[2],
          text = line:sub(mark[3] + 1, mark[4].end_col),
          group = mark[4].hl_group,
        }
      end
    end
  end
  return found
end

--- Assert that typed arguments and return labels are highlighted precisely.
--
-- Checks that each `StrdlFloatArgKey` / `StrdlFloatArgType` mark covers only
-- its key or type text, that the type follows the key, and that no other field
-- mark spills onto the argument row.
---@param bufnr bufnr Float buffer whose marks are read.
---@param lines string[] Rendered lines of the same float.
---@private
---@return nil Nothing; the function acts through side effects.
local function assert_argument_colours(bufnr, lines)
  local row
  for index, line in ipairs(lines) do
    if line:find('^  sound : ', 1) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'argument line is visible')
  for index, line in ipairs(lines) do
    if line:find('^Returns ', 1) then
      test.eq(lines[index - 1], '', 'blank line separates arguments from Returns')
      test.ok(row ~= nil and row < index - 1, 'the argument line stays above that blank line')
      local label_mark, value_mark
      for _, mark in ipairs(field_marks_at(bufnr, index - 1)) do
        if mark[4].hl_group == 'StrdlFloatArgKey' then
          label_mark = mark
        elseif mark[4].hl_group == 'StrdlFloatArgType' then
          value_mark = mark
        end
      end
      test.ok(label_mark ~= nil, 'Returns label is coloured')
      test.ok(value_mark ~= nil, 'Returns type is coloured')
      if label_mark and value_mark then
        test.eq(line:sub(label_mark[3] + 1, label_mark[4].end_col), 'Returns',
          'label mark covers only the word Returns')
        test.eq(line:sub(value_mark[3] + 1, value_mark[4].end_col), 'Pattern',
          'type mark covers only the return type')
      end
      break
    end
  end
  local key_mark, type_mark, others = nil, nil, 0
  for _, mark in ipairs(field_marks_at(bufnr, row - 1)) do
    if mark[4].hl_group == 'StrdlFloatArgKey' then
      key_mark = mark
    elseif mark[4].hl_group == 'StrdlFloatArgType' then
      type_mark = mark
    else
      others = others + 1
    end
  end
  test.ok(key_mark ~= nil, 'argument key is coloured')
  test.ok(type_mark ~= nil, 'argument type is coloured')
  test.eq(others, 0, 'no other field mark covers the argument line')
  if key_mark and type_mark then
    local text = lines[row]
    test.eq(text:sub(key_mark[3] + 1, key_mark[4].end_col), 'sound',
      'key mark covers only the key')
    test.eq(text:sub(type_mark[3] + 1, type_mark[4].end_col), 'string | Pattern',
      'type mark covers only the type')
    test.ok(type_mark[3] > key_mark[4].end_col, 'type is coloured after the key')
  end
end

test.run('argument keys and types are coloured in reference floats', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.detail('s'), true, 'detail float opens')
  local winid = new_float(before)
  test.ok(winid ~= nil, 'detail float exists')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  assert_argument_colours(bufnr, vim.api.nvim_buf_get_lines(bufnr, 0, -1, false))
  vim.api.nvim_win_close(winid, true)
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end

  before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('s'), true, 'reference popup opens')
  local popup = new_float(before)
  test.ok(popup ~= nil, 'reference popup exists')
  local popup_buf = vim.api.nvim_win_get_buf(popup)
  assert_argument_colours(popup_buf, vim.api.nvim_buf_get_lines(popup_buf, 0, -1, false))
  sidebar.close_word()

  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('dotted argument keys are coloured in every reference detail float', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  local covered = 0
  for _, entry in ipairs(reference.entries()) do
    local has_dotted = false
    for _, param in ipairs(entry.params or {}) do
      if type(param.name) == 'string' and param.name:find('.', 1, true) then
        has_dotted = true
      end
    end
    if has_dotted then
      covered = covered + 1
      local before = vim.api.nvim_tabpage_list_wins(0)
      test.eq(sidebar.detail(entry.name), true, 'detail float opens for ' .. entry.name)
      local winid = new_float(before)
      test.ok(winid ~= nil, 'detail float exists for ' .. entry.name)
      if winid then
        local bufnr = vim.api.nvim_win_get_buf(winid)
        local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
        local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
        local dotted, coloured = 0, 0
        for row, line in ipairs(lines) do
          local key = line:match('^%s+([%w_.]+%.[%w_.]+)%s+:%s+')
          if key then
            dotted = dotted + 1
            for _, mark in ipairs(marks) do
              if mark[2] == row - 1 and mark[4].hl_group == 'StrdlFloatArgKey'
                and line:sub(mark[3] + 1, mark[4].end_col) == key then
                coloured = coloured + 1
              end
            end
          end
        end
        test.ok(dotted > 0, entry.name .. ' shows dotted argument keys')
        test.eq(coloured, dotted, 'every dotted argument key is coloured in ' .. entry.name)
        vim.api.nvim_win_close(winid, true)
        if vim.api.nvim_buf_is_valid(bufnr) then
          vim.api.nvim_buf_delete(bufnr, { force = true })
        end
      end
    end
  end
  test.ok(covered > 0, 'entries with dotted argument keys are covered')
  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('reference float labels use the sidebar key highlight', function()
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  test.ok(ns ~= nil, 'field namespace exists')

  --- Return the first 1-based line that contains a literal label.
  ---@param lines string[] Lines to scan.
  ---@param needle string Literal label to find.
  ---@return number|nil 1-based index, or nil when not found.
  ---@return string|nil The matching line, or nil when not found.
  ---@private
  local function labelled_line(lines, needle)
    for index, line in ipairs(lines) do
      if line:find(needle, 1, true) then
        return index, line
      end
    end
    return nil
  end

  --- Return field extmarks on a 1-based row of a float.
  ---@param bufnr bufnr Float buffer whose marks are read.
  ---@param row number 1-based row to read.
  ---@return table[] Extmarks covering that row.
  ---@private
  local function marks_on(bufnr, row)
    return vim.api.nvim_buf_get_extmarks(bufnr, ns, { row - 1, 0 }, { row, 0 },
      { details = true })
  end

  --- Assert a label is highlighted and covers only its own text.
  --
  -- Verifies a `StrdlConsoleKey` mark exists on the row, spans exactly `key`,
  -- and leaves the following value unmarked when one is present.
  ---@param bufnr bufnr Float buffer whose marks are read.
  ---@param row number 1-based row containing the label.
  ---@param key string Expected label text.
  ---@param line string Rendered line at `row`.
  ---@private
  local function assert_label(bufnr, row, key, line)
    local found
    for _, mark in ipairs(marks_on(bufnr, row)) do
      if mark[4].hl_group == 'StrdlConsoleKey' then
        found = mark
        break
      end
    end
    test.ok(found ~= nil, key .. ' label is highlighted')
    if found then
      test.eq(line:sub(found[3] + 1, found[4].end_col), key,
        key .. ' mark covers only the label')
      if line:find(':%s+.+') then
        test.ok(found[4].end_col < #line, key .. ' value stays plain')
      end
    end
  end

  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  -- Legacy v1 detail: the source field is a label/value pair.
  reference.setup({ path = fixture })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.detail('note'), true, 'detail float opens for a v1 entry')
  local winid = new_float(before)
  test.ok(winid ~= nil, 'v1 detail float exists')
  if winid then
    local bufnr = vim.api.nvim_win_get_buf(winid)
    local row, line = labelled_line(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), 'source:')
    test.ok(row ~= nil, 'v1 detail float shows the source field')
    if row then
      assert_label(bufnr, row, 'source', line)
    end
    vim.api.nvim_win_close(winid, true)
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_delete(bufnr, { force = true })
    end
  end

  -- v2 detail: Synonyms is a label, while typed arguments and returns keep
  -- their own highlight groups instead of being marked twice.
  reference.setup({})
  before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.detail('s'), true, 'detail float opens for a v2 entry')
  winid = new_float(before)
  test.ok(winid ~= nil, 'v2 detail float exists')
  if winid then
    local bufnr = vim.api.nvim_win_get_buf(winid)
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local row, line = labelled_line(lines, 'Synonyms:')
    test.ok(row ~= nil, 'v2 detail float shows synonyms')
    if row then
      assert_label(bufnr, row, 'Synonyms', line)
    end
    local arg_row = labelled_line(lines, '  sound : ')
    test.ok(arg_row ~= nil, 'typed argument is visible')
    if arg_row then
      local generic = 0
      for _, mark in ipairs(marks_on(bufnr, arg_row)) do
        if mark[4].hl_group == 'StrdlConsoleKey' then
          generic = generic + 1
        end
      end
      test.eq(generic, 0, 'typed arguments keep their own key highlight')
    end
    vim.api.nvim_win_close(winid, true)
    if vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_delete(bufnr, { force = true })
    end
  end

  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('reference floats put tags on the title line and space synonyms', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  sidebar.open()

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.detail('wt'), true, 'detail float opens')
  local winid = new_float(before)
  test.ok(winid ~= nil, 'detail float exists')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local tags = 'wavetable, superdough, core'
  test.ok(lines[1]:match('^# wt%s+' .. vim.pesc(tags) .. '$') ~= nil,
    'tags share the title line, right-aligned')
  local tag_start = lines[1]:find(tags, 1, true)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  local marked = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == 0 and mark[4].hl_group == 'StrdlFloatTag' then
      marked = true
      test.eq(mark[3], tag_start - 1, 'tag mark starts at the tags')
      test.eq(mark[4].end_col, #lines[1], 'tag mark ends with the title line')
    end
  end
  test.eq(marked, true, 'tags are coloured')
  for index, line in ipairs(lines) do
    if line:find('^Synonyms: ', 1) then
      test.eq(lines[index + 1], '', 'a blank line follows synonyms')
      break
    end
  end
  vim.api.nvim_win_close(winid, true)
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end

  before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('wt'), true, 'reference popup opens')
  local popup = new_float(before)
  test.ok(popup ~= nil, 'reference popup exists')
  local popup_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(popup), 0, -1, false)
  test.ok(popup_lines[1]:match('^# wt%s+' .. vim.pesc(tags) .. '$') ~= nil,
    'popup also right-aligns tags on the title line')
  sidebar.close_word()

  if vim.api.nvim_win_is_valid(code) then
    vim.api.nvim_set_current_win(code)
  end
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('top row arrows switch tabs immediately', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  test.ok(type(keymaps['<Right>']) == 'function' and type(keymaps['<Left>']) == 'function',
    'left and right arrows are mapped')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { 1, 0 })
  test.eq(sidebar.status().tab_index, 3, 'selection starts on the active section')

  keymaps['<Right>']()
  test.eq(sidebar.status().section, 'settings', 'right switches to the next section')
  test.eq(sidebar.status().tab_index, 4, 'tab index matches the active section')
  test.ok(vim.api.nvim_win_get_cursor(winid)[2] > 0, 'cursor stays on the selected tab')
  keymaps['<Right>']()
  test.eq(sidebar.status().section, 'export', 'a second right switches again')
  test.eq(sidebar.status().tab_index, 5, 'tab index advances')
  keymaps['<Left>']()
  test.eq(sidebar.status().section, 'settings', 'left switches back one section')
  test.eq(sidebar.status().tab_index, 4, 'tab index steps back')
  keymaps['<CR>']()
  test.eq(sidebar.status().section, 'settings', '<CR> keeps the active tab')

  keymaps['<Right>']()
  keymaps['<Right>']()
  keymaps['<Right>']()
  test.eq(sidebar.status().tab_index, 2, 'selection wraps around the tabs')
  test.eq(sidebar.status().section, 'sounds', 'wrapping switches to the wrapped section')
  sidebar.close()
end)

test.run('sidebar arrows keep normal motion outside the tab row', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'patterns' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  -- The two tab rows plus separator occupy rows 1-3, so pick the first
  -- non-layout row below them instead of a fixed row number.
  local content_row
  for index, line in ipairs(sidebar.build()) do
    if index > 3 and line ~= '' then
      content_row = index
      break
    end
  end
  test.ok(content_row ~= nil, 'a content row sits below the two tab rows')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { content_row, 2 })
  local before = vim.api.nvim_win_get_cursor(winid)[2]
  keymaps['<Right>']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], before + 1, 'right moves one character on content')
  keymaps['<Left>']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], before, 'left moves back on content')
  test.eq(sidebar.status().tab_index, 1, 'tab selection is unchanged')
  sidebar.close()
end)

test.run('vertical motion skips layout rows to reach useful items', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  for _, key in ipairs({ '<Down>', 'j', '<Up>', 'k' }) do
    test.eq(type(keymaps[key]), 'function', key .. ' is mapped')
  end
  local category = reference.categories()[1].name
  local folder
  for row, line in ipairs(sidebar.build()) do
    if not folder and line:find(category .. ' (', 1, true) then
      folder = row
    end
  end
  test.ok(folder ~= nil and folder > 2, 'first category sits below the header')
  vim.api.nvim_set_current_win(winid)

  for _, key in ipairs({ '<Down>', 'j' }) do
    vim.api.nvim_win_set_cursor(winid, { 1, 0 })
    keymaps[key]()
    test.eq(vim.api.nvim_win_get_cursor(winid)[1], 2,
      key .. ' stops first on the second tab row')
    keymaps[key]()
    local cursor = vim.api.nvim_win_get_cursor(winid)
    test.eq(cursor[1], folder, key .. ' then skips layout rows to the folder')
    test.ok(cursor[2] > 0, key .. ' lands on the folder name')
  end
  for _, key in ipairs({ '<Up>', 'k' }) do
    vim.api.nvim_win_set_cursor(winid, { folder, 0 })
    keymaps[key]()
    test.eq(vim.api.nvim_win_get_cursor(winid)[1], 2,
      key .. ' returns first to the second tab row')
    keymaps[key]()
    local cursor = vim.api.nvim_win_get_cursor(winid)
    test.eq(cursor[1], 1, key .. ' reaches the first tab row')
    test.eq(cursor[2], 0, key .. ' lands at the start of the first tab row')
  end

  local lines = sidebar.build()
  local next_row = folder + 1
  repeat
    next_row = next_row + 1
  until next_row > #lines
    or (lines[next_row] ~= '' and not lines[next_row]:match('^## '))
  vim.api.nvim_win_set_cursor(winid, { folder + 1, 0 })
  keymaps['j']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], next_row,
    'j skips blank lines and ## titles to the next useful row')
  keymaps['k']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], folder + 1,
    'k skips back to the previous useful row')
  sidebar.close()
end)

test.run('digits are free so counts work with j and k', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local maps = sidebar_keymap(vim.api.nvim_win_get_buf(winid))
  for _, key in ipairs({ '1', '2', '3', '4', '5' }) do
    test.eq(type(maps[key]), 'nil', key .. ' no longer switches tabs')
  end

  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { 1, 0 })
  local stops = {}
  for _ = 1, 6 do
    maps['j']()
    stops[#stops + 1] = vim.api.nvim_win_get_cursor(winid)[1]
  end
  vim.api.nvim_win_set_cursor(winid, { 1, 0 })
  -- A typed count reaches the mapping and multiplies the useful-row jump.
  vim.cmd('normal 5j')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], stops[5], '5j jumps five useful rows')
  vim.cmd('normal 3k')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], stops[2], '3k jumps back three useful rows')
  test.eq(sidebar.status().section, 'reference', 'count motions never switch tabs')
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('vertical motion skips layout rows in every sidebar section', function()
  for _, section_name in ipairs({ 'patterns', 'sounds', 'reference', 'settings' }) do
    reference.setup({ path = fixture })
    config.setup({ config_version = 1 })
    sidebar.shutdown()
    sidebar.setup({ enable = true, default_section = section_name })
    local winid = sidebar.open()
    test.ok(winid ~= nil, section_name .. ': sidebar opened')
    local bufnr = vim.api.nvim_win_get_buf(winid)
    local keymaps = sidebar_keymap(bufnr)
    local lines = sidebar.build()
    --- Report whether a rendered row is blank or a `##` heading.
    --
    -- Captures the built sidebar lines so vertical-motion cases can assert
    -- that cursor movement never stops on a layout-only row.
    ---@param row number 1-based row to classify.
    ---@return boolean True when the row is blank or a section heading.
    ---@private
    local function layout_row(row)
      local text = lines[row] or ''
      return text == '' or text:match('^## ') ~= nil
    end
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { 1, 0 })
    keymaps['j']()
    test.eq(layout_row(vim.api.nvim_win_get_cursor(winid)[1]), false,
      section_name .. ': j from the header skips layout rows')
    local row = vim.api.nvim_win_get_cursor(winid)[1]
    for _ = 1, 10 do
      keymaps['j']()
      local next = vim.api.nvim_win_get_cursor(winid)[1]
      test.eq(layout_row(next), false, section_name .. ': j never stops on a layout row')
      if next == row then break end
      row = next
    end
    for _ = 1, 3 do
      keymaps['k']()
      local previous = vim.api.nvim_win_get_cursor(winid)[1]
      test.eq(layout_row(previous), false, section_name .. ': k never stops on a layout row')
      if previous == 1 then break end
    end
    sidebar.close()
  end
end)

test.run('sidebar hover shows method details like K', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local original = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for hover')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens for the reference row')
  local hover_win
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      hover_win = candidate
    end
  end
  test.ok(hover_win ~= nil, 'hover window exists')
  local config = vim.api.nvim_win_get_config(hover_win)
  test.eq(config.relative, 'editor', 'hover is editor-relative beside the split')
  local sidebar_col = vim.fn.win_screenpos(winid)[2]
  test.ok(config.col < sidebar_col, 'hover sits left of the sidebar')
  test.eq(config.col, math.max(0, sidebar_col - config.width - 3),
    'hover keeps a two-column gap from the sidebar so wrapped lines stay clear')
  local hover_buf = vim.api.nvim_win_get_buf(hover_win)
  local first = vim.api.nvim_buf_get_lines(hover_buf, 0, 1, false)[1] or ''
  test.eq(first:find('strdl reference', 1, true), nil, 'hover title omits strdl reference prefix')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_hover']
  test.ok(ns ~= nil, 'hover namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(hover_buf, ns, 0, -1, { details = true })
  test.ok(#marks > 0, 'title extmark exists')
  test.eq(marks[1][4].hl_group, 'StrdlHoverTitle', 'title highlight is applied')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlHoverTitle' }).bold, true, 'title highlight is bold')
  vim.api.nvim_set_current_win(original)
  sidebar.close()
  test.eq(vim.api.nvim_win_is_valid(hover_win), false, 'hover closes with the sidebar')
end)

test.run('sidebar hover on s shows the full web REPL documentation', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:match('^%s+%S+ s$') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 's reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens on the s row')
  local hover_win
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then hover_win = candidate end
  end
  test.ok(hover_win ~= nil, 'hover window exists')
  local hover_buf = vim.api.nvim_win_get_buf(hover_win)
  local hover_lines = vim.api.nvim_buf_get_lines(hover_buf, 0, -1, false)
  test.eq(vim.api.nvim_win_get_config(hover_win).height, #hover_lines,
    'hover height fits the full doc without truncation')
  test.ok(#hover_lines >= 13, 'full documentation is rendered')
  local content = table.concat(hover_lines, '\n')
  test.ok(content:find('# s', 1, true) ~= nil, 'title is the entry name')
  test.ok(content:find('superdough, samples', 1, true) ~= nil, 'tags are visible')
  test.ok(content:find('Synonyms: sound', 1, true) ~= nil, 'synonyms are visible')
  test.ok(content:find('## Arguments', 1, true) ~= nil, 'arguments section is visible')
  test.ok(content:find('sound : string | Pattern', 1, true) ~= nil, 'argument types are visible')
  test.ok(content:find('Returns Pattern', 1, true) ~= nil, 'return type is visible')
  test.ok(content:find('## Examples', 1, true) ~= nil, 'examples section is visible')
  test.ok(content:find('s("bd:0 bd:1 bd:0:0.3 bd:1:1.4")', 1, true) ~= nil,
    'both examples are visible')
  sidebar.close()
end)

test.run('sidebar hover follows the cursor immediately', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  local appeared = vim.wait(300, function()
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then
          seen = true
        end
      end
      if not seen then
        return true
      end
    end
    return false
  end, 20)
  test.eq(appeared, true, 'cursor movement opens the hover without waiting for updatetime')
  sidebar.close()
end)

-- Shared setup for the q-dismissal specs: open the sidebar, land on a reference
-- method row and open its hover float. Returns the sidebar buffer, the float
-- window and the window list taken before the float appeared.
--- Open the sidebar with a hover float on a reference method row.
--
-- Shared setup for the q-dismissal cases. Returns the pre-float window and
-- cursor state so each case can exercise dismissal and reopening.
---@return number Original window before opening the sidebar.
---@return number Sidebar window id.
---@return bufnr Sidebar buffer number.
---@return number 1-based row of the hovered method.
---@return table[] Window ids captured before the float appeared.
---@return number Hover float window id.
---@private
local function open_hovered_sidebar()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local original = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens for the reference row')
  local hover_win = new_float(before)
  test.ok(hover_win ~= nil, 'hover window exists')
  return original, winid, bufnr, row, before, hover_win
end

--- Invoke a named normal-mode mapping on the sidebar buffer.
---@param bufnr bufnr Sidebar buffer.
---@param lhs string Mapping key, e.g. `'q'` or `'<Down>'`.
---@private
---@return nil Nothing; the function acts through side effects.
local function sidebar_key(bufnr, lhs)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == lhs and type(mapping.callback) == 'function' then
      mapping.callback()
      return
    end
  end
end

test.run('q dismisses an open sidebar float before closing the sidebar', function()
  local original, _, bufnr = open_hovered_sidebar()

  -- First q with a float open dismisses the float and keeps the sidebar.
  sidebar_key(bufnr, 'q')
  test.eq(sidebar.is_open(), true, 'sidebar stays open after the first q')
  test.eq(sidebar.status().float_dismissed, true, 'dismissal is recorded')

  -- With no float left, a second q closes the sidebar.
  sidebar_key(bufnr, 'q')
  test.eq(sidebar.is_open(), false, 'second q closes the sidebar')
  vim.api.nvim_set_current_win(original)
end)

test.run('a dismissed sidebar float reopens only on K', function()
  local original, winid, bufnr, row, before, hover_win = open_hovered_sidebar()

  sidebar_key(bufnr, 'q')
  test.eq(vim.api.nvim_win_is_valid(hover_win), false, 'q closes the open hover')
  test.eq(sidebar.status().float_dismissed, true, 'dismissal is recorded')

  -- Cursor movement and vertical arrows must not bring the float back.
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  local reopened = vim.wait(250, function()
    return new_float(before) ~= nil
  end, 20)
  test.eq(reopened, false, 'cursor movement alone keeps the float dismissed')
  test.eq(sidebar.status().float_dismissed, true, 'dismissal survives cursor movement')

  sidebar_key(bufnr, '<Down>')
  test.eq(sidebar.status().float_dismissed, true, 'down arrow keeps the dismissal')
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  local arrow_reopened = vim.wait(250, function()
    return new_float(before) ~= nil
  end, 20)
  test.eq(arrow_reopened, false, 'a vertical arrow keeps the float dismissed')

  -- K is the explicit signal to show the dismissed float again.
  sidebar_key(bufnr, 'K')
  test.eq(sidebar.status().float_dismissed, false, 'K clears the dismissal')
  test.ok(new_float(before) ~= nil, 'K brings the float back')

  -- Esc closes the sidebar even while a float is open.
  sidebar_key(bufnr, '<Esc>')
  test.eq(sidebar.is_open(), false, 'Esc closes the sidebar')
  vim.api.nvim_set_current_win(original)
end)

test.run('sidebar is resizable like a normal split', function()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for resize')
  test.eq(vim.api.nvim_win_get_width(winid), 40, 'initial width applied')
  test.eq(sidebar.resize(60), true, 'resize is accepted')
  test.eq(vim.api.nvim_win_get_width(winid), 60, 'window width changed')
  test.eq(sidebar.status().width, 60, 'status tracks the resized width')
  sidebar.close()
end)

test.run('sidebar resize shortcuts snap, step and bound the width', function()
  sidebar.setup({ enable = true, width = 54, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for shortcut test')
  local bufnr = vim.api.nvim_win_get_buf(winid)

  sidebar_key(bufnr, '+')
  test.eq(sidebar.status().width, 56, 'plus widens by 2 columns')
  sidebar_key(bufnr, '-')
  test.eq(sidebar.status().width, 54, 'minus narrows by 2 columns')

  sidebar_key(bufnr, ']')
  test.eq(sidebar.status().width, 66, 'close bracket widens by 12 columns')
  sidebar_key(bufnr, '[')
  test.eq(sidebar.status().width, 54, 'open bracket narrows by 12 columns')

  sidebar_key(bufnr, 'm')
  test.eq(sidebar.status().width, 36, 'm snaps to the minimum')
  test.eq(vim.api.nvim_win_get_width(winid), 36, 'minimum applies to the window')
  sidebar_key(bufnr, '[')
  test.eq(sidebar.status().width, 36, 'coarse narrowing clamps at the minimum')
  sidebar_key(bufnr, 'M')
  test.eq(sidebar.status().width, 100, 'M snaps to the maximum')
  sidebar_key(bufnr, ']')
  test.eq(sidebar.status().width, 100, 'coarse widening clamps at the maximum')

  local leader = vim.api.nvim_replace_termcodes('<leader>', true, true, true)
  local snaps = {
    { count = 1, width = 36 },
    { count = 2, width = 50 },
    { count = 3, width = 74 },
    { count = 4, width = 98 },
  }
  for _, case in ipairs(snaps) do
    sidebar_key(bufnr, leader .. case.count)
    test.eq(sidebar.status().width, case.width,
      '<leader>' .. case.count .. ' snaps to ' .. case.width .. ' columns')
    test.eq(sidebar.status().method_column_count, case.count,
      '<leader>' .. case.count .. ' shows ' .. case.count .. ' reference column(s)')
  end

  for _, digit in ipairs({ '1', '2', '3', '4' }) do
    local bound = false
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
      if mapping.lhs == digit then
        bound = true
      end
    end
    test.eq(bound, false, 'bare ' .. digit .. ' is left free for count motions')
  end
  sidebar.close()
end)

test.run('settings notes wrap to the sidebar width and reflow on resize', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 36, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')

  --- Collect the wrapped rows of the merged session-only settings note.
  --
  -- Reads the live sidebar buffer, so reflowing after a resize yields a
  -- different set of rows for the same note.
  ---@return string[] Consecutive note rows in display order.
  ---@private
  local function note_parts()
    local lines = sidebar.build()
    local start
    for i, line in ipairs(lines) do
      if line:find('session-only', 1, true) then
        start = i
        break
      end
    end
    test.ok(start ~= nil, 'session-only note is rendered')
    local parts = {}
    if start then
      local i = start
      while i <= #lines do
        local line = lines[i]
        if line:match('^  %S') and not line:match('^   ') then
          parts[#parts + 1] = line
          i = i + 1
        else
          break
        end
      end
    end
    return parts
  end

  local narrow = note_parts()
  test.ok(#narrow > 2, 'notes wrap into multiple rows when narrow')
  for _, line in ipairs(narrow) do
    test.ok(vim.fn.strdisplaywidth(line) <= 36, 'note row fits the narrow sidebar: ' .. line)
    test.eq(line:sub(1, 2), '  ', 'wrapped rows keep the indentation')
  end
  test.eq(contains(narrow, 'session-only; width, relative numbers and visuals apply immediately'), false,
    'the narrow note is split across rows')

  sidebar.resize(70)
  test.eq(sidebar.status().width, 70, 'resize updates the tracked width')
  local wide = note_parts()
  test.eq(#wide, 3, 'the merged note wraps into three rows when wide')
  test.eq(contains(wide, '  session-only; width, relative numbers and visuals apply'), true,
    'first wide row ends after apply')
  test.eq(contains(wide, '  immediately; persistent changes belong in setup() or'), true,
    'no hard break between immediately and persistent')
  test.eq(contains(wide, '  .strdl/config.json'), true, 'last wide row holds the config path')

  local bufnr = vim.api.nvim_win_get_buf(winid)
  local buffer_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(contains(buffer_lines, '  session-only; width, relative numbers and visuals apply'), true,
    'buffer rows are rebuilt on resize')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('settings note and Reset Settings fit the content text area', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 54, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local usable = sidebar.content_width()
  test.eq(usable < sidebar.status().width, true, 'the number gutter consumes content columns')
  local note_rows, reset_rows = 0, 0
  for _, line in ipairs(sidebar.build()) do
    local width = vim.fn.strdisplaywidth(line)
    if line:find('session-only', 1, true) or line:find('apply immediately', 1, true)
      or line:find('persistent changes', 1, true) or line:find('.strdl/config.json', 1, true) then
      note_rows = note_rows + 1
      test.ok(width <= usable, 'settings note row fits the text area: ' .. line)
    end
    if line:find('Reset Settings', 1, true) then
      reset_rows = reset_rows + 1
      test.eq(width, usable, 'reset is right-aligned to the text area')
    end
  end
  test.ok(note_rows > 0, 'the settings note is rendered')
  test.eq(reset_rows, 1, 'the Reset Settings row is rendered once')
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('dragging the sidebar left edge resizes it', function()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local original_mouse = vim.fn.getmousepos
  local original_screenpos = vim.fn.win_screenpos
  rawset(vim.fn, 'win_screenpos', function() return { 1, 100 } end)
  -- Right edge is 139; dragging the left edge to screen column 90 gives 50.
  rawset(vim.fn, 'getmousepos', function()
    return { winid = winid, wincol = 1, screencol = 90, line = 1, column = 1 }
  end)
  local drag
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<LeftDrag>' and type(mapping.callback) == 'function' then
      drag = mapping.callback
    end
  end
  test.ok(type(drag) == 'function', 'left drag is mapped')
  drag = assert(drag, 'drag is available')
  drag()
  test.eq(vim.api.nvim_win_get_width(winid), 50, 'drag from the left edge widens the sidebar')
  test.eq(sidebar.status().width, 50, 'status follows the dragged width')

  rawset(vim.fn, 'getmousepos', function()
    return { winid = winid, wincol = 10, screencol = 90, line = 1, column = 1 }
  end)
  drag = assert(drag, 'drag is available')
  drag()
  test.eq(vim.api.nvim_win_get_width(winid), 50, 'a drag inside the body does not resize')
  vim.fn.getmousepos = original_mouse
  vim.fn.win_screenpos = original_screenpos
  sidebar.close()
end)

test.run('an external window resize below the minimum is clamped', function()
  sidebar.setup({ enable = true, width = 54 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for clamp test')
  -- A native separator drag resizes the window without going through the
  -- buffer-local <LeftDrag> mapping. Simulate one WinResized notification.
  local original_width = vim.api.nvim_win_get_width
  local simulated = true
  rawset(vim.api, 'nvim_win_get_width', function(win)
    if win == winid and simulated then
      simulated = false
      return 20
    end
    return original_width(win)
  end)
  vim.api.nvim_exec_autocmds('WinResized', {})
  vim.api.nvim_win_get_width = original_width
  test.eq(vim.api.nvim_win_get_width(winid), 36, 'the window itself is clamped to the minimum')
  test.eq(sidebar.status().width, 36, 'status tracks the clamped width')
  sidebar.close()
end)

test.run('sidebar mouse mapping tolerates an empty mouse position', function()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for click test')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local original = vim.fn.getmousepos
  rawset(vim.fn, 'getmousepos', function()
    return {}
  end)
  local ok = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      ok = pcall(mapping.callback)
    end
  end
  vim.fn.getmousepos = original
  test.eq(ok, true, 'empty mouse position does not raise an error')
  sidebar.close()
end)

test.run('StrdlReference word shows a compact bottom-right popup', function()
  reference.setup({ path = fixture })
  sidebar.shutdown()
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('note'), true, 'word popup opens')
  test.eq(sidebar.is_open(), false, 'full sidebar is not opened')
  local popup
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      popup = candidate
    end
  end
  test.ok(popup ~= nil, 'popup window exists')
  local config = vim.api.nvim_win_get_config(popup)
  test.eq(config.relative, 'editor', 'popup is editor-relative')
  test.ok(config.row >= vim.o.lines - 16, 'popup is near the bottom')
  test.ok(config.col >= vim.o.columns - 55, 'popup is near the right edge')
  local bufnr = vim.api.nvim_win_get_buf(popup)
  local first = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ''
  test.eq(first:find('strdl reference', 1, true), nil, 'popup title omits the prefix')
  local popup_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(first:sub(1, 2), '# ', 'popup title is a markdown heading')
  test.eq(popup_lines[2], '', 'a blank line separates the title from the detail')
  test.eq(contains(popup_lines, '## Params'), true, 'params have a section heading')
  test.eq(contains(popup_lines, '## Aliases'), true, 'aliases have a section heading')
  test.eq(contains(popup_lines, '## Examples'), true, 'examples have a section heading')
  sidebar.close_word()
  test.eq(vim.api.nvim_win_is_valid(popup), false, 'popup closes')
end)

test.run('patterns tree expands and collapses without losing state', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = '/tmp/strdl-tree'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function()
    return { base .. '/a/one.strudel', base .. '/a/b/two.strdl', base .. '/top.strudel' }
  end)

  sidebar.setup({ enable = true, width = 40 })
  sidebar.set_section('patterns')
  local lines = sidebar.build()
  test.eq(contains(lines, 'top.strudel'), true, 'root-level file is visible')
  test.eq(contains(lines, 'one.strudel'), false, 'collapsed directory hides children')

  test.eq(sidebar.toggle_node('a'), true, 'directory expands')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), true, 'expanded directory shows children')
  test.eq(contains(lines, 'two.strdl'), false, 'nested collapsed directory stays hidden')

  sidebar.set_section('reference')
  sidebar.set_section('patterns')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), true, 'expansion survives a section switch')

  test.eq(sidebar.toggle_node('a'), false, 'directory collapses')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), false, 'collapse hides children again')
  test.ok(#lines <= 80, 'tree output stays bounded')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('patterns folders are prefixed by the folder icon', function()
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = '/tmp/strdl-folder-icons'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/a/nested.strudel' } end)

  sidebar.setup({ enable = true, default_section = 'patterns' })
  local lines = sidebar.build()
  test.eq(contains(lines, '▸ 󰉋 a/'), true, 'collapsed folder has a closed fold and folder icon')
  sidebar.expand_node('a')
  lines = sidebar.build()
  test.eq(contains(lines, '▾ 󰉋 a/'), true, 'expanded folder has an open fold and folder icon')
  test.eq(contains(lines, 'nested.strudel'), true, 'folder icon does not hide children')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('p/P previews the file under the cursor while arrows keep moving the sidebar', function()
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = '/tmp/strdl-preview'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/a.strudel', base .. '/b.strdl' } end)

  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'patterns' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  test.ok(type(keymaps['p']) == 'function' and type(keymaps['P']) == 'function',
    'p and P are mapped')
  local lines = sidebar.build()
  local row_a, row_b
  for index, line in ipairs(lines) do
    if line:find('a.strudel', 1, true) then row_a = index end
    if line:find('b.strdl', 1, true) then row_b = index end
  end
  test.ok(row_a ~= nil and row_b ~= nil, 'two pattern rows are visible')

  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row_a, 2 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  keymaps['p']()
  test.eq(sidebar.status().preview_open, true, 'p opens the file preview')
  test.eq(vim.api.nvim_get_current_win(), winid, 'preview does not take focus')
  local preview = new_float(before)
  test.ok(preview ~= nil, 'preview float exists')
  test.eq(vim.api.nvim_win_get_config(preview).focusable, false, 'preview cannot take focus')
  local preview_buf = vim.api.nvim_win_get_buf(preview)
  test.eq(contains(vim.api.nvim_buf_get_lines(preview_buf, 0, 1, false), 'a.strudel'), true,
    'preview shows the file under the cursor')
  local preview_keys = {}
  for _, mark in ipairs(guide_marks(preview_buf)) do
    if mark.group == 'StrdlConsoleKey' then
      preview_keys[#preview_keys + 1] = mark.text
    end
  end
  test.eq(vim.tbl_contains(preview_keys, 'p/P'), true, 'preview colours p/P')
  test.eq(vim.tbl_contains(preview_keys, 'Enter'), true, 'preview colours Enter')

  vim.api.nvim_win_set_cursor(winid, { row_b, 2 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  local next_preview = new_float(before)
  test.ok(next_preview ~= nil, 'preview stays open on the next file')
  test.eq(contains(vim.api.nvim_buf_get_lines(
    vim.api.nvim_win_get_buf(next_preview), 0, 1, false), 'b.strdl'), true,
  'preview follows the cursor to the next file')
  test.eq(vim.api.nvim_get_current_win(), winid, 'focus stays in the sidebar')

  local column = vim.api.nvim_win_get_cursor(winid)[2]
  keymaps['<Right>']()
  test.ok(vim.api.nvim_win_get_cursor(winid)[2] > column,
    'arrow keys still move inside the sidebar')
  test.eq(sidebar.status().preview_open, true, 'preview survives sidebar motion')

  keymaps['P']()
  test.eq(sidebar.status().preview_open, false, 'P toggles the preview closed')
  test.eq(vim.api.nvim_win_is_valid(next_preview), false, 'preview window is closed')
  sidebar.close()

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('reference catalogue shows every method in foldable, icon-prefixed categories', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  -- Single column keeps every full name visible for this completeness check;
  -- the two-column layout is covered separately with short fixture names.
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  expand_reference_categories()

  local expected = reference.entries()
  local expected_names = {}
  for _, entry in ipairs(expected) do
    expected_names[entry.name] = true
  end
  local lines = sidebar.build()
  local seen, rows = {}, 0
  for _, line in ipairs(lines) do
    local name = line:match('^    %S+ (%S+)$')
    if name then
      rows = rows + 1
      seen[name] = true
    end
  end
  test.eq(rows, #expected, 'every catalogue entry has a row')
  local missing = 0
  for name in pairs(expected_names) do
    if not seen[name] then
      missing = missing + 1
    end
  end
  test.eq(missing, 0, 'no Controls/Pattern/Samples/Signal method is omitted')

  local categories = reference.categories()
  for _, category in ipairs(categories) do
    test.eq(contains(lines, '󰉋 ' .. category.name .. ' (' .. category.count .. ')'), true,
      'category has a folder icon and count: ' .. category.name)
  end

  local first = categories[1].name
  test.eq(sidebar.collapse_node('reference/' .. first), true, 'a category collapses')
  lines = sidebar.build()
  local folded = 0
  local in_reference = false
  for _, line in ipairs(lines) do
    if line == '## Reference' then
      in_reference = true
    elseif in_reference and line:match('^    %S+ %S+') then
      folded = folded + 1
    end
  end
  test.ok(folded < rows, 'collapsing hides only that category rows')
  test.eq(contains(lines, '▸ 󰉋 ' .. first), true, 'collapsed category uses the closed fold glyph')
  test.eq(sidebar.expand_node('reference/' .. first), true, 'a category expands')
  test.eq(#sidebar.build(), #lines + (rows - folded), 'expanding restores every hidden row')

  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('reference methods use two columns at default width and one column when narrow', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()

  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  expand_reference_categories()
  test.eq(sidebar.status().method_columns, true, 'default width allows two columns')
  local lines = sidebar.build()
  local paired
  for _, line in ipairs(lines) do
    if is_row(line, 'note') and is_row(line, 'gain') then
      paired = line
      break
    end
  end
  test.ok(paired ~= nil, 'note and gain share a two-column row')
  test.ok(vim.fn.strdisplaywidth(paired) <= 52, 'the paired row fits the sidebar width')
  local right_col = paired:find('gain', 1, true)
  test.ok(type(right_col) == 'number' and right_col > 4, 'gain renders in the right column')
  local header = 0
  for index, line in ipairs(lines) do
    if line == '## Reference' then
      header = index
      break
    end
  end
  test.ok(header >= 2 and lines[header - 1]:match('^[─-]+$') ~= nil,
    'Reference follows the pinned separator without an extra blank row')

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  expand_reference_categories()
  test.eq(sidebar.status().method_columns, false, 'narrow width falls back to one column')
  lines = sidebar.build()
  for _, line in ipairs(lines) do
    test.eq(is_row(line, 'note') and is_row(line, 'gain'), false,
      'narrow layout gives each method its own row')
  end
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('reference methods use up to four columns as the sidebar widens', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  for _, case in ipairs({
    { width = 40, columns = 1 },
    { width = 52, columns = 2 },
    { width = 74, columns = 3 },
    { width = 98, columns = 4 },
  }) do
    sidebar.shutdown()
    sidebar.setup({ enable = true, width = case.width, default_section = 'reference' })
    expand_reference_categories()
    test.eq(sidebar.status().method_column_count, case.columns,
      'width ' .. case.width .. ' fits ' .. case.columns .. ' column(s)')
    test.eq(sidebar.status().method_columns, case.columns > 1,
      'the multi-column flag follows the count')
    local lines = sidebar.build()
    local most = 0
    for _, line in ipairs(lines) do
      most = math.max(most, method_icon_count(line))
    end
    test.eq(most, case.columns, 'a row renders ' .. case.columns .. ' method(s)')
    if case.columns > 1 then
      for _, line in ipairs(lines) do
        if method_icon_count(line) == case.columns then
          test.ok(vim.fn.strdisplaywidth(line) <= case.width,
            'a full row fits width ' .. case.width)
        end
      end
    end
  end
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('arrows move through every reference method column', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  local columns = vim.o.columns
  vim.o.columns = 120
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'reference' })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if method_icon_count(line) == 4 then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'a four-column method row is visible')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local keymaps = sidebar_keymap(bufnr)
  local cols = { 4 }
  for _ = 1, 3 do
    keymaps['<Right>']()
    test.eq(vim.api.nvim_win_get_cursor(winid)[1], row, 'right stays on the same row')
    cols[#cols + 1] = vim.api.nvim_win_get_cursor(winid)[2]
  end
  for index = 2, 4 do
    test.ok(cols[index] > cols[index - 1], 'column ' .. index .. ' is further right')
  end
  keymaps['<Left>']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], cols[3], 'left steps back one column')
  sidebar.close()
  sidebar.shutdown()
  vim.o.columns = columns
  reference.setup({ path = fixture })
end)

test.run('truncated long names keep the right method column aligned', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  expand_reference_categories()
  local lines = sidebar.build()
  local checked = 0
  for _, line in ipairs(lines) do
    if line:find('…', 1, true) then
      local first = line:find('🌀', 1, true)
      local second = line:find('🌀', first + 1, true)
      test.ok(second ~= nil, 'a truncated row still has two columns')
      if second then
        test.eq(vim.fn.strdisplaywidth(line:sub(1, second - 1)), 28,
          'the right column starts at the same display column')
      end
      test.ok(vim.fn.strdisplaywidth(line) <= 52, 'the row fits the sidebar width')
      checked = checked + 1
      if checked >= 3 then break end
    end
  end
  test.ok(checked > 0, 'long catalogue names are shortened in two-column mode')
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('arrows jump between reference method columns', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  local row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if is_row(line, 'note') and is_row(line, 'gain') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'two-column method row is visible')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  keymaps['<Right>']()
  local cursor = vim.api.nvim_win_get_cursor(winid)
  test.eq(cursor[1], row, 'right stays on the same method row')
  test.ok(cursor[2] > 4, 'right jumps into the second column')
  keymaps['<Left>']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], 4, 'left returns to the first column')
  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('<CR> opens the method in the column under the cursor', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  expand_reference_categories()
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if is_row(line, 'note') and is_row(line, 'gain') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'two-column method row is visible')
  local right_col = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1]:find('gain', 1, true)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, right_col - 1 })
  sidebar_keymap(bufnr)['<CR>']()
  test.eq(vim.api.nvim_get_current_win(), code, 'doc opens in the code window')
  local detail = vim.api.nvim_buf_get_lines(vim.api.nvim_get_current_buf(), 0, 1, false)[1] or ''
  test.ok(detail:find('gain', 1, true) ~= nil, 'right column opens the gain detail')
  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('<CR> opens the method in the fourth column under the cursor', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  local columns = vim.o.columns
  vim.o.columns = 120
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'reference' })
  expand_reference_categories()
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row, line
  for index, text in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if method_icon_count(text) == 4 then
      row, line = index, text
      break
    end
  end
  test.ok(row ~= nil, 'four-column method row is visible')
  local glyph, from = '🌀', 1
  for _ = 1, 4 do
    local at = line:find(glyph, from, true)
    from = at + #glyph
  end
  local method = (line:sub(from + 1):match('^%S+') or ''):gsub('…$', '')
  test.ok(#method > 0, 'fourth method name is readable')
  local cell_col = from - #glyph - 1
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, cell_col })
  sidebar_keymap(bufnr)['<CR>']()
  test.eq(vim.api.nvim_get_current_win(), code, 'doc opens in the code window')
  local detail = vim.api.nvim_buf_get_lines(vim.api.nvim_get_current_buf(), 0, 1, false)[1] or ''
  test.ok(detail:find(method, 1, true) ~= nil, 'fourth column opens its own detail')
  sidebar.close()
  sidebar.shutdown()
  vim.o.columns = columns
  reference.setup({ path = fixture })
end)

--- Return the 1-based row of the first line containing a sound name.
---@param bufnr bufnr Sidebar buffer.
---@param name string Sound or sample-map name to find.
---@return number|nil Row index, or nil when the name is absent.
---@private
local function sound_row(bufnr, name)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  -- Prefer a network map row when a category folder shares the same name.
  for index, line in ipairs(lines) do
    if line:find(name, 1, true) and line:find('https://', 1, true) then
      return index
    end
  end
  for index, line in ipairs(lines) do
    if line:find(name, 1, true) then
      return index
    end
  end
  return nil
end

--- Position the cursor on a sound row and press Enter in the sidebar.
---@param winid number Sidebar window.
---@param bufnr bufnr Sidebar buffer.
---@param name string Sound row to activate.
---@private
---@return nil Nothing; the function acts through side effects.
local function press_sound(winid, bufnr, name)
  local row = sound_row(bufnr, name)
  test.ok(row ~= nil, 'found sound row ' .. name)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar_keymap(bufnr)['<CR>']()
end

--- Return the first loaded buffer with the given name.
---@param name string Exact buffer name, e.g. `'strdl://sidebar/input'`.
---@return bufnr|nil The matching buffer, or nil when none is loaded.
---@private
local function buffer_by_name(name)
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(bufnr) == name then
      return bufnr
    end
  end
  return nil
end

--- Invoke a named insert-mode mapping on the input float.
---@param key string Mapping key, e.g. `'<CR>'` or `'<Esc>'`.
---@private
---@return nil Nothing; the function acts through side effects.
local function press_input(key)
  local buf = buffer_by_name('strdl://sidebar/input')
  test.ok(buf ~= nil, 'input float is open')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buf, 'i')) do
    if mapping.lhs == key and type(mapping.callback) == 'function' then
      mapping.callback()
    end
  end
end

--- Set the input float to a value and confirm it with Enter.
---@param value string Text to place in the input buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function submit_input(value)
  local buf = buffer_by_name('strdl://sidebar/input')
  test.ok(buf ~= nil, 'input float is open')
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { value })
  press_input('<CR>')
end

test.run('<CR> on a network sample map opens only a float beside the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  local code_buf = vim.api.nvim_win_get_buf(code)
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  sidebar.set_section('sounds')

  press_sound(winid, bufnr, 'uzu-drumkit')
  test.eq(vim.api.nvim_win_get_buf(winid), bufnr, 'the sidebar window still shows the sidebar')
  test.eq(vim.api.nvim_get_current_win(), winid, 'the float does not take focus')
  test.eq(vim.api.nvim_win_get_buf(code), code_buf, 'the code window is untouched')
  test.eq(buffer_by_name('strdl://sidebar/sound'), nil, 'no sound scratch buffer is created')
  local float_buf = buffer_by_name('strdl://sidebar/sound/map')
  test.ok(float_buf ~= nil, 'the sample map float has a named buffer')
  local lines = vim.api.nvim_buf_get_lines(float_buf, 0, -1, false)
  test.eq(contains(lines, "samples('https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json')"), true,
    'the float shows the map URL in a copyable samples() call')
  local has_close = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
    if mapping.lhs == 'q' then
      has_close = true
    end
  end
  test.eq(has_close, true, 'q closes the float')
  local float_win = vim.fn.win_findbuf(float_buf)[1]
  test.ok(type(float_win) == 'number', 'the float has a window')
  test.eq(vim.api.nvim_win_get_config(float_win).focusable, true,
    'the float accepts mouse clicks so its text can be selected')
  local has_yank = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
    if mapping.lhs == 'y' then
      has_yank = true
      test.ok(type(mapping.callback) == 'function', 'y has a callback')
      mapping.callback()
    end
  end
  test.eq(has_yank, true, 'y copies the samples() call')
  -- Headless CI may have no clipboard provider; the unnamed register is the
  -- documented fallback for y in that case.
  local copied = {
    vim.fn.getreg('+'), vim.fn.getreg('*'), vim.fn.getreg('"'),
  }
  test.eq(vim.tbl_contains(copied,
    "samples('https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json')"), true,
    'the clipboard or unnamed register holds the samples() call')

  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  local row = sound_row(bufnr, 'uzu-drumkit')
  local highlighted = false
  for _, mark in ipairs(marks) do
    if mark[2] == row - 1 and mark[4].hl_group == 'StrdlConsoleKey'
      and mark[4].end_col - mark[3] == #'uzu-drumkit' then
      highlighted = true
    end
  end
  test.eq(highlighted, true, 'the map name is highlighted as a key')
  test.eq(code ~= winid, true, 'sidebar is a separate window')

  -- q in the float closes it; the synth path still uses a code-window snippet.
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
    if mapping.lhs == 'q' then
      mapping.callback()
    end
  end
  test.eq(buffer_by_name('strdl://sidebar/sound/map'), nil, 'q wipes the map float')

  -- Cursor hover and K both show the map float; leaving the row closes it.
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar.hover_cursor()
  test.ok(buffer_by_name('strdl://sidebar/sound/map') ~= nil, 'cursor hover opens the map float')
  local synth_row = sound_row(bufnr, 'sine')
  vim.api.nvim_win_set_cursor(winid, { synth_row, 0 })
  sidebar.hover_cursor()
  test.eq(buffer_by_name('strdl://sidebar/sound/map'), nil, 'moving off a map row closes the float')
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  test.eq(sidebar.hover(), true, 'K on a map row opens the float')
  test.ok(buffer_by_name('strdl://sidebar/sound/map') ~= nil, 'K shows the map float')
  local hover_buf = buffer_by_name('strdl://sidebar/sound/map')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(hover_buf, 'n')) do
    if mapping.lhs == 'q' then
      mapping.callback()
    end
  end

  -- Synth rows get the same focusable, copyable float with offline details.
  vim.api.nvim_win_set_cursor(winid, { synth_row, 0 })
  sidebar.hover_cursor()
  local synth_buf = buffer_by_name('strdl://sidebar/sound/synth')
  test.ok(synth_buf ~= nil, 'cursor hover opens the synth float')
  local synth_float_lines = vim.api.nvim_buf_get_lines(synth_buf, 0, -1, false)
  test.eq(contains(synth_float_lines, 'Offline synth voice'), true, 'synth float labels the voice')
  test.eq(contains(synth_float_lines, 'Waveform: sine oscillator'), true, 'synth float shows the waveform')
  test.eq(contains(synth_float_lines, 'Alias: sin'), true, 'synth float shows the alias')
  -- Narrow floats wrap long chains between calls, so check the wrapped parts.
  test.eq(contains(synth_float_lines, 'note("<c4 e4 g4 e4>").'), true,
    'synth float shows a playable example')
  test.eq(contains(synth_float_lines, 's("sine")'), true, 'synth float shows the voice call')
  test.eq(contains(synth_float_lines, 'Related reference: s,'), true,
    'synth float points to the offline reference')
  local synth_win = vim.fn.win_findbuf(synth_buf)[1]
  test.eq(vim.api.nvim_win_get_config(synth_win).focusable, true, 'synth float is mouse-selectable')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(synth_buf, 'n')) do
    if mapping.lhs == 'y' then
      mapping.callback()
    end
  end
  local synth_copied = {
    vim.fn.getreg('+'), vim.fn.getreg('*'), vim.fn.getreg('"'),
  }
  test.eq(vim.tbl_contains(synth_copied, 'note("<c4 e4 g4 e4>").s("sine")'), true,
    'y copies the synth example')
  test.eq(sidebar.hover(), true, 'K on a synth row opens the synth float')
  test.ok(buffer_by_name('strdl://sidebar/sound/synth') ~= nil, 'K shows the synth float')
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar.hover_cursor()
  test.eq(buffer_by_name('strdl://sidebar/sound/synth'), nil, 'moving to a map row swaps the float')
  test.ok(buffer_by_name('strdl://sidebar/sound/map') ~= nil, 'map float replaces the synth float')

  press_sound(winid, bufnr, 'sine')
  test.eq(vim.api.nvim_get_current_win(), winid,
    'Enter keeps focus in the sidebar for a sound preview')
  test.eq(vim.api.nvim_win_get_buf(code), code_buf, 'the code window is untouched')
  test.eq(buffer_by_name('strdl://sidebar/sound'), nil,
    'no scratch Strudel buffer replaces the code buffer')
  local synth_float = buffer_by_name('strdl://sidebar/sound/synth')
  test.ok(synth_float ~= nil, 'Enter opens the small synth preview float')
  local preview_text = table.concat(vim.api.nvim_buf_get_lines(synth_float,
    0, -1, false), '\n')
  test.ok(preview_text:find('## Example', 1, true)
    and preview_text:find('s("sine")', 1, true),
    'the preview float shows the playable example')
  test.eq(vim.api.nvim_win_get_buf(winid), bufnr, 'the sidebar survives a sound selection')

  local synth_row = sound_row(bufnr, 'sine')
  vim.api.nvim_win_set_cursor(winid, { synth_row, 0 })
  vim.api.nvim_set_current_win(code)
  vim.bo[code_buf].modifiable = true
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, {})
  vim.api.nvim_win_set_cursor(code, { 1, 0 })
  vim.api.nvim_set_current_win(winid)
  sidebar_keymap(bufnr)['i']()
  test.eq(vim.api.nvim_get_current_win(), code,
    'i inserts at the code cursor like Reference examples')
  test.eq(contains(vim.api.nvim_buf_get_lines(code_buf, 0, -1, false),
    'note("<c4 e4 g4 e4>").s("sine")'), true,
    'i inserts the sound snippet into the code buffer')

  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('y falls back to the unnamed register without a clipboard provider', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  sidebar.set_section('sounds')
  local row = sound_row(bufnr, 'uzu-drumkit')
  test.ok(row ~= nil, 'map row is visible')
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  test.eq(sidebar.hover(), true, 'map float opens')
  local float_buf = buffer_by_name('strdl://sidebar/sound/map')
  test.ok(float_buf ~= nil, 'map float exists')

  local original_setreg = vim.fn.setreg
  local original_getreg = vim.fn.getreg
  local copied = {}
  rawset(vim.fn, 'getreg', function(register)
    if register == '+' or register == '*' then
      return ''
    end
    return original_getreg(register)
  end)
  rawset(vim.fn, 'setreg', function(register, value)
    if register == '+' or register == '*' then
      -- A provider-less headless build can silently discard the write.
      return 0
    end
    copied[register] = value
    return 0
  end)
  local ok, err = pcall(function()
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
      if mapping.lhs == 'y' and type(mapping.callback) == 'function' then
        mapping.callback()
        return
      end
    end
    error('y mapping is missing', 0)
  end)
  vim.fn.setreg = original_setreg
  vim.fn.getreg = original_getreg
  test.ok(ok, err)
  test.eq(copied['"'],
    "samples('https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json')",
    'y keeps the call in the unnamed register when no clipboard is available')
  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('sound and settings floats colour their key/value labels', function()
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  test.ok(ns ~= nil, 'field namespace exists')

  --- Return field extmarks on a 1-based row of a float.
  ---@param bufnr bufnr Float buffer whose marks are read.
  ---@param row number 1-based row to read.
  ---@return table[] Extmarks covering that row.
  ---@private
  local function marks_on(bufnr, row)
    return vim.api.nvim_buf_get_extmarks(bufnr, ns, { row - 1, 0 }, { row, 0 },
      { details = true })
  end

  --- Assert a label found by substring is highlighted in a sound/settings float.
  --
  -- Locates the row by `needle`, then checks that a `StrdlConsoleKey` mark
  -- covers exactly `key` and does not colour the following value.
  ---@param bufnr bufnr Float buffer whose marks are read.
  ---@param needle string Substring identifying the label row.
  ---@param key string Expected label text.
  ---@private
  local function assert_label(bufnr, needle, key)
    local row
    for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
      if line:find(needle, 1, true) then
        row = index
        break
      end
    end
    test.ok(row ~= nil, needle .. ' is visible in the float')
    if not row then
      return
    end
    local line = vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1] or ''
    local found
    for _, mark in ipairs(marks_on(bufnr, row)) do
      if mark[4].hl_group == 'StrdlConsoleKey' then
        found = mark
        break
      end
    end
    test.ok(found ~= nil, key .. ' label is highlighted')
    if found then
      test.eq(line:sub(found[3] + 1, found[4].end_col), key,
        key .. ' mark covers only the label')
      if line:find(':%s+.+') then
        test.ok(found[4].end_col < #line, key .. ' value stays plain')
      end
    end
  end

  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  local synth_row = sound_row(bufnr, 'sine')
  test.ok(synth_row ~= nil, 'synth row exists')
  vim.api.nvim_win_set_cursor(winid, { synth_row, 0 })
  test.eq(sidebar.hover(), true, 'synth float opens')
  local synth_buf = buffer_by_name('strdl://sidebar/sound/synth')
  test.ok(synth_buf ~= nil, 'synth float exists')
  if synth_buf then
    assert_label(synth_buf, 'Waveform:', 'Waveform')
    assert_label(synth_buf, 'Alias:', 'Alias')
  end

  sidebar.set_section('settings')
  local target
  for index, line in ipairs(sidebar.build()) do
    if line:find('Audio Output Device:', 1, true) then
      target = index
      break
    end
  end
  test.ok(target ~= nil, 'settings row exists')
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_win_set_cursor(winid, { target, 4 })
  test.eq(sidebar.hover_cursor(), true, 'settings hover opens')
  local hover_buf
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      hover_buf = vim.api.nvim_win_get_buf(candidate)
    end
  end
  test.ok(hover_buf ~= nil, 'settings hover float exists')
  if hover_buf then
    assert_label(hover_buf, 'Config path:', 'Config path')
    assert_label(hover_buf, 'Current:', 'Current')
  end

  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('custom sample map URL prompt starts with https://', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  local winid = sidebar.open()
  vim.api.nvim_set_current_win(winid)
  -- Start from normal mode: an insert-mode session would allow an end-of-line
  -- cursor column and hide the clamping this regression checks.
  vim.cmd('stopinsert')

  sidebar.add_custom_map()
  local input = buffer_by_name('strdl://sidebar/input')
  test.ok(input ~= nil, 'URL input float is open')
  local lines = vim.api.nvim_buf_get_lines(input, 0, -1, false)
  test.eq(lines[1], 'https://', 'URL input is pre-filled with https://')
  local input_win
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_buf(win) == input then
      input_win = win
      break
    end
  end
  test.ok(input_win ~= nil, 'URL input float window exists')
  local cursor = vim.api.nvim_win_get_cursor(input_win)
  test.eq(cursor[2], #'https://', 'cursor sits after the pre-filled https://')

  press_input('<Esc>')
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('custom sample maps are session-only and open the same float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  sidebar.set_section('sounds')

  sidebar.add_custom_map()
  submit_input('https://example.com/my-samples.json')
  submit_input('my kit')

  local lines = sidebar.build()
  test.eq(contains(lines, '## Custom Sample Maps (Session-Only)'), true, 'custom group is rendered')
  test.eq(contains(lines, '    my kit  https://example.com/my-samples.json'), true,
    'custom map is listed with its URL')
  test.eq(contains(lines, 'Add custom sample map (Enter to add)'), true, 'the add action is listed')

  sidebar.refresh()
  press_sound(winid, bufnr, 'my kit')
  local float_buf = buffer_by_name('strdl://sidebar/sound/map')
  test.ok(float_buf ~= nil, 'custom map opens the float')
  local float_lines = vim.api.nvim_buf_get_lines(float_buf, 0, -1, false)
  test.eq(contains(float_lines, 'Custom map (session-only)'), true, 'float marks it as custom')
  test.eq(contains(float_lines, "samples('https://example.com/my-samples.json')"), true,
    'float shows the custom URL in a samples() call')

  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  lines = sidebar.build()
  test.eq(contains(lines, 'my kit'), false, 'shutdown clears session-only custom maps')
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('adding a custom sample map restores normal mode after each prompt', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')

  sidebar.add_custom_map()
  local original_mode = vim.fn.mode
  local original_cmd = vim.cmd
  local stopinserts = 0
  -- Headless Neovim never really enters insert mode, so stub the mode seen by
  -- the prompt and count the stopinsert calls it should make on confirm.
  rawset(vim.fn, 'mode', function() return 'i' end)
  rawset(vim, 'cmd', function(arg)
    if arg == 'stopinsert' then
      stopinserts = stopinserts + 1
    end
    return original_cmd(arg)
  end)
  submit_input('https://example.com/new-map.json')
  submit_input('new map')
  vim.fn.mode = original_mode
  vim.cmd = original_cmd

  test.eq(stopinserts, 2, 'both prompts leave insert mode before their callback')
  test.eq(contains(sidebar.build(), 'new map'), true, 'the custom map was added')
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('Esc dismisses setting and custom-map input floats without applying', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  -- Esc on the URL prompt cancels the whole add flow.
  sidebar.add_custom_map()
  press_input('<Esc>')
  test.eq(buffer_by_name('strdl://sidebar/input'), nil, 'Esc closes the URL prompt')
  test.eq(contains(sidebar.build(), 'example.com'), false, 'no custom map was added')

  -- Esc on the name prompt also cancels instead of accepting the default.
  sidebar.add_custom_map()
  submit_input('https://example.com/cancelled.json')
  press_input('<Esc>')
  test.eq(buffer_by_name('strdl://sidebar/input'), nil, 'Esc closes the name prompt')
  test.eq(contains(sidebar.build(), 'cancelled'), false, 'no map was added on Esc')

  -- Esc on a settings value prompt leaves config unchanged.
  sidebar.set_section('settings')
  local line = vim.api.nvim_win_get_buf(winid)
  local row
  for index, text in ipairs(vim.api.nvim_buf_get_lines(line, 0, -1, false)) do
    if text:match('^%s*sidebar width%s*: ') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'number setting row is visible')
  local before = config.get().reference.sidebar.width
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar_keymap(bufnr)['<CR>']()
  local input = buffer_by_name('strdl://sidebar/input')
  test.ok(input ~= nil, 'setting input float opens')
  vim.api.nvim_buf_set_lines(input, 0, -1, false, { '77' })
  press_input('<Esc>')
  test.eq(config.get().reference.sidebar.width, before, 'Esc leaves the setting unchanged')
  test.eq(buffer_by_name('strdl://sidebar/input'), nil, 'Esc closes the setting prompt')

  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('sound float examples are highlighted as Strudel code', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'sounds' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  with_code_capture(function()
    vim.api.nvim_win_set_cursor(winid, { sound_row(bufnr, 'sine'), 0 })
    sidebar.hover_cursor()
    local float_buf = buffer_by_name('strdl://sidebar/sound/synth')
    test.ok(float_buf ~= nil, 'synth float opens')
    local lines = vim.api.nvim_buf_get_lines(float_buf, 0, -1, false)
    local header
    for index, line in ipairs(lines) do
      if line == '## Example' then
        header = index
        break
      end
    end
    test.ok(header ~= nil, 'synth float has an Example header')
    test.ok(#code_marks_at(float_buf, header) >= 1, 'synth example has a Strudel capture')
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
      if mapping.lhs == 'q' then
        mapping.callback()
      end
    end

    vim.api.nvim_win_set_cursor(winid, { sound_row(bufnr, 'uzu-drumkit'), 0 })
    sidebar.hover_cursor()
    local map_buf = buffer_by_name('strdl://sidebar/sound/map')
    test.ok(map_buf ~= nil, 'map float opens')
    local map_lines = vim.api.nvim_buf_get_lines(map_buf, 0, -1, false)
    local map_header
    for index, line in ipairs(map_lines) do
      if line == '## Example' then
        map_header = index
        break
      end
    end
    test.ok(map_header ~= nil, 'map float has an Example header')
    test.ok(#code_marks_at(map_buf, map_header) >= 1, 'map example has a Strudel capture')
  end)

  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('i on a sound row inserts the snippet at the code cursor', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'sounds' })
  local code = vim.api.nvim_get_current_win()
  vim.cmd('enew')
  local code_buf = vim.api.nvim_get_current_buf()
  vim.bo[code_buf].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'const x = 1', 's("bd")' })
  vim.api.nvim_win_set_cursor(code, { 1, 0 })

  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  sidebar.set_section('sounds')
  local insert = sidebar_keymap(bufnr)['i']
  test.ok(type(insert) == 'function', 'sidebar i mapping exists')

  vim.api.nvim_win_set_cursor(winid, { sound_row(bufnr, 'sine'), 0 })
  insert()
  test.eq(vim.api.nvim_get_current_win(), code, 'i returns focus to the code window')
  local lines = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  test.eq(contains(lines, 'note("<c4 e4 g4 e4>").s("sine")'), true,
    'i inserts the synth example at the previous code cursor')

  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { sound_row(bufnr, 'uzu-drumkit'), 0 })
  insert()
  lines = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  test.eq(contains(lines, "samples('https://raw.githubusercontent.com/tidalcycles/uzu-drumkit/main/strudel.json')"), true,
    'i inserts the map samples() call into the code buffer')

  vim.api.nvim_buf_delete(code_buf, { force = true })
  sidebar.close()
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('reference categories fold from the sidebar o mapping', function()
  reference.setup({ path = fixture })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local category_row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:find('󰉋 Controls', 1, true) then
      category_row = index
      break
    end
  end
  test.ok(category_row ~= nil, 'category row is visible')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { category_row, 0 })
  local toggle
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == 'o' then
      toggle = mapping.callback
    end
  end
  test.ok(type(toggle) == 'function', 'o is mapped')
  toggle = assert(toggle, 'toggle is available')
  toggle()
  test.eq(contains(sidebar.build(), '▸ 󰉋 Controls'), true, 'o collapses the category')
  toggle = assert(toggle, 'toggle is available')
  toggle()
  test.eq(contains(sidebar.build(), '▾ 󰉋 Controls'), true, 'o expands the category')
  sidebar.close()
  sidebar.shutdown()
end)

test.run('reference categories start closed until opened', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local lines = sidebar.build()
  for _, category in ipairs(reference.categories()) do
    test.eq(contains(lines, '▸ 󰉋 ' .. category.name), true,
      'category starts closed: ' .. category.name)
    test.eq(contains(lines, '▾ 󰉋 ' .. category.name), false,
      'category is not open: ' .. category.name)
  end
  test.eq(has_row(lines, 'note'), false, 'no method is shown before opening')
  test.eq(sidebar.expand_node('reference/Controls'), true, 'a category opens on demand')
  test.eq(has_row(sidebar.build(), 'note'), true, 'opening reveals its methods')
  sidebar.shutdown()
end)

test.run('an active filter opens only categories with matches and restores folds', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local lines = sidebar.build()
  test.eq(contains(lines, '▸ 󰉋 Visual'), true, 'Visual starts closed')
  test.eq(has_row(lines, 'wordfall'), false, 'wordfall is hidden before filtering')

  sidebar.filter('wordfall')
  lines = sidebar.build()
  test.eq(contains(lines, '▾ 󰉋 Visual'), true, 'the matching category opens')
  test.eq(has_row(lines, 'wordfall'), true, 'the matching method is visible')
  test.eq(contains(lines, '▸ 󰉋 Controls'), true, 'a category without matches stays closed')
  test.eq(contains(lines, '▾ 󰉋 Controls'), false, 'a category without matches does not open')

  sidebar.filter('')
  lines = sidebar.build()
  test.eq(contains(lines, '▸ 󰉋 Visual'), true, 'clearing the filter closes it again')
  test.eq(has_row(lines, 'wordfall'), false, 'clearing the filter hides the methods')

  test.eq(sidebar.expand_node('reference/Controls'), true, 'a category opens explicitly')
  sidebar.filter('wordfall')
  test.eq(contains(sidebar.build(), '▾ 󰉋 Controls'), true,
    'an explicit open survives an active filter')
  sidebar.filter('')
  test.eq(contains(sidebar.build(), '▾ 󰉋 Controls'), true,
    'an explicit open survives filter clearing')

  test.eq(sidebar.collapse_node('reference/Visual'), true, 'a category closes explicitly')
  sidebar.filter('wordfall')
  test.eq(contains(sidebar.build(), '▾ 󰉋 Visual'), true,
    'a matching category opens even when explicitly closed')
  sidebar.filter('')
  test.eq(contains(sidebar.build(), '▸ 󰉋 Visual'), true,
    'filter clearing restores the explicit close')

  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('reference method rows use optional devicons like pattern files', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local original_devicons = package.loaded['nvim-web-devicons']
  local requested = {}
  package.loaded['nvim-web-devicons'] = {
    get_icon = function(name, extension, opts)
      requested[#requested + 1] = { name = name, extension = extension, opts = opts }
      return 'IC', 'DevIconRef'
    end,
  }
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference', icons = true })
  expand_reference_categories()
  local lines = sidebar.build()
  test.eq(contains(lines, 'IC note'), true, 'method row uses the devicon')
  local method_request
  for _, request in ipairs(requested) do
    if request.extension == 'mjs' then
      method_request = request
    end
  end
  test.ok(method_request ~= nil, 'method icon lookup passes the module extension')
  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
end)

test.run('patterns extras use one local git call and open-buffer diagnostics', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_systemlist = vim.fn.systemlist
  local base = '/tmp/strdl-extras'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/one.strudel', base .. '/two.strdl' } end)
  local commands = {}
  rawset(vim.fn, 'systemlist', function(command)
    commands[#commands + 1] = command
    return { ' M one.strudel', '?? two.strdl' }
  end)

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, base .. '/two.strdl')
  local ns = vim.api.nvim_create_namespace('strdl_sidebar_test_diag')
  vim.diagnostic.set(ns, buf, {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = 'diagnostic' },
  })

  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  sidebar.set_section('patterns')
  local lines = sidebar.build()
  test.eq(#commands, 1, 'exactly one local subprocess is used')
  test.eq(type(commands[1]) == 'table' and commands[1][1], 'git', 'the subprocess is git')
  test.eq(contains(lines, '[M]'), true, 'modified marker is rendered')
  test.eq(contains(lines, '[?]'), true, 'untracked marker is rendered')
  test.eq(contains(lines, '[E]'), true, 'open-buffer diagnostic marker is rendered')
  local has_icon = contains(lines, '🌀') or contains(lines, '*')
  test.eq(has_icon, true, 'file icon is rendered')

  vim.api.nvim_buf_delete(buf, { force = true })
  lines = sidebar.build()
  test.eq(contains(lines, '[E]'), false, 'diagnostic marker clears with the buffer')

  rawset(vim.fn, 'systemlist', function() error('git unavailable') end)
  local ok = pcall(function() return sidebar.build() end)
  test.eq(ok, true, 'git failure does not break rendering')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  vim.fn.systemlist = original_systemlist
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('patterns file rows use optional nvim-web-devicons and fall back cleanly', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_devicons = package.loaded['nvim-web-devicons']
  local base = '/tmp/strdl-icons'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/top.strudel', base .. '/a/nested.strdl' } end)
  local requested = {}
  package.loaded['nvim-web-devicons'] = {
    get_icon = function(name, extension, opts)
      requested[#requested + 1] = { name = name, extension = extension, opts = opts }
      return 'IC', 'DevIconStrudel'
    end,
  }

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns', icons = true })
  local lines = sidebar.build()
  test.eq(contains(lines, 'IC top.strudel'), true, 'devicon replaces the built-in file glyph')
  test.eq(contains(lines, 'IC a/'), true, 'folder icon prefixes a directory row')
  test.eq(contains(lines, '🌀'), false, 'built-in glyph is not rendered when devicons are active')
  local file_request, folder_request
  for _, request in ipairs(requested) do
    if request.extension == 'strudel' then
      file_request = request
    elseif request.name == 'folder' then
      folder_request = request
    end
  end
  test.ok(file_request ~= nil, 'a file icon lookup is requested')
  test.eq(file_request.opts and file_request.opts.default == false, true,
    'strict icon lookup is requested')
  test.eq(folder_request ~= nil, true, 'a folder icon lookup is requested')
  test.eq(folder_request.opts and folder_request.opts.default == false, true,
    'folder icon uses a strict devicons lookup')

  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'icon namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.ok(#marks > 0, 'icon highlight extmarks are applied')
  local devicon_mark
  for _, mark in ipairs(marks) do
    if mark[4].hl_group == 'DevIconStrudel' then
      devicon_mark = mark
      break
    end
  end
  test.ok(devicon_mark ~= nil, 'devicon highlight group is used')
  sidebar.close()

  package.loaded['nvim-web-devicons'] = nil
  lines = sidebar.build()
  test.eq(contains(lines, '🌀 top.strudel') or contains(lines, '* top.strudel'), true,
    'built-in glyph returns when devicons are absent')

  package.loaded['nvim-web-devicons'] = {
    get_icon = function() error('devicons broken') end,
  }
  local ok = pcall(function() return sidebar.build() end)
  test.eq(ok, true, 'a failing devicons lookup does not break rendering')

  sidebar.setup({ enable = true, width = 40, default_section = 'patterns', icons = false })
  lines = sidebar.build()
  test.eq(contains(lines, '🌀 top.strudel') or contains(lines, '* top.strudel'), true,
    'icons=false keeps the built-in glyph')

  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('devicons without a strudel entry does not hide the cyclone fallback', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_devicons = package.loaded['nvim-web-devicons']
  local base = '/tmp/strdl-generic-devicons'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/top.strudel', base .. '/other.strdl' } end)
  -- Mirror installed nvim-web-devicons: no strudel entry, a generic default
  -- icon, but a real icon for .mjs methods.
  package.loaded['nvim-web-devicons'] = {
    get_icon = function(_, extension, opts)
      if extension == 'strudel' or extension == 'strdl' then
        if opts and opts.default == false then
          return nil, nil
        end
        return 'GEN', 'DevIconDefault'
      end
      if extension == 'mjs' then
        return 'MJS', 'DevIconMjs'
      end
      return nil, nil
    end,
  }

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns', icons = true })
  expand_reference_categories()
  local lines = sidebar.build()
  test.eq(contains(lines, '🌀 top.strudel'), true, 'strudel file uses the cyclone fallback')
  test.eq(contains(lines, '🌀 other.strdl'), true, 'strdl file uses the cyclone fallback')
  test.eq(contains(lines, 'GEN'), false, 'devicons generic default icon does not mask it')

  sidebar.set_section('reference')
  expand_reference_categories()
  lines = sidebar.build()
  local has_method_icon = false
  for _, line in ipairs(lines) do
    if line:find('    MJS ', 1, true) then
      has_method_icon = true
    end
  end
  test.eq(has_method_icon, true, 'reference methods keep their real devicons icon')

  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('sidebar settings toggle file icons without writing config', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local original_devicons = package.loaded['nvim-web-devicons']
  package.loaded['nvim-web-devicons'] = {
    get_icon = function() return 'IC', 'DevIconStrudel' end,
  }
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  vim.api.nvim_set_current_win(winid)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:match('^%s*sidebar file icons%s*: true$') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'file icons setting row is available')
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(sidebar.status().icons, false, 'sidebar state follows the toggle')
  test.eq(config.get().reference.sidebar.icons, false, 'session config is updated')
  test.eq(contains_setting(sidebar.build(), 'sidebar file icons', 'false'), true,
    'setting row shows the new value')
  sidebar.close()
  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
  config.setup({ config_version = 1 })
end)

--- Find a rendered row by substring, focus it and press Enter.
---@param winid number Sidebar window.
---@param needle string Substring identifying the row.
---@private
---@return nil Nothing; the function acts through side effects.
local function cr_on_row(winid, needle)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find(needle, 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'row found: ' .. needle)
  if not row then
    return
  end
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      return
    end
  end
  test.ok(false, '<CR> mapping exists')
end

--- Replace the export API entry points with recording stubs.
---
--- The stubs never touch a session, helper or file. The returned restore
--- closure puts the originals back so later specs keep the real API.
---@return table[] calls Recorded `{ kind, opts, callback }` calls in order.
---@return callback restore Restores the three original API functions.
---@private
local function stub_export_api()
  local api = require('strdl.api')
  local kinds = { 'wav', 'png', 'events' }
  local originals = {}
  local calls = {}
  for _, kind in ipairs(kinds) do
    local name = 'export_' .. kind
    originals[name] = api[name]
    rawset(api, name, function(opts, callback)
      calls[#calls + 1] = { kind = kind, opts = opts, callback = callback }
    end)
  end
  return calls, function()
    for _, kind in ipairs(kinds) do
      local name = 'export_' .. kind
      api[name] = originals[name]
    end
  end
end

--- Hover a rendered row and return the float's lines.
---
--- Fails the spec when the row or the hover float is missing. Action rows use
--- the explicit K path, which describes rows that cursor hover skips.
---@param winid number Sidebar window.
---@param needle string Substring identifying the row.
---@param explicit boolean|nil Use K (`M.hover`) instead of cursor-driven hover.
---@return string[]|nil Float buffer lines, or nil when no row or float was found.
---@private
local function hover_row_lines(winid, needle, explicit)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find(needle, 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'row found: ' .. needle)
  if not row then
    return nil
  end
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  local opened = explicit and sidebar.hover() or sidebar.hover_cursor()
  test.eq(opened, true, 'hover opens on ' .. needle)
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(candidate), 0, -1, false)
    end
  end
  test.ok(false, 'hover float exists for ' .. needle)
  return nil
end

--- Report whether hover text contains a needle despite float line wrapping.
---@param lines string[]|nil Hover float lines.
---@param needle string Text to find across wrapped lines.
---@return boolean True when the whitespace-free text contains the needle.
---@private
local function hover_has(lines, needle)
  local flat = table.concat(lines or {}, ' '):gsub('%s+', '')
  return flat:find(tostring(needle):gsub('%s+', ''), 1, true) ~= nil
end

test.run('export section renders bounded gates and actions without exporting', function()
  local calls, restore_api = stub_export_api()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1, runtime = { io = { export = {
    dir = '.strdl/export-spec', wav = true, png = false, events = true,
  } } } })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'export' })
  local lines = sidebar.build()
  test.eq(contains(lines, '## Export'), true, 'export heading is rendered')
  test.eq(contains(lines, '## Export Gates'), true, 'gates heading is rendered')
  test.eq(contains(lines, 'dir: .strdl/export-spec'), true, 'configured directory is shown')
  test.eq(contains(lines, 'wav: enabled'), true, 'enabled WAV gate is shown')
  test.eq(contains(lines, 'png: disabled'), true, 'disabled PNG gate is shown')
  test.eq(contains(lines, 'events: enabled'), true, 'enabled events gate is shown')
  test.eq(contains(lines, '## Actions (Enter to Apply)'), true, 'actions heading is rendered')
  for _, label in ipairs({ 'export wav', 'export png', 'export events' }) do
    test.eq(contains(lines, '    ' .. label), true, label .. ' action row is rendered')
  end
  test.ok(#lines < 40, 'export output stays bounded')
  test.eq(#calls, 0, 'rendering the section exports nothing')

  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on the export section')
  vim.api.nvim_set_current_win(winid)
  test.eq(sidebar.status().section, 'export', 'export is the active section')
  test.eq(#calls, 0, 'opening the section exports nothing')
  -- Moving the cursor and hovering describe rows but never run an export.
  for _, line in ipairs(lines) do
    if line:find('dir:', 1, true) or line:find('export wav', 1, true)
      or line:find('export png', 1, true) or line:find('export events', 1, true) then
      local row
      for index, built in ipairs(lines) do
        if built == line then
          row = index
          break
        end
      end
      vim.api.nvim_win_set_cursor(winid, { row, 4 })
    end
  end
  test.eq(#calls, 0, 'selecting export rows exports nothing')

  local hovered = hover_row_lines(winid, 'dir: .strdl/export-spec')
  if hovered then
    test.eq(contains(hovered, '# dir'), true, 'hover titles the directory row')
    test.eq(hover_has(hovered, 'No path is written by opening this tab.'), true,
      'hover states that opening writes nothing')
  end
  hovered = hover_row_lines(winid, 'png: disabled')
  if hovered then
    test.eq(hover_has(hovered, 'runtime.io.export.png is disabled'), true,
      'hover describes the disabled gate')
  end
  hovered = hover_row_lines(winid, '    export wav', true)
  if hovered then
    test.eq(contains(hovered, '# export wav'), true, 'hover titles the action row')
    test.eq(hover_has(hovered, 'Render the active pattern to WAV'), true,
      'hover explains the WAV action')
  end
  test.eq(#calls, 0, 'hovering export rows exports nothing')

  sidebar.close()
  restore_api()
  config.setup({ config_version = 1 })
end)

test.run('export action rows delegate once to the export API', function()
  local calls, restore_api = stub_export_api()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'export' })
  local winid = sidebar.open()
  vim.api.nvim_set_current_win(winid)

  for index, kind in ipairs({ 'wav', 'png', 'events' }) do
    cr_on_row(winid, '    export ' .. kind)
    test.eq(#calls, index, kind .. ' action delegates exactly once')
    test.eq(calls[index].kind, kind, kind .. ' action reaches the matching API')
    test.eq(type(calls[index].opts), 'table', kind .. ' action passes options')
    test.eq(type(calls[index].callback), 'function', kind .. ' action passes a callback')
  end

  sidebar.close()
  restore_api()
  config.setup({ config_version = 1 })
end)

test.run('choice settings open a float picker with validated options', function()
  local audio_devices = require('strdl.audio_devices')
  local original_pick = audio_devices.pick
  local cases = {
    {
      label = 'logs target', path = 'ui.logs',
      choices = { 'quickfix', 'scratch' },
      get = function(cfg) return cfg.ui.logs end,
    },
    {
      label = 'sidebar default_section', path = 'reference.sidebar.default_section',
      choices = { 'patterns', 'sounds', 'reference', 'settings', 'export' },
      get = function(cfg) return cfg.reference.sidebar.default_section end,
    },
    {
      label = 'auto-eval mode', path = 'runtime.eval.auto_eval_mode',
      choices = { 'refresh_only', 'autostart' },
      get = function(cfg) return cfg.runtime.eval.auto_eval_mode end,
    },
  }
  for _, case in ipairs(cases) do
    reference.setup({ path = fixture })
    config.setup({ config_version = 1 })
    sidebar.shutdown()
    sidebar.setup({ enable = true, default_section = 'settings' })
    local winid = sidebar.open()
    vim.api.nvim_set_current_win(winid)
    local captured, callback
    rawset(audio_devices, 'pick', function(opts, cb)
      captured, callback = opts, cb
      return true
    end)
    cr_on_row(winid, case.label)
    test.ok(captured ~= nil, case.label .. ': picker opened')
    test.eq(captured.include_default, false, case.label .. ': no Default row')
    test.eq(captured.allow_typed, false, case.label .. ': typed values are rejected')
    test.eq(captured.title, case.label, case.label .. ': title names the setting')
    test.eq(#captured.items, #case.choices, case.label .. ': choices are passed to the picker')
    test.eq(captured.current, case.get(config.get()), case.label .. ': current value is highlighted')

    local before = case.get(config.get())
    local target = case.choices[1] == before and case.choices[2] or case.choices[1]
    callback(target)
    test.eq(case.get(config.get()), target, case.label .. ': selection updates config')
    callback(nil)
    test.eq(case.get(config.get()), target, case.label .. ': cancel leaves the value alone')
    sidebar.close()
  end
  audio_devices.pick = original_pick
  config.setup({ config_version = 1 })
end)

test.run('audio engine target opens a display-only choice picker', function()
  local audio_devices = require('strdl.audio_devices')
  local original_pick = audio_devices.pick
  local captured, callback
  rawset(audio_devices, 'pick', function(opts, cb)
    captured, callback = opts, cb
    return true
  end)
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  vim.api.nvim_set_current_win(winid)
  cr_on_row(winid, 'Audio Engine Target')
  test.ok(captured ~= nil, 'picker opened')
  test.eq(#captured.items, 1, 'only one engine target is offered')
  test.eq(captured.items[1], 'webaudio', 'the target is webaudio')
  test.eq(captured.current, 'webaudio', 'current target is highlighted')
  test.ok(captured.note ~= nil, 'picker explains the row is display-only')
  test.eq(captured.allow_typed, false, 'no typed target is accepted')
  callback('webaudio')
  test.eq(contains(sidebar.build(), 'Audio Engine Target: webaudio'), true,
    'display-only row stays selectable but shows a clean value')
  sidebar.close()
  audio_devices.pick = original_pick
end)

test.run('sidebar settings mirror the web REPL settings with advanced rows folded', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'settings' })
  local lines = sidebar.build()
  test.eq(contains(lines, '## Web REPL — Audio'), true, 'audio group is rendered')
  test.eq(contains(lines, 'Audio Output Device: default'), true, 'audio device row shows the default')
  test.eq(contains(lines, 'Audio Engine Target: webaudio'), true, 'engine target is reported')
  test.eq(contains(lines, 'Maximum Polyphony: 16'), true, 'polyphony row shows the current value')
  test.eq(contains(lines, 'Multi Channel Orbits: false'), true, 'orbits row shows the current value')
  test.eq(contains(lines, '## Web REPL — Appearance'), false, 'appearance group is removed')
  test.eq(contains(lines, 'Theme: strudelTheme (read-only)'), false, 'theme row is removed')
  test.eq(contains(lines, 'Font Family: monospace (read-only)'), false, 'font rows are removed')
  test.eq(contains(lines, 'Keybindings: vim (read-only)'), false, 'keybinding row is removed')
  test.eq(contains(lines, 'Panel Position: right (read-only)'), false, 'panel position row is removed')
  test.eq(contains(lines, 'More Settings (2 hidden'), true,
    'only the two UI advanced rows stay folded behind More Settings')
  test.eq(contains(lines, 'hidden — Enter to show advanced'), true,
    'the fold reports how many rows are hidden')
  test.eq(contains(lines, '## Web REPL — Editor'), false,
    'the empty placeholder Editor group is removed')
  for _, placeholder in ipairs({
    'Enable bracket matching', 'Auto close brackets', 'Display line numbers',
    'Highlight active line', 'Enable tooltips on Ctrl and hover',
    'Enable line wrapping', 'Enable Tab indentation',
    'Enable Multi-Cursor', 'Sync across Browser Tabs / Windows',
    'Disable CSS Animations', '(read-only)',
  }) do
    test.eq(contains(lines, placeholder), false,
      'redundant read-only placeholder is omitted: ' .. placeholder)
  end
  for _, duplicate in ipairs({
    'Highlight events in code', 'Enable auto-completion',
    'Enable flashing on evaluation', 'Auto-start pattern on pattern change',
  }) do
    test.eq(contains(lines, duplicate), false,
      'editable key is not duplicated in the REPL mirror: ' .. duplicate)
  end
  test.eq(contains_setting(lines, 'current-note highlight', 'true'), true,
    'interactive source highlight remains under Editable Settings')
  test.eq(contains_setting(lines, 'LSP autotrigger', 'true'), true,
    'interactive LSP autotrigger remains under Editable Settings')
  test.eq(contains_setting(lines, 'eval marks', 'true'), true,
    'interactive eval marks remain under Editable Settings')
  test.eq(contains_setting(lines, 'auto-eval mode', 'refresh_only'), true,
    'interactive auto-eval mode remains under Editable Settings')

  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  vim.api.nvim_set_current_win(winid)
  cr_on_row(winid, 'More Settings')
  lines = sidebar.build()
  test.eq(contains(lines, '## Web REPL — Behaviour'), true,
    'advanced behaviour group is revealed')
  test.eq(contains(lines, 'Hide action buttons: off'), true,
    'hide action buttons is a real toggle')
  test.eq(contains(lines, 'Zen Mode: off'), true, 'zen mode is a real toggle')
  test.eq(contains(lines, 'Reset Settings'), true, 'reset action is listed')

  cr_on_row(winid, 'Hide action buttons: off')
  test.eq(contains(sidebar.build(), '## Actions (Enter to Apply)'), false,
    'hide action buttons removes the actions subsection')
  cr_on_row(winid, 'Zen Mode: off')
  lines = sidebar.build()
  test.eq(contains(lines, '## Settings'), false, 'zen mode hides the config overview')
  test.eq(contains(lines, '## Editable Settings'), false, 'zen mode hides plugin-only settings')
  test.eq(contains(lines, 'Maximum Polyphony: 16'), true, 'zen mode keeps the web REPL settings')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('More Settings is a highlighted fold control', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']

  --- Return the index and text of the "More Settings" fold row.
  ---@return number|nil 1-based row index, or nil when not found.
  ---@return string|nil Rendered row text, or nil when not found.
  ---@private
  local function fold_row()
    for index, line in ipairs(sidebar.build()) do
      if line:find('More Settings', 1, true) then
        return index, line
      end
    end
  end

  local row, collapsed = fold_row()
  test.ok(row ~= nil, 'fold row exists when collapsed')
  collapsed = assert(collapsed, 'collapsed is available')
  test.eq(collapsed:find('▸', 1, true) ~= nil, true, 'collapsed fold uses the closed glyph')

  -- The whole fold control is highlighted, not just its label.
  local found = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarFold' then
      local text = vim.api.nvim_buf_get_lines(bufnr, mark[2], mark[2] + 1, false)[1]
      found = text:find('More Settings', 1, true) ~= nil
        and mark[4].end_col == #text
      break
    end
  end
  test.eq(found, true, 'the fold row carries the StrdlSidebarFold highlight')

  local fold_hl = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarFold' })
  test.eq(fold_hl.bold, true, 'fold control is bold')
  test.eq(fold_hl.link, 'WarningMsg', 'fold control follows the theme WarningMsg')

  vim.api.nvim_set_current_win(winid)
  cr_on_row(winid, 'More Settings')
  local _, expanded = fold_row()
  expanded = assert(expanded, 'expanded is available')
  test.eq(expanded:find('▾', 1, true) ~= nil, true, 'expanded fold uses the open glyph')
  expanded = assert(expanded, 'expanded is available')
  test.eq(expanded:find('Enter to hide advanced', 1, true) ~= nil, true,
    'expanded fold offers to hide advanced rows')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('settings group labels are skipped and Reset Settings is red at the bottom', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  vim.api.nvim_set_current_win(winid)

  local lines = sidebar.build()
  local runtime_row, visual_row, icons_row, numbers_row
  for index, line in ipairs(lines) do
    if line == '  runtime:' then runtime_row = index end
    if line == '  visual:' then visual_row = index end
    if line:find('  icons: ', 1, true) == 1 then icons_row = index end
    if line:find('  relative_numbers: ', 1, true) == 1 then numbers_row = index end
  end
  test.ok(runtime_row and visual_row and icons_row and numbers_row,
    'group labels and config rows are rendered')

  vim.api.nvim_win_set_cursor(winid, { icons_row, 2 })
  keymaps['j']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], numbers_row,
    'j steps from icons to the relative_numbers row')
  keymaps['j']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], runtime_row + 1,
    'j then skips the runtime: label and lands on its first real row')
  for _ = 1, 40 do
    keymaps['j']()
    local row = vim.api.nvim_win_get_cursor(winid)[1]
    test.eq(lines[row] == '  runtime:' or lines[row] == '  visual:', false,
      'j never stops on a group label')
    if row == #lines then break end
  end

  local reset = string.rep(' ', sidebar.content_width() - #'Reset Settings') .. 'Reset Settings'
  test.eq(lines[#lines], reset, 'reset is right-aligned on the last row')
  test.eq(lines[#lines - 1], '', 'a blank line separates reset from the settings above')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local red = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarReset' then
      local text = vim.api.nvim_buf_get_lines(bufnr, mark[2], mark[2] + 1, false)[1]
      red = text == reset and mark[4].end_col == #text
      break
    end
  end
  test.eq(red, true, 'the reset row carries the StrdlSidebarReset highlight')
  local hl = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarReset' })
  test.eq(hl.bold, true, 'reset is bold')
  test.eq(hl.link, 'ErrorMsg', 'reset follows the theme ErrorMsg')

  cr_on_row(winid, 'More Settings')
  cr_on_row(winid, 'Zen Mode: off')
  lines = sidebar.build()
  test.eq(lines[#lines], reset, 'right-aligned reset stays last in Zen Mode')
  test.eq(lines[#lines - 1], '', 'the separator stays above reset in Zen Mode')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('G lands on Reset above the pinned footer', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'settings' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  test.eq(type(keymaps['G']), 'function', 'G is mapped in the sidebar')
  vim.api.nvim_set_current_win(winid)
  set_win_height(winid, 12)
  vim.api.nvim_win_set_cursor(winid, { 1, 0 })
  keymaps['G']()
  local row = vim.api.nvim_win_get_cursor(winid)[1]
  local expected = string.rep(' ', sidebar.content_width() - #'Reset Settings') .. 'Reset Settings'
  test.eq(vim.api.nvim_buf_get_lines(bufnr, row - 1, row, false)[1], expected,
    'G lands on the Reset row')
  test.ok(vim.fn.winline() <= vim.api.nvim_win_get_height(winid) - 2,
    'Reset stays above the two-line footer')

  vim.api.nvim_win_set_cursor(winid, { row - 2, 0 })
  keymaps['j']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], row, 'j reaches Reset')
  test.ok(vim.fn.winline() <= vim.api.nvim_win_get_height(winid) - 2,
    'j-revealed Reset stays above the footer')
  sidebar.close()
end)

test.run('reference navigation keeps the cursor above the pinned footer', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local keymaps = sidebar_keymap(bufnr)
  vim.api.nvim_set_current_win(winid)
  -- The pinned header now includes Current, so leave room below it for the
  -- catalogue to scroll.
  set_win_height(winid, 16)

  keymaps['G']()
  test.ok(vim.fn.winline() <= vim.api.nvim_win_get_height(winid) - 2,
    'G leaves the cursor above the footer in the reference catalogue')
  vim.cmd('execute "normal! 4\\<C-y>"')
  -- Hover must not fight a scroll by re-centering the cursor. Record the
  -- viewport and cursor, then assert hover leaves both untouched.
  local top = vim.fn.line('w0', winid)
  local cursor = vim.api.nvim_win_get_cursor(winid)
  sidebar.hover()
  test.eq(vim.fn.line('w0', winid), top, 'hover does not undo a scroll')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], cursor[1], 'hover does not move the cursor row')
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], cursor[2], 'hover does not move the cursor column')
  for _ = 1, 6 do
    keymaps['j']()
    test.ok(vim.fn.winline() <= vim.api.nvim_win_get_height(winid) - 2,
      'down navigation never parks the cursor under the footer')
  end
  test.eq(sidebar.is_open(), true, 'sidebar stays open')
  sidebar.close()
end)

test.run('wheel scrolling does not re-center the sidebar', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  set_win_height(winid, 16)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { 1, 0 })

  -- Wheel steps scroll the viewport and fire WinScrolled. The old callback
  -- re-centered the cursor there, feeding the next scroll and trapping the
  -- wheel in a few rows; repeated events must now be inert.
  local total = vim.api.nvim_buf_line_count(vim.api.nvim_win_get_buf(winid))
  vim.api.nvim_win_set_cursor(winid, { math.min(40, total - 3), 0 })
  local top = vim.fn.line('w0', winid)
  local cursor = vim.api.nvim_win_get_cursor(winid)
  test.ok(top > 1, 'the viewport actually scrolled')
  for _ = 1, 4 do
    vim.api.nvim_exec_autocmds('WinScrolled', { pattern = tostring(winid) })
    test.eq(vim.fn.line('w0', winid), top, 'WinScrolled keeps the wheel-scrolled viewport')
    test.eq(vim.api.nvim_win_get_cursor(winid)[1], cursor[1], 'WinScrolled keeps the cursor row')
  end

  -- The deferred hover path must not scroll either, even after a wheel step.
  sidebar.hover_cursor()
  test.eq(vim.fn.line('w0', winid), top, 'hover keeps the wheel-scrolled viewport')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], cursor[1], 'hover keeps the cursor row')
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('switching tabs after G returns the cursor to the top', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  local keymaps = sidebar_keymap(vim.api.nvim_win_get_buf(winid))
  vim.api.nvim_set_current_win(winid)
  keymaps['G']()
  test.ok(vim.api.nvim_win_get_cursor(winid)[1] > 10, 'G moved to the bottom of Settings')

  keymaps['<Tab>']()
  test.eq(sidebar.status().section, 'export', 'Tab opens the next section')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 1, 'cursor returns to the Export tab row')

  keymaps['<S-Tab>']()
  test.eq(sidebar.status().section, 'settings', 'S-Tab returns to the previous section')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 1, 'cursor returns to the Settings tab row')
  sidebar.close()
end)

test.run('settings keys use the console key highlight', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local coloured, sub_coloured = {}, {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    local text = lines[mark[2] + 1]:sub(mark[3] + 1, mark[4].end_col)
    if mark[4].hl_group == 'StrdlConsoleKey' then
      coloured[text] = true
    elseif mark[4].hl_group == 'StrdlConsoleSubKey' then
      sub_coloured[text] = true
    end
  end
  for _, key in ipairs({
    'enable', 'width', 'section', 'follow_cursor', 'icons', 'runtime',
    'autoplay_gesture', 'visual', 'snippets.trust_external',
    'Audio Output Device', 'Maximum Polyphony', 'sidebar width',
    'sidebar follow_cursor', 'inline visuals',
  }) do
    test.eq(coloured[key], true, key .. ' is coloured')
  end
  for _, key in ipairs({ 'provider', 'backend' }) do
    test.eq(sub_coloured[key], true, key .. ' is coloured as a nested key')
    test.eq(coloured[key], nil, key .. ' is not coloured as a top-level key')
  end
  test.eq(coloured['true'], nil, 'values are not coloured as keys')
  test.eq(sub_coloured['true'], nil, 'nested values are not coloured as keys')
  local sub_key = vim.api.nvim_get_hl(0, { name = 'StrdlConsoleSubKey' })
  test.eq(sub_key.link, 'Special', 'nested keys follow the theme Special group')
  sidebar.close()
end)

test.run('general settings put each key/value pair on its own row', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local lines = sidebar.build()
  test.eq(contains(lines, '  enable: true'), true, 'enable is on its own row')
  test.eq(contains(lines, '  width: 54'), true, 'width is on its own row')
  test.eq(contains(lines, '  runtime:'), true, 'runtime is a group row')
  test.eq(contains(lines, '    enable: true'), true, 'runtime enable is nested')
  test.ok(contains(lines, '    provider: headless')
    or contains(lines, '    provider: strdl-lsp-server'), 'runtime provider is nested')
  test.eq(contains(lines, '  visual:'), true, 'visual is a group row')
  test.eq(contains(lines, '    enable: false'), true, 'visual enable is nested')
  test.eq(contains(lines, '    backend: vim.ui.img'), true, 'visual backend is nested')
  test.eq(contains(lines, '  enable: true  width: 54'), false, 'packed key/value rows are gone')
  test.eq(contains(lines, '  visual: enable=false  backend=vim.ui.img'), false,
    'packed nested rows are gone')

  -- Hover metadata on overview rows must not make them editable.
  local winid = sidebar.open()
  vim.api.nvim_set_current_win(winid)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local target
  for index, line in ipairs(sidebar.build()) do
    if line == '  enable: true' then
      target = index
      break
    end
  end
  test.ok(target ~= nil, 'overview row is available')
  local prompted = false
  local original_input = vim.ui.input
  rawset(vim.ui, 'input', function()
    prompted = true
  end)
  vim.api.nvim_win_set_cursor(winid, { target, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  vim.ui.input = original_input
  test.eq(prompted, false, 'Enter on an overview row does not prompt for a value')
  test.eq(config.get().reference.sidebar.enable, true, 'overview value is unchanged')
  sidebar.close()
end)

test.run('settings rows show docs details in the cursor hover float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  vim.api.nvim_set_current_win(winid)

  -- Hover floats wrap to the room left of the split, so match ignoring
  -- whitespace rather than depending on where a line break lands.
  --- Report whether text contains a substring, ignoring all whitespace.
  --
  -- Hover floats wrap into the space left of the split, so line breaks must
  -- not affect the comparison.
  ---@param content any Text coerced with `tostring`.
  ---@param needle any Substring coerced with `tostring`.
  ---@return boolean True when the whitespace-free texts match.
  ---@private
  local function has(content, needle)
    local flat = tostring(content):gsub('%s+', '')
    return flat:find(tostring(needle):gsub('%s+', ''), 1, true) ~= nil
  end

  --- Hover a rendered row and return the resulting float's lines.
  ---@param needle string Row text, matched exactly or by substring.
  ---@param exact boolean|nil When true require an exact line match.
  ---@return string[]|nil Float buffer lines or nil when no row/float was found.
  ---@private
  local function hover_on_row(needle, exact)
    local target
    for index, line in ipairs(sidebar.build()) do
      if (exact and line == needle) or (not exact and line:find(needle, 1, true)) then
        target = index
        break
      end
    end
    test.ok(target ~= nil, 'row found: ' .. needle)
    if not target then
      return nil
    end
    vim.api.nvim_win_set_cursor(winid, { target, 4 })
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.hover_cursor(), true, 'cursor hover opens on ' .. needle)
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then
          seen = true
        end
      end
      if not seen then
        return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(candidate), 0, -1, false)
      end
    end
    test.ok(false, 'hover float exists')
    return nil
  end

  local lines = hover_on_row('Audio Output Device: default')
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, '# Audio Output Device'), 'hover titles the setting')
    test.ok(has(content, 'float picker of detected system audio outputs'),
      'hover explains the option')
    test.ok(has(content, 'Config path: runtime.audio.audio_device_name'),
      'hover names the config path')
    test.ok(has(content, 'Current: default'), 'hover shows the current value')
  end

  lines = hover_on_row('  enable: true', true)
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, '# reference.sidebar.enable'),
      'overview hover uses the full config path as its title')
    test.ok(has(content, 'Master switch for the native tabbed sidebar'),
      'overview hover explains the option')
    test.ok(has(content, 'Display-only here'),
      'overview row is marked display-only')
  end

  lines = hover_on_row('sidebar follow_cursor')
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, 'moving the code cursor updates the Current reference row'),
      'editable plugin settings get docs details too')
    test.ok(has(content, 'Type: boolean'), 'editable hover shows the value type')
  end

  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('Maximum Polyphony: 16', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'polyphony row is available')
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  test.eq(sidebar.hover(), true, 'K shows the same setting detail')
  sidebar.close()
end)

test.run('sidebar web REPL audio rows edit validated session-only config', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'settings' })
  local winid = sidebar.open()
  vim.api.nvim_set_current_win(winid)

  cr_on_row(winid, 'Multi Channel Orbits: false')
  test.eq(config.get().runtime.audio.multi_channel_orbits, true, 'boolean row toggles the audio knob')
  test.eq(contains(sidebar.build(), 'Multi Channel Orbits: true'), true, 'row shows the new value')

  cr_on_row(winid, 'Maximum Polyphony: 16')
  submit_input('128')
  test.eq(config.get().runtime.audio.max_polyphony, 128, 'number row updates the audio knob')
  cr_on_row(winid, 'Maximum Polyphony: 128')
  submit_input('0')
  test.eq(config.get().runtime.audio.max_polyphony, 128, 'invalid polyphony is rejected')

  local audio_devices = require('strdl.audio_devices')
  local original_available = audio_devices.available
  local original_pick = audio_devices.pick
  rawset(audio_devices, 'available', function(_, callback)
    callback({ 'Built-in Output' })
  end)
  rawset(audio_devices, 'pick', function(opts, callback)
    test.eq(opts.items[1], 'Built-in Output', 'device picker receives detected outputs')
    callback('Built-in Output')
  end)
  cr_on_row(winid, 'Audio Output Device: default')
  test.eq(config.get().runtime.audio.audio_device_name, 'Built-in Output',
    'device row sets the audio device name')
  test.eq(contains(sidebar.build(), 'Audio Output Device: Built-in Output'), true,
    'device row shows the selected device')
  rawset(audio_devices, 'pick', function(_, callback)
    callback(false)
  end)
  cr_on_row(winid, 'Audio Output Device: Built-in Output')
  test.eq(config.get().runtime.audio.audio_device_name, false, 'Default clears the override')
  audio_devices.available = original_available
  audio_devices.pick = original_pick

  cr_on_row(winid, 'Reset Settings')
  test.eq(config.get().runtime.audio.max_polyphony, 16, 'reset restores the default polyphony')
  test.eq(config.get().runtime.audio.multi_channel_orbits, false, 'reset restores default orbits')
  test.eq(config.get().reference.sidebar.width, 54, 'reset restores the configured sidebar width')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('sidebar restores focus and opens files in the code window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/pattern.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { pattern_path } end)
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local origin = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  test.eq(vim.wo[winid].winfixwidth, true, 'winfixwidth is set')
  vim.api.nvim_set_current_win(winid)
  sidebar.close()
  test.eq(vim.api.nvim_get_current_win(), origin, 'focus returns to the origin window')

  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  winid = sidebar.open()
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find(vim.fs.basename(pattern_path), 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), origin, 'file opens in the code window')
  test.eq(vim.api.nvim_buf_get_name(0):find(vim.fs.basename(pattern_path), 1, true) ~= nil, true,
    'file is loaded in the code window')
  sidebar.close()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  local loaded = vim.api.nvim_get_current_buf()
  vim.cmd('enew')
  if vim.api.nvim_buf_is_valid(loaded) then
    vim.api.nvim_buf_delete(loaded, { force = true })
  end
  os.remove(pattern_path)
end)

test.run('sidebar relative numbers apply to the window and toggle live', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  vim.api.nvim_set_current_win(winid)
  test.ok(vim.wo[winid].statuscolumn ~= '', 'relative numbers on by default')
  test.eq(vim.wo[winid].number, false, 'absolute numbers stay off')
  test.eq(sidebar.status().relative_numbers, true, 'status reports numbers on')

  local maps = sidebar_keymap(vim.api.nvim_win_get_buf(winid))
  test.ok(type(maps['N']) == 'function', 'N key is mapped')
  maps['N']()
  test.eq(config.get().reference.sidebar.relative_numbers, false, 'N disables relative numbers')
  test.eq(vim.wo[winid].statuscolumn, '', 'N updates the window')
  test.eq(sidebar.status().relative_numbers, false, 'status follows the toggle')
  test.eq(sidebar.toggle_relative_numbers(), true, 'API re-enables relative numbers')
  test.ok(vim.wo[winid].statuscolumn ~= '', 'API updates the window')

  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('sidebar relative_numbers', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'editable relative_numbers row is rendered')
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  maps['<CR>']()
  test.eq(config.get().reference.sidebar.relative_numbers, false, 'Enter toggles the settings row')
  test.eq(vim.wo[winid].statuscolumn, '', 'settings row updates the window')

  local reset_row
  for index, line in ipairs(sidebar.build()) do
    if line:find('Reset Settings', 1, true) then
      reset_row = index
      break
    end
  end
  test.ok(reset_row ~= nil, 'Reset Settings row exists')
  vim.api.nvim_win_set_cursor(winid, { reset_row, 4 })
  maps['<CR>']()
  test.eq(config.get().reference.sidebar.relative_numbers, true, 'reset restores the default')
  test.ok(vim.wo[winid].statuscolumn ~= '', 'reset updates the window')

  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('resources open in a float and q returns to the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local origin = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Image backend setup', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'image backend resource row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local guide = new_float(before)
  test.ok(guide ~= nil, 'guide opens in a float')
  test.eq(sidebar.is_open(), true, 'sidebar survives resource activation')
  test.eq(vim.api.nvim_get_current_win(), guide, 'guide float takes focus')
  local guide_buf = vim.api.nvim_win_get_buf(guide)
  test.eq(vim.api.nvim_buf_get_name(guide_buf), 'strdl://image-backend',
    'image backend guide is shown in the float')
  test.eq(vim.api.nvim_get_current_win(), guide, 'code window keeps its buffer')
  local returned = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(guide_buf, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      returned = true
      break
    end
  end
  test.eq(returned, true, 'guide has a q close mapping')
  test.eq(vim.api.nvim_win_is_valid(guide), false, 'q closes the guide float')
  test.eq(vim.api.nvim_get_current_win(), winid, 'q returns focus to the sidebar')
  test.eq(vim.api.nvim_get_current_win() ~= origin, true, 'code window was not repurposed')
  test.eq(sidebar.is_open(), true, 'sidebar remains open after returning')
  sidebar.close()
end)

test.run('Info and health opens the info report in a guide float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Info and health', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'info resource row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local guide = new_float(before)
  test.ok(guide ~= nil, 'info opens a guide float')
  if guide then
    local bufnr = vim.api.nvim_win_get_buf(guide)
    test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://sidebar/info',
      'info report is shown in the sidebar guide')
    test.eq(vim.fn.bufnr('strdl://info'), -1, 'Enter does not open the info scratch buffer')
    local guide_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    test.eq(guide_lines[1], 'strdl.nvim info', 'report title is shown in the float')
    test.eq(contains(guide_lines, 'runtime:'), true, 'runtime state is part of the guide')
    test.eq(contains(guide_lines, 'Press q or <Esc>'), true,
      'guide shows the return hint')
    test.eq(vim.api.nvim_get_current_win(), guide, 'guide float takes focus')
    sidebar_keymap(bufnr)['q']()
    test.eq(vim.api.nvim_win_is_valid(guide), false, 'q closes the info guide')
    test.eq(vim.api.nvim_get_current_win(), winid, 'q returns focus to the sidebar')
  end
  sidebar.close()
end)

test.run('Dashboard opens the dashboard report in a guide float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Dashboard', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'dashboard resource row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  local dashboard_buffer_before = vim.fn.bufnr('strdl://dashboard')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local guide = new_float(before)
  test.ok(guide ~= nil, 'dashboard opens a guide float')
  if guide then
    local bufnr = vim.api.nvim_win_get_buf(guide)
    test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://sidebar/dashboard',
      'dashboard report is shown in the sidebar guide')
    test.eq(vim.fn.bufnr('strdl://dashboard'), dashboard_buffer_before,
      'Enter does not open the dashboard scratch buffer')
    local guide_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    test.eq(guide_lines[1], 'strdl.nvim dashboard', 'report title is shown in the float')
    test.eq(contains(guide_lines, 'Session:'), true, 'session state is part of the guide')
    test.eq(contains(guide_lines, 'Press q or <Esc>'), true,
      'guide shows the return hint')
    test.eq(vim.api.nvim_get_current_win(), guide, 'guide float takes focus')
    sidebar_keymap(bufnr)['q']()
    test.eq(vim.api.nvim_win_is_valid(guide), false, 'q closes the dashboard guide')
    test.eq(vim.api.nvim_get_current_win(), winid, 'q returns focus to the sidebar')
  end
  sidebar.close()
end)

test.run('Tutorial opens the cheatsheet in a guide float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Tutorial', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'tutorial resource row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  local tutorial_buffer_before = vim.fn.bufnr('strdl://tutorial')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local guide = new_float(before)
  test.ok(guide ~= nil, 'tutorial opens a guide float')
  if guide then
    local bufnr = vim.api.nvim_win_get_buf(guide)
    test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://sidebar/tutorial',
      'tutorial is shown in the sidebar guide')
    test.eq(vim.fn.bufnr('strdl://tutorial'), tutorial_buffer_before,
      'Enter does not open the tutorial scratch buffer')
    local guide_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    test.eq(guide_lines[1], 'strdl.nvim cheatsheet', 'cheatsheet title is shown in the float')
    test.eq(contains(guide_lines, ':StrdlEnableAudio'), true, 'audio consent is part of the guide')
    test.eq(contains(guide_lines, ':StrdlGo'), true, 'full first set is part of the guide')
    test.eq(contains(guide_lines, '<leader>sg'), true, 'first-set shortcut is part of the guide')
    test.eq(contains(guide_lines, 'Press q or <Esc>'), true,
      'guide shows the return hint')
    test.eq(vim.api.nvim_get_current_win(), guide, 'guide float takes focus')
    sidebar_keymap(bufnr)['q']()
    test.eq(vim.api.nvim_win_is_valid(guide), false, 'q closes the tutorial guide')
    test.eq(vim.api.nvim_get_current_win(), winid, 'q returns focus to the sidebar')
  end
  sidebar.close()
end)

test.run('guide floats stay left of the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local screen = vim.fn.win_screenpos(winid)
  local sidebar_col = type(screen) == 'table' and screen[2] or 0
  test.ok(sidebar_col > 20, 'sidebar occupies the right of the screen')

  for _, label in ipairs({ 'Inline visuals', 'Image backend setup', 'Info and health', 'Dashboard' }) do
    local lines = sidebar.build()
    local row
    for index, line in ipairs(lines) do
      if line:find(label, 1, true) then
        row = index
        break
      end
    end
    test.ok(row ~= nil, label .. ' row is available')
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { row, 4 })
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
      if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
        mapping.callback()
        break
      end
    end
    local guide = new_float(before)
    test.ok(guide ~= nil, label .. ' opens a guide float')
    if guide then
      local cfg = vim.api.nvim_win_get_config(guide)
      test.eq(cfg.relative, 'editor', label .. ' is placed in editor coordinates')
      test.ok(cfg.col + cfg.width <= sidebar_col, label .. ' does not cover the sidebar')
      test.eq(vim.api.nvim_get_current_win(), guide, label .. ' takes focus')
      vim.api.nvim_win_close(guide, true)
    end
  end
  sidebar.close()
end)

test.run('visual guide floats highlight titles, steps and technical tokens', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')

  for _, case in ipairs({
    {
      label = 'Image backend setup', name = 'strdl://image-backend',
      title = 'strdl.nvim inline image backend',
      tokens = {
        '1.', '2.', '3.', '4.', '5.', ':checkhealth', ':StrdlEval',
        '"vim.ui.img"', '_pianoroll', '_animate', 'q', '<Esc>',
      },
    },
    {
      label = 'Inline visuals', name = 'strdl://visuals',
      title = 'strdl.nvim inline visuals',
      tokens = {
        '_pianoroll', '_punchcard', '_spiral', '_pitchwheel', '_scope',
        '_spectrum', '_animate', '<Esc>',
      },
    },
    {
      label = 'Info and health', name = 'strdl://sidebar/info',
      title = 'strdl.nvim info',
      tokens = { 'q', '<Esc>' },
    },
    {
      label = 'Dashboard', name = 'strdl://sidebar/dashboard',
      title = 'strdl.nvim dashboard',
      tokens = { ':StrdlStart', 'q', '<Esc>' },
    },
    {
      label = 'Tutorial', name = 'strdl://sidebar/tutorial',
      title = 'strdl.nvim cheatsheet',
      tokens = {
        ':StrdlGo', '<leader>sg',
        '<leader>sE', '<leader>se', '<leader>sH', ':StrdlMetadata', '<leader>sM',
        'q', '<Esc>',
      },
    },
  }) do
    local lines = sidebar.build()
    local row
    for index, line in ipairs(lines) do
      if line:find(case.label, 1, true) then
        row = index
        break
      end
    end
    test.ok(row ~= nil, case.label .. ' row is available')
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { row, 4 })
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
      if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
        mapping.callback()
        break
      end
    end
    local guide = new_float(before)
    test.ok(guide ~= nil, case.label .. ' opens a guide float')
    if guide then
      local bufnr = vim.api.nvim_win_get_buf(guide)
      test.eq(vim.api.nvim_buf_get_name(bufnr), case.name, case.label .. ' guide is shown')
      local title_rows, title = {}, {}
      local texts = {}
      for _, mark in ipairs(guide_marks(bufnr)) do
        if mark.group == 'StrdlHoverTitle' then
          title_rows[mark.row] = mark.text
        else
          texts[#texts + 1] = mark.text
        end
      end
      for row = 0, #title_rows do
        if title_rows[row] then
          title[#title + 1] = title_rows[row]
        end
      end
      test.eq(table.concat(title, ' '), case.title, case.label .. ' title is coloured')
      test.ok(#title >= 1, case.label .. ' has a coloured title')
      for _, token in ipairs(case.tokens) do
        test.eq(vim.tbl_contains(texts, token), true, case.label .. ' colours ' .. token)
      end
      if case.label == 'Tutorial' then
        test.eq(vim.tbl_contains(texts, '<leader>'), false,
          'leader shortcuts are coloured whole, not the prefix alone')
      end
      if case.label == 'Image backend setup' then
        -- A narrow float can wrap the config key mid-token; its coloured span
        -- must still start with the config path.
        local key_coloured = false
        for _, text in ipairs(texts) do
          if text:find('visual.inline.', 1, true) then
            key_coloured = true
          end
        end
        test.eq(key_coloured, true, case.label .. ' colours the config key')
      end
      test.eq(vim.tbl_contains(texts, 'Visual frames are image-only'), false,
        case.label .. ' keeps prose plain')
      vim.api.nvim_win_close(guide, true)
    end
  end
  sidebar.close()
end)

test.run('sidebar floats colour key hints and owned prompt titles', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  local sidebar_buf = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  --- Collect the `StrdlConsoleKey` texts of a float buffer.
  ---@param bufnr bufnr Float buffer to inspect.
  ---@return string[] Highlighted key labels.
  ---@private
  local function key_texts(bufnr)
    local found = {}
    for _, mark in ipairs(guide_marks(bufnr)) do
      if mark.group == 'StrdlConsoleKey' then
        found[#found + 1] = mark.text
      end
    end
    return found
  end

  sidebar.set_section('sounds')
  press_sound(winid, sidebar_buf, 'uzu-drumkit')
  local map_buf = buffer_by_name('strdl://sidebar/sound/map')
  test.ok(map_buf ~= nil, 'map float opens')
  if map_buf then
    local keys = key_texts(map_buf)
    for _, key in ipairs({ 'q', '<Esc>', 'y' }) do
      test.eq(vim.tbl_contains(keys, key), true, 'map float colours ' .. key)
    end
    sidebar_keymap(map_buf)['q']()
  end

  -- Synth rows insert on <CR>; their float opens on hover instead.
  local sine_row = sound_row(sidebar_buf, 'sine')
  test.ok(sine_row ~= nil, 'synth row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { sine_row, 0 })
  sidebar.hover()
  local synth_buf = buffer_by_name('strdl://sidebar/sound/synth')
  test.ok(synth_buf ~= nil, 'synth float opens')
  if synth_buf then
    test.eq(vim.tbl_contains(key_texts(synth_buf), 'y'), true, 'synth float colours y')
    sidebar_keymap(synth_buf)['q']()
  end

  local filter_win = sidebar.open_filter()
  test.ok(type(filter_win) == 'number', 'filter prompt opens')
  local filter_title = vim.api.nvim_win_get_config(filter_win).title
  test.ok(filter_title ~= nil and vim.inspect(filter_title):find('Filter', 1, true) ~= nil,
    'filter prompt names its purpose in the border')
  test.eq(vim.wo[filter_win].winhighlight, 'FloatTitle:StrdlHoverTitle',
    'filter prompt colours its border title')
  sidebar.close_filter(false)

  sidebar.set_section('settings')
  local row
  for index, text in ipairs(vim.api.nvim_buf_get_lines(sidebar_buf, 0, -1, false)) do
    if text:match('^%s*sidebar width%s*: ') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'number setting row is visible')
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar_keymap(sidebar_buf)['<CR>']()
  local input_buf = buffer_by_name('strdl://sidebar/input')
  test.ok(input_buf ~= nil, 'setting input float opens')
  local input_win = input_buf and vim.fn.win_findbuf(input_buf)[1] or nil
  test.ok(type(input_win) == 'number', 'setting input float has a window')
  test.eq(vim.wo[input_win].winhighlight, 'FloatTitle:StrdlHoverTitle',
    'input prompt colours its border title')
  press_input('<Esc>')

  sidebar.close()
end)

test.run('Help reference opens the in-editor help without E149', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Help reference', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'help reference row is available')

  -- Use an isolated doc copy so on-demand helptags never touch the checkout.
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir .. '/doc', 'p')
  local doc_path = temp_dir .. '/doc/strdl.txt'
  vim.fn.writefile(vim.fn.readfile(root .. '/doc/strdl.txt'), doc_path)
  local original_rtp = vim.o.runtimepath
  vim.o.runtimepath = temp_dir .. ',' .. original_rtp
  local original_runtime_file = vim.api.nvim_get_runtime_file
  rawset(vim.api, 'nvim_get_runtime_file', function(name, all)
    if name == 'doc/strdl.txt' then
      return { doc_path }
    end
    return original_runtime_file(name, all)
  end)

  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local failure
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      local ok, err = pcall(mapping.callback)
      if not ok then failure = err end
      break
    end
  end
  vim.api.nvim_get_runtime_file = original_runtime_file
  vim.o.runtimepath = original_rtp
  test.eq(failure, nil, 'help reference opens without an error')
  local help_win = new_float(before)
  test.ok(help_win ~= nil, 'help reference opens a help window')
  if help_win then
    local buf = vim.api.nvim_win_get_buf(help_win)
    -- macOS reports /var/... paths while Neovim resolves them to
    -- /private/var/... in buffer names.
    test.eq(vim.fn.resolve(vim.api.nvim_buf_get_name(buf)), vim.fn.resolve(doc_path),
      'the in-editor reference is shown')
    test.eq(vim.bo[buf].buftype, 'help', 'the reference opens as a help buffer')
    vim.api.nvim_win_close(help_win, true)
  end
  vim.fn.delete(temp_dir, 'rf')
  sidebar.close()
end)

test.run('s and S open Help reference in a vertical help split', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('Help reference', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'help reference row is available')

  -- Use an isolated doc copy so on-demand helptags never touch the checkout.
  local temp_dir = vim.fn.tempname()
  vim.fn.mkdir(temp_dir .. '/doc', 'p')
  local doc_path = temp_dir .. '/doc/strdl.txt'
  vim.fn.writefile(vim.fn.readfile(root .. '/doc/strdl.txt'), doc_path)
  local original_rtp = vim.o.runtimepath
  vim.o.runtimepath = temp_dir .. ',' .. original_rtp
  local original_runtime_file = vim.api.nvim_get_runtime_file
  rawset(vim.api, 'nvim_get_runtime_file', function(name, all)
    if name == 'doc/strdl.txt' then
      return { doc_path }
    end
    return original_runtime_file(name, all)
  end)

  local sidebar_width = vim.api.nvim_win_get_width(winid)
  for _, key in ipairs({ 's', 'S' }) do
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { row, 4 })
    sidebar_key(bufnr, key)

    local split_win = new_float(before)
    test.ok(split_win ~= nil, key .. ' opens a new window')
    if split_win then
      test.eq(vim.api.nvim_win_get_config(split_win).relative, '',
        key .. ' opens a normal split, not a float')
      local buf = vim.api.nvim_win_get_buf(split_win)
      test.eq(vim.fn.resolve(vim.api.nvim_buf_get_name(buf)), vim.fn.resolve(doc_path),
        key .. ' shows the user manual')
      test.eq(vim.bo[buf].buftype, 'help', key .. ' opens a help buffer')
      test.eq(vim.api.nvim_get_current_win(), split_win, key .. ' leaves focus in the split')
      test.eq(vim.api.nvim_win_get_width(winid), sidebar_width,
        key .. ' does not resize the sidebar')
      vim.api.nvim_win_close(split_win, true)
    end
  end

  vim.api.nvim_get_runtime_file = original_runtime_file
  vim.o.runtimepath = original_rtp
  vim.fn.delete(temp_dir, 'rf')
  sidebar.close()
end)

test.run('cursor hover opens only for reference rows', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local header_row, resource_row
  for index, line in ipairs(lines) do
    if line == '## Reference' and not header_row then
      header_row = index
    end
    if line:find('Tutorial', 1, true) and not resource_row then
      resource_row = index
    end
  end
  test.ok(header_row ~= nil, 'section header row is available')
  test.ok(resource_row ~= nil, 'resource row is available')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  --- Assert that cursor movement on a row does not open a hover float.
  ---@param row number 1-based row to move the cursor to.
  ---@private
  local function expect_no_hover(row)
    vim.api.nvim_win_set_cursor(winid, { row, 1 })
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
    local appeared = vim.wait(250, function()
      for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local seen = false
        for _, existing in ipairs(before) do
          if existing == candidate then seen = true end
        end
        if not seen then return true end
      end
      return false
    end, 10)
    test.eq(appeared, false, 'no cursor hover on row ' .. row)
  end

  expect_no_hover(header_row)
  expect_no_hover(resource_row)

  vim.api.nvim_win_set_cursor(winid, { header_row, 1 })
  test.eq(sidebar.hover(), true, 'explicit hover still shows section details')
  sidebar.close()
end)

test.run('< and > move between sidebar sections', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  --- Return the normal-mode mapping callback for a given key.
  --
  -- Accepts `<lt>` as the canonical spelling of `<` so the section-switch
  -- mapping is found regardless of how Neovim records it.
  ---@param lhs string Mapping key.
  ---@return callback|nil The callback, or nil when no mapping exists.
  ---@private
  local function callback_for(lhs)
    local canonical = lhs == '<' and '<lt>' or lhs
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
      if (mapping.lhs == lhs or mapping.lhs == canonical)
        and type(mapping.callback) == 'function' then
        return mapping.callback
      end
    end
    return nil
  end
  local next_section = callback_for('>')
  local previous_section = callback_for('<')
  test.ok(next_section ~= nil, '> is mapped')
  test.ok(previous_section ~= nil, '< is mapped')

  test.eq(sidebar.status().section, 'reference', 'starts on reference')
  next_section = assert(next_section, 'next_section is available')
  next_section()
  test.eq(sidebar.status().section, 'settings', '> moves to settings')
  next_section = assert(next_section, 'next_section is available')
  next_section()
  test.eq(sidebar.status().section, 'export', '> moves to export')
  next_section = assert(next_section, 'next_section is available')
  next_section()
  test.eq(sidebar.status().section, 'patterns', '> wraps to patterns')
  previous_section = assert(previous_section, 'previous_section is available')
  previous_section()
  test.eq(sidebar.status().section, 'export', '< wraps to export')
  previous_section = assert(previous_section, 'previous_section is available')
  previous_section()
  test.eq(sidebar.status().section, 'settings', '< moves backward')
  previous_section = assert(previous_section, 'previous_section is available')
  previous_section()
  test.eq(sidebar.status().section, 'reference', '< keeps wrapping backward')
  sidebar.close()
end)

test.run('? shows the implemented sidebar keybinds in a float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  local before = vim.api.nvim_tabpage_list_wins(0)
  local help_callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '?' and type(mapping.callback) == 'function' then
      help_callback = mapping.callback
    end
  end
  test.ok(help_callback ~= nil, '? is mapped')
  help_callback = assert(help_callback, 'help_callback is available')
  help_callback()
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'help float opens')
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
  test.eq(lines[1], '# StrdlSidebar keys', 'help has a title')
  local has_question, has_split = false, false
  for _, line in ipairs(lines) do
    if line:find('?', 1, true) and line:find('key', 1, true) then has_question = true end
    if line:find('S', 1, true) and line:find('split', 1, true) then has_split = true end
  end
  test.eq(has_question, true, 'help lists ?')
  test.eq(has_split, true, 'help lists S')
  local float_buf = vim.api.nvim_win_get_buf(float)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_fields']
  test.ok(ns ~= nil, 'float field namespace exists')
  local coloured = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(float_buf, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlConsoleKey' then
      coloured[#coloured + 1] = lines[mark[2] + 1]:sub(mark[3] + 1, mark[4].end_col)
    end
  end
  for _, key in ipairs({ '<count>j/k', '<Tab>', 's/S', '?', 'q', '<Esc>' }) do
    test.eq(vim.tbl_contains(coloured, key), true, key .. ' is coloured in the help float')
  end
  test.eq(vim.tbl_contains(coloured, '1-5'), false, 'digit tab keys are gone from the help')
  test.eq(vim.tbl_contains(coloured, 'open'), false, 'help descriptions stay plain')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(float_buf, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_win_is_valid(float), false, 'help closes with q')
  test.eq(vim.api.nvim_get_current_win(), winid, 'focus returns to the sidebar')
  sidebar.close()
end)

test.run('S opens the pattern under the cursor in a vertical split', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/pattern.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { pattern_path } end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('pattern.strudel', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = #vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'S' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(#vim.api.nvim_tabpage_list_wins(0), before + 1, 'a split window opens')
  test.eq(vim.api.nvim_buf_get_name(0):find('pattern.strudel', 1, true) ~= nil, true,
    'pattern is shown in the new window')
  test.eq(sidebar.is_open(), true, 'sidebar stays open')

  sidebar.close()
  local current = vim.api.nvim_get_current_buf()
  vim.cmd('enew')
  if vim.api.nvim_buf_is_valid(current) and current ~= vim.api.nvim_get_current_buf() then
    vim.api.nvim_buf_delete(current, { force = true })
  end
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  os.remove(pattern_path)
end)

test.run('S never resizes the sidebar after it is widened', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/pattern.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { pattern_path } end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local code_win = vim.api.nvim_get_current_win()
  local before = {}
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    before[win] = true
  end

  -- A mouse drag can widen the sidebar. Splitting the code area must respect
  -- that width instead of shrinking the sidebar behind the user.
  sidebar.resize(50)
  local sidebar_width = vim.api.nvim_win_get_width(winid)
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('pattern.strudel', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'S' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end

  local split_win
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not before[win] and vim.api.nvim_win_get_config(win).relative == '' then
      split_win = win
    end
  end
  test.ok(split_win ~= nil, 'S opens a new split window')
  test.eq(vim.api.nvim_win_get_width(winid), sidebar_width,
    'the sidebar keeps its width after S')
  test.eq(sidebar.status().width, sidebar_width,
    'the tracked sidebar width is unchanged after S')
  test.ok(vim.api.nvim_win_get_width(code_win) >= 1,
    'the original code window still exists after the split')

  sidebar.close()
  if split_win and vim.api.nvim_win_is_valid(split_win) then
    vim.api.nvim_win_close(split_win, true)
  end
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  os.remove(pattern_path)
end)

test.run('S opens resource scratch buffers in a vertical split', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')

  for _, case in ipairs({
    { label = 'Dashboard', name = 'strdl://dashboard' },
    { label = 'Info and health', name = 'strdl://info' },
    { label = 'Tutorial', name = 'strdl://tutorial' },
  }) do
    local lines = sidebar.build()
    local row
    for index, line in ipairs(lines) do
      if line:find(case.label, 1, true) then
        row = index
        break
      end
    end
    test.ok(row ~= nil, case.label .. ' row is available')
    local width = vim.api.nvim_win_get_width(winid)
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { row, 4 })
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
      if mapping.lhs == 'S' and type(mapping.callback) == 'function' then
        mapping.callback()
        break
      end
    end
    local split
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, window in ipairs(before) do
        if window == candidate then
          seen = true
        end
      end
      if not seen and vim.api.nvim_win_get_config(candidate).relative == '' then
        split = candidate
      end
    end
    test.ok(split ~= nil, case.label .. ' opens in a vertical split')
    if split then
      test.eq(vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(split)), case.name,
        case.label .. ' scratch buffer is shown in the split')
      test.eq(vim.api.nvim_win_get_width(winid), width,
        case.label .. ' does not resize the sidebar')
      vim.api.nvim_win_close(split, true)
    end
  end
  sidebar.close()
end)

test.run('keybind help stays open on the cursor event from entering the float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  vim.api.nvim_set_current_win(winid)
  local before = vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '?' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'help float opens')
  local float_buf = vim.api.nvim_win_get_buf(float)
  -- Entering the float fires CursorMoved at the initial position; it must not
  -- dismiss the help before the operator can read it (S001-open).
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = float_buf })
  test.eq(vim.api.nvim_win_is_valid(float), true, 'initial cursor event keeps the help float open')
  sidebar.close()
end)

test.run('keybind help closes on cursor movement', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  vim.api.nvim_set_current_win(winid)
  local before = vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '?' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'help float opens')
  local float_buf = vim.api.nvim_win_get_buf(float)
  vim.api.nvim_win_set_cursor(float, { 2, 0 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = float_buf })
  test.eq(vim.api.nvim_win_is_valid(float), false, 'cursor movement closes the help float')
  test.eq(sidebar.is_open(), true, 'sidebar remains open')
  sidebar.close()
end)

test.run('reference floats do not orphan a word between two lines', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local original_columns = vim.o.columns
  vim.o.columns = 70
  local before = vim.api.nvim_tabpage_list_wins(0)
  sidebar.detail('fmdecay')
  local float
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not vim.tbl_contains(before, win) then
      float = win
    end
  end
  test.ok(float ~= nil, 'detail float opens')
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('is reached', 1, true) ~= nil,
    'is and reached stay on the same float row')
  test.eq(joined:find('level is\n', 1, true), nil,
    'no break immediately before reached')
  local in_examples = false
  for _, line in ipairs(lines) do
    if line == '## Examples' then
      in_examples = true
    end
    local word = line:match('^%s*(%S+)%s*$')
    if not in_examples then
      test.eq(word ~= nil, false, 'no single-word prose row: ' .. line)
    end
  end
  if float and vim.api.nvim_win_is_valid(float) then
    vim.api.nvim_win_close(float, true)
  end

  -- fm's upstream JSDoc wraps sentences mid-line; the generated data must
  -- join them and the float must not reintroduce a break or stray space.
  local fm_before = vim.api.nvim_tabpage_list_wins(0)
  sidebar.detail('fm')
  local fm_float
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not vim.tbl_contains(fm_before, win) then
      fm_float = win
    end
  end
  test.ok(fm_float ~= nil, 'fm detail float opens')
  local fm_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(fm_float), 0, -1, false)
  local fm_joined = table.concat(fm_lines, '\n')
  test.ok(fm_joined:find('synth. Controls', 1, true) ~= nil,
    'fm first paragraph is not broken at the source wrap')
  for _, line in ipairs(fm_lines) do
    -- The title pads tags to the right and examples indent code; check prose.
    if not line:match('^#') and not line:match('^%s') then
      test.eq(line:find('  ', 1, true), nil, 'no doubled space in fm float: ' .. line)
    end
  end
  vim.api.nvim_win_close(fm_float, true)

  vim.o.columns = original_columns
  sidebar.shutdown()
  reference.setup({ path = fixture })
end)

test.run('settings advisory counters render one per line', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'settings' })
  local lines = sidebar.build()
  local eval_line, frame_line, event_line
  for _, line in ipairs(lines) do
    if line:match('^%s+eval: ') then eval_line = line end
    if line:match('^%s+frame: ') then frame_line = line end
    if line:match('^%s+event: ') then event_line = line end
  end
  test.ok(eval_line ~= nil, 'eval counter has its own line')
  test.ok(frame_line ~= nil, 'frame counter has its own line')
  test.ok(event_line ~= nil, 'event counter has its own line')
  test.eq(eval_line and eval_line:find('frame:', 1, true), nil, 'eval line holds no other counter')
  test.eq(frame_line and frame_line:find('eval:', 1, true), nil, 'frame line holds no other counter')
  sidebar.shutdown()
end)

test.run('<S-Tab> moves to the previous sidebar section', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local previous
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<S-Tab>' and type(mapping.callback) == 'function' then
      previous = mapping.callback
    end
  end
  test.ok(previous ~= nil, '<S-Tab> is mapped')
  previous = assert(previous, 'previous is available')
  previous()
  test.eq(sidebar.status().section, 'sounds', '<S-Tab> moves backward from reference')
  previous = assert(previous, 'previous is available')
  previous()
  test.eq(sidebar.status().section, 'patterns', '<S-Tab> keeps moving backward')
  previous = assert(previous, 'previous is available')
  previous()
  test.eq(sidebar.status().section, 'export', '<S-Tab> wraps at the first section')
  sidebar.close()
end)

test.run('default width fits five tabs on one row with a separator', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  test.eq(config.get().reference.sidebar.width, 54, 'default width is unchanged')
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local lines = sidebar.build()
  test.eq(sidebar.status().width, 54, 'sidebar uses the config default width')
  local header = lines[1] or ''
  test.ok(header ~= '', 'tab row is rendered')
  test.ok(vim.fn.strdisplaywidth(header) <= 54, 'tab row fits the default width')
  for _, name in ipairs({ 'Patterns', 'Sounds', 'Reference', 'Settings', 'Export' }) do
    test.ok(header:find(name, 1, true), name .. ' is present in the tab header')
  end
  local separator = lines[2] or ''
  test.ok(separator:match('^[─-]+$') ~= nil, 'second line is a separator')
  test.ok(vim.fn.strdisplaywidth(separator) >= vim.fn.strdisplaywidth(header),
    'separator spans the tab row')
  sidebar.shutdown()
end)

test.run('minimum width keeps tab titles and method rows unwrapped', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  test.eq(config.setup({ config_version = 1, reference = { sidebar = { width = 20 } } }), false,
    'width below the readable minimum is rejected')
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 20, default_section = 'reference' })
  expand_reference_categories()
  test.eq(sidebar.status().width, 36, 'setup clamps to the readable minimum')
  local lines = sidebar.build()
  local joined = (lines[1] or '') .. '|' .. (lines[2] or '')
  for _, name in ipairs({ 'Patterns', 'Sounds', 'Reference', 'Settings', 'Export' }) do
    test.eq(joined:find(name, 1, true) ~= nil, true, name .. ' stays whole in the wrapped header')
  end
  test.eq(joined:find('[Reference]', 1, true) ~= nil, true,
    'the active tab keeps its brackets across the wrap')
  test.ok(vim.fn.strdisplaywidth(lines[1]) <= 36, 'first tab row fits the minimum width')
  test.ok(vim.fn.strdisplaywidth(lines[2]) <= 36, 'second tab row fits the minimum width')
  test.ok((lines[3] or ''):match('^[─-]+$') ~= nil, 'separator follows the wrapped header')
  local method_rows = 0
  for index, line in ipairs(lines) do
    if line:find('^    %S+ ') then
      method_rows = method_rows + 1
      test.ok(vim.fn.strdisplaywidth(line) <= 36, 'method row ' .. index .. ' fits without wrapping')
    end
  end
  test.ok(method_rows > 0, 'single-column methods render at the minimum width')
  sidebar.shutdown()
end)

test.run('wrapped tab rows stay clickable and confirmable', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 36, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened at the minimum width')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local row, col
  for index = 1, 2 do
    local found = lines[index] and lines[index]:find('Settings', 1, true)
    if found then
      row, col = index, found - 1
    end
  end
  test.ok(row ~= nil and row > 1, 'a tab title lives on the second header row')
  vim.api.nvim_win_set_cursor(winid, { row, col })
  sidebar_keymap(bufnr)['<CR>']()
  test.eq(sidebar.status().section, 'settings', '<CR> on the wrapped row switches section')
  sidebar.close()
end)

test.run('header tab row stays centered as the sidebar widens', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  -- Five tabs need 51 columns to share a single row, so that width is the
  -- unpadded baseline for the centering comparison at 72 columns.
  sidebar.setup({ enable = true, width = 51, default_section = 'settings' })
  local narrow_row = sidebar.build()[1]
  test.eq(#narrow_row, 51, 'tab row fills the narrow header with no padding')

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 72, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened at the wider width')
  local lines = sidebar.build()
  local pad = #lines[1] - #narrow_row
  local right = 72 - #lines[1]
  test.ok(math.abs(pad - right) <= 1, 'tab row is centered in the wider header')
  test.eq(pad, 10, 'the wider header adds ten columns of left padding')
  test.eq(lines[1]:sub(-#narrow_row), narrow_row, 'centered row keeps the same tabs and spacing')
  test.eq(vim.fn.strdisplaywidth(lines[2]), 72, 'separator spans the wider header')

  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local selected
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, 1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarTab' then
      selected = mark
      break
    end
  end
  test.ok(selected ~= nil, 'active tab highlight is present')
  if selected then
    test.eq(lines[1]:sub(selected[3] + 1, selected[4].end_col), '[Settings]',
      'active tab highlight follows the centered tab')
  end
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('sidebar footer stays pinned at the bottom with the help hint', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local help = string.rep(' ', 35) .. ' Press ? for help'
  local buffer_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(not contains(buffer_lines, help), 'content does not end with a footer text row')

  local footer_win, footer_buf
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local candidate_buf = vim.api.nvim_win_get_buf(candidate)
    if candidate ~= winid and candidate_buf ~= bufnr then
      local lines = vim.api.nvim_buf_get_lines(candidate_buf, 0, -1, false)
      if lines[#lines] == help then
        footer_win, footer_buf = candidate, candidate_buf
      end
    end
  end
  test.ok(footer_win ~= nil, 'pinned footer overlay opens')
  local cfg = vim.api.nvim_win_get_config(footer_win)
  test.eq(cfg.relative, 'editor', 'footer is an editor overlay')
  test.eq(cfg.height, 2, 'footer holds the separator and text')
  local screen = vim.fn.win_screenpos(winid)
  test.eq(cfg.row, screen[1] - 1 + vim.api.nvim_win_get_height(winid) - 2,
    'footer is pinned to the bottom of the sidebar')
  local lines = vim.api.nvim_buf_get_lines(footer_buf, 0, -1, false)
  test.ok(lines[1]:match('^[─-]+$') ~= nil, 'footer overlay shows the separator')
  test.eq(lines[2], help, 'footer overlay shows the right-aligned help hint')
  test.eq(#lines[2], 52, 'footer text ends at the sidebar width')
  test.ok(lines[2]:sub(1, 35):match('^ +$') ~= nil, 'padding is on the left')
  test.ok(#lines[1] >= 52, 'footer separator spans the sidebar width')
  test.eq(contains(lines, 'Reset Settings'), false, 'footer has no Reset Settings button')
  local help_hl = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarFooter' })
  test.eq(help_hl.link, 'Comment', 'footer text follows the theme Comment group')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local marks = vim.api.nvim_buf_get_extmarks(footer_buf, ns, 0, -1, { details = true })
  test.eq(#marks, 2, 'footer has separator and help extmarks')
  local help_mark, rule_mark
  for _, mark in ipairs(marks) do
    if mark[4].hl_group == 'StrdlSidebarFooter' then help_mark = mark end
    if mark[4].hl_group == 'StrdlSidebarSeparator' then rule_mark = mark end
  end
  test.ok(help_mark ~= nil and help_mark[2] == 1, 'help text is highlighted')
  test.eq(help_mark[3], 35, 'highlight starts at the first visible character')
  test.eq(help_mark[4].end_col, 52, 'highlight ends at the right edge')
  test.ok(rule_mark ~= nil and rule_mark[2] == 0, 'footer rule is highlighted')
  test.eq(vim.fn.strdisplaywidth(lines[1]:sub(1, rule_mark[4].end_col)), 52,
    'footer rule spans the sidebar width')
  local mouse_handler = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(footer_buf, 'n')) do
    if mapping.lhs == '<LeftMouse>' then mouse_handler = true end
  end
  test.eq(mouse_handler, false, 'footer has no click handler')

  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { vim.api.nvim_buf_line_count(bufnr), 0 })
  vim.api.nvim_exec_autocmds('WinScrolled', { pattern = tostring(winid) })
  test.eq(vim.api.nvim_win_is_valid(footer_win), true, 'footer stays open while scrolling')
  test.eq(vim.api.nvim_win_get_config(footer_win).row, cfg.row, 'footer stays at the bottom')
  sidebar.close()
  test.eq(vim.api.nvim_win_is_valid(footer_win), false, 'footer closes with the sidebar')
  test.eq(vim.api.nvim_buf_is_valid(footer_buf), false, 'footer scratch buffer is cleaned up')
end)

test.run('pinned footer keeps the help hint at every sidebar height', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local content = vim.api.nvim_win_get_buf(winid)
  local original_height = vim.api.nvim_win_get_height(winid)
  local help = string.rep(' ', 35) .. ' Press ? for help'

  --- Find the pinned footer overlay and its rendered rows.
  ---@return number|nil Footer window id.
  ---@return number|nil Footer buffer id.
  ---@return table|nil Footer rows.
  ---@private
  local function pinned_footer()
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local candidate_buf = vim.api.nvim_win_get_buf(candidate)
      if candidate ~= winid and candidate_buf ~= content then
        local lines = vim.api.nvim_buf_get_lines(candidate_buf, 0, -1, false)
        if contains(lines, 'Press ? for help') then
          return candidate, candidate_buf, lines
        end
      end
    end
    return nil, nil, nil
  end

  for _, height in ipairs({ 2, 3, 4, 6, 12, 24 }) do
    set_win_height(winid, height)
    sidebar.refresh()
    local footer_win, footer_buf, lines = pinned_footer()
    test.ok(footer_win ~= nil, 'pinned footer exists at height ' .. height)
    if footer_win then
      test.eq(contains(lines, help), true, 'help hint stays visible at height ' .. height)
      test.eq(contains(lines, 'Reset Settings'), false, 'no reset button at height ' .. height)
      local actual = vim.api.nvim_win_get_height(winid)
      local cfg = vim.api.nvim_win_get_config(footer_win)
      test.ok(cfg.height <= math.max(1, actual - 1), 'footer leaves content space at height ' .. height)
      local screen = vim.fn.win_screenpos(winid)
      test.eq(cfg.row + cfg.height, screen[1] - 1 + actual,
        'footer bottom stays aligned with the sidebar at height ' .. height)
      test.ok(type(footer_buf) == 'number', 'footer has a scratch buffer at height ' .. height)
    end
  end

  set_win_height(winid, 8)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { vim.api.nvim_buf_line_count(content), 0 })
  vim.api.nvim_exec_autocmds('WinScrolled', { pattern = tostring(winid) })
  local footer_win, footer_buf, lines = pinned_footer()
  test.ok(footer_win ~= nil and contains(lines, help), 'help hint survives scrolling')

  -- Reset is still offered once, at the bottom of the Settings section.
  local content_lines = vim.api.nvim_buf_get_lines(content, 0, -1, false)
  local reset = string.rep(' ', sidebar.content_width() - #'Reset Settings') .. 'Reset Settings'
  test.eq(contains(content_lines, reset), true, 'Reset Settings is in the settings section')

  set_win_height(winid, math.max(original_height, 24))
  sidebar.refresh()
  sidebar.close()
  sidebar.shutdown()
  config.setup({ config_version = 1 })
end)

test.run('pinned header keeps the tab row, Current section and separator while scrolling', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  -- The overlay height is clamped by the window height; make it deterministic
  -- rather than inheriting a short split left by an earlier test.
  set_win_height(winid, 24)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local header
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if candidate ~= winid and vim.api.nvim_win_get_buf(candidate) == bufnr then
      header = candidate
    end
  end
  test.ok(header ~= nil, 'pinned header overlay opens')
  test.eq(vim.api.nvim_win_get_config(header).relative, 'editor', 'header is an editor overlay')
  local built = sidebar.build()
  local reference_row
  for index, line in ipairs(built) do
    if line == '## Reference' then
      reference_row = index
      break
    end
  end
  test.ok(reference_row ~= nil, 'reference section is rendered')
  test.ok(built[reference_row - 1]:match('^[─-]+$') ~= nil,
    'Reference follows its closing separator with no blank row')
  local pinned = reference_row - 1
  test.eq(vim.api.nvim_win_get_height(header), pinned,
    'header pins the tab row, Current section and its separator')
  local top = vim.api.nvim_buf_get_lines(bufnr, 0, pinned, false)
  test.eq(top[1], built[1], 'overlay displays the exact tab row')
  test.ok(top[2]:match('^[─-]+$') ~= nil, 'overlay displays the ─ separator below the tab row')
  test.eq(contains(top, '## Current'), true, 'overlay pins the Current section')
  test.ok(top[#top]:match('^[─-]+$') ~= nil, 'a second separator closes the pinned block')
  test.eq(contains(top, '## Reference'), false, 'the catalogue starts below the pinned block')
  test.eq(vim.api.nvim_win_get_cursor(header)[1], 1, 'overlay is pinned to the first line')

  -- The selector is the same buffer extmark, not a re-rendered copy.
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local selected_tab = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, 1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarTab' then
      selected_tab = true
    end
  end
  test.eq(selected_tab, true, 'selected tab keeps its original highlight')

  -- A click inside the overlay uses the normal sidebar mouse mapping.
  local tab_row, col
  for index, line in ipairs(top) do
    local found = line:find('Settings', 1, true)
    if found then
      tab_row, col = index, found - 1
      break
    end
  end
  test.ok(tab_row ~= nil and col ~= nil, 'Settings tab is pinned in the overlay')
  local callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      callback = mapping.callback
    end
  end
  local original_mouse = vim.fn.getmousepos
  rawset(vim.fn, 'getmousepos', function()
    return { winid = header, line = tab_row, column = col }
  end)
  local ok = pcall(callback)
  vim.fn.getmousepos = original_mouse
  test.eq(ok, true, 'click in the overlay runs the sidebar mouse mapping')
  test.eq(sidebar.status().section, 'settings', 'clicking a pinned tab switches section')
  test.ok(vim.api.nvim_win_is_valid(header), 'overlay survives a tab switch')

  vim.api.nvim_set_current_win(winid)
  set_win_height(winid, 8)
  vim.api.nvim_win_set_cursor(winid, { vim.api.nvim_buf_line_count(bufnr), 0 })
  test.ok(vim.fn.line('w0', winid) > 1, 'sidebar scrolled past the buffer header')
  test.ok(vim.api.nvim_win_is_valid(header), 'overlay stays while content scrolls')
  sidebar.close()
  test.eq(vim.api.nvim_win_is_valid(header), false, 'overlay closes with the sidebar')
  test.eq(vim.api.nvim_get_current_win(), code, 'focus returns to the code window')
end)

test.run('pinned Current rows cannot wrap below the overlay', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 54, default_section = 'reference' })
  sidebar.pin('note')
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  test.ok(vim.wo[winid].statuscolumn ~= '', 'relative numbers narrow the content split')
  test.eq(vim.wo[winid].wrap, false, 'content rows never wrap under the pinned overlay')
  local header
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if candidate ~= winid and vim.api.nvim_win_get_buf(candidate) == vim.api.nvim_win_get_buf(winid) then
      header = candidate
    end
  end
  test.ok(header ~= nil, 'pinned header overlay opens')
  local pinned = vim.api.nvim_win_get_height(header)
  test.ok(vim.fn.screenpos(winid, pinned, 0).row <= pinned,
    'the last pinned row stays inside the overlay height')
  sidebar.close()
end)

--- Return the first catalogue folder row after the `## Reference` heading.
---@param lines string[] Rendered sidebar lines.
---@return number|nil 1-based row of the first folder.
---@private
local function first_folder_row(lines)
  local heading
  for index, line in ipairs(lines) do
    if line == '## Reference' then
      heading = index
    elseif heading and line ~= '' then
      return index
    end
  end
  return nil
end

test.run('reference opens with the cursor on the first catalogue folder', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local folder_row = first_folder_row(sidebar.build())
  test.ok(folder_row ~= nil, 'first folder row is rendered')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], folder_row,
    'opening jumps past the pinned header to the first folder')

  -- Switching away and back repeats the jump instead of returning to the tab row.
  test.eq(sidebar.set_section('patterns'), true, 'patterns tab opens')
  test.eq(sidebar.set_section('reference'), true, 'reference tab reopens')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], folder_row,
    'returning to reference jumps to the first folder again')
  sidebar.close()
end)

test.run('navigation steps over the pinned Current row', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local winid = sidebar.open()
  sidebar.pin('note')
  local keymaps = sidebar_keymap(vim.api.nvim_win_get_buf(winid))
  vim.api.nvim_set_current_win(winid)
  local folder_row = first_folder_row(sidebar.build())
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], folder_row, 'cursor starts on the first folder')
  keymaps['k']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 1, '<Up> reaches the tab row, not Current')
  keymaps['k']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 1, 'a second <Up> stays on the tab row')
  keymaps['j']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], folder_row, '<Down> returns to the first folder')
  sidebar.close()
end)

test.run('clicking the pinned overlay never focuses its window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local header
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if candidate ~= winid and vim.api.nvim_win_get_buf(candidate) == bufnr then
      header = candidate
    end
  end
  test.ok(header ~= nil, 'header overlay exists')
  local overlay = vim.api.nvim_win_get_config(header)
  test.eq(overlay.focusable, false, 'overlay cannot take focus')
  test.eq(overlay.mouse, false, 'mouse events pass through the overlay')

  local callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      callback = mapping.callback
    end
  end
  vim.api.nvim_set_current_win(winid)
  local original_mouse = vim.fn.getmousepos
  -- A click on the separator below both tab rows has no tab to switch to; it
  -- must still stay in the real split instead of entering the overlay.
  rawset(vim.fn, 'getmousepos', function()
    return { winid = header, line = 3, column = 1 }
  end)
  local ok = pcall(callback)
  vim.fn.getmousepos = original_mouse
  test.eq(ok, true, 'separator click runs without error')
  test.eq(vim.api.nvim_get_current_win(), winid, 'focus stays in the sidebar split')
  test.eq(vim.api.nvim_win_get_cursor(header)[1], 1, 'overlay stays on the tab row')
  test.eq(vim.api.nvim_win_is_valid(header), true, 'overlay stays open')

  -- Shrink first so the catalogue cannot fit whole; with the taller header a
  -- full-height window would not need to scroll at all.
  set_win_height(winid, 8)
  vim.api.nvim_win_set_cursor(winid, { vim.api.nvim_buf_line_count(bufnr), 0 })
  test.ok(vim.fn.line('w0', winid) > 1, 'content scrolled past the header')
  test.eq(vim.api.nvim_win_get_cursor(header)[1], 1, 'overlay still shows the tab row')
  sidebar.close()
  test.eq(vim.api.nvim_get_current_win(), code, 'focus returns to the code window')
end)

test.run('follow cursor stops its timer without errors', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, follow_cursor = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'follow.strudel')
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")' })
  vim.bo[bufnr].buftype = ''
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_set_current_buf(bufnr)
  sidebar.open()
  vim.api.nvim_win_set_cursor(0, { 1, 1 })

  vim.v.errmsg = ''
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  test.eq(vim.v.errmsg, '', 'first cursor move does not error')
  vim.v.errmsg = ''
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  test.eq(vim.v.errmsg, '', 'stopping a pending follow timer does not error')
  vim.wait(400, function() return false end, 20)

  vim.v.errmsg = ''
  test.eq(sidebar.close(), true, 'close succeeds after a follow update')
  test.eq(vim.v.errmsg, '', 'closing does not leave a timer error')
  sidebar.shutdown()
end)

test.run('mouse clicks switch tabs without re-feeding the click', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local col = lines[1]:find('Sounds', 1, true)
  test.ok(col ~= nil, 'sounds tab is on the header row')

  local original_mouse = vim.fn.getmousepos
  local original_feed = vim.api.nvim_feedkeys
  local fed = false
  rawset(vim.api, 'nvim_feedkeys', function() fed = true end)
  local click
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      click = mapping.callback
    end
  end
  test.ok(click ~= nil, 'left mouse is mapped')

  -- Real getmousepos() uses line/column, not lnum/col.
  rawset(vim.fn, 'getmousepos', function() return { winid = winid, line = 1, column = col } end)
  click = assert(click, 'click is available')
  click()
  test.eq(sidebar.status().section, 'sounds', 'clicking a tab switches the section')
  test.eq(fed, false, 'handled click does not re-feed the mouse key')

  fed = false
  rawset(vim.fn, 'getmousepos', function() return { winid = winid, line = 3, column = 1 } end)
  click = assert(click, 'click is available')
  click()
  test.eq(fed, false, 'a non-tab click does not recurse through feedkeys')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 3, 'a non-tab click moves the cursor')

  vim.fn.getmousepos = original_mouse
  vim.api.nvim_feedkeys = original_feed
  sidebar.close()
end)

test.run('a click in another window moves its cursor while the sidebar is focused', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56 })

  vim.cmd('enew')
  local code = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(0, 0, -1, false, {
    'one', 'two', 'three', 'four', 'five', 'six',
  })
  vim.api.nvim_win_set_cursor(code, { 1, 0 })

  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  test.eq(sidebar.focus(), true, 'sidebar takes the cursor')
  test.eq(vim.api.nvim_get_current_win(), winid, 'cursor is in the sidebar')

  local click
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      click = mapping.callback
    end
  end
  test.ok(click ~= nil, 'left mouse is mapped')

  local original_mouse = vim.fn.getmousepos
  rawset(vim.fn, 'getmousepos', function()
    return { winid = code, line = 4, column = 3 }
  end)
  click = assert(click, 'click is available')
  click()
  vim.fn.getmousepos = original_mouse

  test.eq(vim.api.nvim_get_current_win(), code, 'the clicked window becomes current')
  test.eq(vim.api.nvim_win_get_cursor(code)[1], 4, 'cursor moves to the clicked line')
  test.eq(vim.api.nvim_win_get_cursor(code)[2], 2, 'cursor moves to the clicked column')
  sidebar.close()
end)

test.run('clicking a reference category toggles it like <CR>', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56 })
  expand_reference_categories()
  sidebar.set_section('reference')
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local category_line
  for index, line in ipairs(lines) do
    if line:find('Controls (', 1, true) then
      category_line = index
      break
    end
  end
  test.ok(category_line ~= nil, 'Controls category row is visible')
  test.eq(has_row(lines, 'note'), true, 'category starts expanded')

  local click
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      click = mapping.callback
    end
  end
  test.ok(click ~= nil, 'left mouse is mapped')

  local original_mouse = vim.fn.getmousepos
  rawset(vim.fn, 'getmousepos', function()
    return { winid = winid, line = category_line, column = 1 }
  end)
  click = assert(click, 'click is available')
  click()
  lines = sidebar.build()
  test.eq(has_row(lines, 'note'), false, 'clicking the category collapses it')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], category_line,
    'click leaves the cursor on the category')

  click = assert(click, 'click is available')
  click()
  lines = sidebar.build()
  test.eq(has_row(lines, 'note'), true, 'clicking the category again expands it')

  vim.fn.getmousepos = original_mouse
  sidebar.close()
end)

test.run('git markers use distinct highlight groups', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_systemlist = vim.fn.systemlist
  local base = '/tmp/strdl-git-colors'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/top.strudel', base .. '/new.strdl' } end)
  rawset(vim.fn, 'systemlist', function()
    return { ' M top.strudel', '?? new.strdl' }
  end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'patterns' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'icon namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(winid), ns, 0, -1,
    { details = true })
  local groups = {}
  for _, mark in ipairs(marks) do
    groups[mark[4].hl_group] = true
  end
  test.eq(groups.StrdlGitModified, true, 'modified marker is highlighted')
  test.eq(groups.StrdlGitUntracked, true, 'untracked marker is highlighted')
  test.eq(vim.fn.hlexists('StrdlGitModified'), 1, 'modified highlight group is defined')
  test.eq(vim.fn.hlexists('StrdlGitUntracked'), 1, 'untracked highlight group is defined')

  sidebar.close()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  vim.fn.systemlist = original_systemlist
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('runtime status rows explain their values in the hover float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  vim.api.nvim_set_current_win(winid)

  --- Report whether text contains a substring, ignoring all whitespace.
  --
  -- Hover floats wrap into the space left of the split, so line breaks must
  -- not affect the comparison.
  ---@param content any Text coerced with `tostring`.
  ---@param needle any Substring coerced with `tostring`.
  ---@return boolean True when the whitespace-free texts match.
  ---@private
  local function has(content, needle)
    local flat = tostring(content):gsub('%s+', '')
    return flat:find(tostring(needle):gsub('%s+', ''), 1, true) ~= nil
  end

  --- Hover a rendered row and return the resulting float's lines.
  ---@param needle string Row text matched by substring.
  ---@return string[]|nil Float buffer lines, or nil when no row/float was found.
  ---@private
  local function hover_on_row(needle)
    local target
    for index, line in ipairs(sidebar.build()) do
      if line:find(needle, 1, true) then
        target = index
        break
      end
    end
    test.ok(target ~= nil, 'row found: ' .. needle)
    if not target then
      return nil
    end
    vim.api.nvim_win_set_cursor(winid, { target, 4 })
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.hover_cursor(), true, 'cursor hover opens on ' .. needle)
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then
          seen = true
        end
      end
      if not seen then
        return vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(candidate), 0, -1, false)
      end
    end
    test.ok(false, 'hover float exists')
    return nil
  end

  local lines = hover_on_row('  state: ')
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, '# state'), 'hover titles the status key')
    test.ok(has(content, 'no helper has connected'), 'hover explains the state field')
    test.ok(has(content, 'R refreshes this section'), 'hover marks the row read-only')
  end

  lines = hover_on_row('  StrdlLog')
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, '# StrdlLog'), 'hover titles the event schema')
    test.ok(has(content, 'Required fields: version, event, level, message, session, time'),
      'hover lists the required payload fields')
    test.ok(has(content, 'Optional fields: data'), 'hover lists the optional payload fields')
  end

  -- Settings rows keep their own hover metadata in the same section.
  lines = hover_on_row('  enable: ')
  if lines then
    local content = table.concat(lines, '\n')
    test.ok(has(content, 'Config path: reference.sidebar.enable'),
      'settings hover is unchanged')
    test.ok(has(content, 'Master switch'), 'settings hover keeps its explanation')
  end
  sidebar.close()
end)

test.run('runtime status renders one labeled value per line', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'settings' })
  local lines = sidebar.build()
  for _, key in ipairs({ 'state', 'consent', 'session', 'evaluating', 'pending', 'logs' }) do
    local found = false
    for _, line in ipairs(lines) do
      if line:match('^%s+' .. key .. ': ') then found = true end
    end
    test.eq(found, true, key .. ' has its own labeled line')
  end
  sidebar.shutdown()
end)

test.run('settings live status keys are coloured and event schemas use one line each', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'sidebar namespace exists')
  local coloured = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlConsoleKey' then
      coloured[#coloured + 1] = lines[mark[2] + 1]:sub(mark[3] + 1, mark[4].end_col)
    end
  end
  for _, key in ipairs({ 'state', 'eval', 'frame', 'event' }) do
    test.eq(vim.tbl_contains(coloured, key), true, key .. ' is coloured')
  end

  local names = {}
  for name in pairs(require('strdl.events').schemas() or {}) do
    names[#names + 1] = name
  end
  table.sort(names)
  test.ok(#names > 1, 'several event schemas exist')
  for _, name in ipairs(names) do
    test.eq(contains(lines, '  ' .. name), true, name .. ' has its own line')
    test.eq(vim.tbl_contains(coloured, name), true, name .. ' is coloured')
  end
  test.eq(contains(lines, table.concat(names, ', ')), false,
    'schemas are no longer comma-separated')
  sidebar.close()
end)

test.run('resource and live set keys are coloured', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  --- Return the label strings highlighted by `StrdlConsoleKey` in the sidebar.
  ---@return string[] Highlighted label text in buffer order.
  ---@private
  local function coloured_keys()
    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
    local coloured = {}
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
      if mark[4].hl_group == 'StrdlConsoleKey' then
        coloured[#coloured + 1] = lines[mark[2] + 1]:sub(mark[3] + 1, mark[4].end_col)
      end
    end
    return coloured
  end
  local reference_keys = coloured_keys()
  for _, key in ipairs({
    'Tutorial', 'Dashboard', 'Image backend setup', 'Help reference',
  }) do
    test.eq(vim.tbl_contains(reference_keys, key), true, key .. ' is coloured')
  end
  test.eq(vim.tbl_contains(reference_keys, 'recent evaluations'), false,
    'live status keys are not coloured in the reference tab')
  sidebar.set_section('settings')
  local settings_keys = coloured_keys()
  for _, key in ipairs({ 'state', 'consent', 'recent evaluations' }) do
    test.eq(vim.tbl_contains(settings_keys, key), true, key .. ' is coloured')
  end
  sidebar.close()
end)

test.run('reference category folder icons are green', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  sidebar.filter('')
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.eq(vim.fn.hlexists('StrdlSidebarFolder'), 1, 'folder highlight is defined')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlSidebarFolder' }).link,
    'Directory', 'folder highlight follows the theme Directory group')
  local categories = reference.categories()
  test.ok(#categories > 0, 'fixture has categories')
  local found = 0
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlSidebarFolder' then
      found = found + 1
      local line = lines[mark[2] + 1] or ''
      local labelled = false
      for _, category in ipairs(categories) do
        if line:find(category.name, 1, true) then
          labelled = true
        end
      end
      test.eq(labelled, true, 'green mark sits on a category row')
    end
  end
  test.eq(found, #categories, 'every category folder icon is green')
  sidebar.close()
end)

test.run('active filter row is yellow', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'reference' })
  sidebar.filter('lfo')
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.eq(contains(lines, '  filter: lfo'), true, 'filter row is rendered')
  test.eq(vim.fn.hlexists('StrdlSidebarFilter'), 1, 'filter highlight is defined')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlSidebarFilter' }).link,
    'WarningMsg', 'filter highlight follows the theme WarningMsg group')
  local row
  for index, line in ipairs(lines) do
    if line == '  filter: lfo' then
      row = index
    end
  end
  test.ok(row ~= nil, 'filter row exists')
  local marked = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == row - 1 and mark[4].hl_group == 'StrdlSidebarFilter' then
      marked = true
      test.eq(mark[3], 2, 'yellow starts at the filter label')
      test.eq(mark[4].end_col, 2 + #('filter: lfo'), 'yellow covers the label and query')
    end
  end
  test.eq(marked, true, 'the filter row carries the yellow extmark')
  sidebar.filter('')
  sidebar.close()
end)

test.run('long example content wraps inside the float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local original_lookup = reference.lookup
  local long_example = string.rep('note("c4") ', 24)
  rawset(reference, 'lookup', function(word)
    return { name = word, examples = { long_example } }
  end)

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.example('note'), true, 'example float opens')
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'example float exists')
  local cfg = vim.api.nvim_win_get_config(float)
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
  test.ok(#lines > 1, 'long example is wrapped into multiple lines')
  for _, line in ipairs(lines) do
    test.ok(#line <= cfg.width, 'each line fits the float width')
  end
  test.ok(table.concat(lines, ' '):find('note("c4")', 1, true) ~= nil,
    'example content is preserved')

  reference.lookup = original_lookup
  sidebar.close()
end)

test.run('hover preview wraps long detail lines inside the float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local original_lookup = reference.lookup
  local long_example = string.rep('note("c4") ', 12) .. string.rep('x', 80)
  rawset(reference, 'lookup', function(word)
    return { name = word, examples = { long_example } }
  end)

  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for hover')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens for the long example')
  local hover_win
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then hover_win = candidate end
  end
  test.ok(hover_win ~= nil, 'hover window exists')
  local cfg = vim.api.nvim_win_get_config(hover_win)
  local hover_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(hover_win), 0, -1, false)
  test.ok(#hover_lines > 2, 'long example wraps into multiple lines')
  test.eq(cfg.height, #hover_lines, 'hover height fits all wrapped lines')
  for _, line in ipairs(hover_lines) do
    test.ok(#line <= cfg.width - 2, 'each line fits inside the float border')
  end
  test.eq(vim.wo[hover_win].linebreak, true, 'residual long words break on whitespace')
  test.ok(table.concat(hover_lines, ' '):find('note("c4")', 1, true) ~= nil,
    'example content is preserved')

  reference.lookup = original_lookup
  sidebar.close()
end)

test.run('example float formats a long chain without breaking inside a call', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local chained = 's("wt_digital").seg(8).note("F1").wt("0 0.25 0.5 0.75 1")'
  with_example(chained, function()
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.example('wt'), true, 'example float opens')
    local float
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then seen = true end
      end
      if not seen then float = candidate end
    end
    test.ok(float ~= nil, 'example float exists')
    local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
    test.eq(#lines, 4, 'one chained method per line')
    test.eq(lines[1], 's("wt_digital")', 'head call is intact')
    test.eq(lines[2], '  .seg(8)', 'first chained method is intact')
    test.eq(lines[3], '  .note("F1")', 'second chained method is intact')
    test.eq(lines[4], '  .wt("0 0.25 0.5 0.75 1")', 'spaces inside the string stay on one line')
    for _, line in ipairs(lines) do
      local opens = select(2, line:gsub('%(', '%('))
      local closes = select(2, line:gsub('%)', '%)'))
      test.eq(opens, closes, 'no line breaks inside a call: ' .. line)
    end
  end)
end)

test.run('example float never hard-splits a call wider than the float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local call = 'note("' .. string.rep('c4 ', 40) .. '")'
  with_example(call, function()
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.example('note'), true, 'example float opens')
    local float
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then seen = true end
      end
      if not seen then float = candidate end
    end
    test.ok(float ~= nil, 'example float exists')
    local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
    test.eq(#lines, 1, 'a call wider than the float stays on one line')
    test.eq(lines[1], call, 'call text is neither truncated nor broken')
  end)
end)

test.run('hover preview formats a chained example at method boundaries', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  expand_reference_categories()
  local chained = 's("bd sd").gain(0.9).delay(0.25).room(0.4)'
  with_example(chained, function()
    local winid = sidebar.open()
    test.ok(winid ~= nil, 'sidebar opened for hover')
    local lines = sidebar.build()
    local row
    for index, line in ipairs(lines) do
      if is_row(line, 'note') then
        row = index
        break
      end
    end
    test.ok(row ~= nil, 'reference row is available')
    vim.api.nvim_set_current_win(winid)
    vim.api.nvim_win_set_cursor(winid, { row, 4 })
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.hover(), true, 'hover opens for the chained example')
    local hover_win
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then seen = true end
      end
      if not seen then hover_win = candidate end
    end
    test.ok(hover_win ~= nil, 'hover window exists')
    local hover_lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(hover_win), 0, -1, false)
    test.ok(contains(hover_lines, 's("bd sd")'), 'head call is a complete line')
    test.ok(contains(hover_lines, '  .gain(0.9)'), 'first chained method is a complete line')
    test.ok(contains(hover_lines, '  .delay(0.25)'), 'second chained method is a complete line')
    test.ok(contains(hover_lines, '  .room(0.4)'), 'last chained method is a complete line')
    for _, line in ipairs(hover_lines) do
      local opens = select(2, line:gsub('%(', '%('))
      local closes = select(2, line:gsub('%)', '%)'))
      test.eq(opens, closes, 'hover line never ends inside a call: ' .. line)
    end
  end)
end)

test.run('<CR> opens the full reference doc in the code window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), code, 'doc opens in the code window')
  test.eq(vim.api.nvim_buf_get_name(0), 'strdl://reference/detail', 'full doc buffer is shown')
  test.eq(sidebar.is_open(), true, 'sidebar stays open')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(0, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), winid, 'q returns to the sidebar')
  sidebar.close()
end)

test.run('i inserts an example into the code buffer without evaluating', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code_buf, 'insert.strudel')
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  vim.bo[code_buf].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code_buf)
  local code = vim.api.nvim_get_current_win()
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'i' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), code, 'focus returns to the code window')
  local inserted = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  local found = false
  for _, line in ipairs(inserted) do
    if line:find('note("c a f e")', 1, true) then found = true end
  end
  test.eq(found, true, 'example is inserted into the code buffer')
  test.eq(vim.api.nvim_buf_get_name(0):find('insert.strudel', 1, true) ~= nil, true,
    'the code buffer is unchanged')
  sidebar.close()
end)

test.run('i appends a chain call when a method has no example', function()
  reference.setup({})
  config.setup({ config_version = 1 })
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code_buf, 'fallback.strudel')
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 's("bd sd")' })
  vim.bo[code_buf].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code_buf)
  local code = vim.api.nvim_get_current_win()
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local winid = sidebar.open()
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if is_row(line, 'wtattack') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'a method without examples is listed')
  row = assert(row, 'row is available')
  local col = assert(lines[row]:find('wtattack', 1, true)) - 1
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, col })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'i' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local inserted = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  test.eq(inserted[1], 's("bd sd").wtattack(1)', 'a minimal chain call is appended')
  test.eq(vim.api.nvim_get_current_win(), code, 'focus returns to the code window')
  sidebar.close()
  reference.setup({ path = fixture })
end)

test.run('icons off uses ASCII fallback glyphs', function()
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = '/tmp/strdl-ascii-icons'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { base .. '/a/nested.strudel' } end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, icons = false, default_section = 'patterns' })
  local lines = sidebar.build()
  test.eq(contains(lines, '+ [+] a/'), true, 'ASCII folder glyph replaces the nerd-font one')
  local joined = table.concat(lines, '\n')
  test.eq(joined:find('󰉋', 1, true), nil, 'folder nerd glyph is absent with icons off')
  test.eq(joined:find('🌀', 1, true), nil, 'file swirl glyph is absent with icons off')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('reference doc is highlighted and q restores the original buffer', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  local fresh = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(fresh, 0, -1, false, { 's("bd sd")' })
  vim.api.nvim_set_current_buf(fresh)
  for _, existing in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(existing) == 'strdl://reference/detail' then
      pcall(vim.api.nvim_buf_delete, existing, { force = true })
    end
  end
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local code = vim.api.nvim_get_current_win()
  local original_buf = vim.api.nvim_get_current_buf()
  test.ok(vim.api.nvim_win_is_valid(code), 'code window is valid at setup')
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local row
  for index, line in ipairs(sidebar.build()) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local detail = vim.api.nvim_get_current_buf()
  test.eq(vim.bo[detail].filetype, 'markdown', 'detail buffer is highlighted as markdown')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_hover']
  local marks = vim.api.nvim_buf_get_extmarks(detail, ns, 0, -1, {})
  test.ok(#marks > 0, 'detail extmarks are applied')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(detail, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_win_get_buf(code), original_buf, 'q restores the original code buffer')
  test.eq(vim.api.nvim_get_current_win(), winid, 'q returns to the sidebar')
  sidebar.close()
end)

test.run('clicking a reference method opens its doc in the code window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  for _, existing in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(existing) == 'strdl://reference/detail' then
      pcall(vim.api.nvim_buf_delete, existing, { force = true })
    end
  end
  local fresh = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(fresh, 0, -1, false, { 's("bd sd")' })
  vim.api.nvim_set_current_buf(fresh)
  local code = vim.api.nvim_get_current_win()
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local row
  for index, line in ipairs(sidebar.build()) do
    if is_row(line, 'note') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  local click
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      click = mapping.callback
      break
    end
  end
  test.ok(click ~= nil, 'left mouse is mapped')
  local original_mouse = vim.fn.getmousepos
  rawset(vim.fn, 'getmousepos', function()
    return { winid = winid, line = row, column = 5 }
  end)
  click()
  vim.fn.getmousepos = original_mouse
  test.eq(vim.api.nvim_buf_get_name(0), 'strdl://reference/detail',
    'mouse click opens the detail buffer')
  test.eq(vim.api.nvim_get_current_win(), code, 'detail opens in the code window')
  sidebar.close()
end)

test.run('q dismisses a word popup without closing the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  expand_reference_categories()
  local original, _, bufnr = open_hovered_sidebar()
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('note'), true, 'word popup opened')
  local word_win = new_float(before)
  test.ok(word_win ~= nil, 'word popup window exists')
  sidebar_key(bufnr, 'q')
  test.eq(sidebar.is_open(), true, 'q keeps the sidebar open')
  test.eq(vim.api.nvim_win_is_valid(word_win), false, 'q closes the word popup')
  sidebar.close()
  vim.api.nvim_set_current_win(original)
end)

-- The word popup is non-focusing, so a `q` typed in the calling code window
-- never reaches the popup buffer's own mappings. It must dismiss via a
-- temporary mapping on the caller instead.
test.run('q in the calling buffer dismisses a non-focusing word popup', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })

  local code = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code, 0, -1, false, { 'note("c e g")' })
  local original = vim.api.nvim_get_current_win()
  local original_buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(code)

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('note'), true, 'word popup opened from the code buffer')
  local word_win = new_float(before)
  test.ok(word_win ~= nil, 'word popup window exists')
  test.eq(vim.api.nvim_get_current_buf(), code, 'popup keeps focus in the code buffer')

  local q_map
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(code, 'n')) do
    if mapping.lhs == 'q' then
      q_map = mapping
      break
    end
  end
  test.ok(q_map ~= nil and type(q_map.callback) == 'function',
    'q is mapped on the calling code buffer')
  q_map.callback()
  test.eq(vim.api.nvim_win_is_valid(word_win), false, 'q in the code buffer closes the popup')

  local still_mapped = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(code, 'n')) do
    if mapping.lhs == 'q' then
      still_mapped = true
      break
    end
  end
  test.eq(still_mapped, false, 'temporary q mapping is removed when the popup closes')

  vim.api.nvim_set_current_buf(original_buf)
  vim.api.nvim_set_current_win(original)
  vim.api.nvim_buf_delete(code, { force = true })
end)

test.run('word popup preserves an existing q mapping in the calling buffer', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })

  local code = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(code, 0, -1, false, { 'note("c e g")' })
  local original = vim.api.nvim_get_current_win()
  local original_buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(code)

  local called = 0
  vim.keymap.set('n', 'q', function() called = called + 1 end,
    { buffer = code, silent = true, desc = 'user q mapping' })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('note'), true, 'word popup opened')
  local word_win = new_float(before)
  test.ok(word_win ~= nil, 'word popup window exists')

  local q_map
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(code, 'n')) do
    if mapping.lhs == 'q' then
      q_map = mapping
      break
    end
  end
  test.ok(q_map ~= nil and q_map.desc == 'user q mapping',
    'the existing q mapping is left in place')
  q_map.callback()
  test.eq(called, 1, 'the existing q mapping still runs')
  test.eq(vim.api.nvim_win_is_valid(word_win), true, 'an existing q mapping keeps the popup open')

  sidebar.close_word()
  test.eq(vim.api.nvim_win_is_valid(word_win), false, 'the popup still closes on cursor-driven cleanup')
  vim.api.nvim_set_current_buf(original_buf)
  vim.api.nvim_set_current_win(original)
  vim.api.nvim_buf_delete(code, { force = true })
end)

test.run('settings action rows and active choices have visible feedback', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local toggle_row, choice_row
  for index, line in ipairs(lines) do
    if line:find('mute / unmute', 1, true) then
      toggle_row = index
    end
    if line:match('^%s*auto%-eval mode%s*: ') then
      choice_row = index
    end
  end
  test.ok(toggle_row ~= nil, 'mute action row is visible')
  test.ok(choice_row ~= nil, 'auto-eval choice row is visible')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local function has_hl(row, hl)
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
      if mark[2] == row - 1 and mark[4].hl_group == hl then
        return true
      end
    end
    return false
  end
  test.eq(has_hl(toggle_row, 'StrdlSidebarAction'), true, 'action word has button-like feedback')
  test.eq(has_hl(choice_row, 'StrdlSidebarAction'), true, 'active choice value is highlighted')
  local hl = vim.api.nvim_get_hl(0, { name = 'StrdlSidebarAction' })
  test.eq(hl.link, 'PmenuSel', 'action highlight follows the theme PmenuSel group')
  sidebar.close()
end)

test.run('q dismisses a sound float before closing the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on sounds')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row = sound_row(bufnr, 'sine')
  test.ok(row ~= nil, 'synth row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  test.eq(sidebar.hover(), true, 'synth float opens')
  local float = new_float(before)
  test.ok(float ~= nil, 'sound float exists')
  sidebar_key(bufnr, 'q')
  test.eq(sidebar.is_open(), true, 'q keeps the sidebar open')
  test.eq(vim.api.nvim_win_is_valid(float), false, 'q closes only the sound float')
  sidebar.close()
end)

test.run('follow cursor updates the Current row in the sidebar buffer', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  -- follow_cursor is deliberately omitted: the shipped default must update
  -- Current when the cursor moves in a Strudel buffer.
  sidebar.setup({ enable = true, width = 56, default_section = 'reference' })
  local code = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code, 'follow-current.strudel')
  vim.api.nvim_buf_set_lines(code, 0, -1, false, { 'note("c4")' })
  vim.bo[code].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code)
  local code_win = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened with follow cursor on')
  test.eq(sidebar.status().follow_cursor, true, 'follow cursor is on by default')
  local sidebar_buf = vim.api.nvim_win_get_buf(winid)

  vim.api.nvim_set_current_win(code_win)
  vim.api.nvim_win_set_cursor(code_win, { 1, 1 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = code })
  local pinned = vim.wait(600, function()
    return sidebar.status().pinned == 'note'
  end, 20)
  test.eq(pinned, true, 'moving over a known word pins it')

  local current = false
  local in_current = false
  for _, line in ipairs(vim.api.nvim_buf_get_lines(sidebar_buf, 0, -1, false)) do
    if line:find('^## Current', 1) then
      in_current = true
    elseif in_current and line:find('^## ', 1) then
      in_current = false
    elseif in_current and line:find('note', 1, true) then
      current = true
    end
  end
  test.eq(current, true, 'the rendered Current row shows the pinned word')
  sidebar.close()
  vim.api.nvim_buf_delete(code, { force = true })
end)

test.run('Current row wraps to the sidebar width and highlights the method key', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 32 })
  test.eq(sidebar.status().width, 36, 'too-narrow width is clamped to the readable minimum')
  sidebar.pin('note')
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first, last, rows = nil, nil, {}
  for index, line in ipairs(lines) do
    if line:find('^## Current', 1) then
      first = index
    elseif first and line:find('^## ', 1) then
      last = index - 1
      break
    elseif first then
      rows[#rows + 1] = index
    end
  end
  test.ok(first ~= nil and last ~= nil, 'Current section is bounded')
  test.ok(#rows > 1, 'the description wraps instead of overflowing')
  for _, row in ipairs(rows) do
    test.ok(vim.fn.strdisplaywidth(lines[row]) <= 36,
      'Current row ' .. row .. ' fits the sidebar width')
  end
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local marked = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == rows[1] - 1 and mark[4].hl_group == 'StrdlConsoleKey' then
      marked = true
    end
  end
  test.eq(marked, true, 'the pinned method name is highlighted')
  sidebar.close()
end)

test.run('follow cursor shows the chained method in Current', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 48 })
  local code = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code, 'chain.strudel')
  vim.api.nvim_buf_set_lines(code, 0, -1, false, { 'note("c4").gain(0.5)' })
  vim.bo[code].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code)
  local code_win = vim.api.nvim_get_current_win()
  local winid = sidebar.open()

  vim.api.nvim_set_current_win(code_win)
  vim.api.nvim_win_set_cursor(code_win, { 1, 11 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = code })
  local pinned = vim.wait(600, function()
    return sidebar.status().pinned == 'gain'
  end, 20)
  test.eq(pinned, true, 'the chained method under the cursor is pinned')
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(winid), 0, -1, false)
  local found = false
  local in_current = false
  for _, line in ipairs(lines) do
    if line:find('^## Current', 1) then
      in_current = true
    elseif in_current and line:find('^## ', 1) then
      in_current = false
    elseif in_current and line:find('gain', 1, true) then
      found = true
    end
  end
  test.eq(found, true, 'Current shows the chained method')
  sidebar.close()
end)

test.run('follow cursor shows a plugin-specific chained call in Current', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 48 })
  local code = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code, 'widget.strudel')
  vim.api.nvim_buf_set_lines(code, 0, -1, false, {
    'note("c4 f3 c3 d3")._pianoroll()',
  })
  vim.bo[code].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code)
  local code_win = vim.api.nvim_get_current_win()
  local winid = sidebar.open()

  vim.api.nvim_set_current_win(code_win)
  vim.api.nvim_win_set_cursor(code_win, { 1, 20 })
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = code })
  local pinned = vim.wait(600, function()
    return sidebar.status().pinned == '_pianoroll'
  end, 20)
  test.eq(pinned, true, 'the plugin-specific method is pinned')

  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local row, shown = nil, false
  for index, line in ipairs(lines) do
    if line:find('^## Current', 1) then
      row = index
    elseif row and line:find('^## ', 1) then
      break
    elseif row and line:find('_pianoroll', 1, true) then
      shown = true
    end
  end
  test.eq(shown, true, 'Current shows the plugin-specific method')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  local marked = false
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    if mark[2] == row and mark[4].hl_group == 'StrdlConsoleKey' then
      marked = true
    end
  end
  test.eq(marked, true, 'the plugin-specific method name is highlighted')
  sidebar.close()
end)

test.run('pattern open retries without a swap file on E325', function()
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_cmd = vim.cmd
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/swap.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function() return 1 end)
  rawset(vim.fn, 'glob', function() return { pattern_path } end)

  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('swap.strudel', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')

  local attempts = {}
  rawset(vim, 'cmd', function(arg)
    if type(arg) == 'string' and arg:find('edit ', 1, true) then
      attempts[#attempts + 1] = arg
      if arg:find('^noswapfile ', 1) then
        return original_cmd(arg)
      end
      error('Vim(edit):E325: ATTENTION')
    end
    return original_cmd(arg)
  end)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  vim.cmd = original_cmd

  test.eq(#attempts, 2, 'the edit is retried once')
  test.eq(attempts[1]:find('^edit ', 1), 1, 'first attempt is a normal edit')
  test.eq(attempts[2]:find('^noswapfile edit ', 1), 1, 'retry uses noswapfile')
  test.eq(vim.api.nvim_buf_get_name(0):find('swap.strudel', 1, true) ~= nil, true,
    'the file opens after the retry')
  sidebar.close()

  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('statuscolumn numbers count only navigable rows', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'reference' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = sidebar.build()
  local layout_row, first_useful, next_useful, fifth_useful
  for index, line in ipairs(lines) do
    if not layout_row and (line == '' or line:sub(1, 3) == '## ') then
      layout_row = index
    end
    if sidebar.useful_row(index) then
      if not first_useful then first_useful = index
      elseif first_useful and not next_useful then next_useful = index end
    end
  end
  test.ok(layout_row ~= nil and first_useful ~= nil and next_useful ~= nil,
    'layout and navigable rows exist')
  test.eq(sidebar.status_number(layout_row), '', 'a layout row shows no number')

  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { first_useful, 0 })
  test.eq(sidebar.status_number(first_useful), '1', 'the cursor row shows its own ordinal')
  test.eq(sidebar.status_number(next_useful), '1', 'the next stop is labelled 1')
  sidebar_key(bufnr, 'j')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], next_useful, 'j lands on the row labelled 1')

  local ordinal = 0
  for index in ipairs(lines) do
    if sidebar.useful_row(index) then
      ordinal = ordinal + 1
      if ordinal == 6 then fifth_useful = index break end
    end
  end
  test.ok(fifth_useful ~= nil, 'six navigable rows exist')
  vim.api.nvim_win_set_cursor(winid, { first_useful, 0 })
  test.eq(sidebar.status_number(fifth_useful), '5', 'the fifth stop is labelled 5')
  sidebar.close()
  config.setup({ config_version = 1 })
end)

test.run('filter row is skipped by j and k', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  sidebar.filter('nt')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local filter_row
  for index, line in ipairs(sidebar.build()) do
    if line:find('filter: nt', 1, true) then filter_row = index break end
  end
  test.ok(filter_row ~= nil, 'filter row is rendered')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { filter_row - 1, 0 })
  sidebar_key(bufnr, 'j')
  test.ok(vim.api.nvim_win_get_cursor(winid)[1] ~= filter_row,
    'j skips the filter row')
  sidebar.close()
  config.setup({ config_version = 1 })
end)

test.run('h and l step between reference method columns without folding', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'reference' })
  expand_reference_categories()
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local paired, paired_row
  for index, line in ipairs(sidebar.build()) do
    if line:find('note', 1, true) and line:find('gain', 1, true) then
      paired, paired_row = line, index
      break
    end
  end
  test.ok(paired ~= nil, 'a two-column method row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { paired_row, 0 })
  local before_col = vim.api.nvim_win_get_cursor(winid)[2]
  sidebar_key(bufnr, 'l')
  local next_col = vim.api.nvim_win_get_cursor(winid)[2]
  test.ok(next_col > before_col, 'l moves to the next column')
  sidebar_key(bufnr, 'h')
  test.ok(vim.api.nvim_win_get_cursor(winid)[2] < next_col, 'h moves back')

  local workspace = require('strdl.workspace')
  local original_root = workspace.root
  local original_trusted = workspace.is_trusted
  local original_glob = vim.fn.glob
  local original_readable = vim.fn.filereadable
  local base = '/tmp/strdl-hl-tree'
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'glob', function() return { base .. '/group/demo.strudel' } end)
  rawset(vim.fn, 'filereadable', function() return 1 end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 52, default_section = 'patterns' })
  expand_reference_categories()
  winid = sidebar.open()
  bufnr = vim.api.nvim_win_get_buf(winid)
  local dir_row
  for index, line in ipairs(sidebar.build()) do
    if line:find('group/', 1, true) then dir_row = index break end
  end
  test.ok(dir_row ~= nil, 'a directory row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { dir_row, 0 })
  local before = sidebar.build()[dir_row]
  sidebar_key(bufnr, 'h')
  test.eq(sidebar.build()[dir_row], before, 'h leaves the folder fold unchanged')
  sidebar_key(bufnr, 'l')
  test.eq(sidebar.build()[dir_row], before, 'l leaves the folder fold unchanged')
  sidebar.close()
  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  reference.setup({ path = fixture })
end)

test.run('inserting a sound closes its hover float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row = sound_row(bufnr, 'sine')
  test.ok(row ~= nil, 'synth row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  test.eq(sidebar.hover(), true, 'synth float opens')
  local float = new_float(before)
  test.ok(float ~= nil, 'sound float exists')
  sidebar_key(bufnr, 'i')
  test.eq(vim.api.nvim_win_is_valid(float), false, 'insert closes the sound float')
  sidebar.close()
end)

test.run('leaving the sidebar closes an open sound float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row = sound_row(bufnr, 'sine')
  test.ok(row ~= nil, 'synth row is available')
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  test.eq(sidebar.hover(), true, 'synth float opens')
  local float = new_float(before)
  test.ok(float ~= nil, 'sound float exists')
  vim.api.nvim_exec_autocmds('WinLeave', { buffer = bufnr })
  test.eq(vim.api.nvim_win_is_valid(float), false, 'leaving the sidebar closes the sound float')
  sidebar.close()
end)

test.run('pattern file preview highlights its wrapped Strudel source', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local base = vim.fn.tempname()
  vim.fn.mkdir(base, 'p')
  -- A long header path wraps, so the source no longer starts at its line 6.
  local path = base .. '/' .. string.rep('a', 70) .. '.strudel'
  local handle = io.open(path, 'w')
  test.ok(handle ~= nil, 'long-named pattern file was created')
  handle = assert(handle, 'handle is available')
  handle:write('note("c4 e4")\n')
  handle = assert(handle, 'handle is available')
  handle:close()
  local workspace = require('strdl.workspace')
  local original_root = workspace.root
  local original_trusted = workspace.is_trusted
  local original_glob = vim.fn.glob
  local original_readable = vim.fn.filereadable
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'glob', function() return { path } end)
  rawset(vim.fn, 'filereadable', function(candidate) return candidate == path and 1 or 0 end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'patterns' })
  local winid = sidebar.open()
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('checklist', 1, true) or line:find(string.rep('a', 8), 1, true) then row = index break end
  end
  test.ok(row ~= nil, 'a pattern file row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })

  with_code_capture(function()
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.preview(), true, 'file preview opens')
    local preview_win = new_float(before)
    test.ok(preview_win ~= nil, 'file preview float exists')
    local preview_buf = vim.api.nvim_win_get_buf(preview_win)
    local lines = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
    local code_row
    for index, line in ipairs(lines) do
      if line:find('note(', 1, true) then code_row = index break end
    end
    test.ok(code_row ~= nil, 'source is visible in the preview')
    test.ok(code_row > 6, 'the long header wrapped the source below its source row')
    -- Extmark rows are zero-based; code_row is a one-based buffer line index.
    local marks = code_marks_at(preview_buf, code_row - 1)
    test.ok(#marks >= 1, 'Strudel capture lands on the wrapped source row')
    test.eq(marks[1][4].hl_group, '@string', 'capture uses the Strudel query group')
  end)
  sidebar.close()
  os.remove(path)
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('wrapped comment rows in a preview stay comment-coloured', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local base = vim.fn.tempname()
  vim.fn.mkdir(base, 'p')
  local path = base .. '/comments.strudel'
  local comment = '// ' .. string.rep('note gain ', 12)
  local handle = io.open(path, 'w')
  test.ok(handle ~= nil, 'comment-heavy pattern file was created')
  handle = assert(handle, 'handle is available')
  handle:write(comment .. '\n' .. 'note("c4")\n')
  handle = assert(handle, 'handle is available')
  handle:close()
  local workspace = require('strdl.workspace')
  local original_root = workspace.root
  local original_trusted = workspace.is_trusted
  local original_glob = vim.fn.glob
  local original_readable = vim.fn.filereadable
  rawset(workspace, 'root', function() return base end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'glob', function() return { path } end)
  rawset(vim.fn, 'filereadable', function(candidate) return candidate == path and 1 or 0 end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'patterns' })
  local winid = sidebar.open()
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('comments.strudel', 1, true) then row = index break end
  end
  test.ok(row ~= nil, 'a pattern file row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })

  with_code_capture(function()
    local before = vim.api.nvim_tabpage_list_wins(0)
    test.eq(sidebar.preview(), true, 'file preview opens')
    local preview_buf = vim.api.nvim_win_get_buf(new_float(before))
    local lines = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
    local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_code']
    local wrapped_rows = 0
    for index, line in ipairs(lines) do
      if line:find('note gain', 1, true) then
        wrapped_rows = wrapped_rows + 1
        local comment_mark, code_mark = false, false
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(preview_buf, ns,
          { index - 1, 0 }, { index, 0 }, { details = true })) do
          if mark[4].hl_group == 'StrdlFloatComment' then comment_mark = true end
          if mark[4].hl_group == '@string' then code_mark = true end
        end
        test.eq(comment_mark, true, 'wrapped comment row is comment-coloured')
        test.eq(code_mark, false, 'wrapped comment row has no Strudel code capture')
      end
    end
    test.ok(wrapped_rows > 1, 'the long comment wrapped into several rows')
  end)
  sidebar.close()
  os.remove(path)
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('n and d create pattern entries in the trusted folder', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local root = vim.fn.tempname() .. '/strdl-create'
  vim.fn.mkdir(root, 'p')
  local workspace = require('strdl.workspace')
  local original_root = workspace.root
  local original_trusted = workspace.is_trusted
  local original_glob = vim.fn.glob
  local original_input = vim.ui.input
  rawset(workspace, 'root', function() return root end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'glob', function() return {} end)
  rawset(vim.ui, 'input', function(opts, on_confirm) on_confirm('demo') end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'patterns' })
  local winid = sidebar.open()
  test.eq(sidebar.create_pattern_entry(false), true, 'file prompt opens')
  test.eq(vim.fn.filereadable(root .. '/demo.strudel'), 1, 'file was created')
  test.eq(sidebar.create_pattern_entry(true), true, 'folder prompt opens')
  test.eq(vim.fn.isdirectory(root .. '/demo'), 1, 'folder was created')

  sidebar.close()
  vim.ui.input = original_input
  vim.fn.glob = original_glob
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  vim.fn.delete(root, 'rf')
  config.setup({ config_version = 1 })
end)

test.run('opening a pattern from the tree keeps a way back to the code buffer', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_readable = vim.fn.filereadable
  local original_trusted = workspace.is_trusted
  local original_root = workspace.root
  local pattern = fixture:gsub('reference.json$', 'sidebar/checklist.strudel')
  rawset(workspace, 'root', function() return vim.fs.dirname(pattern) end)
  rawset(workspace, 'is_trusted', function() return true end)
  rawset(vim.fn, 'filereadable', function(path) return path == pattern and 1 or 0 end)
  rawset(vim.fn, 'glob', function() return { pattern } end)

  sidebar.shutdown()
  sidebar.setup({ enable = true, default_section = 'patterns' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local code_win = vim.api.nvim_get_current_win()
  local code_buf = vim.api.nvim_win_get_buf(code_win)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('checklist.strudel', 1, true) then row = index break end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 0 })
  sidebar_key(bufnr, '<CR>')
  local opened = vim.api.nvim_win_get_buf(code_win)
  test.ok(opened ~= code_buf, 'the pattern replaced the code buffer')
  local back
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(opened, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      back = mapping.callback
      break
    end
  end
  test.ok(back ~= nil, 'the opened buffer maps q back')
  if back then
    back()
    test.eq(vim.api.nvim_win_get_buf(code_win), code_buf, 'q restores the original code buffer')
  end

  sidebar.close()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  config.setup({ config_version = 1 })
end)

test.run('sidebar auto_open is enabled by default and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().reference.sidebar.auto_open, true,
    'sidebar auto-opens on Strudel filetypes by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { auto_open = false },
  } }), true, 'auto_open can be disabled')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { auto_open = 'yes' },
  } }), false, 'non-boolean auto_open is rejected')
  config.setup({ config_version = 1 })
end)

test.run('FileType autocmd opens the sidebar without stealing focus', function()
  config.setup({ config_version = 1 })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  local original_schedule = vim.schedule
  local scheduled = {}
  vim.schedule = function(fn) scheduled[#scheduled + 1] = fn end
  local original_open = sidebar.open
  local opened = 0
  sidebar.open = function() opened = opened + 1; return true end
  sidebar.setup({ enable = true, auto_open = true })
  vim.bo[bufnr].buftype = ''
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_exec_autocmds('FileType', { pattern = 'strudel' })
  for _, fn in ipairs(scheduled) do fn() end
  test.eq(opened, 1, 'FileType opens the sidebar once')
  test.eq(vim.api.nvim_get_current_buf(), bufnr, 'focus stays in the code buffer')
  scheduled = {}
  opened = 0
  sidebar.setup({ enable = true, auto_open = false })
  vim.bo[bufnr].buftype = ''
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_exec_autocmds('FileType', { pattern = 'strudel' })
  for _, fn in ipairs(scheduled) do fn() end
  test.eq(opened, 0, 'auto_open=false disables the FileType autocmd')
  sidebar.open = original_open
  vim.schedule = original_schedule
  sidebar.shutdown()
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- Sounds voice category folders reuse fold, filter and refresh semantics.
test.run('sounds voice folders fold, filter and obey map gating', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('Voice Categories', 1, true) ~= nil,
    'voice categories section renders')
  test.ok(joined:find('dough-piano', 1, true) ~= nil,
    'source-derived category folder renders')
  test.ok(joined:find('uzu-drumkit', 1, true) ~= nil,
    'legacy network map row is unchanged')
  test.ok(joined:find('Offline Synths', 1, true) ~= nil,
    'offline synth rows are unchanged')

  test.eq(sidebar.toggle_node('sounds/dough-piano'), true,
    'folder expands via toggle_node')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local folder_line, piano_row, piano_line
  for index, line in ipairs(lines) do
    if line:find('dough-piano', 1, true) and not line:find('https', 1, true) then
      folder_line = folder_line or line
    end
    if line:match('^%s+%S+%s+piano$') then
      piano_row = index - 1
      piano_line = line
    end
  end
  test.ok(folder_line ~= nil, 'category folder row renders with an icon')
  test.ok(folder_line:match('[%+]') ~= nil or folder_line:match('[\128-\255]') ~= nil,
    'category folder shows a folder glyph')
  test.ok(piano_line ~= nil, 'expanded folder lists its voice handle')
  local category_col = vim.fn.strdisplaywidth(
    folder_line:match('^(.-)dough%-piano'))
  local voice_col = vim.fn.strdisplaywidth(piano_line:match('^(.-)piano'))
  test.ok(voice_col > 4, 'voice sub-items are indented deeper than legacy rows')
  test.eq(voice_col, category_col + 2,
    'voice sub-items sit two cells deeper than the category label')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, -1,
    { piano_row, 0 }, { piano_row, -1 }, { details = true })
  local voice_hl, folder_hl
  for _, mark in ipairs(marks) do
    local hl = mark[4] and mark[4].hl_group
    if hl == 'StrdlSidebarVoice' then voice_hl = true end
    if hl == 'StrdlSidebarFolder' then folder_hl = true end
  end
  test.eq(voice_hl, true, 'voice sub-item has its own theme-linked highlight')
  test.eq(folder_hl, nil, 'voice sub-item does not share the folder highlight')
  test.eq(sidebar.toggle_node('sounds/dough-piano'), false,
    'folder collapses via toggle_node')
  test.eq(sidebar.toggle_node('sounds/dough-piano'), true,
    'folder expands again')
  sidebar.refresh()
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(contains(lines, piano_line),
    'fold state survives refresh')

  local custom_at, maps_at
  for index, line in ipairs(lines) do
    if line:find('Custom Sample Maps', 1, true) then custom_at = index end
    if line:find('Network Sample Maps', 1, true) then maps_at = index end
  end
  test.ok(custom_at ~= nil and maps_at ~= nil and maps_at > custom_at,
    'network sample maps appear at the bottom of the Sounds column')

  sidebar.filter('AJKPercusyn')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(table.concat(lines, '\n'):find('AJKPercusyn', 1, true) ~= nil,
    'live filter opens matching voice categories')
  sidebar.filter('')

  config.setup({ config_version = 1,
    runtime = { network = { sample_maps = false } } })
  sidebar.refresh()
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  joined = table.concat(lines, '\n')
  test.ok(joined:find('dough-piano', 1, true) == nil,
    'map-derived folders disappear when sample_maps=false')
  test.ok(joined:find('soundfont', 1, true) ~= nil,
    'offline voice groups remain')
  config.setup({ config_version = 1 })
  sidebar.shutdown()
end)

--- Return part of the Sounds column following a section heading.
---
---@param lines string[] Rendered sidebar lines.
---@param heading string Heading text without the `## ` prefix.
---@return string[] Lines below the heading up to the next section heading.
---@private
local function section_lines(lines, heading)
  local start, finish
  for index, line in ipairs(lines) do
    if line == '## ' .. heading then
      start = index + 1
    elseif start and line:match('^## ') then
      finish = index - 1
      break
    end
  end
  local out = {}
  for index = start or 1, finish or #lines do
    out[#out + 1] = lines[index]
  end
  return out
end

test.run('voice rows show a compact Strudel-highlighted example in the hover float', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/uzu-drumkit'), true,
    'small drum category expands flat')
  local row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:match('^%s+%S+%s+bd%s') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'bd handle row renders')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 6 })
  with_code_capture(function()
    test.eq(sidebar.hover(), true, 'K/hover opens a float for the voice handle')
  end)
  local detail, detail_buf, example_row
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      if lines[1] and lines[1]:find('# bd', 1, true) then
        detail = table.concat(lines, '\n')
        detail_buf = buf
        for index, line in ipairs(lines) do
          if line:find('s("bd")', 1, true) then
            example_row = index
          end
        end
      end
    end
  end
  test.ok(detail ~= nil, 'a compact voice float is present')
  test.ok(detail:find('## Example', 1, true) and detail:find('s("bd")', 1, true),
    'highlighted example snippet is shown')
  test.ok(detail:find('uzu', 1, true),
    'sourced category context is shown')
  test.eq(detail:find('License note:', 1, true), nil,
    'provenance footer is omitted')
  local marks = code_marks_at(detail_buf, example_row - 1)
  test.ok(#marks >= 1, 'example line receives a Strudel capture')
  test.eq(marks[1][4].hl_group, '@string',
    'capture uses the Strudel query group')
  sidebar.shutdown()
end)

test.run('large voice categories nest derived machine-family subfolders', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 60, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines'), true,
    'large drum category expands')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local joined = table.concat(lines, '\n')
  test.ok(joined:find('AkaiXR10  (16)', 1, true),
    'derived machine family folder renders with a count')
  local family_row, family_hls, category_hls
  for index, line in ipairs(lines) do
    if line:find('AkaiXR10  (16)', 1, true) and not family_row then
      family_row = index - 1
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
        { family_row, 0 }, { family_row, -1 }, { details = true })) do
        family_hls = family_hls or {}
        family_hls[mark[4] and mark[4].hl_group] = true
      end
    end
    if line:find('dough-tidal-drum-machines', 1, true) and not line:find('https', 1, true)
      and not category_hls then
      for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
        { index - 1, 0 }, { index - 1, -1 }, { details = true })) do
        category_hls = category_hls or {}
        category_hls[mark[4] and mark[4].hl_group] = true
      end
    end
  end
  test.eq(family_hls and family_hls.StrdlSidebarFamily, true,
    'family subfolder uses its own theme-linked highlight')
  test.eq(family_hls and family_hls.StrdlSidebarFolder, nil,
    'family subfolder does not share the main folder highlight')
  test.eq(category_hls and category_hls.StrdlSidebarFolder, true,
    'main category folder keeps the folder highlight')
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines/AkaiXR10'), true,
    'family subfolder expands via toggle_node')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local handle_row
  for _, line in ipairs(lines) do
    if line:find('AkaiXR10_bd', 1, true) then
      handle_row = line
      break
    end
  end
  test.ok(handle_row ~= nil, 'family subfolder lists its member handles')
  test.eq(sidebar.toggle_node('sounds/dough-piano'), true,
    'flat one-handle category expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local subfolder_row, flat_col, sub_col
  for _, line in ipairs(lines) do
    if line:match('^%s+%S+%s+piano$') then
      flat_col = vim.fn.strdisplaywidth(line:match('^(.-)piano'))
    end
    if line:find('AkaiXR10  (16)', 1, true) and not subfolder_row then
      subfolder_row = line
    end
  end
  test.ok(flat_col ~= nil, 'flat voice handle row renders at the category child level')
  test.ok(subfolder_row ~= nil, 'family subfolder row renders')
  sub_col = #subfolder_row:match('^(%s*)')
  test.eq(sub_col, 4, 'family subfolder fold starts two cells below the main fold')
  test.eq(flat_col, 8, 'flat handles sit two cells deeper than the category label')
  local handle_name_col = vim.fn.strdisplaywidth(
    handle_row:match('^(.-)AkaiXR10_bd'))
  test.eq(handle_name_col, flat_col,
    'family member handles align with flat category handles')
  test.ok(handle_name_col > sub_col,
    'family member handles sit one level deeper than the subfolder fold')
  sidebar.refresh()
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.ok(contains(lines, handle_row), 'subfolder fold survives refresh')
  test.eq(sidebar.toggle_node('sounds/soundfont'), true,
    'soundfont category expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local font_lines = table.concat(section_lines(lines, 'Voice Categories'), '\n')
  test.eq(font_lines:find('gm  (125)', 1, true), nil,
    'uniform gm_* category stays flat instead of nesting one folder')
  sidebar.shutdown()
end)

--- Count the largest number of extmarks carrying one highlight on any row.
---
---@param bufnr bufnr Sidebar buffer.
---@param hl string Highlight group name.
---@return integer Maximum extmark count on a single row.
---@private
local function max_row_highlights(bufnr, hl)
  local total = vim.api.nvim_buf_line_count(bufnr)
  local largest = 0
  for row = 0, total - 1 do
    local count = 0
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
      { row, 0 }, { row, -1 }, { details = true })) do
      if mark[4] and mark[4].hl_group == hl then
        count = count + 1
      end
    end
    largest = math.max(largest, count)
  end
  return largest
end

test.run('sounds folders and handles pack into one to four width-driven columns', function()
  for _, case in ipairs({ { 36, 1 }, { 52, 2 }, { 76, 3 }, { 98, 4 } }) do
    config.setup({ config_version = 1 })
    sidebar.shutdown()
    sidebar.setup({ enable = true, width = case[1], default_section = 'sounds' })
    local winid = sidebar.open()
    local bufnr = vim.api.nvim_win_get_buf(winid)
    test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines'), true,
      'drum categories expand at width ' .. case[1])
    -- Family rows reserve two extra display cells, so one fewer column fits.
    local family_cols = case[2]
    -- Each family cell paints both its folder icon and its label.
    test.eq(max_row_highlights(bufnr, 'StrdlSidebarFamily'), family_cols * 2,
      'family folders pack into ' .. family_cols .. ' column(s) at width ' .. case[1])
    test.eq(sidebar.expand_node('sounds/dough-tidal-drum-machines/AJKPercusyn'),
      true, 'a family subfolder expands at width ' .. case[1])
    test.ok(max_row_highlights(bufnr, 'StrdlSidebarVoice') >= 2,
      'expanded family handles render in their own column at width ' .. case[1])
  end
  sidebar.shutdown()
end)

test.run('sound snippet previews stay in a small float like references', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  local code = vim.api.nvim_get_current_win()
  local code_buf = vim.api.nvim_win_get_buf(code)
  sidebar.setup({ enable = true, width = 60, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/uzu-drumkit'), true,
    'drum category expands')
  local row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:match('^%s+%S+%s+bd%s') then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'bd handle row renders')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 6 })

  test.eq(sidebar.preview(), true, 'p/P opens a small preview float for voices')
  test.eq(vim.api.nvim_get_current_win(), winid,
    'p/P does not steal focus from the sidebar')
  test.eq(vim.api.nvim_win_get_buf(code), code_buf,
    'p/P leaves the code buffer untouched')
  test.eq(buffer_by_name('strdl://sidebar/sound'), nil,
    'no scratch Strudel buffer replaces the code buffer')
  local preview_text = ''
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      if lines[1] and lines[1]:find('# bd', 1, true)
        and #lines > 5 and lines[1] ~= vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] then
        preview_text = table.concat(lines, '\n')
      end
    end
  end
  test.ok(preview_text:find('s("bd")', 1, true),
    'preview float shows the copyable sound snippet')
  test.eq(sidebar.preview(), false, 'p/P toggles the same preview closed')

  vim.api.nvim_set_current_win(winid)
  sidebar_keymap(bufnr)['<CR>']()
  test.eq(vim.api.nvim_get_current_win(), winid,
    'Enter keeps focus in the sidebar')
  test.eq(vim.api.nvim_win_get_buf(code), code_buf,
    'Enter leaves the code window untouched')
  test.eq(buffer_by_name('strdl://sidebar/sound/voice') ~= nil, true,
    'Enter opens the small copyable voice float')

  vim.bo[code_buf].modifiable = true
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, {})
  vim.api.nvim_win_set_cursor(code, { 1, 0 })
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 6 })
  sidebar_keymap(bufnr)['i']()
  test.eq(vim.api.nvim_get_current_win(), code,
    'i focuses the code window like Reference insert')
  test.eq(contains(vim.api.nvim_buf_get_lines(code_buf, 0, -1, false),
    's("bd")'), true, 'i inserts the sound snippet')
  sidebar.shutdown()
end)

test.run('vertical navigation handles multi-column sounds folder icons', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines'), true,
    'large category expands into packed family rows')
  local first_family
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:find('AJKPercusyn  (4)', 1, true) then
      first_family = index
      break
    end
  end
  test.ok(first_family ~= nil, 'packed family row renders')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { first_family - 1, 0 })
  local map = sidebar_keymap(bufnr)
  map['j']()
  local cursor = vim.api.nvim_win_get_cursor(winid)
  test.eq(cursor[1], first_family, 'j lands on the packed family row')
  test.ok(cursor[2] >= 4, 'cursor sits past the first folder fold')
  map['j']()
  map['k']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], first_family,
    'k returns to the packed family row without error')
  sidebar.shutdown()
end)

--- Return the first open hover or preview float containing `# <heading>`.
---
---@param heading string Heading text to look for.
---@return string|nil Joined buffer lines, or nil when absent.
---@private
local function float_text(heading)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      if lines[1] and lines[1]:find('# ' .. heading, 1, true) then
        local text = (table.concat(lines, ' '):gsub('%s+', ' '))
        vim.api.nvim_buf_delete(buf, { force = true })
        return text
      end
    end
  end
  return nil
end

test.run('family folders and their handles share the same instrument context hover', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines'), true,
    'drum category expands')
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines/AkaiXR10'), true,
    'AkaiXR10 family expands')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local family_row, family_col, handle_row
  for index, line in ipairs(lines) do
    local start = line:find('AkaiXR10  (16)', 1, true)
    if start then
      family_row = index
      family_col = start - 1
    end
    if line:find('AkaiXR10_bd', 1, true) then
      handle_row = handle_row or index
    end
  end
  test.ok(family_row ~= nil and handle_row ~= nil,
    'family folder and inner handle rows render')
  local context = '1990 XR10'
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { family_row, family_col })
  test.eq(sidebar.hover(), true, 'K on a family folder opens a context float')
  local folder_hover = float_text('AkaiXR10')
  test.ok(folder_hover ~= nil, 'family context float is present')
  test.ok(folder_hover:find(context, 1, true)
    and folder_hover:find('16-bit PCM', 1, true),
    'folder hover shows the cited historical description')
  test.eq(folder_hover:find('Instrument family', 1, true), nil,
    'generic fallback description is omitted when a cited note exists')
  test.ok(folder_hover:find('Voices:', 1, true),
    'folder hover lists derived voice roles')
  test.ok(folder_hover:find('## Example', 1, true)
    and folder_hover:find('s("AkaiXR10_bd")', 1, true),
    'folder hover ends at the Strudel example')
  test.eq(folder_hover:find('License note:', 1, true), nil,
    'folder hover omits the provenance footer')

  vim.api.nvim_win_set_cursor(winid, { handle_row, 6 })
  test.eq(sidebar.hover_cursor(), true,
    'cursor hover on an inner handle opens the same context')
  local handle_hover = float_text('AkaiXR10')
  test.ok(handle_hover ~= nil, 'handle context float is present')
  test.ok(handle_hover:find(context, 1, true)
    and handle_hover:find('16-bit PCM', 1, true),
    'inner handle shows the same historical description')
  test.ok(handle_hover:find('s("AkaiXR10_bd")', 1, true),
    'inner handle adds its own copyable call')
  test.eq(sidebar.preview(), true,
    'p/P previews the family context on a handle row')
  sidebar.shutdown()
end)

test.run('category and family notes appear in Sounds hovers', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/dough-vcsl'), true,
    'VCSL category expands')
  test.eq(sidebar.toggle_node('sounds/dough-vcsl/recorder'), true,
    'recorder family expands')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local family_row, family_col, handle_row
  for index, line in ipairs(lines) do
    local start = line:find('recorder  (11)', 1, true)
    if start then
      family_row = index
      family_col = start - 1
    end
    if line:match('^%s+%S+%s+recorder_') then
      handle_row = handle_row or index
    end
  end
  test.ok(family_row ~= nil and handle_row ~= nil,
    'VCSL family and handle rows render')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { family_row, family_col })
  test.eq(sidebar.hover(), true, 'VCSL family hover opens')
  local folder_hover = float_text('recorder')
  test.ok(folder_hover ~= nil and folder_hover:find('Fipple flute', 1, true),
    'VCSL family hover shows the sourced instrument history')
  test.eq(float_text('recorder'), nil, 'float buffer cleaned between checks')

  vim.api.nvim_win_set_cursor(winid, { handle_row, 6 })
  test.eq(sidebar.hover_cursor(), true, 'VCSL handle hover opens')
  local handle_hover = float_text('recorder')
  test.ok(handle_hover ~= nil and handle_hover:find('Fipple flute', 1, true),
    'VCSL handle shares the same instrument history')
  test.eq(float_text('recorder'), nil, 'float buffer cleaned between checks')

  test.eq(sidebar.toggle_node('sounds/soundfont'), true,
    'General MIDI category expands')
  test.eq(sidebar.toggle_node('sounds/soundfont/Organ'), true,
    'GM Organ family expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local gm_row, gm_col
  for index, line in ipairs(lines) do
    local start = line:find('gm_accordion', 1, true)
    if start then
      gm_row = index
      gm_col = start - 1
      break
    end
  end
  test.ok(gm_row ~= nil, 'gm_accordion row renders beneath its GM family')
  vim.api.nvim_win_set_cursor(winid, { gm_row, gm_col })
  test.eq(sidebar.hover(), true, 'GM handle hover opens')
  local gm_hover = float_text('gm_accordion')
  test.ok(gm_hover ~= nil and gm_hover:find('General MIDI', 1, true)
    and gm_hover:find('22', 1, true),
    'GM handle shows its sourced program and family')
  test.eq(gm_hover:find('Offline name-only voice handle', 1, true), nil,
    'generic fallback is omitted when a sourced note exists')
  sidebar.shutdown()
end)

test.run('Sounds columns step one folder or instrument per arrow press', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines'), true,
    'large category expands into four packed columns')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local family_row
  for index, line in ipairs(lines) do
    if line:find('AJKPercusyn  (4)', 1, true) then
      family_row = index
      break
    end
  end
  test.ok(family_row ~= nil, 'first packed family row renders')
  local map = sidebar_keymap(bufnr)
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { family_row, 4 })
  map['l']()
  local second_col = vim.api.nvim_win_get_cursor(winid)[2]
  test.ok(second_col > 20,
    'one l press jumps a full family column, not one character')
  test.eq(sidebar.hover_cursor(), true, 'hover follows the selected column')
  local family_hover = float_text('AkaiLinn')
  test.ok(family_hover ~= nil and family_hover:find('(13 handles)', 1, true),
    'cursor hover describes the newly selected instrument family')
  test.eq(float_text('AkaiLinn'), nil, 'float cleaned between checks')
  map['l']()
  local third_col = vim.api.nvim_win_get_cursor(winid)[2]
  test.ok(third_col > second_col,
    'a second l press jumps to the third family column')
  test.eq(sidebar.hover_cursor(), true, 'hover follows the third column')
  local verified_hover = float_text('AkaiMPC60')
  test.ok(verified_hover ~= nil and verified_hover:find('1988 MPC60', 1, true),
    'third column shows its cited instrument history')
  test.eq(float_text('AkaiMPC60'), nil, 'float cleaned between checks')
  map['h']()
  test.eq(vim.api.nvim_win_get_cursor(winid)[2], second_col,
    'h steps back one family column')

  test.eq(sidebar.toggle_node('sounds/dough-tidal-drum-machines/AkaiLinn'), true,
    'selected family expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local handle_row
  for index, line in ipairs(lines) do
    if line:find('AkaiLinn_bd', 1, true) then
      handle_row = index
      break
    end
  end
  test.ok(handle_row ~= nil, 'family handle row renders beneath its folder')
  local handle_col
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
    { handle_row - 1, 0 }, { handle_row - 1, -1 }, { details = true })) do
    if mark[4] and mark[4].hl_group == 'StrdlSidebarVoice'
      and type(mark[4].end_col) == 'number' and mark[4].end_col - mark[3] > 5 then
      handle_col = mark[3]
      break
    end
  end
  test.ok(handle_col ~= nil, 'family member handle carries a full-word highlight')
  vim.api.nvim_win_set_cursor(winid, { handle_row, handle_col })
  map['l']()
  test.ok(vim.api.nvim_win_get_cursor(winid)[2] > handle_col,
    'l steps to the next handle column in the packed block')
  test.eq(sidebar.hover_cursor(), true, 'handle hover resolves its own column')
  local handle_hover = float_text('AkaiLinn')
  test.ok(handle_hover ~= nil, 'handle hover shows the family context')
  sidebar.shutdown()
end)

test.run('voice handles use the md-waveform Nerd Font glyph with ASCII fallback', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 36, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.toggle_node('sounds/uzu-drumkit'), true,
    'drum category expands')
  local voice_row
  for index, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if line:match('^%s+%S+%s+bd%s*$') then
      voice_row = index
      break
    end
  end
  test.ok(voice_row ~= nil, 'bd voice row renders')
  local line = vim.api.nvim_buf_get_lines(bufnr, voice_row - 1, voice_row, false)[1]
  test.ok(line:find('    󱑽 bd', 1, true),
    'voice handle shows the md-waveform Nerd Font glyph')
  local icons = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
    { voice_row - 1, 0 }, { voice_row - 1, -1 }, { details = true })) do
    icons[mark[4] and mark[4].hl_group] = true
  end
  test.eq(icons.StrdlSidebarVoice, true,
    'sample icon shares the voice handle highlight')
  config.setup({ config_version = 1,
    reference = { sidebar = { icons = false } } })
  sidebar.setup({ enable = true, width = 36, default_section = 'sounds',
    icons = false })
  winid = sidebar.open()
  bufnr = vim.api.nvim_win_get_buf(winid)
  sidebar.toggle_node('sounds/uzu-drumkit')
  local ascii_row
  for index, row_line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)) do
    if row_line:match('^%s+%*%s+bd%s*$') then
      ascii_row = index
      break
    end
  end
  test.ok(ascii_row ~= nil,
    'icons=false falls back to the ASCII sample glyph')
  config.setup({ config_version = 1 })
  sidebar.shutdown()
end)

test.run('voice name highlight spans the whole handle after a multibyte icon', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.expand_node('sounds/soundfont'), true,
    'General MIDI category expands')
  test.eq(sidebar.expand_node('sounds/soundfont/Bass'), true,
    'GM Bass family expands')
  local longest
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, -1,
    { 0, 0 }, { -1, -1 }, { details = true })) do
    local detail = mark[4] or {}
    if detail.hl_group == 'StrdlSidebarVoice'
      and type(detail.end_col) == 'number'
      and detail.end_col - mark[3] > 10 then
      longest = { row = mark[2], col = mark[3], end_col = detail.end_col }
      break
    end
  end
  test.ok(longest ~= nil, 'a long voice name highlight exists')
  local line = vim.api.nvim_buf_get_lines(bufnr,
    longest.row, longest.row + 1, false)[1]
  local word = line:sub(longest.col + 1, longest.end_col)
  local after = line:sub(longest.end_col + 1, longest.end_col + 1)
  test.ok(word:match('^[%w_]+$') ~= nil and #word > 10,
    'voice highlight covers the full handle word')
  test.ok(after == '' or after:match('[^%w_]') ~= nil,
    'voice highlight ends at the word boundary')
  sidebar.shutdown()
end)

test.run('expanded families pack handles across available columns in their own block', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  sidebar.expand_node('sounds/dough-tidal-drum-machines')
  sidebar.expand_node('sounds/dough-tidal-drum-machines/AJKPercusyn')
  sidebar.expand_node('sounds/dough-tidal-drum-machines/AkaiLinn')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local first_folder, second_folder
  for index, line in ipairs(lines) do
    if line:find('AJKPercusyn  (4)', 1, true) and not first_folder then
      first_folder = index
    elseif line:find('AkaiLinn  (13)', 1, true) and not second_folder then
      second_folder = index
    end
  end
  test.ok(first_folder ~= nil and second_folder ~= nil and second_folder > first_folder,
    'both expanded families render their folder rows')
  local first_block = table.concat(
    vim.list_slice(lines, first_folder + 1, second_folder - 1), '\n')
  local second_block = table.concat(
    vim.list_slice(lines, second_folder + 1, #lines), '\n')
  test.ok(first_block:find('AJKPercusyn_bd', 1, true)
    and first_block:find('AJKPercusyn_cb', 1, true)
    and first_block:find('AJKPercusyn_ht', 1, true),
    'first family packs multiple handles across available columns')
  test.eq(first_block:find('AkaiLinn_bd', 1, true), nil,
    'first family block does not merge sibling handles')
  test.ok(second_block:find('AkaiLinn_bd', 1, true)
    and second_block:find('AkaiLinn_cb', 1, true),
    'second family packs its own handles in its own block')
  local first_col = vim.fn.strdisplaywidth(
    lines[first_folder + 1]:match('^(.-)AJKPercusyn_bd'))
  test.eq(first_col, 8,
    'first member sits two cells deeper than its folder fold')
  sidebar.shutdown()
end)

test.run('soundfont and bank aliases get collapsible subfolders without overflow', function()
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 98, default_section = 'sounds' })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  test.eq(sidebar.expand_node('sounds/soundfont'), true,
    'General MIDI category expands')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local gm_text = table.concat(lines, '\n')
  test.ok(gm_text:find('Brass  (8)', 1, true)
    and gm_text:find('Piano  (5)', 1, true),
    'GM program family folders render')
  test.eq(gm_text:find('%+ %d+ more', 1, true), nil,
    'soundfont no longer shows an uncollapsible overflow row')
  test.eq(sidebar.expand_node('sounds/soundfont/Bass'), true,
    'GM Bass family expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local bass_handles = 0
  for _, line in ipairs(lines) do
    bass_handles = bass_handles + select(2, line:gsub('󱑽 gm_', ''))
  end
  test.eq(bass_handles, 8, 'all eight Bass sounds render without a +2 more row')
  test.eq(table.concat(lines, '\n'):find('%+ %d+ more', 1, true), nil,
    'Bass has no uncollapsible overflow note')
  test.eq(sidebar.expand_node('sounds/soundfont/Brass'), true,
    'GM Brass family expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local gm_row
  for index, line in ipairs(lines) do
    if line:find('gm_trumpet', 1, true) then
      gm_row = index
      break
    end
  end
  test.ok(gm_row ~= nil, 'GM Brass handle renders beneath its family')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { gm_row, 12 })
  test.eq(sidebar.hover(), true, 'GM handle hover opens')
  test.ok(float_text('gm_trumpet') ~= nil, 'GM handle context float opens')
  test.eq(float_text('gm_trumpet'), nil, 'float cleaned')
  test.eq(sidebar.expand_node('sounds/todepond-bank-aliases'), true,
    'bank aliases category expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local alias_text = table.concat(lines, '\n')
  test.ok(alias_text:find('Roland  (21)', 1, true)
    and alias_text:find('Akai  (3)', 1, true),
    'bank aliases group by manufacturer folder')
  test.eq(alias_text:find('%+ %d+ more', 1, true), nil,
    'bank aliases no longer show an overflow row')
  test.eq(sidebar.expand_node('sounds/todepond-bank-aliases/Roland'), true,
    'Roland alias folder expands')
  lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local alias_hit, tr808_hit
  for _, line in ipairs(lines) do
    if line:find('󱑽 Roland', 1, true) then
      alias_hit = true
    end
    if line:find('RolandTR808', 1, true) then
      tr808_hit = true
    end
  end
  test.eq(alias_hit, true, 'Roland aliases render beneath their maker folder')
  test.eq(tr808_hit, true, 'all 21 Roland aliases are reachable without overflow')
  test.eq(table.concat(lines, '\n'):find('%+ %d+ more', 1, true), nil,
    'no uncollapsible overflow row remains in these categories')
  sidebar.shutdown()
end)

sidebar.shutdown()
test.finish()
