local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local headless = require('strdl.runtime.headless')
local noop = require('strdl.runtime.noop')
local custom = require('strdl.runtime.custom')
local fake_runtime = require('tests.harness.fake_runtime')
local visual = require('strdl.visual')

local PNG = vim.base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==')
local PNG_B64 = vim.base64.encode(PNG)

local function make_frame(overrides)
  local frame = {
    stream_id = 'draw-1',
    source = 'draw',
    view = 'spiral',
    window = 'strdl://visual/draw',
    seq = 1,
    ts_ms = 1000,
    encoding = 'base64-png',
    mime = 'image/png',
    width = 1,
    height = 1,
    bytes = #PNG,
    data = PNG_B64,
  }
  for key, value in pairs(overrides or {}) do
    frame[key] = value
  end
  return frame
end

local function make_batch(overrides)
  local batch = {
    stream_id = 'native-1',
    source = 'native',
    view = 'steps',
    window = 'strdl://visual/native',
    seq = 2,
    cycle = 4,
    events = {
      { onset = 0, duration = 0.25, value = 'bd', note = 36, velocity = 0.9, label = 'bd' },
    },
  }
  for key, value in pairs(overrides or {}) do
    batch[key] = value
  end
  return batch
end

local function new_session(name)
  local handlers = {}
  local session = {
    name = name or 'default',
    requests = {},
    transition_calls = {},
    status_result = { state = 'ready', provider = 'fake', session = name or 'default' },
  }

  function session:subscribe_events(handler)
    handlers[#handlers + 1] = handler
    return function()
      for i, candidate in ipairs(handlers) do
        if candidate == handler then
          table.remove(handlers, i)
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

  function session:status()
    return self.status_result
  end

  function session:transition(state_name, extra)
    self.transition_calls[#self.transition_calls + 1] = state_name
  end

  function session:emit(event)
    for _, handler in ipairs(vim.deepcopy(handlers)) do
      handler(event)
    end
  end

  function session:subscriber_count()
    return #handlers
  end

  return session
end

local function setup_visual(session, options)
  options = options or {}
  local cfg_options = {
    config_version = 1,
    visual = options.visual or {},
    runtime = { enable = false, provider = 'noop' },
  }
  local ok, cfg = config.setup(cfg_options)
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = options.features or {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function() end },
    },
    notify = function() end,
  })
  return cfg
end

test.run('show creates source-tagged windows for every layout', function()
  local session = new_session()
  setup_visual(session)

  for _, layout in ipairs({ 'float', 'split', 'buffer', 'focus' }) do
    local result, err = visual.show({ source = 'draw', layout = layout })
    test.eq(err, nil, layout .. ' show succeeds')
    local record = result.sources.draw
    test.eq(record.active, true, layout .. ' source is active')
    test.eq(vim.api.nvim_buf_get_name(record.bufnr), 'strdl://visual/draw', layout .. ' buffer name')
    test.eq(vim.bo[record.bufnr].filetype, 'strdl-visual', layout .. ' filetype')
    test.eq(vim.bo[record.bufnr].bufhidden, 'wipe', layout .. ' bufhidden')
    test.eq(vim.bo[record.bufnr].buflisted, false, layout .. ' not listed')
    test.eq(vim.bo[record.bufnr].modifiable, false, layout .. ' not modifiable')
    test.ok(vim.api.nvim_win_is_valid(record.win), layout .. ' window is valid')
    test.eq(vim.w[record.win].strdl_layout, layout, layout .. ' recorded on window')

    local stopped, stop_err = visual.stop({ source = 'draw' })
    test.eq(stop_err, nil, layout .. ' stop succeeds')
    test.eq(stopped.sources.draw.active, false, layout .. ' source stopped')
    test.eq(vim.api.nvim_buf_is_valid(record.bufnr), false, layout .. ' buffer cleaned up')
  end
end)

test.run('WP9 accepts all six canonical draw views', function()
  local session = new_session()
  setup_visual(session)

  for _, view in ipairs({ 'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope' }) do
    local result, err = visual.show({ source = 'draw', view = view })
    test.eq(err, nil, view .. ' show succeeds: ' .. tostring(err and err.message))
    test.eq(result.sources.draw.view, view, view .. ' is recorded')
    visual.stop({ source = 'draw' })
  end

  local result, err = visual.show({ source = 'draw', view = 'step-grid' })
  test.eq(result, nil, 'legacy token is still rejected')
  test.eq(err and err.code, 'invalid_view', 'legacy token error code')
end)

test.run('multi-source view validation happens before windows open', function()
  local session = new_session()
  setup_visual(session)

  local result, err = visual.show({ source = 'all', view = 'pianoroll' })
  test.eq(result, nil, 'invalid view for hydra rejects the call')
  test.eq(err and err.code, 'invalid_view', 'multi-source error code')
  test.eq(visual.status().sources.draw.active, false, 'no draw window opened before validation')
  test.eq(#session.requests, 0, 'no control request sent before validation')
end)

test.run('numeric visual options must be integers', function()
  local session = new_session()
  setup_visual(session)

  local result, err = visual.show({ source = 'draw', fps = 1.5 })
  test.eq(result, nil, 'fractional fps is rejected')
  test.eq(err and err.code, 'invalid_fps', 'fractional fps code')

  result, err = visual.show({ source = 'draw', max_frame_bytes = 1024.5 })
  test.eq(result, nil, 'fractional frame size is rejected')
  test.eq(err and err.code, 'invalid_frame_size', 'fractional frame size code')
  test.eq(#session.requests, 0, 'invalid options do not reach the provider')
end)

test.run('visual controls travel through the headless provider', function()
  local helper = fake_runtime.new({
    auto_responder = function(envelope)
      if envelope.method == 'configure_visual' then
        return { applied = {} }
      elseif envelope.method == 'start_visual' then
        return { stream_id = envelope.params.source .. '-1', window = envelope.params.window }
      elseif envelope.method == 'visual.visibility' then
        return { visible = envelope.params.visible }
      elseif envelope.method == 'stop_visual' then
        return { stopped = true }
      end
      return {}
    end,
  })
  local provider = headless.new({
    transport_factory = function()
      return helper.transport
    end,
  })
  local session = runtime.new({ provider = provider, config = config.defaults() })
  setup_visual(session)

  local result, err = visual.show({ source = 'draw' })
  test.eq(err, nil, 'headless show succeeds: ' .. tostring(err and err.message))
  test.eq(result.sources.draw.stream_id, 'draw-1', 'helper stream_id registered')
  visual.visibility({ source = 'draw', visible = false })
  visual.stop({ source = 'draw' })

  for _, method in ipairs({ 'configure_visual', 'start_visual', 'visual.visibility', 'stop_visual' }) do
    test.ok(helper:find(method) ~= nil, method .. ' sent over the protocol transport')
  end
  local visibility = helper:find('visual.visibility')
  test.eq(visibility.params.visible, false, 'visibility value sent over the transport')
end)

test.run('custom provider fallbacks keep visual result shapes', function()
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
    status = function() return { state = 'ready', provider = 'custom' } end,
    subscribe_events = function() return function() end end,
  }
  local session = runtime.new({ provider = custom.new(adapter), config = config.defaults() })
  setup_visual(session)

  local result, err = visual.show({ source = 'draw' })
  test.eq(err, nil, 'custom show succeeds: ' .. tostring(err and err.message))
  test.eq(result.sources.draw.stream_id, 'draw-custom', 'custom fallback stream is registered')

  local results = {}
  local function control(method, params)
    session:control(method, { params }, function(control_err, value)
      results[method] = { err = control_err, value = value }
    end)
  end
  control('configure_visual', {})
  control('start_visual', { source = 'native', window = 'strdl://visual/native' })
  control('stop_visual', {})
  control('visual.visibility', { source = 'draw', visible = false })
  control('visual_status', {})

  test.eq(results.configure_visual.err, nil, 'configure visual fallback succeeds')
  test.ok(results.configure_visual.value.applied ~= nil, 'configure visual fallback returns applied')
  test.eq(results.start_visual.value.stream_id, 'native-custom', 'start visual fallback returns stream_id')
  test.eq(results.start_visual.value.window, 'strdl://visual/native', 'start visual fallback returns window')
  test.eq(results.stop_visual.value.stopped, true, 'stop visual fallback returns stopped')
  test.eq(results['visual.visibility'].value.visible, false, 'visibility fallback returns visible')
  test.ok(results.visual_status.value.streams ~= nil, 'visual status fallback returns streams')
end)

test.run('noop provider accepts visual controls without diagnostics', function()
  local session = runtime.new({ provider = noop.new(), config = config.defaults() })
  setup_visual(session)

  local result, err = visual.show({ source = 'draw' })
  test.eq(err, nil, 'noop show succeeds: ' .. tostring(err and err.message))
  test.eq(result.sources.draw.active, true, 'noop provider still supports local visual windows')

  for _, entry in ipairs(visual.status().diagnostics) do
    test.ok(entry.code ~= 'capture_unavailable', 'noop visual control did not emit capture_unavailable')
  end
end)

test.run('visibility pauses and resumes frame consumption', function()
  local session = new_session()
  local calls = {}
  setup_visual(session, {
    features = {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function(frame, context)
        calls[#calls + 1] = { seq = frame.seq, layout = context.layout }
      end },
    },
  })

  visual.show({ source = 'draw', layout = 'float', backend = 'ascii' })
  session:emit({ type = 'visual_frame', params = make_frame() })
  visual.tick()
  test.eq(#calls, 1, 'visible frame rendered')
  test.eq(calls[1].layout, 'float', 'layout passed to backend')

  local hidden, err = visual.visibility({ source = 'draw', visible = false })
  test.eq(err, nil, 'visibility update succeeds')
  test.eq(hidden.visible, false, 'hidden state returned')
  local last = session.requests[#session.requests]
  test.eq(last.method, 'visual.visibility', 'helper method alias used')
  test.eq(last.params.source, 'draw', 'visibility source sent')
  test.eq(last.params.visible, false, 'visibility value sent')
  test.eq(last.params.window, 'strdl://visual/draw', 'visibility window sent')

  local before_drop = visual.status().counters.dropped
  session:emit({ type = 'visual_frame', params = make_frame({ seq = 2 }) })
  visual.tick()
  test.eq(#calls, 1, 'hidden window did not render')
  test.eq(visual.status().sources.draw.frames_queued, 0, 'hidden frame was not queued')
  test.eq(visual.status().counters.dropped, before_drop + 1, 'hidden drop is counted')

  visual.visibility({ source = 'draw', visible = true })
  session:emit({ type = 'visual_frame', params = make_frame({ seq = 3 }) })
  visual.tick()
  test.eq(#calls, 2, 'visible window resumed rendering')
  test.eq(calls[2].seq, 3, 'resumed renderer received a fresh frame')
end)

test.run('status, summary, and snapshot expose latest local state', function()
  local session = new_session()
  setup_visual(session)

  visual.show({ source = 'draw' })
  visual.show({ source = 'native' })
  session:emit({ type = 'visual_frame', params = make_frame({ seq = 5 }) })
  session:emit({ type = 'pattern_events', params = make_batch() })
  visual.tick()

  local status = visual.status()
  test.eq(status.enable, true, 'visuals enabled')
  test.eq(status.sources.draw.last_seq, 5, 'status shows latest draw sequence')
  test.eq(status.sources.draw.rendered, 1, 'status shows rendered count')
  test.eq(status.sources.native.rendered, 1, 'native batch rendered')
  test.eq(#status.visibility, 3, 'visibility reported for all sources')
  test.eq(status.backend.name, 'ascii', 'selected backend reported')

  local filtered = visual.status({ source = 'native' })
  test.eq(filtered.sources.draw, nil, 'filtered status excludes other sources')
  test.eq(filtered.sources.native.window, 'strdl://visual/native', 'filtered native window')

  local summary = visual.summary({ source = 'all' })
  test.ok(table.concat(summary.text, '\n'):find('bd', 1, true) ~= nil, 'all-source summary includes native events')
  local native_summary = visual.summary({ source = 'native' })
  test.eq(native_summary.source, 'native', 'native summary source tag')
  test.eq(native_summary.view, 'steps', 'native summary uses steps')

  local path = vim.fn.tempname()
  local snapshot, err = visual.snapshot({ path = path, source = 'draw' })
  test.eq(err, nil, 'PNG snapshot written')
  test.eq(snapshot.bytes, #PNG, 'snapshot byte count')
  local file = assert(io.open(path, 'rb'))
  local contents = file:read('*a')
  file:close()
  test.eq(contents, PNG, 'snapshot contains the decoded PNG')
  os.remove(path)

  local all_snapshot, all_err = visual.snapshot({ path = path, source = 'all' })
  test.eq(all_err, nil, 'snapshot source all succeeds: ' .. tostring(all_err and all_err.message))
  test.eq(all_snapshot.source, 'draw', 'snapshot all selects the buffered image source')
  os.remove(path)

  local native_snapshot, native_err = visual.snapshot({ path = path, source = 'native' })
  test.eq(native_snapshot, nil, 'native snapshot is unsupported')
  test.eq(native_err.code, 'unsupported_source', 'native snapshot error code')
end)

test.run('stop, runtime transitions, and VimLeavePre clean up visual windows', function()
  local session = new_session()
  setup_visual(session)

  local result = visual.show({ source = 'draw' })
  local bufnr = result.sources.draw.bufnr
  test.eq(vim.api.nvim_buf_is_valid(bufnr), true, 'buffer created')
  visual.stop('draw')
  test.eq(vim.api.nvim_buf_is_valid(bufnr), false, 'explicit stop wiped the buffer')

  result = visual.show({ source = 'hydra' })
  bufnr = result.sources.hydra.bufnr
  session:transition('disconnected')
  test.eq(vim.api.nvim_buf_is_valid(bufnr), false, 'disconnect cleaned the window')
  test.ok(vim.tbl_contains(visual.status().cleanups, 'runtime_disconnected'), 'cleanup reason recorded')

  result = visual.show({ source = 'native' })
  bufnr = result.sources.native.bufnr
  vim.api.nvim_exec_autocmds('VimLeavePre', {})
  test.eq(vim.api.nvim_buf_is_valid(bufnr), false, 'VimLeavePre cleaned the window')
  test.ok(vim.tbl_contains(visual.status().cleanups, 'VimLeavePre'), 'VimLeavePre reason recorded')
  test.eq(session.status_result.state, 'ready', 'cleanup did not change runtime state')
end)

test.run('visual events detach on stop, disconnect, and VimLeavePre', function()
  local session = new_session()
  setup_visual(session)

  visual.show({ source = 'draw' })
  test.eq(session:subscriber_count(), 1, 'show subscribes to runtime events')

  visual.stop('draw')
  test.eq(session:subscriber_count(), 0, 'stop-all detaches the event subscriber')
  session:emit({ type = 'visual_frame', params = make_frame({ seq = 9 }) })
  test.eq(visual.status().sources.draw.received, 0, 'late events no longer mutate reset state')

  visual.show({ source = 'draw' })
  test.eq(session:subscriber_count(), 1, 'show reattaches after a full stop')
  session:transition('disconnected')
  test.eq(session:subscriber_count(), 0, 'disconnect detaches the event subscriber')
  session:emit({ type = 'visual_frame', params = make_frame({ seq = 10 }) })
  test.eq(visual.status().sources.draw.received, 0, 'post-disconnect frame is ignored')

  visual.show({ source = 'hydra' })
  vim.api.nvim_exec_autocmds('VimLeavePre', {})
  test.eq(session:subscriber_count(), 0, 'VimLeavePre detaches the event subscriber')
end)

test.run('disabled visuals leave runtime state and control requests untouched', function()
  local session = new_session()
  setup_visual(session, { visual = { enable = false } })
  local before = vim.deepcopy(session:status())

  local result, err = visual.show('draw')
  test.eq(result, nil, 'disabled show returns no result')
  test.eq(err.code, 'visuals_disabled', 'disabled show code')

  visual.stop('draw')
  test.eq(vim.api.nvim_get_current_buf() > 0, true, 'editor still usable')
  test.eq(session:status().state, before.state, 'runtime state unchanged')
  test.eq(session:status().provider, before.provider, 'runtime provider unchanged')
  test.eq(#session.requests, 0, 'no visual control requests sent')
end)

test.run('visual commands are thin wrappers over the public API', function()
  local ok = require('strdl').setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
    visual = { enable = false },
  })
  test.eq(ok ~= false, true, 'plugin setup succeeds')

  local calls = {}
  local strdl = require('strdl')
  local original_notify = vim.notify
  vim.notify = function() end
  strdl.visual.show = function(opts)
    calls[#calls + 1] = { name = 'show', opts = opts }
  end
  strdl.visual.stop = function(opts)
    calls[#calls + 1] = { name = 'stop', opts = opts }
  end
  strdl.visual.summary = function(opts)
    calls[#calls + 1] = { name = 'summary', opts = opts }
    return { text = { 'summary text' } }
  end
  strdl.visual.snapshot = function(opts)
    calls[#calls + 1] = { name = 'snapshot', opts = opts }
    return { path = opts.path or 'default.png' }
  end

  vim.cmd('StrdlVisual draw float')
  vim.cmd('StrdlVisualStop hydra')
  vim.cmd('StrdlVisualSummary')
  vim.cmd('StrdlVisualSnapshot /tmp/strdl-command-snapshot.png')
  vim.cmd('StrdlVisual')
  vim.cmd('StrdlVisualStop')

  vim.notify = original_notify

  test.eq(calls[1].name, 'show', 'first command routed to show')
  test.eq(calls[1].opts.source, 'draw', 'source argument forwarded')
  test.eq(calls[1].opts.layout, 'float', 'layout argument forwarded')
  test.eq(calls[2].name, 'stop', 'second command routed to stop')
  test.eq(calls[2].opts.source, 'hydra', 'stop source forwarded')
  test.eq(calls[3].name, 'summary', 'summary command routed')
  test.eq(calls[3].opts.source, nil, 'summary called without source')
  test.eq(calls[4].name, 'snapshot', 'snapshot command routed')
  test.eq(calls[4].opts.path, '/tmp/strdl-command-snapshot.png', 'snapshot path forwarded')
  test.eq(calls[5].opts.source, nil, 'bare visual command uses default source')
  test.eq(calls[6].opts.source, 'all', 'bare visual stop uses all sources')
end)

test.finish()
