--- Shared roll geometry for native piano-roll and punchcard views.
--
-- Consumes normalized haps from the hidden engine's `_pianoroll` or
-- `_punchcard` payload (`begin`, `duration`, `note`/`freq`/`s`/`value`,
-- `velocity`, `gain`, `tags`, `source_start`/`source_end`) and maps them to
-- Strudel's native roll steps: duration bars on a time axis and values on a
-- pitch or sample axis. Returns backend-independent `clear`, `rect`, `text`
-- and `line` operations. Wrapper visualizers choose the event set and window.
---@module 'strdl.visualization.visualizers.roll'

local M = {}

local coordinates = require('strdl.visualization.core.coordinates')

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach roll geometry.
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

--- Sort roll values with numbers before strings.
--
-- Numeric values sort ascending; mixed tables put all numbers first and
-- compare remaining values as strings. Sorts the input list in place.
---@param values any[] Values to sort.
---@return any[] The sorted list.
---@private
local function sorted_values(values)
  table.sort(values, function(a, b)
    local a_num, b_num = type(a) == 'number', type(b) == 'number'
    if a_num and b_num then
      return a < b
    end
    if a_num ~= b_num then
      return a_num
    end
    return tostring(a) < tostring(b)
  end)
  return values
end

--- Collect the distinct visible values from a set of haps.
--
-- Uses `coordinates.event_value` and `sorted_values`, so note, frequency,
-- sample and literal values mix deterministically.
---@param events table[] Visible roll events.
---@return any[] Sorted values with duplicates removed.
---@private
local function unique_values(events)
  local seen = {}
  local values = {}
  for _, event in ipairs(events) do
    local value = coordinates.event_value(event)
    if value ~= nil and not seen[value] then
      seen[value] = true
      values[#values + 1] = value
    end
  end
  return sorted_values(values)
end

--- Find the 1-based position of a value in a list.
---@param values any[] List to search.
---@param value any Value to locate.
---@return number|nil Position or nil when absent.
---@private
local function index_of(values, value)
  for index, item in ipairs(values) do
    if item == value then
      return index
    end
  end
  return nil
end

--- Choose the text label for a roll bar.
--
-- Prefers a custom `active_label`/`label` for active haps, then a note
-- qualified by its sample `s`, the sample name or the raw value.
---@param event table Roll event.
---@param is_active boolean Whether the event is under the playhead.
---@return string Label text.
---@private
local function default_label(event, is_active)
  local custom = is_active and (event.active_label or event.label) or event.label
  if custom then
    return custom
  end
  if event.note then
    local base = event.s or ''
    return base ~= '' and (base .. ':' .. tostring(event.note)) or tostring(event.note)
  end
  if event.s then
    return event.s
  end
  return tostring(event.value or 'x')
end

-- Shared backend-independent roll geometry. Both piano roll and punchcard use
-- this function; their wrappers choose the event set and time window.
--- Render a shared roll frame for a `_pianoroll` or `_punchcard` payload.
--
-- Computes a time window from `cycles` and `playhead`, filters events by tag,
-- `id` and visibility options, then emits a bar per visible hap, optional
-- labels and a playhead line. Honours orientation and flip flags, `fold`,
-- `hideNegative`, `hideInactive`, `colorizeInactive`, `fill`/`fillActive`,
-- `stroke`/`strokeActive`, `active`/`inactive` colors, `minMidi`/`maxMidi`
-- with `autorange`, `smear`, `background`, `playheadColor` and `labels`.
-- No canvas or window is touched; a presentation layer maps the operations
-- to a backend.
---@param opts table|nil Frame options with the event list in `events`.
---@return table Frame with `operations` and a `meta` summary.
function M.render(opts)
  opts = type(opts) == 'table' and opts or {}
  local events = type(opts.events) == 'table' and opts.events or {}
  local time = number(opts.time, 0)
  local cycles = math.max(1e-9, number(opts.cycles, 4))
  local playhead = clamp(number(opts.playhead, 0.5), 0, 1)
  local from = -cycles * playhead
  local to = cycles * (1 - playhead)
  local width = math.max(1, math.floor(number(opts.width, 64)))
  local height = math.max(1, math.floor(number(opts.height, 16)))
  local vertical = opts.vertical == true
  local flip_time = opts.flipTime == true
  local flip_values = opts.flipValues == true
  local fold = opts.fold == true or opts.fold == 1
  local hide_negative = opts.hideNegative == true
  local hide_inactive = opts.hideInactive == true
  local colorize_inactive = opts.colorizeInactive ~= false
  local fill_inactive = opts.fill ~= false
  local fill_active = opts.fillActive == true
  local stroke = opts.stroke
  local stroke_active = opts.strokeActive ~= false
  local active_color = type(opts.active) == 'string' and opts.active or '#ffca28'
  local inactive_color = type(opts.inactive) == 'string' and opts.inactive or '#7491d2'
  local tag = type(opts.id) == 'string' and opts.id or nil

  local time_axis = vertical and height or width
  local value_axis = vertical and width or height
  local time_extent = to - from
  local time_range = vertical and { time_axis, 0 } or { 0, time_axis }
  local value_range = vertical and { 0, value_axis } or { value_axis, 0 }
  if flip_time then
    time_range = { time_range[2], time_range[1] }
  end
  if flip_values then
    value_range = { value_range[2], value_range[1] }
  end

  local visible = {}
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
      if tagged and (not hide_negative or event.begin >= 0)
        and event['end'] >= time + from and event.begin <= time + to then
        visible[#visible + 1] = event
      end
    end
  end

  local values = unique_values(visible)
  local min_midi = number(opts.minMidi, 10)
  local max_midi = number(opts.maxMidi, 90)
  if opts.autorange == true then
    local numeric = {}
    for _, value in ipairs(values) do
      if type(value) == 'number' then
        numeric[#numeric + 1] = value
      end
    end
    if #numeric > 0 then
      min_midi, max_midi = math.huge, -math.huge
      for _, value in ipairs(numeric) do
        min_midi = math.min(min_midi, value)
        max_midi = math.max(max_midi, value)
      end
    end
  end
  local value_extent = math.max(1, max_midi - min_midi + 1)
  local bar_thickness = fold
    and (#values > 0 and value_axis / #values or value_axis / value_extent)
    or value_axis / value_extent

  local operations = {}
  if opts.smear ~= true then
    operations[#operations + 1] = { op = 'clear', color = opts.background or 'transparent' }
  end

  local offset = coordinates.scale(time, from, to, time_range[1], time_range[2])
  local active_count = 0
  for _, event in ipairs(visible) do
    local is_active = event.begin <= time and time < event['end']
    if is_active then
      active_count = active_count + 1
    end
    if not (hide_inactive and not is_active) then
      local base_color = event.color
      local color = is_active and (base_color or active_color)
        or (colorize_inactive and base_color or inactive_color)
      local stroke_current = type(stroke) == 'boolean' and stroke or (stroke_active and is_active)
      local fill_current = is_active and fill_active or (not is_active and fill_inactive)
      local alpha = clamp(number(event.velocity, 1) * number(event.gain, 1), 0, 1)

      local time_progress = (event.begin - (flip_time and to or from)) / time_extent
      local time_px = coordinates.scale(time_progress, 0, 1, time_range[1], time_range[2])
      local duration_px = event.duration / time_extent * time_axis
      local value = coordinates.event_value(event)
      local value_progress
      if fold then
        local position = index_of(values, value)
        value_progress = position and (position - 1) / #values or 0
      else
        value_progress = (type(value) == 'number' and value or min_midi) - min_midi
        value_progress = value_progress / value_extent
      end
      local value_px = coordinates.scale(value_progress, 0, 1, value_range[1], value_range[2])

      local x, y, w, h
      if vertical then
        x = value_px + 1 - (flip_values and bar_thickness or 0)
        y = time_axis - offset + time_px + 1 - (flip_time and 0 or duration_px)
        w, h = bar_thickness - 2, duration_px - 2
      else
        x = time_px - offset + 1 - (flip_time and duration_px or 0)
        y = value_px + 1 - (flip_values and 0 or bar_thickness)
        w, h = duration_px - 2, bar_thickness - 2
      end
      operations[#operations + 1] = {
        op = 'rect', x = x, y = y, w = w, h = h,
        color = color, alpha = alpha, fill = fill_current, stroke = stroke_current,
        active = is_active, value = value,
        source_start = event.source_start, source_end = event.source_end,
        tags = event.tags,
      }
      if opts.labels == true then
        local measure = vertical and duration_px or bar_thickness * 0.75
        operations[#operations + 1] = {
          op = 'text', text = default_label(event, is_active),
          x = x, y = y, size = math.max(1, measure),
          color = fill_current and '#000000' or color, alpha = alpha,
        }
      end
    end
  end

  local playhead_position = coordinates.scale(-from / time_extent, 0, 1, time_range[1], time_range[2])
  if vertical then
    operations[#operations + 1] = {
      op = 'line', x1 = 0, y1 = playhead_position,
      x2 = value_axis, y2 = playhead_position,
      color = opts.playheadColor or active_color, alpha = 1,
    }
  else
    operations[#operations + 1] = {
      op = 'line', x1 = playhead_position, y1 = 0,
      x2 = playhead_position, y2 = value_axis,
      color = opts.playheadColor or active_color, alpha = 1,
    }
  end

  return {
    operations = operations,
    meta = {
      from = time + from, to = time + to, time = time,
      cycles = cycles, playhead = playhead,
      active = active_count, events = #visible,
      values = values, bar_thickness = bar_thickness,
      min = min_midi, max = max_midi, fold = fold,
    },
  }
end

return M
