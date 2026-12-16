--- Select the one source token that is sounding at a cycle phase.
--
-- A `pattern_events` batch carries every onset in its four-cycle window, so the
-- current token can be derived from the batch phase without waiting for a poll
-- to land inside a note's short duration. Ties (chords) choose the earliest
-- source range so the result is deterministic. Pure: no buffer, timer, runtime
-- or window access.
---@module 'strdl.visual.current_token'

local M = {}

--- Choose the event whose onset is the latest one at or before `phase`.
--
-- Events without a usable onset or source range are ignored. `phase` is
-- relative to the batch cycle; onsets from earlier cycles are negative and
-- still valid. Returns nil when no event has started yet.
--
---@param events table[]|nil Normalized pattern events.
---@param phase number|nil Cycle phase to resolve.
---@return table|nil The chosen event, or nil when none is current.
function M.select(events, phase)
  if type(events) ~= 'table' or type(phase) ~= 'number' then
    return nil
  end
  local best = nil
  for _, event in ipairs(events) do
    if type(event) == 'table' and type(event.onset) == 'number'
      and event.onset <= phase and event.source_start and event.source_end then
      if not best or event.onset > best.onset
        or (event.onset == best.onset and event.source_start < best.source_start) then
        best = event
      end
    end
  end
  return best
end

--- Choose the event whose absolute onset is the latest at or before `time`.
--
-- Uses the helper's absolute `begin` values, so a playhead can advance across
-- cycle boundaries without rebasing to each batch's relative phase.
--
---@param events table[]|nil Normalized pattern events.
---@param time number|nil Absolute cycle time.
---@return table|nil The chosen event, or nil when none has started.
function M.select_at(events, time)
  if type(events) ~= 'table' or type(time) ~= 'number' then
    return nil
  end
  local best = nil
  for _, event in ipairs(events) do
    if type(event) == 'table' and type(event.begin) == 'number'
      and event.begin <= time and event.source_start and event.source_end then
      if not best or event.begin > best.begin
        or (event.begin == best.begin and event.source_start < best.source_start) then
        best = event
      end
    end
  end
  return best
end

--- Choose every event that starts together at the latest onset at or before time.
--
-- Sequential notes yield one event, so a fast single line still advances one
-- token at a time. Simultaneous haps from chords or stacked source lines all
-- light their own token; the earlier single-winner tie-break always favoured
-- the first line and left later lines unmarked.
--
---@param events table[]|nil Normalized pattern events.
---@param time number|nil Absolute cycle time.
---@return table[] Events sharing the latest onset, in source order.
function M.select_all_at(events, time)
  local best = M.select_at(events, time)
  if not best then return {} end
  local chosen = {}
  for _, event in ipairs(events or {}) do
    if type(event) == 'table' and type(event.begin) == 'number'
      and math.abs(event.begin - best.begin) < 1e-9
      and event.source_start and event.source_end then
      chosen[#chosen + 1] = event
    end
  end
  table.sort(chosen, (function(a, b)
    if a.source_start == b.source_start then
      return (a.begin or 0) < (b.begin or 0)
    end
    return a.source_start < b.source_start
  end))
  return chosen
end

return M
