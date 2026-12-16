--- Viewport geometry for visual frames.
--
-- A viewport holds cycle count, playhead fraction, pixel dimensions and value
-- axis bounds. `from_draw_time` converts an upstream `[lookbehind, lookahead]`
-- draw-time window into cycles and playhead; `time_window` and `value_window`
-- resolve the visible ranges. `axes` swaps width and height for vertical
-- layouts. Pure geometry: no rendering or Neovim state.
---@module 'strdl.visualization.core.viewport'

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

-- Equivalent of upstream getDrawOptions: a [lookbehind, lookahead] window
-- becomes a cycle count and a playhead fraction.
--- Derive a viewport from an upstream `[lookbehind, lookahead]` draw window.
--
-- Equivalent to upstream getDrawOptions: the absolute lookbehind becomes the
-- playhead fraction of the total cycle count. Extra `options` fields are
-- copied over the generated defaults.
---@param draw_time table|nil Two-element `lookbehind`/`lookahead` array.
---@param options table|nil Additional viewport fields to overlay.
---@return table Fields `fold`, `cycles` and `playhead` plus any options.
---@see strdl.visualization.core.timeline.playhead_ratio
function M.from_draw_time(draw_time, options)
  options = type(options) == 'table' and options or {}
  local behind = type(draw_time) == 'table' and finite(draw_time[1], -2) or -2
  local ahead = type(draw_time) == 'table' and finite(draw_time[2], 2) or 2
  behind = math.abs(behind)
  local cycles = behind + ahead
  local out = { fold = 1, cycles = cycles, playhead = cycles > 0 and behind / cycles or 0 }
  for key, value in pairs(options) do
    out[key] = value
  end
  return out
end

--- Create a viewport with bounded defaults.
--
-- Cycles are at least 1, playhead is clamped to 0-1 and pixel dimensions are
-- at least 1x1. `vertical`, `fold` and `autorange` are opt-in booleans.
---@param opts table|nil Options: `cycles`, `playhead`, `width`, `height`,
--   `min_value`, `max_value`, `vertical`, `fold`, `autorange`.
---@return table Viewport state.
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  local cycles = math.max(1, finite(opts.cycles, 4))
  local playhead = math.min(1, math.max(0, finite(opts.playhead, 0.5)))
  return {
    cycles = cycles,
    playhead = playhead,
    width = math.max(1, math.floor(finite(opts.width, 64))),
    height = math.max(1, math.floor(finite(opts.height, 16))),
    min_value = finite(opts.min_value, 0),
    max_value = finite(opts.max_value, 0),
    vertical = opts.vertical == true,
    fold = opts.fold == true or opts.fold == 1,
    autorange = opts.autorange == true,
  }
end

-- Visible time range for a current time; playhead 0.5 gives [-cycles/2, cycles/2].
--- Return the visible absolute time range around a current time.
--
-- With a playhead of 0.5 the range is `[time - cycles/2, time + cycles/2]`.
---@param vp table Viewport state from `new`.
---@param time number|nil Current time.
---@return number Window start time.
---@return number Window end time.
function M.time_window(vp, time)
  time = finite(time, 0)
  local from = -vp.cycles * vp.playhead
  local to = vp.cycles * (1 - vp.playhead)
  return time + from, time + to
end

--- Update pixel dimensions, clamping each to at least one.
---@param vp table Viewport state from `new`.
---@param width number|nil New width; non-finite values keep the current width.
---@param height number|nil New height; non-finite values keep the current height.
---@return table The same viewport.
function M.resize(vp, width, height)
  vp.width = math.max(1, math.floor(finite(width, vp.width)))
  vp.height = math.max(1, math.floor(finite(height, vp.height)))
  return vp
end

-- Computes the value axis from observed event values when autorange is set.
--- Resolve the visible value axis.
--
-- When `autorange` is set and a non-empty numeric `values` list is supplied,
-- returns the observed min/max; otherwise returns the configured bounds.
---@param vp table Viewport state from `new`.
---@param values number[]|nil Observed event values.
---@return number Value axis lower bound.
---@return number Value axis upper bound.
function M.value_window(vp, values)
  if not vp.autorange or type(values) ~= 'table' or #values == 0 then
    return vp.min_value, vp.max_value
  end
  local min = math.huge
  local max = -math.huge
  for _, value in ipairs(values) do
    if type(value) == 'number' then
      min = math.min(min, value)
      max = math.max(max, value)
    end
  end
  if min == math.huge then
    return vp.min_value, vp.max_value
  end
  return min, max
end

--- Return drawable pixel dimensions, swapped for vertical layouts.
---@param vp table Viewport state from `new`.
---@return table `{ width, height }` in drawing orientation.
function M.axes(vp)
  if vp.vertical then
    return { width = vp.height, height = vp.width }
  end
  return { width = vp.width, height = vp.height }
end

return M
