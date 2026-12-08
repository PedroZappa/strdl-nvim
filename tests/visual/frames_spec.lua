local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local visual_state = require('strdl.visual.state')
local visual_stream = require('strdl.visual.stream')

local PNG = vim.base64.decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==')
local PNG_B64 = vim.base64.encode(PNG)
local TRUNCATED_PNG_B64 = vim.base64.encode(PNG:sub(1, #PNG - 8))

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

test.run('runtime exposes an extra event subscription', function()
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop', timeout_ms = 100 },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))

  local provider = require('strdl.runtime.noop').new()
  local emit
  provider.subscribe_events = function(handler)
    emit = handler
    return function()
      emit = nil
    end
  end

  local session = runtime.new({ provider = provider, config = cfg })
  local received = {}
  local unsubscribe = session:subscribe_events(function(event)
    received[#received + 1] = event.type
  end)

  emit({ type = 'visual_frame', params = make_frame({ seq = 7 }) })
  test.eq(received[1], 'visual_frame', 'extra subscriber received the event')
  test.eq(#session.recent_events, 1, 'existing event bookkeeping still runs')

  unsubscribe()
  emit({ type = 'visual_visibility', params = { source = 'draw', visible = false } })
  test.eq(#received, 1, 'unsubscribed handler receives no further events')
  test.eq(#session.recent_events, 2, 'existing bookkeeping is unaffected after unsubscribe')
end)

test.run('malformed and oversize frames are discarded with diagnostics', function()
  local visual = visual_state.new()
  local warnings = {}
  local stream = visual_stream.new({
    state = visual,
    max_frame_bytes = 128,
    on_warning = function(code, message, meta)
      warnings[#warnings + 1] = { code = code, message = message, meta = meta }
    end,
  })

  local wrong_mime = make_frame({ mime = 'image/jpeg' })
  local record, err = stream:queue_frame(wrong_mime)
  test.eq(record, nil, 'wrong mime frame is not queued')
  test.eq(err.code, 'frame_invalid', 'wrong mime code')

  local bad_png = make_frame({ data = 'not-a-png!!!' })
  record, err = stream:queue_frame(bad_png)
  test.eq(record, nil, 'malformed PNG is not queued')
  test.eq(err.code, 'frame_invalid', 'malformed PNG code')

  local bad_bytes = make_frame({ bytes = #PNG + 1 })
  record, err = stream:queue_frame(bad_bytes)
  test.eq(record, nil, 'mismatched byte count is not queued')
  test.eq(err.code, 'frame_invalid', 'mismatched bytes code')

  local truncated = make_frame({ data = TRUNCATED_PNG_B64, bytes = #PNG - 8 })
  record, err = stream:queue_frame(truncated)
  test.eq(record, nil, 'truncated PNG with a valid signature is not queued')
  test.eq(err.code, 'frame_invalid', 'truncated PNG code')

  local bad_view = make_frame({ view = 'unknown-view' })
  record, err = stream:queue_frame(bad_view)
  test.eq(record, nil, 'unknown draw view is not queued from an event')
  test.eq(err.code, 'invalid_view', 'event view code')

  local oversize = make_frame({ bytes = 129 })
  record, err = stream:queue_frame(oversize)
  test.eq(record, nil, 'oversize frame is not queued')
  test.eq(err.code, 'frame_oversize', 'oversize code')

  test.eq(#visual:source('draw').frames, 0, 'no invalid frame entered the queue')
  test.eq(visual.counters.frame_invalid, 4, 'four invalid diagnostics recorded')
  test.eq(visual.counters.invalid_view, 1, 'invalid view diagnostic recorded')
  test.eq(visual.counters.frame_oversize, 1, 'one oversize diagnostic recorded')
  test.eq(warnings[1].code, 'frame_invalid', 'non-modal warning emitted')
  test.eq(warnings[6].code, 'frame_oversize', 'oversize warning emitted')
  test.eq(warnings[6].meta.seq, oversize.seq, 'warning keeps source metadata')
end)

test.run('bounded frame queue keeps the newest frames only', function()
  local visual = visual_state.new({ queue_limit = 2 })
  local stream = visual_stream.new({ state = visual, max_frame_bytes = 1024 })

  for seq = 1, 3 do
    test.ok(stream:queue_frame(make_frame({ seq = seq })), 'frame ' .. seq .. ' accepted')
  end

  local record = visual:source('draw')
  test.eq(#record.frames, 2, 'queue is bounded')
  test.eq(record.frames[1].seq, 2, 'oldest queued frame was dropped')
  test.eq(record.frames[2].seq, 3, 'newest queued frame is kept')
  test.eq(record.latest_frame.seq, 3, 'latest frame pointer follows the newest frame')
  test.eq(record.dropped, 1, 'drop counter increments')
  test.eq(visual.counters.dropped, 1, 'global drop counter increments')

  test.eq(visual:pop_frame('draw').seq, 2, 'renderer pops the oldest remaining frame')
  test.eq(visual:pop_frame('draw').seq, 3, 'renderer then pops the newest frame')
  test.eq(visual:pop_frame('draw'), nil, 'empty queue returns nil')
end)

test.run('events preserve source tags, windows, status, and visibility', function()
  local visual = visual_state.new()
  local visibility_calls = {}
  local stream = visual_stream.new({
    state = visual,
    max_frame_bytes = 1024,
    on_visibility = function(record)
      visibility_calls[#visibility_calls + 1] = record
    end,
  })

  test.ok(stream:handle_event({
    type = 'visual_frame',
    params = make_frame({ source = 'draw', stream_id = 'draw-9', seq = 9 }),
  }), 'draw frame handled')
  test.ok(stream:handle_event({
    type = 'visual_frame',
    params = make_frame({
      source = 'hydra', stream_id = 'hydra-3', seq = 3, view = 'hydra',
      window = 'strdl://visual/hydra',
    }),
  }), 'hydra frame handled')
  test.ok(stream:handle_event({ type = 'pattern_events', params = make_batch() }), 'native batch handled')

  local status = visual:status()
  test.eq(status.sources.draw.window, 'strdl://visual/draw', 'draw window name')
  test.eq(status.sources.hydra.window, 'strdl://visual/hydra', 'hydra window name')
  test.eq(status.sources.native.window, 'strdl://visual/native', 'native window name')
  test.eq(status.sources.draw.frames_queued, 1, 'draw frame queued by source')
  test.eq(status.sources.hydra.frames_queued, 1, 'hydra frame queued by source')
  test.eq(status.sources.native.batches_queued, 1, 'native events queued by source')

  stream:handle_event({
    type = 'visual_status',
    params = { streams = {
      { stream_id = 'draw-9', source = 'draw', view = 'spiral', window = 'strdl://visual/draw',
        state = 'running', fps = 8, visible = true },
      { stream_id = 'native-1', source = 'native', view = 'steps', window = 'strdl://visual/native',
        state = 'running', fps = 0, visible = false },
    } },
  })
  test.eq(visual:source('draw').state, 'running', 'visual_status updates stream state')
  test.eq(visual:source('draw').fps, 8, 'visual_status updates fps')

  test.ok(stream:handle_event({
    type = 'visual_visibility',
    params = { source = 'hydra', visible = false, window = 'strdl://visual/hydra' },
  }), 'visibility handled')
  test.eq(visual:source('hydra').paused, true, 'hidden source is paused')
  test.eq(visibility_calls[1].source, 'hydra', 'visibility callback tagged by source')
  test.eq(visibility_calls[1].visible, false, 'visibility callback reports hidden state')

  status = visual:status({ source = 'hydra' })
  test.eq(#status.visibility, 1, 'filtered status returns one visibility record')
  test.eq(status.visibility[1].window, 'strdl://visual/hydra', 'visibility record window')

  stream:handle_event({
    type = 'visual_visibility',
    params = { source = 'hydra', visible = true, window = 'strdl://visual/hydra' },
  })
  test.eq(visual:source('hydra').paused, false, 'visible source resumes')
end)

test.run('pattern batches preserve additive animation fields', function()
  local visual = visual_state.new()
  local stream = visual_stream.new({ state = visual, max_frame_bytes = 1024 })
  local record = stream:queue_batch(make_batch({
    time = 4.5,
    events = {
      {
        onset = 0.2, duration = 0.3, value = 'bd', note = 36, velocity = 0.9, label = 'bd',
        begin = 4.2, ['end'] = 4.5, color = 'red', gain = 0.8, freq = 261.6,
        s = 'bd', activeLabel = 'BD', active = true,
        source_range = { start = 1, ['end'] = 9 }, tags = { 'native-1-widget_0' },
      },
    },
  }))
  test.ok(record ~= nil, 'batch with additive fields accepted')
  local event = record.events[1]
  test.eq(record.time, 4.5, 'scheduler time preserved')
  test.eq(event.begin, 4.2, 'absolute begin preserved')
  test.eq(event['end'], 4.5, 'absolute end preserved')
  test.eq(event.color, 'red', 'color preserved')
  test.eq(event.gain, 0.8, 'gain preserved')
  test.eq(event.freq, 261.6, 'frequency preserved')
  test.eq(event.activeLabel, 'BD', 'active label preserved')
  test.eq(event.active, true, 'active flag preserved')
  test.eq(event.source_range['end'], 9, 'source range preserved')
  test.eq(event.tags[1], 'native-1-widget_0', 'widget tag preserved')

  local tolerant = stream:queue_batch(make_batch({
    events = { { onset = 0, duration = 1, value = 'bd', color = string.rep('x', 65) } },
  }))
  test.ok(tolerant ~= nil, 'client tolerates additive fields the helper would reject')
  test.eq(tolerant.events[1].color, nil, 'out-of-bounds color is ignored')
end)

test.run('analyzer samples survive validation with bounds', function()
  local visual = visual_state.new()
  local stream = visual_stream.new({ state = visual, max_frame_bytes = 1024 })
  local record = stream:queue_batch(make_batch({
    analyzer = { time = { 0, 0.5, -0.5 }, frequency = { -90, -40, 0 } },
  }))
  test.ok(record ~= nil and type(record.analyzer) == 'table', 'analyzer batch accepted')
  test.eq(record.analyzer.time[2], 0.5, 'time samples preserved')
  test.eq(record.analyzer.frequency[3], 0, 'frequency samples preserved')

  local bad = stream:queue_batch(make_batch({
    analyzer = { time = { 0, 2000 } },
  }))
  test.eq(bad, nil, 'out-of-bounds analyzer rejected')
end)

test.finish()
