--- Renderer-free visualization core: events, timelines, viewports and colours.
--
-- Validates normalized `source` event payload shapes and bounded batches,
-- absolute-time activity and filtering, timeline and viewport geometry, pure
-- coordinate conversions, and colour parsing and blending for hex, short hex
-- and named values. These values feed the `strdl://visual/draw|hydra|native`
-- windows without performing any rendering themselves.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.core_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')

test.run('normalized events preserve timing values tags and source ranges', function()
  local event, err = viz.events.normalize({
    begin = 3.5, duration = 0.5, onset = -0.5, value = 'c4',
    note = 60, velocity = 0.8, gain = 0.9, freq = 261.6, s = 'piano',
    label = 'c4', activeLabel = 'NOW', color = '#ff0000',
    active = true, source_range = { start = 4, ['end'] = 8 },
    voice_range = { start = 12, ['end'] = 17 },
    tags = { 'a', 'b' },
  })
  test.eq(err, nil, 'valid event')
  event = assert(event, 'valid event data')
  test.eq(event.begin, 3.5, 'begin preserved')
  test.eq(event['end'], 4, 'end derived from duration')
  test.eq(event.duration, 0.5, 'duration preserved')
  test.eq(event.note, 60, 'note preserved')
  test.eq(event.velocity, 0.8, 'velocity preserved')
  test.eq(event.gain, 0.9, 'gain preserved')
  test.eq(event.freq, 261.6, 'freq preserved')
  test.eq(event.s, 'piano', 'sample name preserved')
  test.eq(event.active_label, 'NOW', 'camelCase field normalized')
  test.eq(event.color, '#ff0000', 'color preserved')
  test.eq(event.active, true, 'active flag preserved')
  test.eq(event.source_start, 4, 'source start preserved')
  test.eq(event.source_end, 8, 'source end preserved')
  test.eq(event.voice_start, 12, 'voice start preserved')
  test.eq(event.voice_end, 17, 'voice end preserved')
  test.eq(#event.tags, 2, 'tags preserved')
end)

test.run('malformed events are dropped and batches are bounded', function()
  local bad, err = viz.events.normalize({ begin = 'x', duration = 1 })
  test.eq(bad, nil, 'invalid event rejected')
  test.eq(err, 'invalid_time', 'reason reported')
  local raw = { cycle = 1, time = 1.25, phase = 0.25, events = {
    { begin = 1, duration = 1 }, { begin = 'bad', duration = 1 }, { begin = 2, duration = 0.5 },
  } }
  local batch = viz.events.normalize_batch(raw)
  test.eq(#batch.events, 2, 'valid events retained')
  test.eq(batch.dropped, 1, 'dropped count reported')
  test.eq(batch.cycle, 1, 'cycle preserved')
  test.eq(batch.phase, 0.25, 'phase preserved')
end)

test.run('event activity and filtering use absolute time', function()
  local events = {
    { begin = 1, ['end'] = 2 },
    { begin = 2.5, ['end'] = 3, active = false },
  }
  test.eq(viz.events.is_active(events[1], 1.5), true, 'active inside span')
  test.eq(viz.events.is_active(events[1], 2.5), false, 'inactive outside span')
  test.eq(viz.events.is_active(events[2], 2.75), false, 'explicit active flag wins')
  test.eq(#viz.events.filter(events, 0, 2.25), 1, 'filter by visible window')
end)

test.run('timeline exposes window cycles and playhead', function()
  local state = viz.timeline.new({ time = 3.75, lookbehind = -2, lookahead = 2 })
  local from, to = viz.timeline.window(state)
  test.eq(from, 1.75, 'lookbehind window')
  test.eq(to, 5.75, 'lookahead window')
  test.eq(viz.timeline.cycles(state), 4, 'cycle count')
  test.eq(viz.timeline.playhead_ratio(state), 0.5, 'centred playhead')
  viz.timeline.update(state, { time = 4.25, phase = 0.25 })
  test.eq(state.cycle, 4, 'cycle derived from time')
  test.eq(state.phase, 0.25, 'phase preserved')
end)

test.run('viewport calculations are independent of rendering', function()
  local opts = viz.viewport.from_draw_time({ -2, 2 })
  test.eq(opts.cycles, 4, 'draw time becomes cycles')
  test.eq(opts.playhead, 0.5, 'draw time becomes playhead')
  local vp = viz.viewport.new({ cycles = 4, playhead = 0.5, width = 64, height = 16 })
  local from, to = viz.viewport.time_window(vp, 10)
  test.eq(from, 8, 'window start')
  test.eq(to, 12, 'window end')
  viz.viewport.resize(vp, 20, 4)
  test.eq(vp.width, 20, 'width resized')
  test.eq(vp.height, 4, 'height resized')
  local min, max = viz.viewport.value_window(viz.viewport.new({ autorange = true }), { 60, 64, 67 })
  test.eq(min, 60, 'autorange minimum')
  test.eq(max, 67, 'autorange maximum')
end)

test.run('coordinate conversions are pure and bounded', function()
  test.eq(viz.coordinates.scale(0.5, 0, 1, 0, 10), 5, 'linear scale')
  test.eq(viz.coordinates.time_x(9, 8, 12, 0, 40), 10, 'time coordinate')
  test.eq(viz.coordinates.duration_width(1, 8, 12, 40), 10, 'duration width')
  test.eq(viz.coordinates.playhead_x(8, 12, 0.5, 0, 40), 20, 'playhead coordinate')
  test.eq(math.floor(viz.coordinates.freq_to_midi(440) + 0.5), 69, 'A4 is midi 69')
  test.eq(viz.coordinates.note_to_midi('c4'), 60, 'note name conversion')
  test.eq(viz.coordinates.note_to_midi('f#3'), 54, 'sharp conversion')
  local value, kind = viz.coordinates.event_value({ freq = 440 })
  test.eq(kind, 'freq', 'freq source')
  test.ok(math.abs(value - 69) < 0.01, 'freq converted to midi')
  value, kind = viz.coordinates.event_value({ s = 'bd' })
  test.eq(value, 'bd', 'sample value')
  test.eq(kind, 'sample', 'sample kind')
end)

test.run('colors parse hex and names with deterministic fallback', function()
  local red = assert(viz.colors.parse('#ff0000'), 'hex color parses')
  test.eq(red.r, 1, 'hex red')
  test.eq(red.g, 0, 'hex green')
  local short = assert(viz.colors.parse('#0f0'), 'short hex parses')
  test.eq(short.g, 1, 'short hex')
  local named = assert(viz.colors.parse('cyan'), 'named color parses')
  test.eq(named.b, 1, 'named color')
  test.eq(viz.colors.parse('var(--foreground)'), nil, 'unsupported value returns nil')
  local blended = assert(viz.colors.blend(red, { r = 0, g = 0, b = 0 }, 0.5), 'colors blend')
  test.eq(blended.r, 0.5, 'blend alpha')
  test.eq(viz.colors.to_hex(red), '#ff0000', 'hex round trip')
end)

test.finish()
