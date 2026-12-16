--- Animation visualizer: smear colours, geometry, frame payloads and session scheduling.
--
-- Validates the colour contract (upstream `#RRGGBBAA` smear alpha), geometry
-- (normalized position and radial placement) and payload shapes (`operations`
-- and `meta`) derived from normalized `source` events, together with
-- deterministic frame scheduling through injected timers and explicit
-- start/stop/cancellation. Frames are rendered into the `strdl://visual/draw`
-- window using `float|split|buffer|focus` layouts; native style `steps` are
-- outside this animation contract.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.animate_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')
local animate = viz.visualizers.animate

--- Build scheduler dependencies backed by in-memory timers for a visual session.
--
-- Returns options suitable for `animate.session`; injected `now`, `set_timer`,
-- `clear_timer`, `in_fast_event` and `on_frame` callbacks keep frame scheduling
-- deterministic. `overrides` may replace any injected callback.
---@param timers table Map of timer id to callback, populated by `set_timer`.
---@param on_frame function Callback receiving `(frame, now)` for each frame.
---@param overrides table|nil Optional callbacks applied after the defaults.
---@return table Scheduler options for `animate.session`.
---@private
local function harness(timers, on_frame, overrides)
  local next_id = 0
  local opts = {
    interval = 10,
    now = function() return 1000 end,
    in_fast_event = function() return false end,
    set_timer = function(_, callback)
      next_id = next_id + 1
      timers[next_id] = callback
      return next_id
    end,
    clear_timer = function(id) timers[id] = nil end,
    on_frame = on_frame,
  }
  for key, value in pairs(overrides or {}) do
    opts[key] = value
  end
  return opts
end

--- Fire one queued timer and remove it from the schedule.
--
-- Drives exactly one frame step without a real clock. Returns false when no
-- timer is queued.
---@param timers table Map of timer id to callback.
---@return boolean True when a callback was invoked, false when empty.
---@private
local function tick(timers)
  local called = false
  for id, callback in pairs(timers) do
    timers[id] = nil
    callback()
    called = true
    break
  end
  return called
end

test.run('smear color reproduces upstream alpha encoding', function()
  test.eq(animate.smear_color(0), '#20001099', 'smear zero keeps full trails')
  test.eq(animate.smear_color(0.5), '#20001050', 'half smear uses 50 percent alpha')
  test.eq(animate.smear_color(1), '#20001000', 'full smear clears every frame')
  test.eq(animate.smear_color(2), '#20001000', 'out-of-range smear is clamped')
  test.eq(animate.smear_color('x'), '#20001050', 'invalid smear uses the default')
end)

test.run('animation params are normalized with upstream defaults', function()
  local event = assert(viz.events.normalize({
    begin = 0, duration = 1, s = 'ellipse', x = 0.25, y = 0.5,
    w = 0.2, h = 0.1, angle = 0.25, r = 0.5, fill = 'red',
  }))
  test.eq(event.s, 'ellipse', 'shape preserved')
  test.eq(event.x, 0.25, 'x preserved')
  test.eq(event.r, 0.5, 'radial parameter preserved')
  test.eq(event.angle, 0.25, 'angle preserved')
  test.eq(event.fill, 'red', 'fill preserved')
  local params = animate.params(event)
  test.eq(params.s, 'ellipse', 'shape read from event')
  test.eq(params.fill, 'red', 'fill read from event')
  test.eq(animate.params({}).fill, animate.DEFAULT_FILL, 'upstream default fill')
  test.eq(animate.params({}).s, 'rect', 'rect is the default shape')
end)

test.run('geometry maps normalized position and radial placement', function()
  local opts = { width = 200, height = 100 }
  local geo = animate.geometry({ x = 0.5, y = 0.5, w = 0.2, h = 0.1 }, opts)
  test.eq(geo.w, 40, 'width scaled to canvas')
  test.eq(geo.h, 10, 'height scaled to canvas')
  test.eq(geo.x, 80, 'x maps into remaining space')
  test.eq(geo.y, 45, 'y maps into remaining space')
  test.eq(geo.cx, 100, 'rectangle center')
  test.eq(geo.cy, 50, 'rectangle center')

  local radial = animate.geometry({ w = 0.2, h = 0.1, r = 0.5, angle = 0 }, opts)
  test.eq(radial.x, 120, 'angle zero places at outer radius')
  test.ok(math.abs(radial.y - 45) < 1e-9, 'angle zero keeps center row')
  local quarter = animate.geometry({ w = 0.2, h = 0.1, r = 0.5, angle = 0.25 }, opts)
  test.ok(math.abs(quarter.x - 80) < 1e-9, 'quarter turn returns to center column')
  test.ok(math.abs(quarter.y - 67.5) < 1e-9, 'quarter turn reaches outer radius')
end)

test.run('frame emits upstream rect ellipse and smear operations', function()
  local events = {
    { x = 0, y = 0, w = 0.2, h = 0.1, s = 'rect', fill = 'blue' },
    { x = 0.5, y = 0.5, w = 0.2, h = 0.2, s = 'ellipse', fill = 'red' },
  }
  local result = animate.frame(events, { width = 200, height = 100, smear = 0.5, time = 1234 })
  test.eq(#result.operations, 3, 'clear plus one operation per event')
  test.eq(result.operations[1].op, 'clear', 'frame starts with a smear clear')
  test.eq(result.operations[1].color, '#20001050', 'clear carries smear alpha')
  test.eq(result.operations[1].trail, true, 'smear marks a trailing frame')
  test.eq(result.operations[2].op, 'rect', 'rect shape')
  test.eq(result.operations[2].color, 'blue', 'per-event fill')
  test.eq(result.operations[3].op, 'draw_ellipse', 'ellipse shape')
  test.eq(result.operations[3].rx, 20, 'ellipse radius x')
  test.eq(result.operations[3].ry, 10, 'ellipse radius y')
  test.eq(result.meta.shapes, 2, 'shape count')
  test.eq(result.meta.rects, 1, 'rect count')
  test.eq(result.meta.ellipses, 1, 'ellipse count')
  test.eq(result.meta.time, 1234, 'time recorded')

  local fresh = animate.frame(events, { smear = 0 })
  test.eq(fresh.operations[1].trail, false, 'no smear means a plain clear')
end)

test.run('parameter transforms are pure and match upstream composition', function()
  local events = { { x = 0.2, y = 0.3, w = 0.4, h = 0.5, fill = 'red' } }
  local scaled = animate.rescale(events, 0.5)
  test.eq(scaled[1].x, 0.1, 'rescale multiplies x')
  test.eq(scaled[1].w, 0.2, 'rescale multiplies w')
  test.eq(events[1].x, 0.2, 'input event is unchanged')

  local moved = animate.move_xy(events, 0.1, -0.1)
  test.ok(math.abs(moved[1].x - 0.3) < 1e-9, 'moveXY adds x offset')
  test.ok(math.abs(moved[1].y - 0.2) < 1e-9, 'moveXY adds y offset')

  local zoomed = animate.zoom_in(events, 0.5)
  test.ok(math.abs(zoomed[1].x - 0.35) < 1e-9, 'zoomIn scales x and centers')
  test.ok(math.abs(zoomed[1].y - 0.4) < 1e-9, 'zoomIn scales y and centers')
  test.eq(zoomed[1].w, 0.2, 'zoomIn scales size')
  test.eq(events[1].x, 0.2, 'zoomIn does not mutate input')
end)

test.run('animation session has explicit start stop and cancellation', function()
  local timers = {}
  local delivered = {}
  local a = animate.session(harness(timers, function(frame, now)
    delivered[#delivered + 1] = { frame = frame, now = now }
  end))
  local b = animate.session(harness(timers, function() end))

  test.eq(animate.start(a), true, 'first session starts')
  test.eq(animate.status(a).active, true, 'first session is active')
  test.eq(animate.start(b), true, 'second session starts')
  test.eq(animate.status(a).running, false, 'starting another cancels the first')
  test.eq(animate.status(a).active, false, 'cancelled session is not active')
  test.eq(animate.status(b).active, true, 'new session is active')

  test.eq(tick(timers), true, 'a frame is delivered')
  test.eq(#delivered, 0, 'cancelled session does not deliver frames')

  test.eq(animate.start(a), true, 'first session restarts')
  test.eq(tick(timers), true, 'a frame is delivered')
  test.eq(#delivered, 1, 'active session delivers frames')
  test.eq(delivered[1].now, 1000, 'frame time forwarded')
  test.eq(delivered[1].frame.meta.shapes, 0, 'empty frame has no shapes')

  test.eq(animate.stop(a), true, 'session stops')
  test.eq(animate.status(a).running, false, 'session no longer runs')
  test.eq(animate.status().active, false, 'no active session remains')
  animate.stop_current()
end)

test.run('session frames use injected events and isolate frame errors', function()
  local timers = {}
  local errors = {}
  local frames = {}
  local state = animate.session(harness(timers, function(frame)
    frames[#frames + 1] = frame
    if #frames == 1 then
      error('boom')
    end
  end, {
    get_events = function(now)
      return { { x = now / 1000, y = 0, w = 0.2, h = 0.1 } }
    end,
    on_error = function(err) errors[#errors + 1] = tostring(err) end,
  }))

  test.eq(animate.start(state), true, 'session starts')
  test.eq(tick(timers), true, 'first frame scheduled')
  test.eq(#errors, 1, 'frame error reported')
  test.ok(errors[1]:find('boom', 1, true) ~= nil, 'error message preserved')
  test.eq(frames[1].operations[2].x, 160, 'injected event geometry used')
  test.eq(animate.status(state).frames, 1, 'frame counted despite error')
  animate.stop(state)
end)

test.finish()
