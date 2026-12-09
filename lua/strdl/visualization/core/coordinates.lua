local M = {}

local function finite(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

function M.clamp(value, min, max)
  return math.max(min, math.min(max, value))
end

function M.scale(value, in_min, in_max, out_min, out_max)
  if in_max == in_min then
    return out_min
  end
  return (value - in_min) / (in_max - in_min) * (out_max - out_min) + out_min
end

function M.time_x(time, from, to, axis_min, axis_max)
  return M.scale(finite(time, 0), from, to, axis_min, axis_max)
end

function M.value_y(value, min, max, axis_min, axis_max, folded_index, folded_count)
  if folded_index and folded_count and folded_count > 0 then
    return M.scale(folded_index - 1, 0, folded_count, axis_min, axis_max)
  end
  return M.scale(finite(value, min), min, max, axis_min, axis_max)
end

function M.duration_width(duration, from, to, axis_length)
  local extent = to - from
  if extent <= 0 then
    return 0
  end
  return finite(duration, 0) / extent * axis_length
end

function M.playhead_x(from, to, ratio, axis_min, axis_max)
  local extent = to - from
  if extent <= 0 then
    return axis_min
  end
  return M.scale(from + extent * M.clamp(finite(ratio, 0), 0, 1), from, to, axis_min, axis_max)
end

-- Note/frequency conversion used by upstream pianoroll and pitchwheel.
function M.freq_to_midi(freq)
  freq = finite(freq, 0)
  if freq <= 0 then
    return 0
  end
  return 69 + 12 * math.log(freq / 440, 2)
end

function M.midi_to_freq(note)
  note = finite(note, nil)
  if not note then
    return nil
  end
  return 440 * 2 ^ ((note - 69) / 12)
end

local NOTE_OFFSETS = { c = 0, d = 2, e = 4, f = 5, g = 7, a = 9, b = 11 }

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
