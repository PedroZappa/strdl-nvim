--- Native `_scope` visualizer: time-domain waveform.
--
-- Consumes the hidden engine's `_scope` payload as bounded analyser samples
-- (one numeric array per graphics-call occurrence) and maps them to Strudel's
-- native time-scope steps: joined line segments from real samples, or a
-- styled baseline when none are available. Alignment follows upstream's first
-- falling crossing of `-trigger`.
---@module 'strdl.visualization.visualizers.scope'

local M = {}

--- Upstream-aligned defaults for the time-scope painter.
---@class strdl.visualization.scope.Defaults
---@field align boolean Align the waveform to the first falling trigger.
---@field color string Stroke color.
---@field thickness number Stroke width in pixels.
---@field scale number Vertical amplitude scale.
---@field pos number Vertical center as a fraction of canvas height.
---@field trigger number Falling-crossing threshold.
M.DEFAULTS = {
  align = true,
  color = '#75baff',
  thickness = 3,
  scale = 0.25,
  pos = 0.75,
  trigger = 0,
}

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach waveform geometry.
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

-- Upstream aligns to the first falling crossing of -trigger, falling back to
-- the first sample. Lua arrays are 1-based, so index 1 is the upstream index 0.
--- Find the sample index at which the waveform triggers.
--
-- With `align` enabled, returns the first index where a value falls from
-- above `-trigger` to at or below it; otherwise falls back to index 1. Lua's
-- 1-based arrays make index 1 the upstream index 0.
---@param samples table|nil Analyser sample values.
---@param trigger number|nil Falling-crossing threshold.
---@param align boolean|nil Whether to align to the crossing.
---@return number 1-based sample index.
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
--- Build a time-domain waveform frame from analyser samples.
--
-- Maps real samples to joined line segments across `width`, using `pos`,
-- `scale`, `thickness`, `color`, `align` and `trigger` from `opts` with
-- `DEFAULTS` fallbacks. With no samples it draws a single baseline instead of
-- inventing data. Returns backend-independent operations and metadata; no
-- canvas is touched here.
---@param samples table|nil Bounded analyser samples for one `_scope` call.
---@param opts table|nil Frame options: `width`, `height`, `pos`, `scale`,
--   `thickness`, `color`, `align`, `trigger`, `background`.
---@return table Frame with `operations` and a `meta` summary.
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

  --- Append one stroke operation to the frame's operation list.
  --
  -- Closes over `operations` and the resolved color and thickness; no drawing
  -- happens until a backend applies the operations.
  ---@param x1 number Start x coordinate.
  ---@param y1 number Start y coordinate.
  ---@param x2 number End x coordinate.
  ---@param y2 number End y coordinate.
  ---@note Mutates the enclosing `operations` list.
  ---@private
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
