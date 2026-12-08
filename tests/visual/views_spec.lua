local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local visual = require('strdl.visual')
local visual_state = require('strdl.visual.state')

local PNG = vim.base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==')
local PNG_B64 = vim.base64.encode(PNG)
local DRAW_VIEWS = { 'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope' }

local function make_frame(view, seq)
  return {
    stream_id = 'draw-' .. tostring(seq),
    source = 'draw',
    view = view,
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

local function new_session()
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
    local result = {}
    if method == 'start_visual' then
      result.stream_id = args[1].source .. '-1'
    end
    if callback then
      callback(nil, result)
    end
  end

  function session:emit(event)
    for _, handler in ipairs(vim.deepcopy(handlers)) do
      handler(event)
    end
  end

  return session
end

local function setup_visual(session, features)
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = features or {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function() end },
    },
    notify = function() end,
  })
end

test.run('draw view registry contains the six canonical tokens', function()
  for _, view in ipairs(DRAW_VIEWS) do
    test.eq(visual_state.is_view('draw', view), true, view .. ' is accepted')
  end
  test.eq(visual_state.is_view('draw', 'step-grid'), false, 'legacy token is still rejected for draw')
  test.eq(visual_state.is_view('native', 'steps'), true, 'native steps remains canonical')
  test.eq(visual_state.is_view('native', 'punchcard'), true, 'punchcard is now a native view')
  test.eq(visual_state.is_view('native', 'spectrum'), true, 'spectrum is a canonical native view')
end)

test.run('all six draw views are selectable through visual.show', function()
  local session = new_session()
  setup_visual(session)

  for _, view in ipairs(DRAW_VIEWS) do
    local result, err = visual.show({ source = 'draw', view = view })
    test.eq(err, nil, view .. ' show succeeds: ' .. tostring(err and err.message))
    test.eq(result.sources.draw.view, view, view .. ' recorded in status')
    local last = session.requests[#session.requests]
    test.eq(last.method, 'start_visual', view .. ' starts a stream')
    test.eq(last.params.view, view, view .. ' forwarded to the provider')
    visual.stop({ source = 'draw' })
  end
end)

test.run('all six draw views pass through the bounded frame pipeline', function()
  local rendered = {}
  local session = new_session()
  setup_visual(session, {
    ['vim.ui.img'] = false,
    ['image.nvim'] = false,
    ueberzugpp = false,
    ansi = false,
    ascii = {
      render = function(frame, context)
        rendered[#rendered + 1] = { view = frame.view, context_view = context.view, seq = frame.seq }
      end,
    },
  })

  for index, view in ipairs(DRAW_VIEWS) do
    visual.show({ source = 'draw', view = view, backend = 'ascii' })
    session:emit({ type = 'visual_frame', params = make_frame(view, index) })
    visual.tick()
    local entry = rendered[#rendered]
    test.eq(entry.view, view, view .. ' frame reached the renderer')
    test.eq(entry.context_view, view, view .. ' is present in the render context')
    test.eq(entry.seq, index, view .. ' sequence preserved')
    visual.stop({ source = 'draw' })
  end

  test.eq(#rendered, #DRAW_VIEWS, 'one rendered frame per view')
  test.eq(visual.status().counters.invalid_view, nil, 'no canonical view was rejected')
end)

test.finish()
