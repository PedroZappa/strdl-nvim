local M = {}

M.DEFAULTS = {
  align = true,
  color = '#75baff',
  thickness = 3,
  scale = 0.25,
  pos = 0.75,
  trigger = 0,
}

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

-- Upstream aligns to the first falling crossing of -trigger, falling back to
-- the first sample. Lua arrays are 1-based, so index 1 is the upstream index 0.
function M.trigger_index(samples, trigger, align)
  if not align or type(samples) ~= 'table' or #samples < 2 then
    return 1
  end
  for index = 2, #samples do
    if samples[index - 1] > -trigger and samples[index] <= -trigger then
      return index
    end
  end
  return 1
end

-- Time-domain waveform geometry from real analyser samples. When no samples
-- are available, upstream draws a straight baseline instead of guessing data.
function M.frame(samples, opts)
  opts = type(opts) == 'table' and opts or {}
  samples = type(samples) == 'table' and samples or {}
  local width = math.max(1, number(opts.width, 500))
  local height = math.max(1, number(opts.height, 60))
  local pos = clamp(number(opts.pos, M.DEFAULTS.pos), 0, 1)
  local scale = math.max(0, number(opts.scale, M.DEFAULTS.scale))
  local thickness = math.max(1, number(opts.thickness, M.DEFAULTS.thickness))
  local color = type(opts.color) == 'string' and opts.color or M.DEFAULTS.color
  local align = opts.align ~= false
  local trigger = number(opts.trigger, M.DEFAULTS.trigger)
  local operations = { { op = 'clear', color = opts.background or 'transparent' } }

  local function line(x1, y1, x2, y2)
    operations[#operations + 1] = {
      op = 'line', x1 = x1, y1 = y1, x2 = x2, y2 = y2,
      color = color, thickness = thickness,
    }
  end

  if #samples == 0 then
    line(0, pos * height, width, pos * height)
    return {
      operations = operations,
      meta = {
        samples = 0, segments = 1, baseline = true,
        direct = false, transformation_aware = false, uses_analyser = true,
      },
    }
  end

  local buffer = #samples
  local slice = width / buffer
  local start = M.trigger_index(samples, trigger, align)
  local previous_x = 0
  local previous_y = (pos - scale * samples[start]) * height
  local segments = 0
  for index = start + 1, buffer do
    local x = (index - start) * slice
    local y = (pos - scale * samples[index]) * height
    line(previous_x, previous_y, x, y)
    previous_x, previous_y = x, y
    segments = segments + 1
  end

  return {
    operations = operations,
    meta = {
      samples = buffer, segments = segments, start = start,
      baseline = false, direct = false,
      transformation_aware = false, uses_analyser = true,
    },
  }
end

return M
