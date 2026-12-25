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
  test.ok(not vim.tbl_contains(labels, 'cycles'),
    'already used cycles option is excluded from remaining keys')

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

test.run('comma after an option value offers only remaining widget keys', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local line = 'note("c4").pianoroll({ labels: 1,'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local ctx = completion.options_at(bufnr, 0, #line)
  test.ok(ctx ~= nil, 'comma reopens option completion')
  test.eq(ctx.start_col, #line, 'replacement starts at the cursor')
  local labels = vim.tbl_map(function(item) return item.label end, ctx.items)
  test.ok(not vim.tbl_contains(labels, 'labels'), 'used labels key is excluded')
  test.ok(vim.tbl_contains(labels, 'cycles') and vim.tbl_contains(labels, 'fold'),
    'remaining option keys are offered')

  local partial = 'note("c4").pianoroll({ labels: 1, fo'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { partial })
  local partial_ctx = completion.options_at(bufnr, 0, #partial)
  test.ok(partial_ctx ~= nil and partial_ctx.start_col == #partial - 2,
    'partial key after comma replaces only the new prefix')
  test.ok(vim.tbl_contains(vim.tbl_map(function(i) return i.label end,
    partial_ctx.items), 'fold'), 'remaining fold key is offered')

  local nested = 'note("c4").pianoroll({ active: "#f,0", labels: 1, '
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { nested })
  local nested_ctx = completion.options_at(bufnr, 0, #nested)
  test.ok(nested_ctx ~= nil, 'commas inside string values do not split entries')
  local nested_labels = vim.tbl_map(function(i) return i.label end, nested_ctx.items)
  test.ok(not vim.tbl_contains(nested_labels, 'active')
    and not vim.tbl_contains(nested_labels, 'labels'),
    'both earlier keys are excluded')
  test.ok(vim.tbl_contains(nested_labels, 'cycles'), 'other keys remain available')

  local quoted = 'note("c4").pianoroll({ labels: 1, active: "#f'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { quoted })
  test.eq(completion.options_at(bufnr, 0, #quoted), nil,
    'cursor inside a string value after a comma offers no option keys')

  local exhausted = 'note("c4").pianoroll({ cycles: 1, playhead: 0.5, overscan: 2, '
    .. 'hideNegative: 1, vertical: 1, flipTime: 1, labels: 1, fold: 1, '
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { exhausted })
  test.eq(completion.options_at(bufnr, 0, #exhausted), nil,
    'no completion when every option key is already used')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('option completion generalizes to Hydra init and other option blocks', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  local init = 'await initHydra({ detectAudio: false,'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { init })
  local ctx = completion.options_at(bufnr, 0, #init)
  test.ok(ctx ~= nil and ctx.method == 'initHydra',
    'Hydra initHydra options block is recognised')
  local init_labels = vim.tbl_map(function(item) return item.label end, ctx.items)
  test.ok(not vim.tbl_contains(init_labels, 'detectAudio'), 'used detectAudio is excluded')
  test.ok(vim.tbl_contains(init_labels, 'feedStrudel')
    and vim.tbl_contains(init_labels, 'pixelated'), 'remaining Hydra keys are offered')

  local lfo = 'lfo({ control: "lpf", ra'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { lfo })
  local lfo_ctx = completion.options_at(bufnr, 0, #lfo)
  test.ok(lfo_ctx ~= nil and lfo_ctx.method == 'lfo',
    'non-visual option blocks are recognised')
  local lfo_labels = vim.tbl_map(function(item) return item.label end, lfo_ctx.items)
  test.ok(not vim.tbl_contains(lfo_labels, 'control'), 'used lfo key is excluded')
  test.ok(vim.tbl_contains(lfo_labels, 'rate'), 'remaining lfo key is offered')
  test.eq(lfo_ctx.start_col, #lfo - 2, 'partial key replaces only its own prefix')

  local capped = 'note("c4").pianoroll({'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { capped })
  local capped_ctx = completion.options_at(bufnr, 0, #capped)
  test.ok(capped_ctx ~= nil and #capped_ctx.items == 7,
    'option dropdown is capped at seven entries')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

completion.shutdown()
test.finish()
