--- Native `_pitchwheel` visualizer.
--
-- Consumes the hidden engine's `_pitchwheel` payload: active haps carrying
-- `freq` or `note`, plus optional `velocity`/`gain`, `tags`, `color` and
-- `active` fields. Maps pitch classes around a circle using EDO divisions and
-- a root frequency, reproducing Strudel's native flake and polygon steps with
-- `draw_circle`, `line` and `text` operations.
---@module 'strdl.visualization.visualizers.pitchwheel'

local M = {}

local coordinates = require('strdl.visualization.core.coordinates')

--- Default pitch-wheel root: frequency of MIDI note 36 (C2).
---@note Matches the upstream wheel's low C reference.
local DEFAULT_ROOT = coordinates.midi_to_freq(36)

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach wheel geometry.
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

--- Map a frequency to a normalized angle relative to a root.
--
-- Converts the octave-wrapped base-2 ratio into 0..1 with the root at the top
-- (0.5). Invalid or non-positive inputs return nil so callers skip the hap.
---@param freq number|nil Hap frequency in Hz.
---@param root number|nil Root frequency; defaults to MIDI note 36.
---@return number|nil Angle in 0..1, or nil for invalid input.
function M.freq_to_angle(freq, root)
  freq = number(freq, nil)
  root = number(root, DEFAULT_ROOT)
  if not freq or not root or freq <= 0 or root <= 0 then
    return nil
  end
  local ratio = math.log(freq / root, 2) % 1
  if ratio < 0 then
    ratio = ratio + 1
  end
  return 0.5 - ratio
end

--- Convert a normalized angle and radius to canvas coordinates.
--
-- Angle 0 points up and increases clockwise over a full turn.
---@param cx number Center x coordinate.
---@param cy number Center y coordinate.
---@param radius number Circle radius.
---@param angle number Normalized angle in 0..1.
---@return number x coordinate.
---@return number y coordinate.
function M.circle_pos(cx, cy, radius, angle)
  local radians = angle * math.pi * 2
  return cx + math.sin(radians) * radius, cy + math.cos(radians) * radius
end

--- Extract a usable frequency from a hap.
--
-- Prefers an explicit `freq`, then converts a MIDI `note` through the
-- coordinates module. Returns nil for non-tables and events with neither.
---@param event table|nil Hap from the `_pitchwheel` payload.
---@return number|nil Frequency in Hz.
function M.event_freq(event)
  if type(event) ~= 'table' then
    return nil
  end
  if number(event.freq, nil) then
    return event.freq
  end
  if number(event.note, nil) then
    return coordinates.midi_to_freq(event.note)
  end
  return nil
end

-- Backend-independent pitchwheel geometry. Painter semantics match upstream:
-- only active haps are passed in, and mode selects flake/polygon rendering.
--- Render a native pitch-wheel frame from the `_pitchwheel` payload.
--
-- Honours `edo`, `root`, `mode` (`flake` or `polygon`), `circle`,
-- `hapcircles`, `thickness`, `hapRadius`, `margin`, `color`, `background` and
-- `id`; the first event may override `edo`/`root` and supplies
-- `degree_indexes`/`int_labels` for the tonal lattice. Only tagged haps with
-- a resolvable frequency contribute shape points, and polygon mode joins
-- them by angle. Returns backend-independent operations and metadata; no
-- canvas is touched here.
---@param opts table|nil Frame options with the event list in `events`.
---@return table Frame with `operations` and a `meta` summary.
function M.render(opts)
  opts = type(opts) == 'table' and opts or {}
  local events = type(opts.events) == 'table' and opts.events or {}
  local width = math.max(1, number(opts.width, 200))
  local height = math.max(1, number(opts.height, 200))
  local hapcircles = opts.hapcircles ~= false and opts.hapcircles ~= 0
  local draw_circle = opts.circle == true or opts.circle == 1
  local edo = math.max(0, math.floor(number(opts.edo, 12)))
  local root = number(opts.root, DEFAULT_ROOT)
  local thickness = math.max(1, number(opts.thickness, 3))
  local hap_radius = math.max(1, number(opts.hapRadius, 6))
  local mode = type(opts.mode) == 'string' and opts.mode or 'flake'
  local margin = math.max(0, number(opts.margin, 10))
  local tag = type(opts.id) == 'string' and opts.id or nil

  local first = events[1]
  if type(first) == 'table' then
    if first.edo then
      edo = math.max(0, math.floor(first.edo))
    end
    if first.root then
      root = first.root
    end
  end

  local size = math.min(width, height)
  local radius = math.max(1, size / 2 - thickness / 2 - hap_radius - margin)
  local cx, cy = width / 2, height / 2
  local color = type(opts.color) == 'string' and opts.color or '#75baff'
  local operations = { { op = 'clear', color = opts.background or 'transparent' } }

  if draw_circle then
    operations[#operations + 1] = {
      op = 'draw_circle', x = cx, y = cy, r = radius,
      color = color, alpha = 1, thickness = thickness,
    }
  end

  if edo > 0 and root > 0 then
    local degree_indexes = type(first) == 'table' and first.degree_indexes or nil
    local int_labels = type(first) == 'table' and first.int_labels or nil
    operations[#operations + 1] = {
      op = 'text', text = edo .. ' EDO', x = cx + radius - #tostring(edo) * 6 + 15,
      y = cy + radius, size = 20, color = color, alpha = 1,
    }
    for index = 0, edo - 1 do
      local angle = M.freq_to_angle(root * 2 ^ (index / edo), root)
      local x, y = M.circle_pos(cx, cy, radius, angle)
      local included = true
      if type(degree_indexes) == 'table' and #degree_indexes > 0 then
        included = false
        for _, degree in ipairs(degree_indexes) do
          if degree == index then
            included = true
            break
          end
        end
      end
      operations[#operations + 1] = {
        op = 'draw_circle', x = x, y = y, r = hap_radius,
        color = color, alpha = included and 1 or 0.15,
        thickness = thickness,
      }
      if included and type(int_labels) == 'table' then
        for position, degree in ipairs(degree_indexes or {}) do
          local label = int_labels[position]
          if degree == index and label then
            operations[#operations + 1] = {
              op = 'text', text = label, x = x + 9, y = y,
              size = 12, color = color, alpha = 1,
            }
          end
        end
      end
    end
  end

  local shape = {}
  local active = 0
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
      local freq = tagged and M.event_freq(event) or nil
      local angle = freq and M.freq_to_angle(freq, root) or nil
      if angle then
        if event.active ~= false then
          active = active + 1
        end
        local x, y = M.circle_pos(cx, cy, radius, angle)
        local hap_color = event.color or color
        local alpha = clamp(number(event.velocity, 1) * number(event.gain, 1), 0, 1)
        shape[#shape + 1] = { x = x, y = y, angle = angle, color = hap_color, alpha = alpha }
        if hapcircles then
          operations[#operations + 1] = {
            op = 'draw_circle', x = x, y = y, r = hap_radius,
            color = hap_color, alpha = alpha, thickness = thickness,
          }
        end
        if mode == 'flake' then
          operations[#operations + 1] = {
            op = 'line', x1 = cx, y1 = cy, x2 = x, y2 = y,
            color = hap_color, alpha = alpha, thickness = hap_radius,
          }
        end
      end
    end
  end

  if mode == 'polygon' and #shape > 0 then
    table.sort(shape, function(a, b) return a.angle < b.angle end)
    for index, point in ipairs(shape) do
      local next_point = shape[index % #shape + 1]
      operations[#operations + 1] = {
        op = 'line', x1 = point.x, y1 = point.y,
        x2 = next_point.x, y2 = next_point.y,
        color = point.color, alpha = point.alpha, thickness = hap_radius,
      }
    end
  end

  return {
    operations = operations,
    meta = {
      active = active, events = #events, shape = #shape,
      radius = radius, center = { x = cx, y = cy },
      edo = edo, root = root, mode = mode,
      direct = false, transformation_aware = true, reuses_source_data = true,
    },
  }
end

return M
