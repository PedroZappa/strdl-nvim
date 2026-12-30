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

--- Choose every event that is sounding at `time`.
--
-- Only haps whose `[begin, end)` interval contains `time` are kept, so
-- finished haps and historical onsets from the four-cycle query window cannot
-- leave a stale motif or voice extmark lit between notes or after a section
-- ends. All overlapping voices are kept, not only the latest onset: a sustained
-- bass or slow synth keeps its voice binding lit while a faster lead plays.
-- Events carrying only a voice range are kept too.
--
---@param events table[]|nil Normalized pattern events.
---@param time number|nil Absolute cycle time.
---@return table[] Sounding events in deterministic source order.
function M.select_all_at(events, time)
  if type(events) ~= 'table' or type(time) ~= 'number' then
    return {}
  end
  local chosen = {}
  for _, event in ipairs(events) do
    if type(event) == 'table' and type(event.begin) == 'number'
      and type(event['end']) == 'number'
      and event.begin <= time and time < event['end']
      and ((event.source_start and event.source_end)
        or (event.voice_start and event.voice_end)) then
      chosen[#chosen + 1] = event
    end
  end
  table.sort(chosen, (function(a, b)
    if (a.source_start or 0) == (b.source_start or 0) then
      if (a.voice_start or 0) == (b.voice_start or 0) then
        return (a.begin or 0) < (b.begin or 0)
      end
      return (a.voice_start or 0) < (b.voice_start or 0)
    end
    return (a.source_start or 0) < (b.source_start or 0)
  end))
  return chosen
end

return M
