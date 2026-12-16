--- Native `_spiral` visualizer.
--
-- Consumes the hidden engine's `_spiral` payload: haps with timing, `tags`,
-- `color`, `id` and source-range fields, plus a `draw_time` window. Draws each
-- hap as a bounded sequence of line segments on an Archimedean spiral,
-- reproducing Strudel's native `drawSpiral` painter steps and a rotating
-- playhead. Runs over the Drawer's final haps, so it is transformation-aware
-- and reuses source data.
---@module 'strdl.visualization.visualizers.spiral'

local M = {}

--- Bounded segment budget and target angular step for one spiral span.
---@class strdl.visualization.spiral.Constants
---@field MAX_SEGMENTS number Hard cap on line segments per hap or playhead.
---@field INCREMENT number Target turn increment used to compute the subdivision.
local MAX_SEGMENTS = 240
local INCREMENT = 1 / 60

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach spiral geometry.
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

--- Convert a polar angle and radius to canvas coordinates.
--
-- Degrees are measured clockwise from straight up (angle 90 is the top).
---@param angle number Angle in degrees.
---@param radius number Distance from the center.
---@param cx number Center x coordinate.
---@param cy number Center y coordinate.
---@return number x coordinate.
---@return number y coordinate.
function M.from_polar(angle, radius, cx, cy)
  local radians = (angle - 90) * math.pi / 180
  return cx + math.cos(radians) * radius, cy + math.sin(radians) * radius
end

--- Map a spiral parameter to a point on the spiral.
--
-- Converts `angle` turns into degrees, applies `rotate` and derives the
-- radius from `margin * angle`, following upstream's spiral geometry.
---@param angle number Spiral parameter in turns.
---@param margin number Radial growth per turn.
---@param cx number Center x coordinate.
---@param cy number Center y coordinate.
---@param rotate number|nil Rotation in turns.
---@return number x coordinate.
---@return number y coordinate.
function M.xy_on_spiral(angle, margin, cx, cy, rotate)
  rotate = number(rotate, 0)
  return M.from_polar((angle + rotate) * 360, margin * angle, cx, cy)
end

--- Append bounded line segments for one spiral span.
--
-- Subdivides `from..to` into at most `MAX_SEGMENTS` steps and appends `line`
-- operations using `settings` (margin, center, thickness, cap). Spans where
-- `to <= from` produce no operations.
---@param operations table Operation list to append to.
---@param settings table Spiral geometry: `margin`, `cx`, `cy`, `thickness`, `cap`.
---@param from number Start of the span in turns.
---@param to number End of the span in turns.
---@param rotate number Rotation in turns.
---@param color string Stroke color.
---@param alpha number Stroke opacity.
---@return number Number of segments appended.
---@private
local function segment(operations, settings, from, to, rotate, color, alpha)
  if to <= from then
    return 0
  end
  local steps = clamp(math.ceil((to - from) / INCREMENT), 1, MAX_SEGMENTS)
  local increment = (to - from) / steps
  local count = 0
  local px, py = M.xy_on_spiral(from, settings.margin, settings.cx, settings.cy, rotate)
  local angle = from + increment
  while angle <= to + 1e-9 and count < MAX_SEGMENTS do
    local x, y = M.xy_on_spiral(angle, settings.margin, settings.cx, settings.cy, rotate)
    operations[#operations + 1] = {
      op = 'line', x1 = px, y1 = py, x2 = x, y2 = y,
      color = color, alpha = alpha,
      thickness = settings.thickness, cap = settings.cap,
    }
    px, py = x, y
    angle = angle + increment
    count = count + 1
  end
  return count
end

-- Backend-independent spiral geometry. Painter semantics match upstream:
-- drawSpiral runs via onPaint against the Drawer's final haps and drawTime.
--- Render a native spiral frame from the `_spiral` payload.
--
-- Draws each tagged hap as a spiral arc over `draw_time`, with `steady`
-- rotation, `stretch`/`size`/`inset`/`padding` geometry, `thickness`/`cap`
-- strokes, active/inactive coloring, `colorizeInactive`, `fade` based on
-- lookbehind and an optional `id` tag filter. A playhead segment marks the
-- current time with `playheadLength`, `playheadThickness` and `playheadColor`.
-- Returns backend-independent operations and metadata; no canvas is touched.
---@param opts table|nil Frame options with the event list in `events`.
---@return table Frame with `operations` and a `meta` summary.
function M.render(opts)
  opts = type(opts) == 'table' and opts or {}
  local events = type(opts.events) == 'table' and opts.events or {}
  local width = math.max(1, number(opts.width, 100))
  local height = math.max(1, number(opts.height, 100))
  local time = number(opts.time, 0)
  local draw_time = type(opts.draw_time) == 'table' and opts.draw_time or { -2, 2 }
  local stretch = math.max(1e-9, number(opts.stretch, 1))
  local size = math.max(1, number(opts.size, 80))
  local thickness = math.max(1, number(opts.thickness, size / 2))
  local cap = type(opts.cap) == 'string' and opts.cap or 'butt'
  local inset = number(opts.inset, 3)
  local playhead_length = number(opts.playheadLength, 0.02)
  local playhead_thickness = number(opts.playheadThickness, thickness)
  local padding = number(opts.padding, 0)
  local steady = number(opts.steady, 1)
  local active_color = type(opts.activeColor) == 'string' and opts.activeColor or '#75baff'
  local inactive_color = type(opts.inactiveColor) == 'string' and opts.inactiveColor or '#8a9199'
  local colorize_inactive = opts.colorizeInactive == true or opts.colorizeInactive == 1
  local fade = opts.fade ~= false
  local tag = type(opts.id) == 'string' and opts.id or nil

  local cx, cy = width / 2, height / 2
  local settings = {
    margin = size / stretch, cx = cx, cy = cy,
    stretch = stretch, thickness = thickness, cap = cap,
  }
  local rotate = steady * time
  local lookbehind = math.max(1e-9, math.abs(number(draw_time[1], -2)))
  local operations = { { op = 'clear', color = opts.background or 'transparent' } }
  local active = 0
  local points = 0

  for _, event in ipairs(events) do
    if type(event) == 'table' then
      local tagged = true
      if tag then
        tagged = false
        for _, value in ipairs(event.tags or {}) do
          if value == tag then
            tagged = true
            break
          end
        end
      end
      if tagged then
        local is_active = event.begin <= time and time < event['end']
        if is_active then
          active = active + 1
        end
        local from = event.begin - time + inset
        local to = event['end'] - time + inset - padding
        local color = is_active and (event.color or active_color)
          or (colorize_inactive and event.color or inactive_color)
        local opacity = fade and clamp(1 - math.abs((event.begin - time) / lookbehind), 0, 1) or 1
        points = points + segment(operations, settings, from, to, rotate, color, opacity)
      end
    end
  end

  local playhead = {
    margin = settings.margin, cx = cx, cy = cy, stretch = stretch,
    thickness = playhead_thickness, cap = cap,
  }
  points = points + segment(operations, playhead,
    inset - playhead_length, inset, rotate,
    type(opts.playheadColor) == 'string' and opts.playheadColor or '#ffffff', 1)

  return {
    operations = operations,
    meta = {
      active = active, events = #events, points = points,
      rotate = rotate, draw_time = { draw_time[1], draw_time[2] },
      direct = false, transformation_aware = true, reuses_source_data = true,
    },
  }
end

return M
