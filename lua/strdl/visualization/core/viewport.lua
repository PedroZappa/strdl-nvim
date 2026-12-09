local M = {}

local function finite(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

-- Equivalent of upstream getDrawOptions: a [lookbehind, lookahead] window
-- becomes a cycle count and a playhead fraction.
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
function M.time_window(vp, time)
  time = finite(time, 0)
  local from = -vp.cycles * vp.playhead
  local to = vp.cycles * (1 - vp.playhead)
  return time + from, time + to
end

function M.resize(vp, width, height)
  vp.width = math.max(1, math.floor(finite(width, vp.width)))
  vp.height = math.max(1, math.floor(finite(height, vp.height)))
  return vp
end

-- Computes the value axis from observed event values when autorange is set.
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

function M.axes(vp)
  if vp.vertical then
    return { width = vp.height, height = vp.width }
  end
  return { width = vp.width, height = vp.height }
end

return M
