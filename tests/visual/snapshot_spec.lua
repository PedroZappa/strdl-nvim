local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local custom = require('strdl.runtime.custom')
local noop = require('strdl.runtime.noop')
local visual = require('strdl.visual')

local PNG = vim.base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==')
local PNG_B64 = vim.base64.encode(PNG)

local function make_frame(seq)
  return {
    stream_id = 'draw-' .. tostring(seq),
    source = 'draw',
    view = 'pianoroll',
    window = 'strdl://visual/draw',
    seq = seq,
    ts_ms = seq,
    encoding = 'base64-png',
    mime = 'image/png',
    width = 1,
    height = 1,
    bytes = #PNG,
    data = PNG_B64,
  }
end

local function new_session(responder)
  local handlers = {}
  local session = { requests = {} }

  function session:subscribe_events(handler)
    handlers[#handlers + 1] = handler
    return function()
      for index, candidate in ipairs(handlers) do
        if candidate == handler then
          table.remove(handlers, index)
          break
        end
      end
    end
  end

  function session:control(method, args, callback)
    self.requests[#self.requests + 1] = { method = method, params = args[1] }
    local result, err = responder(method, args[1])
    if callback then
      callback(err, result)
    end
  end

  function session:emit(event)
    for _, handler in ipairs(vim.deepcopy(handlers)) do
      handler(event)
    end
  end

  return session
end

local function setup_visual(session)
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function() end },
    },
    notify = function() end,
  })
end

local function active_frame(session)
  visual.show({ source = 'draw' })
  session:emit({ type = 'visual_frame', params = make_frame(4) })
end

test.run('visual.snapshot requests a helper-side PNG before using the local fallback', function()
  local seen
  local session = new_session(function(method, params)
    if method == 'visual.snapshot' then
      seen = params
      return { path = params.path, bytes = 11 }
    end
    return {}
  end)
  setup_visual(session)
  active_frame(session)

  local path = vim.fn.tempname()
  local result, err = visual.snapshot({ source = 'draw', path = path })
  test.eq(err, nil, 'helper snapshot succeeds: ' .. tostring(err and err.message))
  test.eq(seen.path, path, 'path forwarded to the helper')
  test.eq(seen.source, 'draw', 'source forwarded to the helper')
  test.eq(seen.window, 'strdl://visual/draw', 'window forwarded to the helper')
  test.eq(result.path, path, 'helper path returned')
  test.eq(result.bytes, 11, 'helper byte count returned')
  test.eq(result.helper, true, 'result marks the helper as the snapshot source')
end)

test.run('visual.snapshot falls back to the buffered frame when the helper defers', function()
  local session = new_session(function(method)
    if method == 'visual.snapshot' then
      return nil, { code = 'method_not_found', message = 'deferred' }
    end
    return {}
  end)
  setup_visual(session)
  active_frame(session)

  local path = vim.fn.tempname()
  local result, err = visual.snapshot({ source = 'draw', path = path })
  test.eq(err, nil, 'local fallback succeeds: ' .. tostring(err and err.message))
  test.eq(result.bytes, #PNG, 'buffered PNG bytes written')
  test.eq(result.helper, nil, 'fallback is not marked as helper output')

  local file = assert(io.open(path, 'rb'))
  local contents = file:read('*a')
  file:close()
  test.eq(contents, PNG, 'fallback wrote the decoded PNG')
  os.remove(path)
end)

test.run('snapshot validates source and window before writing', function()
  local session = new_session(function()
    return nil, { code = 'method_not_found', message = 'deferred' }
  end)
  setup_visual(session)
  active_frame(session)

  local result, err = visual.snapshot({ source = 'draw', path = vim.fn.tempname(), window = 'strdl://visual/hydra' })
  test.eq(result, nil, 'mismatched window is rejected')
  test.eq(err.code, 'invalid_window', 'window error code')

  result, err = visual.snapshot({ source = 'native', path = vim.fn.tempname() })
  test.eq(result, nil, 'native source has no image snapshot')
  test.eq(err.code, 'unsupported_source', 'native error code')
end)

test.run('provider adapters expose the helper snapshot method', function()
  test.eq(type(noop.new()['visual.snapshot']), 'function', 'noop provider exposes visual.snapshot')

  local adapter = {
    name = 'custom',
    hello = function(_, callback) callback(nil, {}) end,
    consent = function(_, callback) callback(nil, {}) end,
    connect = function(_, callback) callback(nil, {}) end,
    disconnect = function(_, callback) callback(nil, {}) end,
    evaluate = function(_, callback) callback(nil, {}) end,
    stop = function(_, callback) callback(nil, {}) end,
    pause = function(_, callback) callback(nil, {}) end,
    hush = function(_, callback) callback(nil, {}) end,
    tempo = function(_, callback) callback(nil, {}) end,
    mute = function(_, callback) callback(nil, {}) end,
    logs = function(_, callback) callback(nil, { entries = {} }) end,
    status = function() return { state = 'ready' } end,
    subscribe_events = function() return function() end end,
  }
  local provider = custom.new(adapter)
  test.eq(type(provider['visual.snapshot']), 'function', 'custom provider adds a snapshot fallback')

  local err_result, result
  provider['visual.snapshot']({ path = '/tmp/strdl.png' }, function(err, value)
    err_result, result = err, value
  end)
  test.eq(result, nil, 'custom fallback produces no fake PNG')
  test.eq(err_result.code, 'method_not_found', 'custom fallback reports method_not_found')
end)

test.finish()
