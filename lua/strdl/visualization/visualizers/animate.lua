--- Native `_animate` visualizer: parameter-space animation frames.
--
-- Consumes the hidden engine's `_animate` payload: haps whose values carry
-- `x`, `y`, `w`, `h`, `angle`, `r`, `fill` and `s` animation parameters. Maps
-- them to Strudel's native `Pattern.animate` steps (rectangles and ellipses)
-- as backend-independent `clear`/`rect`/`draw_ellipse` operations, with
-- smear-based trail coloring and an explicit single-active session lifecycle.
-- No canvas or window is touched here; a presentation layer maps the
-- operations to a backend.
---@module 'strdl.visualization.visualizers.animate'

local M = {}

local scheduler = require('strdl.visualization.core.scheduler')

M.TIME_SCALE = 1000
M.DEFAULT_FILL = 'darkseagreen'
M.DEFAULT_SMEAR = 0.5
--- Animation payload keys and native shape steps accepted by this visualizer.
---@class strdl.visualization.animate.Constants
---@field PARAMS table Keys carried by an `_animate` hap value.
---@field SHAPES table Supported native shape steps; `s` falls back to `rect`.
M.PARAMS = { x = true, y = true, w = true, h = true, angle = true, r = true, fill = true, smear = true }
M.SHAPES = { rect = true, ellipse = true }

local current = nil

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach geometry calculations.
---@param value any Candidate value.
---@param fallback any Value returned when `value` is not finite.
---@return any The finite value or `fallback`.
---@private
local function number(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

--- Clamp a number to an inclusive range.
---@param value number Value to clamp.
---@param min number Lower bound.
---@param max number Upper bound.
---@return number The clamped value.
---@private
local function clamp(value, min, max)
  return math.max(min, math.min(max, value))
end

-- Upstream uses #200010 followed by (1 - smear) * 100 as two hex digits.
-- smear 0 is special-cased to 99 so trails persist instead of clearing.
--- Build the upstream smear clear color for a trail frame.
--
-- Uses `#200010` with a smear-derived alpha byte. An explicit `smear` of 0
-- is special-cased to `99` so trails persist instead of clearing; other values
-- follow the upstream `(1 - smear) * 100` formula, rounded and bounded to two
-- hex digits.
---@param smear number|nil Trail amount in 0..1; invalid values use the default.
---@return string Hex color with a two-digit alpha suffix.
---@see strdl.visualization.visualizers.animate.frame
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
--- Read the animation parameters carried by a hap value or normalized event.
--
-- Accepts a table with `x`, `y`, `w`, `h`, `r`, `angle`, `fill` and `s`; every
-- field is validated. Missing geometry defaults to zero, `s` defaults to the
-- native `rect` step and `fill` to `DEFAULT_FILL`.
---@param value any Hap value or normalized event table.
---@return table Normalized parameters with `s` restricted to `SHAPES`.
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

--- Copy events and apply a transform to each table entry.
--
-- Produces a new list; non-table entries are skipped and the original events
-- are never mutated, so transformation helpers stay side-effect free.
---@param events table[] Source event list.
---@param transform callback Called with each copied event table.
---@return table[] Transformed event copies.
---@private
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
--- Scale the geometry parameters of a set of animation events.
--
-- Pure parameter-space equivalent of upstream `rescale`: multiplies `x`,
-- `y`, `w` and `h` by `factor` on copied events. An invalid factor is a no-op
-- and returns the original list unchanged.
---@param events table[] Animation events to transform.
---@param factor number|nil Scale factor.
---@return table[] Rescaled event copies, or the input list for invalid factors.
---@see strdl.visualization.visualizers.animate.map_events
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

--- Translate the position of a set of animation events.
--
-- Pure parameter-space equivalent of upstream `moveXY`: adds `dx` and `dy`
-- to each event's `x` and `y`, treating missing values as zero. Returns
-- copies; the input events are not mutated.
---@param events table[] Animation events to transform.
---@param dx number|nil Horizontal offset.
---@param dy number|nil Vertical offset.
---@return table[] Translated event copies.
function M.move_xy(events, dx, dy)
  local x = number(dx, 0)
  local y = number(dy, 0)
  return map_events(events, function(event)
    event.x = number(event.x, 0) + x
    event.y = number(event.y, 0) + y
  end)
end

--- Zoom animation events towards the canvas center.
--
-- Pure parameter-space equivalent of upstream `zoomIn`: rescales geometry by
-- `factor` then moves everything by `(1 - factor) / 2` on both axes. An
-- invalid factor is a no-op.
---@param events table[] Animation events to transform.
---@param factor number|nil Zoom factor.
---@return table[] Zoomed event copies, or the input list for invalid factors.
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
--- Map one animation event into canvas coordinates.
--
-- Normalizes `w`/`h` against the canvas, then places the shape radially from
-- `r`/`angle` (upstream's polar placement) or via `x`/`y` in the remaining
-- space. Returns both the top-left corner and the center used by the native
-- rectangle and ellipse steps.
---@param event table Animation event carrying animation parameters.
---@param opts table|nil Canvas options: `width`, `height` (default 200 each).
---@return table Geometry with `x`, `y`, `w`, `h`, `cx` and `cy`.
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
--- Build one frame of backend-compatible animation operations.
--
-- Emits a leading smear `clear` operation followed by one `rect` or
-- `draw_ellipse` per table event, using `params` and `geometry`. Returns
-- metadata for health and parity checks; no canvas or window is touched.
---@param events table[] Animation events for this frame.
---@param opts table|nil Frame options: `width`, `height`, `smear`, `time`.
---@return table Frame with `operations` and a `meta` summary.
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
--- Create an explicit animation session over a scheduler.
--
-- Holds one active animation's events, dimensions, smear and frame callback.
-- Each tick pulls events from `get_events` when supplied (otherwise from the
-- static `events`), builds a frame and forwards it to `on_frame`. Timer and
-- error hooks are injected through `opts` for testability.
---@param opts table|nil Session options: `events`, `get_events`, `width`,
--   `height`, `smear`, `on_frame`, `interval`, `now`, `set_timer`,
--   `clear_timer`, `in_fast_event`, `on_error`.
---@return table Session state carrying `scheduler` and the last built frame.
---@see strdl.visualization.core.scheduler.new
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

--- Stop the currently active animation without naming its session.
--
-- Clears the module-level active slot and stops its scheduler. Returns false
-- when no animation is active.
---@return boolean `true` when an active animation was stopped.
---@note Only one animation is active at a time, matching upstream's
--   `cancelAnimationFrame` behaviour.
function M.stop_current()
  if not current then
    return false
  end
  local state = current
  current = nil
  return scheduler.stop(state.scheduler)
end

--- Start an animation session, cancelling any active one first.
--
-- Validates the session table, stops the current animation and starts the
-- session's scheduler. On success the session becomes the active one.
---@param state table Session state created by `session`.
---@return boolean `true` when the scheduler started.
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

--- Stop a specific animation session.
--
-- Clears the module-level active slot when `state` is the active session and
-- stops its scheduler. Returns false for a non-table state.
---@param state table Session state to stop.
---@return boolean The scheduler stop result.
function M.stop(state)
  if type(state) ~= 'table' then
    return false
  end
  if current == state then
    current = nil
  end
  return scheduler.stop(state.scheduler)
end

--- Report the state of an animation session.
--
-- Without a state returns an inactive snapshot. Otherwise merges the
-- scheduler status with the active flag and the last frame's shape count and
-- smear clear color.
---@param state table|nil Session state to inspect.
---@return table Status with `running`, `active`, `frames` and `errors`, plus
--   `shapes` and `clear_color` when a frame has been built.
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
