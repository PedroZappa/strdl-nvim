--- Deterministic specs for widget option-key completion.
---@module 'tests.unit.completion_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local completion = require('strdl.completion')

completion.setup()

test.run('widget option detection covers underscored and chained spellings', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4")._pianoroll({ cycles: 2, pl'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local ctx = completion.options_at(bufnr, 0, #line)
  test.ok(ctx ~= nil, 'cursor inside an options block gets a context')
  test.eq(ctx.method, '_pianoroll', 'method name is resolved')
  test.eq(ctx.start_col, #line - 2, 'prefix start column is exact')
  local labels = vim.tbl_map(function(item) return item.label end, ctx.items)
  test.ok(vim.tbl_contains(labels, 'playhead'), 'playhead option is offered')
  test.ok(vim.tbl_contains(labels, 'cycles'), 'cycles option is offered')

  local bare = 'note("c4").pianoroll({ la'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { bare })
  local bare_ctx = completion.options_at(bufnr, 0, #bare)
  test.ok(bare_ctx ~= nil and bare_ctx.method == 'pianoroll',
    'bare full-window spelling shares the option schema')
  test.ok(vim.tbl_contains(vim.tbl_map(function(i) return i.label end, bare_ctx.items), 'labels'),
    'bare method offers its options')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('widget option detection excludes strings, closes and unknown calls', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local string_line = 'note("c4")._pianoroll({ color: "#ff'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { string_line })
  test.eq(completion.options_at(bufnr, 0, #string_line), nil,
    'cursor inside a quoted value does not offer option keys')

  local closed = 'note("c4")._pianoroll({ cycles: 2 })'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { closed })
  test.eq(completion.options_at(bufnr, 0, #closed), nil,
    'cursor outside the options block gets no context')

  local unknown = 'note("c4").custom({ foo: 1, ba'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { unknown })
  test.eq(completion.options_at(bufnr, 0, #unknown), nil,
    'unknown methods do not get widget option candidates')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('widget option completion feeds built-in complete() from the main loop', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4")._spiral({ st'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  vim.api.nvim_set_current_buf(bufnr)
  vim.api.nvim_win_set_cursor(0, { 1, #line })
  local calls = {}
  local original_complete = vim.fn.complete
  vim.fn.complete = function(startcol, items)
    calls[#calls + 1] = { startcol = startcol, items = items }
    return 0
  end
  local ok = completion.complete(bufnr)
  vim.fn.complete = original_complete
  test.eq(ok, true, 'completion was dispatched')
  test.eq(#calls, 1, 'complete() called once')
  test.eq(calls[1].startcol, #line - 1, 'replacement starts at the key prefix')
  local stretch = nil
  for _, item in ipairs(calls[1].items) do
    if item.word == 'stretch:' then stretch = item end
  end
  test.ok(stretch ~= nil, 'stretch option is present')
  test.ok(stretch.info ~= '', 'option documentation is carried into the popup')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

completion.shutdown()
test.finish()
