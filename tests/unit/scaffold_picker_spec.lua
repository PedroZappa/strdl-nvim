--- Deterministic unit spec for the scaffold fuzzy float picker.
--
-- Exercises subsequence matching, filtering, the two-float lifecycle,
-- selection navigation, live preview updates, numeric input mode and
-- `<CR>` / `<Esc>` teardown. Uses headless Neovim floats only; no real
-- browser, LSP server or interactive terminal is required.
---@module 'tests.unit.scaffold_picker_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local picker = require('strdl.scaffold_picker')

--- Invoke one buffer-local keymap callback by mode and lhs.
---@param bufnr bufnr Picker buffer.
---@param mode string Neovim mode, e.g. `'i'`.
---@param lhs string Key sequence to look up.
---@return nil Nothing; invokes the mapped callback when present.
---@private
local function press(bufnr, mode, lhs)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
    if mapping.lhs == lhs and type(mapping.callback) == 'function' then
      mapping.callback()
      return
    end
  end
end

--- Read the lines of a named float buffer.
---@param name string Buffer name.
---@return string[] Lines in the buffer.
---@private
local function float_lines(name)
  local bufnr = vim.fn.bufnr(name)
  return vim.api.nvim_buf_is_valid(bufnr)
    and vim.api.nvim_buf_get_lines(bufnr, 0, -1, false) or {}
end

test.run('fuzzy matching and filtering preserve order', function()
  test.eq(picker.matches('syncopated', 'sync'), true, 'subsequence prefix matches')
  test.eq(picker.matches('syncopated', 'sp'), true, 'sparse subsequence matches')
  test.eq(picker.matches('syncopated', 'zz'), false, 'absent characters do not match')
  test.eq(picker.matches('house', ''), true, 'empty query matches everything')
  local choices = {
    { label = 'simple', value = 'simple' },
    { label = 'syncopated', value = 'syncopated' },
    { label = 'polyrhythmic', value = 'polyrhythmic' },
  }
  local filtered = picker.filter(choices, 's')
  test.eq(#filtered, 2, 'filter narrows the choices')
  test.eq(filtered[1].value, 'simple', 'original order is preserved')
end)

test.run('choice floats render previews and navigate before confirming', function()
  local chosen
  local opened = picker.open({
    title = ' Motif style ',
    choices = {
      { label = 'simple', value = 'simple' },
      { label = 'syncopated', value = 'syncopated' },
    },
    preview = function(choice) return { 'preview: ' .. tostring(choice) } end,
    on_choice = function(value) chosen = value end,
  })
  test.eq(opened, true, 'float picker opened')
  test.eq(#vim.api.nvim_list_wins(), 3, 'query and preview floats are visible')
  test.eq(float_lines('strdl://scaffold/picker')[1], '> ', 'query line starts empty')
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'preview: simple',
    'preview reflects the first choice')
  local bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  press(bufnr, 'i', '<Down>')
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'preview: syncopated',
    'preview updates on navigation')
  press(bufnr, 'i', '<CR>')
  vim.wait(500, function() return chosen ~= nil end, 10)
  test.eq(chosen, 'syncopated', 'selection is returned')
  test.eq(#vim.api.nvim_list_wins(), 1, 'both floats are closed on confirm')
end)

test.run('escape cancels the picker and input mode returns typed text', function()
  local cancelled, typed = false, nil
  picker.open({
    choices = { { label = 'house', value = 'house' } },
    preview = function() return { 'house preview' } end,
    on_cancel = function() cancelled = true end,
  })
  local bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  press(bufnr, 'i', '<Esc>')
  vim.wait(500, function() return cancelled end, 10)
  test.eq(cancelled, true, 'escape reports cancellation')
  test.eq(#vim.api.nvim_list_wins(), 1, 'floats close on cancel')

  picker.open({
    input = true, initial = '124',
    preview = function(value) return { 'setcpm(' .. tostring(value) .. '/4)' } end,
    on_choice = function(value) typed = value end,
  })
  bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  test.eq(float_lines('strdl://scaffold/picker')[1], '> 124', 'input starts with default')
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'setcpm(124/4)',
    'numeric input previews live')
  press(bufnr, 'i', '<CR>')
  vim.wait(500, function() return typed ~= nil end, 10)
  test.eq(typed, '124', 'typed value is returned')
  test.eq(#vim.api.nvim_list_wins(), 1, 'input floats close on confirm')
end)

test.run('preview float requests pinned Tree-sitter highlighting', function()
  local original = package.loaded['strdl.ts']
  local highlighted
  package.loaded['strdl.ts'] = {
    start = function(bufnr)
      highlighted = bufnr
      return true, nil
    end,
  }
  local opened = picker.open({
    choices = { { label = 'minimal', value = 'minimal' } },
    preview = function() return { 'const intro = 1' } end,
    on_choice = function() end,
  })
  package.loaded['strdl.ts'] = original
  test.eq(opened, true, 'picker opened with stubbed parser')
  local preview_buf = vim.fn.bufnr('strdl://scaffold/picker-preview')
  test.eq(highlighted, preview_buf, 'Tree-sitter starts on the preview buffer')
  test.eq(vim.bo[preview_buf].filetype, '', 'preview filetype stays empty to avoid ftplugin side effects')
  for _, km in ipairs(vim.api.nvim_buf_get_keymap(vim.fn.bufnr('strdl://scaffold/picker'), 'i')) do
    if km.lhs == '<CR>' then km.callback() end
  end
  vim.wait(500, function() return #vim.api.nvim_list_wins() == 1 end, 10)
end)

test.run('typing preserves spaces and never resets the insert cursor', function()
  local typed
  local opened = picker.open({
    title = ' Section cycles ', input = true, initial = '4 8',
    preview = function(value) return { 'cycles: ' .. tostring(value) } end,
    on_choice = function(value) typed = value end,
  })
  test.eq(opened, true, 'input float opened')
  local bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  local prompt_win = vim.fn.win_findbuf(bufnr)[1]
  local start_cursor = vim.api.nvim_win_get_cursor(prompt_win)
  test.eq(start_cursor[2], #('> 4 8'), 'cursor starts at the end of the prompt')

  -- Simulate typing a space followed by digits; render must leave the cursor
  -- where the insert keystrokes placed it so the next character lands in order.
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> 4 8 ' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  local after_cursor = vim.api.nvim_win_get_cursor(prompt_win)
  test.eq(after_cursor[1], start_cursor[1], 'render keeps the cursor on the prompt line')
  test.eq(after_cursor[2], start_cursor[2],
    'render does not move the cursor while typing')
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'cycles: 4 8',
    'trailing space is kept in the prompt and trimmed only for the preview')

  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '> 4 8 8 4' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  for _, km in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'i')) do
    if km.lhs == '<CR>' then km.callback() end
  end
  vim.wait(500, function() return typed ~= nil end, 10)
  test.eq(typed, '4 8 8 4', 'confirm returns the typed cycles with spaces intact')
  test.eq(#vim.api.nvim_list_wins(), 1, 'input floats close on confirm')
end)

test.run('Tab toggles the picker variant and refreshes the preview', function()
  local slider = false
  local chosen
  picker.open({
    title = ' Effect ',
    choices = { { label = 'dub', value = 'dub' } },
    preview = function(choice)
      return { choice .. (slider and '*' or '') }
    end,
    on_toggle = function() slider = not slider end,
    on_choice = function(value) chosen = value end,
  })
  local bufnr = vim.fn.bufnr('strdl://scaffold/picker')
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'dub',
    'static variant is previewed initially')
  for _, km in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'i')) do
    if km.lhs == '<Tab>' then km.callback() end
  end
  test.eq(float_lines('strdl://scaffold/picker-preview')[1], 'dub*',
    'Tab switches to the slider variant and redraws the preview')
  for _, km in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'i')) do
    if km.lhs == '<CR>' then km.callback() end
  end
  vim.wait(500, function() return chosen ~= nil end, 10)
  test.eq(chosen, 'dub', 'confirm still returns the chosen value')
end)

test.finish()
