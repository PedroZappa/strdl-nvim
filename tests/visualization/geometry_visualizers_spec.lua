--- Spiral and pitchwheel visualizers: geometry, frames, colours and payload shapes.
--
-- Validates upstream polar and angle conversions, then the emitted operations
-- and metadata for spiral segments and fades, pitchwheel circles, centerlines,
-- EDO labels and polygon mode. Frames derive from normalized `source` events and
-- render into the `strdl://visual/draw` window; native style `steps` are outside
-- these geometry contracts.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.geometry_visualizers_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')

--- Normalize a minimal source event with optional field overrides.
--
---@param overrides table|nil Fields merged over the default event shape.
---@return table A normalized event suitable for frame rendering.
---@throws Error through `assert` when normalization rejects the event.
---@private
local function event(overrides)
  local raw = { begin = 0.5, duration = 0.5, value = 'x' }
  for key, value in pairs(overrides or {}) do
    raw[key] = value
  end
  return assert(viz.events.normalize(raw))
end

--- Count emitted operations of a given kind in a rendered frame.
--
---@param result table Rendered frame with an `operations` list.
---@param name string Operation `op` name to count.
---@return number Number of matching operations.
---@private
local function count_ops(result, name)
  local count = 0
  for _, op in ipairs(result.operations) do
    if op.op == name then
      count = count + 1
    end
  end
  return count
end

test.run('spiral polar geometry matches upstream conversions', function()
  local x, y = viz.visualizers.spiral.from_polar(90, 10, 0, 0)
  test.ok(math.abs(x - 10) < 1e-9, 'polar x at 90 degrees')
  test.ok(math.abs(y) < 1e-9, 'polar y at 90 degrees')
  local sx, sy = viz.visualizers.spiral.xy_on_spiral(0, 10, 0, 0, 0)
  test.ok(math.abs(sx) < 1e-9 and math.abs(sy) < 1e-9, 'spiral starts at center')
  local ex, ey = viz.visualizers.spiral.xy_on_spiral(1, 10, 0, 0, 0)
  test.ok(ex ~= 0 or ey ~= 0, 'spiral advances with angle')
end)

test.run('spiral emits segments playhead and bounded fades', function()
  local events = {
    event({ note = 60, label = 'c4', color = '#ff0000' }),
    event({ note = 64, label = 'e4', begin = 1, duration = 0.25 }),
  }
  local result = viz.visualizers.spiral.render({
    events = events, time = 0.6, draw_time = { -2, 2 },
    width = 120, height = 120, size = 40, thickness = 4,
  })
  test.ok(count_ops(result, 'line') > 2, 'spiral segments emitted')
  test.eq(result.meta.active, 1, 'active event counted')
  test.eq(result.meta.rotate, 0.6, 'steady rotation follows time')
  test.eq(result.meta.draw_time[1], -2, 'draw time recorded')
  for _, op in ipairs(result.operations) do
    if op.op == 'line' then
      test.ok(op.alpha >= 0 and op.alpha <= 1, 'fade remains bounded')
    end
  end
end)

test.run('pitchwheel geometry matches upstream angle conversion', function()
  test.ok(math.abs(viz.visualizers.pitchwheel.freq_to_angle(440, 440) - 0.5) < 1e-9,
    'root maps to angle 0.5')
  local x, y = viz.visualizers.pitchwheel.circle_pos(0, 0, 10, 0)
  test.ok(math.abs(x) < 1e-9, 'circle x at angle zero')
  test.ok(math.abs(y - 10) < 1e-9, 'circle y at angle zero')
  test.ok(math.abs(viz.coordinates.midi_to_freq(69) - 440) < 1e-9, 'A4 is 440Hz')
  local freq = viz.visualizers.pitchwheel.event_freq({ note = 60 })
  test.ok(freq and math.abs(freq - 261.6256) < 0.01, 'note 60 converts to C4')
end)

test.run('pitchwheel emits circles centerlines and EDO labels', function()
  local events = {
    event({ note = 60, label = 'c4', color = '#00ff00', velocity = 0.8,
      degreeIndexes = { 0 }, intLabels = { 'C' } }),
    event({ note = 64, label = 'e4', active = false }),
  }
  local result = viz.visualizers.pitchwheel.render({
    events = events, width = 200, height = 200, edo = 12, circle = true,
  })
  test.eq(result.meta.shape, 2, 'both pitched events resolved')
  test.eq(result.meta.edo, 12, 'edo recorded')
  test.ok(count_ops(result, 'draw_circle') >= 14, 'outer circle plus EDO degrees')
  test.ok(count_ops(result, 'line') >= 2, 'flake centerlines emitted')
  local has_label = false
  for _, op in ipairs(result.operations) do
    if op.op == 'text' and op.text == 'C' then
      has_label = true
    end
  end
  test.eq(has_label, true, 'interval label emitted')
end)

test.run('pitchwheel polygon mode connects sorted points', function()
  local events = {
    event({ note = 60, label = 'c4' }),
    event({ note = 64, label = 'e4' }),
    event({ note = 67, label = 'g4' }),
  }
  local result = viz.visualizers.pitchwheel.render({
    events = events, width = 200, height = 200, mode = 'polygon',
  })
  test.eq(count_ops(result, 'line'), 3, 'one closing segment per point')
  test.eq(result.meta.mode, 'polygon', 'mode recorded')
end)

test.finish()
