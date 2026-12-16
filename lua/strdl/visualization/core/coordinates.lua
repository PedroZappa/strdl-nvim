--- Coordinate and value mapping helpers for visual frames.
--
-- Converts timeline positions, durations, values and playhead ratios into axis
-- coordinates using finite-value guards. Time is mapped through a `[from, to]`
-- window; values map directly or through a folded index for stacked rows. The
-- note/frequency helpers follow upstream pianoroll and pitchwheel conventions.
---@module 'strdl.visualization.core.coordinates'

local M = {}

--- Coerce a finite number or fall back.
---@param value any Candidate numeric value.
---@param fallback any Value returned when `value` is not finite.
---@return any `value` when finite, otherwise `fallback`.
---@private
local function finite(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

--- Clamp a value to the inclusive `[min, max]` range.
---@param value number Value to clamp.
---@param min number Lower bound.
---@param max number Upper bound.
---@return number Clamped value.
function M.clamp(value, min, max)
  return math.max(min, math.min(max, value))
end

--- Linearly map a value from an input range to an output range.
--
-- Returns `out_min` for a zero-width input range to avoid division by zero.
---@param value number Input value.
---@param in_min number Input range lower bound.
---@param in_max number Input range upper bound.
---@param out_min number Output range lower bound.
---@param out_max number Output range upper bound.
---@return number Mapped value.
function M.scale(value, in_min, in_max, out_min, out_max)
  if in_max == in_min then
    return out_min
  end
  return (value - in_min) / (in_max - in_min) * (out_max - out_min) + out_min
end

--- Map an absolute event time to a horizontal axis coordinate.
--
-- Non-finite time is treated as zero; `[from, to]` defines the mapping domain.
---@param time number|nil Absolute time.
---@param from number Window start time.
---@param to number Window end time.
---@param axis_min number Pixel/axis start coordinate.
---@param axis_max number Pixel/axis end coordinate.
---@return number Horizontal coordinate.
---@see strdl.visualization.core.coordinates.scale
function M.time_x(time, from, to, axis_min, axis_max)
  return M.scale(finite(time, 0), from, to, axis_min, axis_max)
end

--- Map an event value to a vertical axis coordinate.
--
-- With a positive `folded_count` and a supplied `folded_index`, the folded row
-- is mapped instead of the raw value so stacked rows occupy equal bands;
-- otherwise the value is mapped from `[min, max]`.
---@param value number|nil Event value.
---@param min number Value range lower bound.
---@param max number Value range upper bound.
---@param axis_min number Pixel/axis start coordinate.
---@param axis_max number Pixel/axis end coordinate.
---@param folded_index number|nil One-based row index for folded displays.
---@param folded_count number|nil Total number of folded rows.
---@return number Vertical coordinate.
function M.value_y(value, min, max, axis_min, axis_max, folded_index, folded_count)
  if folded_index and folded_count and folded_count > 0 then
    return M.scale(folded_index - 1, 0, folded_count, axis_min, axis_max)
  end
  return M.scale(finite(value, min), min, max, axis_min, axis_max)
end

--- Convert an event duration to a horizontal pixel width.
--
-- Returns 0 for a non-positive window extent; non-finite duration is zero.
---@param duration number|nil Event duration.
---@param from number Window start time.
---@param to number Window end time.
---@param axis_length number Total pixel length of the axis.
---@return number Width in axis units.
function M.duration_width(duration, from, to, axis_length)
  local extent = to - from
  if extent <= 0 then
    return 0
  end
  return finite(duration, 0) / extent * axis_length
end

--- Compute the playhead's horizontal coordinate within a time window.
--
-- `ratio` is clamped to 0-1 and interpolated across `[from, to]`, then mapped
-- to the axis. A non-positive extent yields `axis_min`.
---@param from number Window start time.
---@param to number Window end time.
---@param ratio number|nil Playhead fraction of the window.
---@param axis_min number Pixel/axis start coordinate.
---@param axis_max number Pixel/axis end coordinate.
---@return number Horizontal playhead coordinate.
function M.playhead_x(from, to, ratio, axis_min, axis_max)
  local extent = to - from
  if extent <= 0 then
    return axis_min
  end
  return M.scale(from + extent * M.clamp(finite(ratio, 0), 0, 1), from, to, axis_min, axis_max)
end

-- Note/frequency conversion used by upstream pianoroll and pitchwheel.
--- Convert a frequency in Hz to a fractional MIDI note number.
--
-- Uses A4 = 440 Hz = MIDI 69. Non-positive or non-finite frequency yields 0.
---@param freq number|nil Frequency in Hz.
---@return number Fractional MIDI note number.
---@see strdl.visualization.core.coordinates.midi_to_freq
function M.freq_to_midi(freq)
  freq = finite(freq, 0)
  if freq <= 0 then
    return 0
  end
  return 69 + 12 * math.log(freq / 440, 2)
end

--- Convert a MIDI note number to a frequency in Hz.
-- Returns nil for non-finite input.
---@param note number|nil MIDI note number, possibly fractional.
---@return number|nil Frequency in Hz, or nil.
---@see strdl.visualization.core.coordinates.freq_to_midi
function M.midi_to_freq(note)
  note = finite(note, nil)
  if not note then
    return nil
  end
  return 440 * 2 ^ ((note - 69) / 12)
end

--- Semitone offsets for natural note names in one octave.
---@private
local NOTE_OFFSETS = { c = 0, d = 2, e = 4, f = 5, g = 7, a = 9, b = 11 }

--- Convert a note name or numeric note to a MIDI note number.
--
-- Accepts scientific names such as `c#4` or `bb3`; sharps and flats are
-- honoured and a missing octave defaults to 3. Numeric input is rounded to the
-- nearest integer. Unparseable names return nil.
---@param note string|number Note name or numeric note value.
---@return number|nil MIDI note number, or nil when unparseable.
function M.note_to_midi(note)
  if type(note) ~= 'string' then
    local value = finite(note, nil)
    return value and math.floor(value + 0.5) or nil
  end
  local name = note:lower():match('^([a-g])')
  if not name then
    return nil
  end
  local rest = note:lower():sub(2)
  local sharp = 0
  if rest:sub(1, 1) == '#' then
    sharp = 1
    rest = rest:sub(2)
  elseif rest:sub(1, 1) == 'b' then
    sharp = -1
    rest = rest:sub(2)
  end
  local octave = tonumber(rest) or 3
  return (octave + 1) * 12 + NOTE_OFFSETS[name] + sharp
end

--- Extract the primary visual value from a helper event.
--
-- Resolution order: numeric `note`, numeric `freq` (converted to MIDI),
-- non-empty string `s` (sample), then `value` or the literal `'x'`. The second
-- return value tags the representation that was used.
---@param event table|nil Normalized event.
---@return any|nil Event value, or nil for non-table input.
---@return string Type tag: `note`, `freq`, `sample`, `value` or `none`.
function M.event_value(event)
  if type(event) ~= 'table' then
    return nil, 'none'
  end
  if finite(event.note, nil) then
    return event.note, 'note'
  end
  if finite(event.freq, nil) then
    return M.freq_to_midi(event.freq), 'freq'
  end
  if type(event.s) == 'string' and event.s ~= '' then
    return event.s, 'sample'
  end
  return event.value or 'x', 'value'
end

return M
