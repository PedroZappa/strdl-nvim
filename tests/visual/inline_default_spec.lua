local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local visual = require('strdl.visual')
local inline = require('strdl.visual.inline')

local NS = vim.api.nvim_create_namespace(inline.NAMESPACE)

local function new_session()
  local handlers = {}
  local session = { name = 'default', requests = {} }
  function session:subscribe_events(handler)
    handlers[#handlers + 1] = handler
    return function() end
  end
  function session:control(method, args, callback)
    self.requests[#self.requests + 1] = { method = method, params = args[1] }
    local result = {}
    if method == 'start_visual' then
      result.stream_id = args[1].source .. '-1'
    end
    if callback then
      callback(nil, result)
    end
  end
  function session:status()
    return { state = 'ready', provider = 'fake', session = 'default' }
  end
  function session:transition() end
  return session
end

local function setup()
  local session = new_session()
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = { ['vim.ui.img'] = false, ['image.nvim'] = false, ueberzugpp = false, ansi = false, ascii = false },
    notify = function() end,
  })
  return session
end

local function source_buffer()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, {
    'note("c4 e4")._pianoroll()',
    's("bd sd")._punchcard()',
  })
  vim.api.nvim_win_set_buf(0, bufnr)
  return bufnr
end

local function inline_text(bufnr)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  local text = ''
  for _, mark in ipairs(marks) do
    for _, line in ipairs(mark[4].virt_lines or {}) do
      for _, chunk in ipairs(line) do
        text = text .. tostring(chunk[1]) .. '\n'
      end
    end
  end
  return text
end

test.run('inline is the default layout and eval renders inline', function()
  local bufnr = source_buffer()
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  local windows = #vim.api.nvim_list_wins()
  local session = setup()
  test.eq(config.get().visual.layout, 'inline', 'default layout is inline')
  test.eq(config.get().visual.eval_inline, true, 'eval renders inline by default')
  local result, err = visual.show({})
  test.eq(err, nil, tostring(err and err.message))
  test.eq(result.sources.native.layout, 'inline', 'default show uses inline')
  test.eq(#vim.api.nvim_list_wins(), windows, 'default show opens no float window')

  local code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), '\n')
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 2 }, scope = 'buffer', code = code },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 2 }, scope = 'buffer', ok = true },
  })
  local text = inline_text(bufnr)
  test.ok(text:find('pianoroll', 1, true) ~= nil, 'pianoroll widget rendered')
  test.ok(text:find('punchcard', 1, true) ~= nil, 'punchcard widget rendered')
  test.ok(text:find('c4 e4', 1, true) ~= nil, 'first mini string rendered')
  test.ok(text:find('bd sd', 1, true) ~= nil, 'second mini string rendered')
  local started = false
  for _, request in ipairs(session.requests) do
    if request.method == 'start_visual' and request.params.source == 'native' then
      started = true
    end
  end
  test.eq(started, true, 'eval posts a native visual stream so events can drive animation')
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), before), true,
    'buffer lines are untouched')
end)

test.run('eval_inline=false suppresses automatic inline output', function()
  local bufnr = source_buffer()
  local ok, cfg = config.setup({
    config_version = 1,
    visual = { eval_inline = false },
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config accepts eval_inline=false')
  visual.setup(cfg, {
    session = new_session(),
    features = { ['vim.ui.img'] = false, ['image.nvim'] = false, ueberzugpp = false, ansi = false, ascii = false },
    notify = function() end,
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 2 }, code = 'note("c4 e4")._pianoroll()' },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 2 }, ok = true },
  })
  test.eq(inline_text(bufnr), '', 'no automatic inline widget')
end)

test.run('explicit image source still gets a window', function()
  local bufnr = source_buffer()
  local windows = #vim.api.nvim_list_wins()
  setup()
  local result, err = visual.show({ source = 'draw' })
  test.eq(err, nil, tostring(err and err.message))
  test.eq(result.sources.draw.layout, 'float', 'float fallback for image source')
  test.ok(#vim.api.nvim_list_wins() > windows, 'a float window was opened')
end)

test.run('each widget renders below its own source line', function()
  local bufnr = source_buffer()
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  setup()
  local range = { start_row = 0, end_row = 2 }
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = { bufnr = bufnr, range = range, scope = 'buffer', code = table.concat(before, '\n') },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = range, scope = 'buffer', ok = true },
  })
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 2, 'one extmark per detected widget call')
  local rows = {}
  for _, mark in ipairs(marks) do
    rows[#rows + 1] = mark[2]
  end
  table.sort(rows)
  test.eq(rows[1], 0, 'pianoroll anchored to the first source line')
  test.eq(rows[2], 1, 'punchcard anchored to the second source line')

  local function text_of(mark)
    local out = ''
    for _, line in ipairs(mark[4].virt_lines or {}) do
      for _, chunk in ipairs(line) do
        out = out .. tostring(chunk[1]) .. '\n'
      end
    end
    return out
  end
  local first = marks[1][2] == 0 and marks[1] or marks[2]
  local second = marks[1][2] == 1 and marks[1] or marks[2]
  test.ok(text_of(first):find('pianoroll', 1, true) ~= nil, 'first anchor holds pianoroll')
  test.ok(text_of(first):find('c4 e4', 1, true) ~= nil, 'first anchor holds its pattern')
  test.ok(text_of(second):find('punchcard', 1, true) ~= nil, 'second anchor holds punchcard')
  test.ok(text_of(second):find('bd sd', 1, true) ~= nil, 'second anchor holds its pattern')
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), before), true,
    'per-line rendering does not mutate source lines')
end)

test.run('plain patterns and non-graphic methods render no inline widget', function()
  local bufnr = source_buffer()
  setup()
  local range = { start_row = 0, end_row = 2 }
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = {
      bufnr = bufnr, range = range, scope = 'buffer',
      code = 'note("c4 e4").color("red").s("piano")._foo("bd sd")',
    },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = range, scope = 'buffer', ok = true },
  })
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0,
    'no graphic method means no inline extmark')
end)

visual.stop({ source = 'all' })
config.setup({ config_version = 1 })
test.finish()
