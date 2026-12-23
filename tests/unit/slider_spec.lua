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

slider.shutdown()
test.finish()
