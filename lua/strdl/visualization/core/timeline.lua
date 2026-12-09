local M = {}

local DEFAULT_LOOKBEHIND = -2
local DEFAULT_LOOKAHEAD = 2

local function finite(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  return {
    time = finite(opts.time, 0),
    cycle = finite(opts.cycle, 0),
    phase = finite(opts.phase, 0),
    lookbehind = finite(opts.lookbehind, DEFAULT_LOOKBEHIND),
    lookahead = finite(opts.lookahead, DEFAULT_LOOKAHEAD),
  }
end

function M.update(state, params)
  params = type(params) == 'table' and params or {}
  local time = finite(params.time, state.time)
  state.time = time
  state.cycle = finite(params.cycle, math.floor(time))
  state.phase = finite(params.phase, time - state.cycle)
  if state.phase < 0 or state.phase >= 1 then
    state.phase = time - math.floor(time)
  end
  return state
end

function M.window(state)
  return state.time + state.lookbehind, state.time + state.lookahead
end

function M.cycles(state)
  return math.abs(state.lookbehind) + state.lookahead
end

-- Fraction of the visible window where the playhead sits, matching the
-- upstream getDrawOptions calculation.
function M.playhead_ratio(state)
  local cycles = M.cycles(state)
  if cycles <= 0 then
    return 0
  end
  return math.abs(state.lookbehind) / cycles
end

function M.playhead_time(state)
  local from = M.window(state)
  return from + M.cycles(state) * M.playhead_ratio(state)
end

function M.within_window(state, event)
  if type(event) ~= 'table' then
    return false
  end
  local from, to = M.window(state)
  return event['end'] >= from and event.begin <= to
end

function M.set_window(state, lookbehind, lookahead)
  state.lookbehind = finite(lookbehind, state.lookbehind)
  state.lookahead = finite(lookahead, state.lookahead)
  return state
end

return M
