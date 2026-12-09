local M = {}

local scheduler = require('strdl.visualization.core.scheduler')

M.TIME_SCALE = 1000
M.DEFAULT_FILL = 'darkseagreen'
M.DEFAULT_SMEAR = 0.5
M.PARAMS = { x = true, y = true, w = true, h = true, angle = true, r = true, fill = true, smear = true }
M.SHAPES = { rect = true, ellipse = true }

local current = nil

local function number(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

local function clamp(value, min, max)
  return math.max(min, math.min(max, value))
end

-- Upstream uses #200010 followed by (1 - smear) * 100 as two hex digits.
-- smear 0 is special-cased to 99 so trails persist instead of clearing.
function M.smear_color(smear)
  if smear == 0 then
    return '#20001099'
  end
  local value = clamp(number(smear, M.DEFAULT_SMEAR), 0, 1)
  local percent = math.floor((1 - value) * 100 + 0.5)
  local digits = tostring(clamp(percent, 0, 99))
  if #digits == 1 then
    digits = '0' .. digits
  end
  return '#200010' .. digits
end

-- Reads the animation parameters carried by a hap value or normalized event.
function M.params(value)
  value = type(value) == 'table' and value or {}
  local shape = type(value.s) == 'string' and value.s or 'rect'
  return {
    x = number(value.x, 0),
    y = number(value.y, 0),
    w = number(value.w, 0),
    h = number(value.h, 0),
    r = number(value.r, nil),
    angle = number(value.angle, 0),
    s = M.SHAPES[shape] and shape or 'rect',
    fill = type(value.fill) == 'string' and value.fill or M.DEFAULT_FILL,
  }
end

local function map_events(events, transform)
  local out = {}
  for index, event in ipairs(events or {}) do
    if type(event) == 'table' then
      local copy = {}
      for key, field in pairs(event) do
        copy[key] = field
      end
      transform(copy)
      out[#out + 1] = copy
    end
  end
  return out
end

-- Pure parameter-space equivalents of upstream rescale / moveXY / zoomIn.
function M.rescale(events, factor)
  local scale = number(factor, nil)
  if not scale then
    return events
  end
  return map_events(events, function(event)
    for _, key in ipairs({ 'x', 'y', 'w', 'h' }) do
      if event[key] then
        event[key] = event[key] * scale
      end
    end
  end)
end

function M.move_xy(events, dx, dy)
  local x = number(dx, 0)
  local y = number(dy, 0)
  return map_events(events, function(event)
    event.x = number(event.x, 0) + x
    event.y = number(event.y, 0) + y
  end)
end

function M.zoom_in(events, factor)
  local scale = number(factor, nil)
  if not scale then
    return events
  end
  local offset = (1 - scale) / 2
  return M.move_xy(M.rescale(events, scale), offset, offset)
end

-- Upstream coordinate mapping: w/h are normalized to the canvas, then either
-- placed with radial r/angle or mapped into the remaining space by x/y.
function M.geometry(event, opts)
  opts = type(opts) == 'table' and opts or {}
  local width = math.max(1, number(opts.width, 200))
  local height = math.max(1, number(opts.height, 200))
  local params = M.params(event)
  local w = params.w * width
  local h = params.h * height
  local x, y
  if params.r ~= nil then
    local radians = params.angle * 2 * math.pi
    local cx = (width - w) / 2
    local cy = (height - h) / 2
    x = cx + math.cos(radians) * params.r * cx
    y = cy + math.sin(radians) * params.r * cy
  else
    x = params.x * (width - w)
    y = params.y * (height - h)
  end
  return { x = x, y = y, w = w, h = h, cx = x + w / 2, cy = y + h / 2 }
end

-- Builds one frame of backend-compatible operations. No canvas or window is
-- touched; a presentation layer may later map these operations to a backend.
function M.frame(events, opts)
  opts = type(opts) == 'table' and opts or {}
  local smear = number(opts.smear, M.DEFAULT_SMEAR)
  local operations = {
    { op = 'clear', color = M.smear_color(smear), trail = smear > 0 },
  }
  local shapes = 0
  local rects = 0
  local ellipses = 0

  for _, event in ipairs(events or {}) do
    if type(event) == 'table' then
      local params = M.params(event)
      local geo = M.geometry(event, opts)
      local operation
      if params.s == 'ellipse' then
        operation = {
          op = 'draw_ellipse', x = geo.cx, y = geo.cy,
          rx = geo.w / 2, ry = geo.h / 2,
          color = params.fill, alpha = 1,
        }
        ellipses = ellipses + 1
      else
        operation = {
          op = 'rect', x = geo.x, y = geo.y, w = geo.w, h = geo.h,
          color = params.fill, alpha = 1,
        }
        rects = rects + 1
      end
      operations[#operations + 1] = operation
      shapes = shapes + 1
    end
  end

  return {
    operations = operations,
    meta = {
      events = #(events or {}), shapes = shapes,
      rects = rects, ellipses = ellipses,
      smear = smear, clear_color = M.smear_color(smear),
      time = number(opts.time, 0),
      direct = false, transformation_aware = true, reuses_source_data = true,
    },
  }
end

-- Explicit lifecycle. One animation is active at a time; starting another
-- cancels it, matching upstream's cancelAnimationFrame on .animate.
function M.session(opts)
  opts = type(opts) == 'table' and opts or {}
  local state = {}
  state.events = type(opts.events) == 'table' and opts.events or {}
  state.get_events = type(opts.get_events) == 'function' and opts.get_events or nil
  state.width = math.max(1, number(opts.width, 200))
  state.height = math.max(1, number(opts.height, 200))
  state.smear = number(opts.smear, M.DEFAULT_SMEAR)
  state.on_frame = type(opts.on_frame) == 'function' and opts.on_frame or nil
  state.last = nil
  -- Declare the local before the closure: inside the table initializer below
  -- `state` would otherwise resolve to a global and every frame would fail.
  state.scheduler = scheduler.new({
    interval = opts.interval,
    now = opts.now,
    set_timer = opts.set_timer,
    clear_timer = opts.clear_timer,
    in_fast_event = opts.in_fast_event,
    on_error = opts.on_error,
    on_frame = function(now)
      local events = state.get_events and state.get_events(now) or state.events
      local frame = M.frame(events, {
        width = state.width, height = state.height,
        smear = state.smear, time = now,
      })
      state.last = frame
      if state.on_frame then
        state.on_frame(frame, now)
      end
    end,
  })
  return state
end

function M.stop_current()
  if not current then
    return false
  end
  local state = current
  current = nil
  return scheduler.stop(state.scheduler)
end

function M.start(state)
  if type(state) ~= 'table' then
    return false
  end
  M.stop_current()
  if not scheduler.start(state.scheduler) then
    return false
  end
  current = state
  return true
end

function M.stop(state)
  if type(state) ~= 'table' then
    return false
  end
  if current == state then
    current = nil
  end
  return scheduler.stop(state.scheduler)
end

function M.status(state)
  if type(state) ~= 'table' then
    return { running = false, active = current ~= nil, frames = 0, errors = 0 }
  end
  local status = scheduler.status(state.scheduler)
  status.active = current == state
  status.shapes = state.last and state.last.meta.shapes or 0
  status.clear_color = state.last and state.last.meta.clear_color or nil
  return status
end

return M
