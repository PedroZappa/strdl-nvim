--- Native `_spectrum` visualizer: frequency-domain bars.
--
-- Consumes the hidden engine's `_spectrum` payload as bounded analyser dB
-- samples (one numeric array per graphics-call occurrence) and maps them to
-- Strudel's native frequency-scope steps: normalized bars with `pos`, `scale`
-- and `lean` geometry. Defaults use the plugin/helper `-80..0` dB range and
-- are configurable per call.
---@module 'strdl.visualization.visualizers.spectrum'

local M = {}

-- The plugin's reference and the helper use -80..0 dB; upstream
-- drawFrequencyScope itself defaults to -150..0. Both are configurable.
--- Upstream-aligned defaults for the frequency-scope painter.
--
-- The plugin and helper use -80..0 dB while upstream defaults to -150..0, so
-- `min` and `max` are configurable.
---@class strdl.visualization.spectrum.Defaults
---@field color string Bar color.
---@field scale number Bar height scale.
---@field pos number Baseline position as a fraction of canvas height.
---@field lean number Horizontal lean applied with bar height.
---@field min number Minimum dB value.
---@field max number Maximum dB value.
M.DEFAULTS = {
  color = '#75baff',
  scale = 0.25,
  pos = 0.75,
  lean = 0.5,
  min = -80,
  max = 0,
}

--- Return a finite number or a fallback.
--
-- Rejects non-numbers, NaN and both infinities so malformed helper values
-- never reach bar geometry.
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

--- Normalize a dB sample into 0..1.
--
-- Returns 0 for an inverted or empty range and clamps otherwise so malformed
-- analyser values never produce negative or oversized bars.
---@param sample number Analyser dB value.
---@param min number Range floor.
---@param max number Range ceiling.
---@return number Normalized value in 0..1.
function M.normalized(sample, min, max)
  if max <= min then
    return 0
  end
  return clamp((sample - min) / (max - min), 0, 1)
end

-- Frequency-domain bar geometry from real analyser samples, matching upstream
-- drawFrequencyScope: dB normalization, y scale/lean and per-bin bar width.
--- Build a frequency-domain bar frame from analyser samples.
--
-- Normalizes each dB sample against `min`/`max`, then emits one `rect` with
-- `pos`, `scale` and `lean` geometry and the raw `db`/normalized metadata.
-- Honours `width`, `height`, `color` and `background` from `opts` and returns
-- backend-independent operations; no canvas is touched here.
---@param samples table|nil Bounded analyser dB samples for one `_spectrum` call.
---@param opts table|nil Frame options: `width`, `height`, `pos`, `scale`,
--   `lean`, `min`, `max`, `color`, `background`.
---@return table Frame with `operations` and a `meta` summary.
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
