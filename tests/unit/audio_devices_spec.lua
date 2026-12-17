--- Audio device discovery and picker specs for strdl.nvim.
--
-- Covers `strdl.audio_devices` parsing of `pactl`, `aplay` and macOS output,
-- the scheduled default runner, and the interactive device and fixed-choice
-- pickers. Deterministic and local: command runners and their output are
-- injected, so no real LSP, browser, network, or visible window is involved.
---@module 'tests.unit.audio_devices_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local audio_devices = require('strdl.audio_devices')

--- Collect discovered device names with an injected runner and platform.
--
-- Calls `audio_devices.available` synchronously through a callback and returns
-- the captured list. The runner is a fake, so no process is executed.
---@param runner callback Fake command runner receiving `(cmd, callback)`.
---@param platform string Platform key (`'linux'` or `'mac'`) for parser selection.
---@return string[]|nil Device names delivered to the callback.
---@private
local function collect(runner, platform)
  local result
  audio_devices.available({ runner = runner, platform = platform }, function(items)
    result = items
  end)
  return result
end

--- Open the device picker and locate its named float buffer.
--
-- Invokes `audio_devices.pick` and asserts that a `strdl://audio/devices`
-- buffer exists in the current tabpage. Fails the test when no float is found.
---@param items string[] Device names to offer.
---@param on_select callback Callback receiving the chosen device name.
---@return window|nil The picker window id, or nil when no float was found.
---@return bufnr|nil The picker buffer number, or nil when no float was found.
---@private
local function open_picker(items, on_select)
  local opened = audio_devices.pick({ items = items }, on_select)
  test.eq(opened, true, 'picker opens')
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local bufnr = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(bufnr) == 'strdl://audio/devices' then
      return win, bufnr
    end
  end
  test.ok(false, 'picker float has a named buffer')
  return nil, nil
end

--- Find a buffer-local callback mapping by mode and left-hand side.
--
-- Scans `nvim_buf_get_keymap` for an entry whose `lhs` matches and whose
-- `callback` is a function. Returns nil when no such mapping exists.
---@param bufnr bufnr Buffer to inspect.
---@param mode string Neovim mode short name, e.g. `'n'` or `'i'`.
---@param lhs string Exact left-hand side to match.
---@return callback|nil The mapped callback, or nil when absent.
---@private
local function mapping(bufnr, mode, lhs)
  for _, entry in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
    if entry.lhs == lhs and type(entry.callback) == 'function' then
      return entry.callback
    end
  end
  return nil
end

--- Feed a key sequence synchronously through Neovim's input machinery.
--
-- Replaces termcodes and feeds them with mode `'x'` so picker keymaps run
-- immediately. Used to drive selection, scrolling and cancellation.
---@param code string Key sequence such as `'j'`, `'<Down>'` or `'<CR>'`.
---@private
---@return nil Nothing; the function acts through side effects.
local function key(code)
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(code, true, false, true), 'x', true)
end

--- Read the currently highlighted row from the picker's extmarks.
--
-- Looks up the `strdl_audio_devices_picker` namespace and returns the row of
-- the first extmark, or nil when none is present.
---@param bufnr bufnr Picker buffer to inspect.
---@return number|nil Zero-based row of the selection mark, or nil.
---@private
local function selected_row(bufnr)
  local ns = vim.api.nvim_get_namespaces()['strdl_audio_devices_picker']
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
  return marks[1] and marks[1][2] or nil
end

test.run('audio devices uses pactl sink descriptions without a fallback', function()
  local calls = {}
  local runner = function(cmd, callback)
    calls[#calls + 1] = cmd[1]
    if cmd[1] == 'pactl' then
      callback('Sink #1\n\tName: alsa_output.pci\n'
        .. '\tDescription: Built-in Audio Analog Stereo\n')
    else
      callback(nil)
    end
  end
  local items = collect(runner, 'linux')
  test.eq(table.concat(items, '|'), 'Built-in Audio Analog Stereo',
    'sink descriptions become selectable device names')
  test.eq(#calls, 1, 'aplay is not consulted when pactl reports sinks')
end)

test.run('audio devices falls back to aplay and sorts unique names', function()
  local runner = function(cmd, callback)
    if cmd[1] == 'pactl' then
      callback('')
    elseif cmd[1] == 'aplay' then
      callback('card 0: PCH [HDA Intel PCH], device 0: IEC958 Stereo [IEC958 Stereo]\n'
        .. 'card 1: USB [USB Audio], device 0: USB Audio [USB Audio]\n'
        .. 'card 1: USB [USB Audio], device 0: USB Audio [USB Audio]\n')
    else
      callback(nil)
    end
  end
  local items = collect(runner, 'linux')
  test.eq(table.concat(items, '|'), 'IEC958 Stereo|USB Audio',
    'fallback descriptions are trimmed, deduplicated and sorted')
end)

test.run('audio devices reads output device names from macOS audio data', function()
  local runner = function(_, callback)
    callback('Audio:\n\n    Devices:\n\n'
      .. '        MacBook Pro Microphone:\n\n'
      .. '            Default Input Device: Yes\n\n'
      .. '        MacBook Pro Speakers:\n\n'
      .. '            Default Output Device: Yes\n')
  end
  local items = collect(runner, 'mac')
  test.eq(table.concat(items, '|'), 'MacBook Pro Speakers',
    'input-only devices are excluded from the picker')
end)

test.run('device discovery schedules results off the command callback', function()
  local original_executable = vim.fn.executable
  local original_system = vim.system
  local original_schedule = vim.schedule
  local scheduled = false
  rawset(vim.fn, 'executable', function() return 1 end)
  rawset(vim, 'schedule', function(fn)
    scheduled = true
    fn()
  end)
  rawset(vim, 'system', function(_, _, on_exit)
    on_exit({ code = 0, stdout = 'Sink #1\n\tDescription: Test Output\n' })
  end)
  local items
  local ok, err = pcall(function()
    -- The stub emits pactl output, so pin the platform on macOS too.
    audio_devices.available({ platform = 'linux' }, function(result) items = result end)
  end)
  vim.system = original_system
  vim.schedule = original_schedule
  vim.fn.executable = original_executable
  test.ok(ok, err or 'default runner completes')
  test.eq(scheduled, true, 'results are scheduled onto the main loop')
  test.eq(table.concat(items or {}, '|'), 'Test Output', 'scheduled results keep the parsed devices')
end)

test.run('audio device picker moves the selection with real keys and scrolls', function()
  local items = {}
  for index = 1, 30 do
    items[index] = string.format('Device %02d', index)
  end
  local chosen = 'unset'
  local win, bufnr = open_picker(items, function(value) chosen = value end)
  if not win then
    return
  end

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], '> ', 'first row is the filter prompt')
  test.eq(lines[2], '  Default (use system default)', 'default clears the override')
  test.eq(lines[3], '  Device 01', 'detected devices are listed')
  test.eq(lines[#lines]:find('<CR>: select', 1, true) ~= nil, true, 'keys are advertised')

  test.eq(selected_row(bufnr), 1, 'default starts selected')
  key('j')
  test.eq(selected_row(bufnr), 2, 'j moves the selection')
  test.eq(vim.api.nvim_win_get_cursor(win)[1], 3, 'the cursor follows the selection')
  key('<Down>')
  test.eq(selected_row(bufnr), 3, 'arrow keys move the selection too')

  for _ = 1, 21 do
    key('j')
  end
  test.eq(selected_row(bufnr), 24, 'long lists keep moving past the visible rows')
  local visible = vim.fn.winline()
  test.ok(visible >= 1 and visible <= vim.api.nvim_win_get_height(win),
    'the selected row stays visible while scrolling')

  key('<CR>')
  test.eq(chosen, 'Device 23', 'the highlighted device is the one that gets selected')
  test.eq(vim.api.nvim_win_is_valid(win), false, 'picker closes after selection')
end)

test.run('audio device picker filters and accepts a typed name', function()
  local chosen = 'unset'
  local _, bufnr = open_picker({ 'Built-in Audio', 'USB Headset' }, function(value) chosen = value end)
  if not bufnr then
    return
  end

  local start_filter = mapping(bufnr, 'n', 'i')
  test.ok(start_filter ~= nil, 'i opens the filter row')
  start_filter = assert(start_filter, 'start_filter is available')
  start_filter()
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> usb' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '|'),
    '> usb|  USB Headset|  i: filter | j/k: move | <CR>: select | Esc: cancel',
    'the filter narrows the list')

  local apply = mapping(bufnr, 'i', '<CR>')
  test.ok(apply ~= nil, 'Enter in the filter row returns to the list')
  apply = assert(apply, 'apply is available')
  apply()
  test.eq(selected_row(bufnr), 1, 'filtering restores the first item as selected')
  local choose = mapping(bufnr, 'n', '<CR>')
  test.ok(choose ~= nil, 'Enter in the list selects')
  choose = assert(choose, 'choose is available')
  choose()
  test.eq(chosen, 'USB Headset', 'the filtered device reaches the callback')

  chosen = 'unset'
  local _, custom_buf = open_picker({}, function(value) chosen = value end)
  if not custom_buf then
    return
  end
  start_filter = mapping(custom_buf, 'n', 'i')
  start_filter = assert(start_filter, 'start_filter is available')
  start_filter()
  vim.api.nvim_buf_set_lines(custom_buf, 0, 1, false, { '> Virtual Output' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = custom_buf })
  local custom_lines = vim.api.nvim_buf_get_lines(custom_buf, 0, -1, false)
  test.ok(custom_lines[2]:find('No matching outputs', 1, true) ~= nil, 'empty results are explained')
  apply = mapping(custom_buf, 'i', '<CR>')
  apply = assert(apply, 'apply is available')
  apply()
  choose = mapping(custom_buf, 'n', '<CR>')
  choose = assert(choose, 'choose is available')
  choose()
  test.eq(chosen, 'Virtual Output', 'a custom sink name is accepted')
end)

test.run('audio device picker colours its key legend', function()
  local _, bufnr = open_picker({ 'Built-in Audio' }, function() end)
  if not bufnr then
    return
  end
  local ns = vim.api.nvim_get_namespaces()['strdl_audio_devices_hint']
  test.ok(ns ~= nil, 'hint namespace exists')
  local texts = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })) do
    local line = vim.api.nvim_buf_get_lines(bufnr, mark[2], mark[2] + 1, false)[1] or ''
    test.eq(mark[4].hl_group, 'StrdlConsoleKey', 'legend keys use the key highlight')
    texts[#texts + 1] = line:sub(mark[3] + 1, mark[4].end_col)
  end
  for _, key in ipairs({ 'i', 'j/k', '<CR>', 'Esc' }) do
    test.eq(vim.tbl_contains(texts, key), true, key .. ' is coloured in the legend')
  end
  test.eq(vim.tbl_contains(texts, 'filter'), false, 'action words stay plain')
  local cancel = mapping(bufnr, 'n', '<Esc>')
  if cancel then
    cancel()
  end
end)

test.run('audio device picker cancels without changing the setting', function()
  local chosen = 'unset'
  local _, bufnr = open_picker({ 'Built-in Audio' }, function(value) chosen = value end)
  if not bufnr then
    return
  end
  local cancel = mapping(bufnr, 'n', '<Esc>')
  test.ok(cancel ~= nil, 'normal-mode Esc cancels')
  cancel = assert(cancel, 'cancel is available')
  cancel()
  test.eq(chosen, nil, 'cancel reports no selection')
end)

test.run('fixed choice picker highlights the current value and shows a note', function()
  local chosen
  local opened = audio_devices.pick({
    items = { 'quickfix', 'scratch' },
    include_default = false,
    allow_typed = false,
    current = 'scratch',
    title = 'logs target',
    name = 'strdl://sidebar/choice',
    note = 'Display-only - no alternative target.',
  }, function(value) chosen = value end)
  test.eq(opened, true, 'choice picker opens')
  local bufnr
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local candidate = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(candidate) == 'strdl://sidebar/choice' then
      bufnr = candidate
    end
  end
  test.ok(bufnr ~= nil, 'choice picker has its own buffer name')
  if not bufnr then
    return
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[2], '  Display-only - no alternative target.', 'note sits above the list')
  test.eq(lines[3], '  quickfix', 'first choice follows the note')
  test.eq(lines[4], '  scratch', 'second choice follows')
  test.eq(selected_row(bufnr), 3, 'current value is highlighted')
  local choose = mapping(bufnr, 'n', '<CR>')
  test.ok(choose ~= nil, 'Enter is mapped')
  choose = assert(choose, 'choose is available')
  choose()
  test.eq(chosen, 'scratch', 'Enter selects the highlighted choice')
end)

test.run('fixed choice picker ignores unmatched typed text', function()
  local chosen = 'unset'
  local opened = audio_devices.pick({
    items = { 'quickfix', 'scratch' },
    include_default = false,
    allow_typed = false,
    title = 'logs target',
    name = 'strdl://sidebar/choice',
  }, function(value) chosen = value end)
  test.eq(opened, true, 'choice picker opens')
  local bufnr
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local candidate = vim.api.nvim_win_get_buf(win)
    if vim.api.nvim_buf_get_name(candidate) == 'strdl://sidebar/choice' then
      bufnr = candidate
    end
  end
  if not bufnr then
    return
  end
  local start_filter = mapping(bufnr, 'n', 'i')
  test.ok(start_filter ~= nil, 'i opens the filter row')
  start_filter = assert(start_filter, 'start_filter is available')
  start_filter()
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> bogus' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  local choose = mapping(bufnr, 'n', '<CR>')
  test.ok(choose ~= nil, 'Enter is mapped')
  choose = assert(choose, 'choose is available')
  choose()
  test.eq(chosen, 'unset', 'unmatched typed text selects nothing')
  local cancel = mapping(bufnr, 'n', '<Esc>')
  cancel = assert(cancel, 'cancel is available')
  cancel()
end)

test.run('audio device filter keeps the cursor at the end of the query', function()
  local win, bufnr = open_picker({ 'USB Headset', 'Built-in Audio' }, function() end)
  if not bufnr then
    return
  end
  local start_filter = mapping(bufnr, 'n', 'i')
  test.ok(start_filter ~= nil, 'i opens the filter row')
  start_filter = assert(start_filter, 'start_filter is available')
  start_filter()
  -- startinsert! appends after the prompt so typing does not overwrite the
  -- space in `> ` and leave a trailing space in the query.
  test.eq(vim.api.nvim_win_get_cursor(win)[2], 2,
    'the filter starts at the end of the empty prompt')
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> u' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  test.eq(vim.api.nvim_win_get_cursor(win)[2], 3,
    'the first typed character leaves the cursor after the query')
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> usb' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1], '> usb',
    'the rendered prompt keeps the typed text')
  test.eq(vim.api.nvim_win_get_cursor(win)[2], 5,
    'continued typing stays at the end of the query')
  local cancel = mapping(bufnr, 'i', '<Esc>')
  if cancel then
    cancel()
  end
end)

test.run('audio device filter matches a device name typed at the prompt', function()
  local chosen = 'unset'
  local win, bufnr = open_picker({ 'Built-in Audio', 'USB Headset' }, function(value)
    chosen = value
  end)
  if not bufnr then
    return
  end
  local start_filter = mapping(bufnr, 'n', 'i')
  test.ok(start_filter ~= nil, 'i opens the filter row')
  start_filter = assert(start_filter, 'start_filter is available')
  start_filter()

  -- Mimic insert-mode typing: insert each character at the cursor the way
  -- Neovim does, then let the picker's TextChangedI handler re-filter. Before
  -- the cursor fix the first character landed before the `> ` space, leaving a
  -- trailing space in the query so every device disappeared.
  for _, ch in ipairs({ 'B', 'u', 'i', 'l', 't', '-', 'i', 'n', ' ', 'A', 'u', 'd', 'i', 'o' }) do
    local col = vim.api.nvim_win_get_cursor(win)[2]
    vim.api.nvim_buf_set_text(bufnr, 0, col, 0, col, { ch })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], '> Built-in Audio', 'typed characters keep their order after the prompt')
  test.eq(vim.tbl_contains(lines, '  Built-in Audio'), true,
    'typing the exact device name keeps it in the list')

  local apply = mapping(bufnr, 'i', '<CR>')
  apply = assert(apply, 'apply is available')
  apply()
  local choose = mapping(bufnr, 'n', '<CR>')
  choose = assert(choose, 'choose is available')
  choose()
  test.eq(chosen, 'Built-in Audio', 'the typed device name can be selected')
end)

test.finish()
