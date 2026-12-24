--- Deterministic specs for editor-side live slider controls (ADR-0070).
---@module 'tests.unit.slider_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local slider = require('strdl.slider')

slider.setup({ enabled = true })

local NS = vim.api.nvim_create_namespace('strdl_slider')

test.run('slider detection renders extmarks and adjusts values without buffer edits', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local lines = {
    '// slider(0.9, 0, 1)',
    'note("c4 e4").gain(slider(0.5, 0, 1, 0.1))',
  }
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  local found = slider.refresh(bufnr)
  test.eq(#found, 1, 'only the code slider is detected')
  test.eq(found[1].id, 'slider_buf_47', 'buffer-derived id matches hidden-page offsets')
  test.eq(found[1].value, 0.5, 'initial value parsed')
  test.eq(found[1].min, 0, 'min parsed')
  test.eq(found[1].max, 1, 'max parsed')
  test.eq(found[1].step, 0.1, 'step parsed')

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'one virtual-text extmark rendered')
  test.eq(marks[1][2], 1, 'extmark is on the code line')
  test.ok(marks[1][4].virt_text[1][1]:find('0%.5', 1, false) ~= nil,
    'bar label shows the current value')

  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  test.eq(slider.adjust(bufnr, 1, 1), true, 'adjust succeeds on the slider line')
  test.ok(math.abs(found[1].value - 0.6) < 1e-9, 'value advances by one step')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[2], lines[2],
    'buffer text is never mutated')
  local updated = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.ok(updated[1][4].virt_text[1][1]:find('0%.6', 1, false) ~= nil,
    'bar label updates after adjustment')

  slider.set_enabled(false)
  test.eq(slider.is_enabled(), false, 'slider controls can be disabled')
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0,
    'extmarks are removed when disabled')
  slider.set_enabled(true)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('slider values clamp to [min, max] and unicode prefixes keep ids aligned', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local prefix = '♪ '
  local line = prefix .. 'note("c4").gain(slider(5, 0, 2, 0.5))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 1, 'slider after unicode prefix detected')
  test.eq(found[1].value, 2, 'initial value clamped to [min, max]')
  test.eq(found[1].id, 'slider_buf_25', 'UTF-16 offset matches the hidden page')
  test.eq(found[1].step, 0.5, 'explicit step parsed')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('text changes refresh slider extmarks on strudel buffers', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'slider-text-changed.strudel')
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4").gain(slider(0.25, 0, 1, 0.1))',
  })
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = bufnr })
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {})
  test.eq(#marks, 1, 'TextChanged renders the slider extmark')

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")' })
  vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0,
    'TextChangedI removes stale slider extmarks')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('multi-slider lines choose the nearest column and reject invalid values', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4").gain(slider(0.2, 0, 1, 0.1)).lpf(slider(0.8, 0, 1, 0.1))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  test.eq(#found, 2, 'two sliders on one row are tracked')
  local first_col, second_col = found[1].col, found[2].col
  test.ok(first_col < second_col, 'descriptors keep source column order')

  test.eq(slider.hit_test(bufnr, 0, first_col).id, found[1].id,
    'hit_test selects the left slider near its column')
  test.eq(slider.hit_test(bufnr, 0, second_col).id, found[2].id,
    'hit_test selects the right slider near its column')
  test.eq(slider.hit_test(bufnr, 0, math.floor((first_col + second_col) / 2)).col,
    first_col, 'equidistant clicks resolve to the leftmost slider')

  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 1, second_col })
  test.eq(slider.adjust(bufnr, 1, 1), true, 'adjust succeeds on a shared line')
  test.ok(math.abs(found[2].value - 0.9) < 1e-9, 'nearest right slider advanced')
  test.ok(math.abs(found[1].value - 0.2) < 1e-9, 'left slider is untouched')
  test.eq(slider.set_value(bufnr, found[1].id, 0 / 0), false,
    'NaN values are rejected without weakening slider.set validation')
  test.eq(slider.set_value(bufnr, found[1].id, math.huge), false,
    'infinite values are rejected')
  test.ok(math.abs(found[1].value - 0.2) < 1e-9, 'invalid values leave state intact')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('opt-in mouse drag updates the nearest slider without buffer edits', function()
  slider.setup({ enabled = true, mouse = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4").gain(slider(0.5, 0, 1, 0.1))'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local found = slider.refresh(bufnr)
  local original_getmousepos = vim.fn.getmousepos
  local mouse = { line = 1, column = 1, winid = 1000 }
  vim.fn.getmousepos = function() return mouse end
  local bufnr_before = vim.api.nvim_get_current_buf()
  vim.api.nvim_set_current_buf(bufnr)
  mouse.column = found[1].col + 11
  test.eq(slider.mouse_down(bufnr), true, 'mouse_down captures the slider')
  test.ok(math.abs(found[1].value - 1) < 1e-9, 'drag right reaches the max')
  mouse.column = found[1].col + 2
  test.eq(slider.mouse_drag(bufnr), true, 'mouse_drag updates the active slider')
  test.ok(math.abs(found[1].value - 0.1) < 1e-9, 'drag left moves by quantized steps')
  test.eq(slider.mouse_release(bufnr), true, 'mouse_release ends the drag')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[1], line,
    'mouse dragging never mutates buffer text')
  vim.fn.getmousepos = original_getmousepos
  vim.api.nvim_set_current_buf(bufnr_before)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  slider.setup({ enabled = true, mouse = false })
end)

slider.shutdown()
test.finish()
