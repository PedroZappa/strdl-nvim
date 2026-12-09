local M = {}

-- The plugin's reference and the helper use -80..0 dB; upstream
-- drawFrequencyScope itself defaults to -150..0. Both are configurable.
M.DEFAULTS = {
  color = '#75baff',
  scale = 0.25,
  pos = 0.75,
  lean = 0.5,
  min = -80,
  max = 0,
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

function M.normalized(sample, min, max)
  if max <= min then
    return 0
  end
  return clamp((sample - min) / (max - min), 0, 1)
end

-- Frequency-domain bar geometry from real analyser samples, matching upstream
-- drawFrequencyScope: dB normalization, y scale/lean and per-bin bar width.
function M.frame(samples, opts)
  opts = type(opts) == 'table' and opts or {}
  samples = type(samples) == 'table' and samples or {}
  local width = math.max(1, number(opts.width, 200))
  local height = math.max(1, number(opts.height, 200))
  local pos = clamp(number(opts.pos, M.DEFAULTS.pos), 0, 1)
  local scale = math.max(0, number(opts.scale, M.DEFAULTS.scale))
  local lean = clamp(number(opts.lean, M.DEFAULTS.lean), 0, 1)
  local min = number(opts.min, M.DEFAULTS.min)
  local max = number(opts.max, M.DEFAULTS.max)
  local color = type(opts.color) == 'string' and opts.color or M.DEFAULTS.color
  local operations = { { op = 'clear', color = opts.background or 'transparent' } }
  local buffer = #samples
  local slice = buffer > 0 and width / buffer or 0
  local bar_width = math.max(slice, 1)

  for index = 1, buffer do
    local value = M.normalized(samples[index], min, max)
    local scaled = value * scale
    local bar_height = scaled * height
    local y = (pos - scaled * lean) * height
    operations[#operations + 1] = {
      op = 'rect', x = (index - 1) * slice, y = y,
      w = bar_width, h = bar_height,
      color = color, alpha = 1, db = samples[index], normalized = value,
    }
  end

  return {
    operations = operations,
    meta = {
      samples = buffer, bars = buffer, min = min, max = max,
      direct = false, transformation_aware = false, uses_analyser = true,
    },
  }
end

return M
