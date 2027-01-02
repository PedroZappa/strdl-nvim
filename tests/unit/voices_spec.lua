--- Deterministic unit specs for the voice handle picker and literal edits.
---
--- Covers cursor resolution, insert/swap/preview actions, quote and chain
--- preservation, one undo step, refusal paths and the built-in float picker.
--- No evaluation, browser or network is involved.
---@module 'tests.unit.voices_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local voices = require('strdl.voices')

--- Create a Strudel scratch buffer.
---@param lines string[] Initial lines.
---@return bufnr New buffer number.
---@private
local function scratch(lines)
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_name(bufnr, vim.fn.tempname() .. '.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  vim.bo[bufnr].undolevels = 1000
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].undolevels = vim.bo[bufnr].undolevels
  return bufnr
end

--- Count `User StrdlEvalPre` events emitted during a callback.
---@param fn callback Operation under test.
---@return integer Number of evaluation events.
---@private
local function count_evals(fn)
  local count = 0
  local group = vim.api.nvim_create_augroup('StrdlVoicesSpec', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'StrdlEvalPre',
    callback = function() count = count + 1 end,
  })
  fn()
  vim.api.nvim_del_augroup_by_id(group)
  return count
end

test.run('sound_at_cursor resolves quoted s and sound literals', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)', 'sound(\'gm_piano\')' })
  local multi = voices.sound_at_cursor(bufnr, 0, 4)
  test.ok(multi ~= nil, 'cursor inside multi-token literal resolves')
  test.eq(multi.quote, '"', 'quote style is recorded')
  test.eq(multi.content, 'bd sd', 'literal content is recorded')
  test.eq(#multi.tokens, 2, 'two mini-notation tokens are found')
  test.eq(multi.token.text, 'bd', 'token under cursor is resolved')

  local single = voices.sound_at_cursor(bufnr, 1, 10)
  test.ok(single ~= nil, 'cursor inside sound literal resolves')
  test.eq(single.quote, "'", 'single quote style is recorded')
  test.eq(single.content, 'gm_piano', 'single handle literal content')
  test.eq(#single.tokens, 1, 'one token is found')

  test.eq(voices.sound_at_cursor(bufnr, 0, 0), nil,
    'cursor before the call does not resolve')
  test.eq(voices.sound_at_cursor(bufnr, 0, 18), nil,
    'cursor in trailing chain does not resolve')

  local comment = scratch({ '// s("bd")' })
  test.eq(voices.sound_at_cursor(comment, 0, 7), nil,
    'commented literal is refused')
end)

test.run('swap preserves quote style, mini tokens and trailing chain in one undo', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)' })
  local range = voices.sound_at_cursor(bufnr, 0, 4)
  local evals = count_evals(function()
    local ok, err = voices.apply_voice(bufnr, range, 'cp', 'swap')
    test.eq(err, nil, 'swap succeeds')
    test.eq(ok, true, 'swap returns true')
  end)
  test.eq(evals, 0, 'swap never evaluates')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("cp sd").gain(0.8)', 'only the token under the cursor changes')
  vim.cmd('undo')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("bd sd").gain(0.8)', 'swap is one undo step')

  local single = scratch({ "sound('gm_piano').room(0.4)" })
  local single_range = voices.sound_at_cursor(single, 0, 10)
  local ok, err = voices.apply_voice(single, single_range, 'gm_epiano1', 'swap')
  test.eq(err, nil, 'single-handle swap succeeds')
  test.eq(ok, true, 'single-handle swap returns true')
  test.eq(vim.api.nvim_buf_get_lines(single, 0, 1, false)[1],
    "sound('gm_epiano1').room(0.4)", 'single handle and chain are preserved')
end)

test.run('insert and preview_only actions follow the ADR-0103 contract', function()
  local bufnr = scratch({ 'note("<c4 e4>")' })
  local evals = count_evals(function()
    local ok, err = voices.apply_voice(bufnr, nil, 'bd', 'insert')
    test.eq(err, nil, 'insert succeeds')
    test.eq(ok, true, 'insert returns true')
  end)
  test.eq(evals, 0, 'insert never evaluates')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("bd")note("<c4 e4>")', 'insert places s("<voice>") at the cursor')

  local preview = scratch({ 's("bd sd").gain(0.8)' })
  local range = voices.sound_at_cursor(preview, 0, 4)
  local ok, result = voices.apply_voice(preview, range, 'cp', 'preview_only')
  test.eq(ok, true, 'preview_only succeeds')
  test.eq(result.line, 's("cp sd").gain(0.8)', 'preview shows resulting line')
  test.eq(vim.api.nvim_buf_get_lines(preview, 0, 1, false)[1],
    's("bd sd").gain(0.8)', 'preview_only does not edit')
end)

test.run('swap refuses invalid literals, unknown voices and unmodifiable buffers', function()
  local bufnr = scratch({ 'note("c4")' })
  local ok, err = voices.apply_voice(bufnr, nil, 'bd', 'swap')
  test.eq(ok, false, 'swap outside a literal is refused')
  test.eq(err.code, 'invalid_voice_literal', 'refusal has a structured code')

  local range = voices.sound_at_cursor(bufnr, 0, 0)
  local unknown_ok, unknown_err = voices.apply_voice(bufnr, range,
    'no_such_voice', 'insert')
  test.eq(unknown_ok, false, 'unknown voice is refused')
  test.eq(unknown_err.code, 'unknown_voice', 'unknown voice code is returned')

  local bad_action, bad_err = voices.apply_voice(bufnr, range, 'bd', 'bogus')
  test.eq(bad_action, false, 'unknown action is refused')
  test.eq(bad_err.code, 'invalid_action', 'invalid action code is returned')

  vim.bo[bufnr].modifiable = false
  local locked_ok, locked_err = voices.apply_voice(bufnr, range, 'bd', 'insert')
  test.eq(locked_ok, false, 'unmodifiable buffer is refused')
  test.eq(locked_err.code, 'unmodifiable_buffer', 'unmodifiable code is returned')
end)

test.run('shared picker source exposes identical actions and metadata', function()
  test.eq(#voices.SOURCE.ACTIONS, 3, 'insert, swap and preview_only actions')
  local action, err = voices.SOURCE.normalize_action('insert_at_cursor')
  test.eq(action, 'insert', 'alias normalizes')
  test.eq(err, nil, 'no error for valid action')
  test.eq(voices.SOURCE.normalize_action('bogus'), nil, 'unknown action rejected')
  local entries = voices.SOURCE.available({ filter = 'AJKPercusyn' })
  test.eq(#entries, 5, 'available forwards the substring filter')
  test.eq(entries[1].name, 'AJKPercusyn', 'exact handle sorts first')
  test.ok(voices.SOURCE.format_item(entries[1]):find('AJKPercusyn', 1, true),
    'format_item includes the handle name')
  local lines, preview_err = voices.SOURCE.preview_lines(entries[1])
  test.eq(preview_err, nil, 'preview_lines succeeds')
  test.eq(lines[1], 's("AJKPercusyn")', 'preview shows the handle call')
  test.eq(voices.pick({ action = 'bogus' }), false, 'pick rejects invalid action')
end)

--- Find an owned float buffer by buffer name.
---
---@param name string Exact buffer name.
---@return bufnr|nil Matching buffer, or nil when absent.
---@private
local function float_buffer(name)
  for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(bufnr)
      and vim.api.nvim_buf_get_name(bufnr) == name then
      return bufnr
    end
  end
  return nil
end

--- Flatten a float window title into plain text.
---
--- Neovim normalizes `title` strings into a list of `{ text, hl }` chunks.
---@param config table Window config from `nvim_win_get_config`.
---@return string Plain title text.
---@private
local function title_text(config)
  local parts = {}
  for _, chunk in ipairs(type(config.title) == 'table' and config.title or {}) do
    parts[#parts + 1] = tostring(chunk[1] or '')
  end
  return type(config.title) == 'string' and config.title or table.concat(parts)
end

--- Dismiss the active float picker via its buffer-local cancel mapping.
---
--- Invoking the registered callback avoids depending on terminal input in a
--- headless `-l` spec while exercising the real cancel path.
---@private
---@return nil Nothing; closes the owned float buffers.
local function close_picker()
  local buf = float_buffer('strdl://scaffold/picker')
  if not buf then
    return
  end
  vim.cmd('stopinsert')
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
    if map.desc == 'Cancel scaffold picker' and type(map.callback) == 'function' then
      map.callback()
    end
  end
end

test.run('voice picker opens a rounded fuzzy float with preview and no fallback', function()
  local bufnr = scratch({ 'setcpm(120/4)' })
  local select_calls = 0
  local original_select = vim.ui.select
  vim.ui.select = function() select_calls = select_calls + 1 end
  local opened, evals = false, 0
  local group = vim.api.nvim_create_augroup('StrdlVoicesFloatSpec', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group, pattern = 'StrdlEvalPre',
    callback = function() evals = evals + 1 end,
  })
  opened = voices.pick({ filter = 'AJKPercusyn', action = 'preview_only',
    bufnr = bufnr })
  vim.api.nvim_del_augroup_by_id(group)
  vim.ui.select = original_select
  test.eq(opened, true, 'float picker opens for voice entries')
  test.eq(select_calls, 0, 'vim.ui.select fallback is never used')
  test.eq(evals, 0, 'opening the picker never evaluates')
  local picker_buf = float_buffer('strdl://scaffold/picker')
  local preview_buf = float_buffer('strdl://scaffold/picker-preview')
  test.ok(picker_buf ~= nil, 'picker float buffer is owned')
  test.ok(preview_buf ~= nil, 'preview float buffer is owned')
  local lines = vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)
  test.eq(lines[1], '> AJKPercusyn', 'prompt carries the initial filter')
  test.ok(lines[2]:find('AJKPercusyn', 1, true), 'choices list matching handles')
  local preview = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
  test.eq(preview[1], 'Action: preview_only', 'preview shows the active action')
  test.eq(preview[2], 's("AJKPercusyn")', 'preview shows the highlighted handle')
  local win = vim.fn.bufwinid(picker_buf)
  local config = vim.api.nvim_win_get_config(win)
  test.eq(type(config.border) == 'table' and #config.border, 8,
    'picker uses a rounded eight-piece border')
  test.eq(config.style, 'minimal', 'picker uses minimal style')
  test.eq(config.focusable, true, 'picker float is focusable')
  test.ok(title_text(config):find('preview_only', 1, true),
    'float title shows the active action')
  close_picker()
  test.eq(float_buffer('strdl://scaffold/picker'), nil, 'picker buffer closes on cancel')
  test.eq(float_buffer('strdl://scaffold/picker-preview'), nil,
    'preview buffer closes on cancel')
end)

test.run('command arguments split reserved action keywords from the filter', function()
  local action, filter = voices.parse_args('swap AJKPercusyn')
  test.eq(action, 'swap', 'leading action keyword resolves')
  test.eq(filter, 'AJKPercusyn', 'remaining words become the filter')
  action, filter = voices.parse_args('AJKPercusyn')
  test.eq(action, nil, 'non-keyword first word is not an action')
  test.eq(filter, 'AJKPercusyn', 'whole argument becomes the filter')
  action, filter = voices.parse_args('PREVIEW_ONLY dough-piano')
  test.eq(action, 'preview_only', 'action keyword is case-insensitive')
  test.eq(filter, 'dough-piano', 'filter keeps its spelling')
  action, filter = voices.parse_args('   ')
  test.eq(action, nil, 'blank command has no action')
  test.eq(filter, nil, 'blank command has no filter')
end)

test.run('default action follows the cursor literal and agrees with load', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)', 'note("c4")' })
  vim.api.nvim_win_set_cursor(0, { 1, 4 })
  test.eq(voices.default_action(bufnr), 'swap', 'cursor inside s literal defaults to swap')
  vim.api.nvim_win_set_cursor(0, { 2, 2 })
  test.eq(voices.default_action(bufnr), 'insert', 'cursor outside literal defaults to insert')
  vim.api.nvim_win_set_cursor(0, { 1, 4 })
  local range = voices.sound_at_cursor(bufnr)
  local ok = voices.load({ name = 'cp' }, { bufnr = bufnr, range = range })
  test.eq(ok, true, 'load uses the captured cursor range')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1],
    's("cp sd").gain(0.8)', 'load swaps the token under the cursor')
end)

test.run('cursor-derived action opens entries directly with Tab cycling', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)' })
  vim.api.nvim_win_set_cursor(0, { 1, 4 })
  test.eq(voices.pick({ args = 'AJKPercusyn', bufnr = bufnr }), true,
    'command args open the entry float without an action prompt')
  local picker_buf = float_buffer('strdl://scaffold/picker')
  local preview_buf = float_buffer('strdl://scaffold/picker-preview')
  test.ok(picker_buf ~= nil, 'entry float buffer is owned')
  local win = vim.fn.bufwinid(picker_buf)
  local config = vim.api.nvim_win_get_config(win)
  test.ok(title_text(config):find('swap', 1, true),
    'title shows the cursor-derived swap default')
  local preview = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
  test.ok(preview[1] == 'Action: swap', 'preview shows swap')
  test.ok(preview[#preview]:find('Result: s("AJKPercusyn sd")', 1, true),
    'preview shows the resulting line for the cursor range')
  local toggle
  for _, map in ipairs(vim.api.nvim_buf_get_keymap(picker_buf, 'i')) do
    if map.desc == 'Toggle picker variant' and type(map.callback) == 'function' then
      toggle = map.callback
    end
  end
  test.ok(toggle ~= nil, 'Tab toggle mapping is registered')
  toggle()
  config = vim.api.nvim_win_get_config(win)
  test.ok(title_text(config):find('preview_only', 1, true),
    'Tab cycles from swap to preview_only in the float title')
  preview = vim.api.nvim_buf_get_lines(preview_buf, 0, -1, false)
  test.eq(preview[1], 'Action: preview_only', 'Tab updates the preview action')
  close_picker()
end)

test.run('swap seeds the fuzzy prompt with the current handle category', function()
  local bufnr = scratch({ 's("bd sd").gain(0.8)' })
  vim.api.nvim_win_set_cursor(0, { 1, 4 })
  local range = voices.sound_at_cursor(bufnr)
  test.eq(voices.swap_seed(range, nil), 'uzu-drumkit',
    'known drum handle seeds its source-derived category')
  test.eq(voices.swap_seed(range, 'cp'), nil,
    'an explicit filter overrides the category seed')
  local unknown = scratch({ 's("custom_voice").gain(0.8)' })
  vim.api.nvim_win_set_cursor(0, { 1, 5 })
  test.eq(voices.swap_seed(voices.sound_at_cursor(unknown), nil), nil,
    'an unknown handle leaves the prompt empty')

  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 1, 4 })
  test.eq(voices.pick({ args = '', bufnr = bufnr }), true,
    'swap picker opens with the seeded category')
  local picker_buf = float_buffer('strdl://scaffold/picker')
  local lines = vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)
  test.eq(lines[1], '> uzu-drumkit', 'prompt shows the seeded category')
  local visible = table.concat(lines, '\n')
  test.ok(visible:find('cp', 1, true), 'sensible drum swap cp is offered')
  test.ok(visible:find('sd', 1, true), 'sibling drum handle sd is offered')
  test.eq(visible:find('AJKPercusyn', 1, true), nil,
    'unrelated synth handles are filtered out')
  close_picker()

  test.eq(voices.pick({ args = 'cp', bufnr = bufnr }), true,
    'explicit filter still opens the picker')
  lines = vim.api.nvim_buf_get_lines(float_buffer('strdl://scaffold/picker'),
    0, 1, false)
  test.eq(lines[1], '> cp', 'explicit filter replaces the category seed')
  close_picker()
end)

test.run('prompt_action forces the action float with all three actions', function()
  local bufnr = scratch({ 'setcpm(120/4)' })
  test.eq(voices.pick({ bufnr = bufnr, prompt_action = true }), true,
    'prompt_action opens the action float')
  local picker_buf = float_buffer('strdl://scaffold/picker')
  test.ok(picker_buf ~= nil, 'action float buffer is owned')
  local lines = vim.api.nvim_buf_get_lines(picker_buf, 0, -1, false)
  test.eq(lines[1], '> ', 'action float starts with an empty prompt')
  test.eq(#lines, 4, 'three actions follow the prompt line')
  test.ok(lines[2]:find('insert s("<voice>")', 1, true), 'insert action is offered')
  test.ok(lines[3]:find('swap handle at cursor', 1, true), 'swap action is offered')
  test.ok(lines[4]:find('preview only', 1, true), 'preview_only action is offered')
  close_picker()
end)

test.run('explicit swap refuses before opening a picker on invalid cursors', function()
  local bufnr = scratch({ 'note("c4")' })
  vim.api.nvim_win_set_cursor(0, { 1, 2 })
  test.eq(voices.swap_refusal(bufnr, voices.sound_at_cursor(bufnr)).code,
    'invalid_voice_literal', 'pure refusal reports a structured code')
  local warnings = {}
  local original_notify = vim.notify
  vim.notify = function(message, level)
    if level == vim.log.levels.WARN then
      warnings[#warnings + 1] = tostring(message)
    end
  end
  local opened = voices.pick({ args = 'swap', bufnr = bufnr })
  vim.notify = original_notify
  test.eq(opened, false, 'swap picker does not open on an invalid cursor')
  test.eq(#warnings, 1, 'one WARN is emitted before the picker')
  test.eq(warnings[1], 'cursor is not inside a quoted s/sound literal',
    'refusal names the missing literal')
  test.eq(float_buffer('strdl://scaffold/picker'), nil, 'no float buffer is created')
end)

test.finish()
