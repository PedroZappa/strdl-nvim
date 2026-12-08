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
  local session = {
    name = 'default',
    requests = {},
  }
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
  function session:emit(event)
    for _, handler in ipairs(vim.deepcopy(handlers)) do
      handler(event)
    end
  end
  return session
end

local function setup(source_bufnr)
  local session = new_session()
  local ok, cfg = config.setup({
    config_version = 1,
    visual = { layout = 'inline', inline = { max_lines = 20, show_header = true } },
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = { ['vim.ui.img'] = false, ['image.nvim'] = false, ueberzugpp = false, ansi = false, ascii = false },
    notify = function() end,
  })
  return session, cfg, source_bufnr
end

local function source_buffer()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'first line', 'const groove = note("bd")', 'third line' })
  vim.api.nvim_win_set_buf(0, bufnr)
  return bufnr
end

local function batch()
  return {
    stream_id = 'native-1',
    source = 'native',
    view = 'steps',
    window = 'strdl://visual/native',
    seq = 3,
    cycle = 2,
    events = {
      { onset = 0, duration = 0.25, value = 'bd', note = 36, velocity = 0.9, label = 'bd' },
    },
  }
end

test.run('inline layout is accepted and validated', function()
  local bufnr = source_buffer()
  local cfg = config.setup({ config_version = 1, visual = { layout = 'inline' } })
  test.ok(cfg, 'inline is a valid layout')
  test.eq(config.get().visual.inline.max_lines, 18, 'inline has a default line cap')
  local ok, err = config.setup({ config_version = 1, visual = { layout = 'inline', inline = { max_lines = 0 } } })
  test.eq(ok, false, 'invalid inline max_lines is rejected')
  test.ok(#config.errors() > 0, 'invalid inline config reports an error')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('inline visual renders virtual lines without opening a window', function()
  local bufnr = source_buffer()
  local windows_before = #vim.api.nvim_list_wins()
  setup(bufnr)

  local result, err = visual.show({
    source = 'native', layout = 'inline', bufnr = bufnr,
    source_range = { start_row = 0, end_row = 2 },
  })
  test.eq(err, nil, tostring(err and err.message))
  test.eq(result.sources.native.layout, 'inline', 'record uses the inline layout')
  test.eq(result.sources.native.anchor_bufnr, bufnr, 'anchor buffer is the source buffer')
  test.eq(result.sources.native.anchor_row, 2, 'anchor follows the last line of the eval range')
  test.eq(#vim.api.nvim_list_wins(), windows_before, 'no window is opened')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)[2], 'const groove = note("bd")',
    'source buffer is not mutated')

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'one inline extmark is present')
  test.eq(marks[1][2], 2, 'extmark is placed on the generating line')

  visual.stop({ source = 'native' })
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, {}), 0, 'stop clears inline marks')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('inline visual follows pattern events without changing buffer lines', function()
  local bufnr = source_buffer()
  local session = setup(bufnr)
  visual.show({
    source = 'native', layout = 'inline', bufnr = bufnr,
    source_range = { start_row = 0, end_row = 0 },
  })
  session:emit({ type = 'pattern_events', params = batch() })
  visual.tick()

  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'inline extmark survives event rendering')
  local text = vim.inspect(marks[1][4].virt_lines)
  test.ok(text:find('"b', 1, true) ~= nil or text:find('#', 1, true) ~= nil,
    'virtual lines contain pattern content')
  test.ok(text:find('cycle=2', 1, true) ~= nil, 'virtual lines follow the live batch cycle')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(#lines, 3, 'no lines are inserted into the source buffer')
  test.eq(lines[1], 'first line', 'source line is unchanged')

  visual.stop({ source = 'native' })
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('inline defaults to native and rejects image sources', function()
  local bufnr = source_buffer()
  setup(bufnr)

  local result, err = visual.show({ layout = 'inline', bufnr = bufnr })
  test.eq(err, nil, tostring(err and err.message))
  test.eq(result.sources.native.active, true, 'inline defaults to the native source')
  visual.stop({ source = 'native' })

  local rejected, reject_err = visual.show({ source = 'draw', layout = 'inline', bufnr = bufnr })
  test.eq(rejected, nil, 'draw inline is rejected')
  test.eq(reject_err and reject_err.code, 'inline_source_unsupported', 'rejection has a stable code')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('inline anchor follows StrdlEvalPre', function()
  local bufnr = source_buffer()
  setup(bufnr)
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = {
      bufnr = bufnr,
      range = { start_row = 2, end_row = 2 },
      scope = 'line',
      code = 'note("bd sd hh*2 cp")._pianoroll()',
    },
  })

  local result, err = visual.show({ layout = 'inline' })
  test.eq(err, nil, tostring(err and err.message))
  test.eq(result.sources.native.anchor_row, 2, 'anchor follows the evaluated line')

  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, ok = true, scope = 'line' },
  })
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, NS, 0, -1, { details = true })
  local text = vim.inspect(marks[1] and marks[1][4].virt_lines or {})
  test.ok(text:find('bd sd hh*2 cp', 1, true) ~= nil,
    'StrdlEvalPost renders the evaluated mini-notation inline')

  visual.stop({ source = 'native' })
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
