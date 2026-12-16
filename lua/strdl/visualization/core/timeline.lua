--- Timeline state for visual draw windows.
--
-- Tracks absolute `time`, `cycle` and `phase` plus the `lookbehind`/`lookahead`
-- window used to select visible events. Defaults mirror upstream Strudel draw
-- options: two cycles behind and two ahead, with phase kept in `[0, 1)`.
---@module 'strdl.visualization.core.timeline'

local M = {}

--- Default number of cycles visible before the current time.
---@private
local DEFAULT_LOOKBEHIND = -2
--- Default number of cycles visible after the current time.
---@private
local DEFAULT_LOOKAHEAD = 2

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

--- Create timeline state at time zero.
--
-- Initial `time`, `cycle` and `phase` are zero; `lookbehind`/`lookahead`
-- default to -2/+2 cycles. Non-finite options fall back to those defaults.
---@param opts table|nil Options: `time`, `cycle`, `phase`, `lookbehind`, `lookahead`.
---@return table Timeline state.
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

--- Advance the timeline from new timing parameters.
--
-- `cycle` defaults to `floor(time)` and `phase` to `time - cycle`; a phase
-- outside `[0, 1)` is recomputed from the fractional part of `time`. Non-finite
-- fields keep their previous values.
---@param state table Timeline state from `new`.
---@param params table|nil Timing parameters: `time`, `cycle`, `phase`.
---@return table The same timeline state.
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

--- Return the visible time range.
---@param state table Timeline state from `new`.
---@return number Window start (`time + lookbehind`).
---@return number Window end (`time + lookahead`).
function M.window(state)
  return state.time + state.lookbehind, state.time + state.lookahead
end

--- Return the total length of the visible window in cycles.
---@param state table Timeline state from `new`.
---@return number `abs(lookbehind) + lookahead`.
function M.cycles(state)
  return math.abs(state.lookbehind) + state.lookahead
end

-- Fraction of the visible window where the playhead sits, matching the
-- upstream getDrawOptions calculation.
--- Return the playhead's fractional position within the visible window.
--
-- Matches the upstream getDrawOptions calculation: the lookbehind portion of
-- the window. Returns 0 for a zero-length window.
---@param state table Timeline state from `new`.
---@return number Playhead fraction in 0-1.
function M.playhead_ratio(state)
  local cycles = M.cycles(state)
  if cycles <= 0 then
    return 0
  end
  return math.abs(state.lookbehind) / cycles
end

--- Return the absolute time at which the playhead sits.
---@param state table Timeline state from `new`.
---@return number Playhead time.
---@see strdl.visualization.core.timeline.window
---@see strdl.visualization.core.timeline.playhead_ratio
function M.playhead_time(state)
  local from = M.window(state)
  return from + M.cycles(state) * M.playhead_ratio(state)
end

--- Report whether an event intersects the visible window.
---@param state table Timeline state from `new`.
---@param event table|nil Normalized event.
---@return boolean True when the event overlaps the window.
function M.within_window(state, event)
  if type(event) ~= 'table' then
    return false
  end
  local from, to = M.window(state)
  return event['end'] >= from and event.begin <= to
end

--- Set the lookbehind/lookahead window.
--
-- Non-finite values keep the previous setting.
---@param state table Timeline state from `new`.
---@param lookbehind number|nil New lookbehind extent.
---@param lookahead number|nil New lookahead extent.
---@return table The same timeline state.
function M.set_window(state, lookbehind, lookahead)
  state.lookbehind = finite(lookbehind, state.lookbehind)
  state.lookahead = finite(lookahead, state.lookahead)
  return state
end

return M
