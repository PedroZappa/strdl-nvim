--- Bounded event history for visual frames.
--
-- Stores normalized pattern events, deduplicates them by a stable key and
-- prunes to the timeline's visible window. `invalidate` mirrors upstream
-- Drawer.invalidate by dropping future events after a pattern change so a
-- following ingest repopulates them deterministically. This is pure data state:
-- no rendering, windows or backend calls.
---@module 'strdl.visualization.core.history'

local M = {}

local event_core = require('strdl.visualization.core.events')

--- Extra time margin on the visible window so near-edge events survive pruning.
---@private
local CATCHUP = 0.1

--- Coerce a finite number or fall back.
---@param value any Candidate numeric value.
---@param fallback any Value returned when `value` is not finite.
---@return any `value` when finite, otherwise `fallback`.
---@private
local function number(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

--- Build a deduplication key for a normalized event.
--
-- Combines begin, duration, value, source start and colour so repeated
-- deliveries of the same event are ignored.
---@param event table Normalized event.
---@return string Stable event key.
---@private
local function event_key(event)
  return string.format('%.6f|%.6f|%s|%s|%s',
    event.begin, event.duration,
    tostring(event.value), tostring(event.source_start or ''), tostring(event.color or ''))
end

--- Create an empty bounded event history.
--
-- `opts.max` caps retained events and defaults to `events.MAX_EVENTS`;
-- duplicate deliveries are tracked in `seen`.
---@param opts table|nil Options: `max` maximum retained events.
---@return table History state with `max`, `events`, `seen`, `dropped` and
--   `invalidated_at`.
---@see strdl.visualization.core.events.MAX_EVENTS
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  return {
    max = math.max(1, math.floor(number(opts.max, event_core.MAX_EVENTS))),
    events = {},
    seen = {},
    dropped = 0,
    invalidated_at = nil,
  }
end

--- Rebuild the duplicate-detection index from retained events.
---@param state table History state from `new`.
---@note Mutates `state.seen` in place; called after any change to `state.events`.
---@private
---@return nil Nothing; the function acts through side effects.
local function rebuild_seen(state)
  state.seen = {}
  for _, event in ipairs(state.events) do
    state.seen[event_key(event)] = true
  end
end

--- Drop events outside the visible window and rebuild the duplicate index.
--
-- Retains events whose interval overlaps `[time + lookbehind, time + lookahead]`
-- with a small catch-up margin; dropped events increment `state.dropped`.
---@param state table History state from `new`.
---@param time number|nil Current timeline time.
---@param lookbehind number Window extent before `time`.
---@param lookahead number Window extent after `time`.
---@return table The same history state.
function M.prune(state, time, lookbehind, lookahead)
  time = number(time, 0)
  local from = time + lookbehind - CATCHUP
  local to = time + lookahead + CATCHUP
  local kept = {}
  for _, event in ipairs(state.events) do
    if event['end'] >= from and event.begin <= to then
      kept[#kept + 1] = event
    else
      state.dropped = state.dropped + 1
    end
  end
  state.events = kept
  rebuild_seen(state)
  return state
end

--- Add events from a batch, deduplicate, cap and prune.
--
-- Normalizes through `events.normalize_batch`, skips events already in `seen`,
-- evicts oldest events past `max` and prunes to the visible window. Pruning
-- rebuilds the duplicate index, so no separate rebuild is needed here. The
-- normalization result is returned so drops from both layers remain visible.
---@param state table History state from `new`.
---@param batch table|nil Raw event batch.
---@param time number|nil Current timeline time.
---@param lookbehind number Window extent before `time`.
---@param lookahead number Window extent after `time`.
---@return table Normalization result with `events`, `dropped` and timing fields.
---@see strdl.visualization.core.events.normalize_batch
function M.ingest(state, batch, time, lookbehind, lookahead)
  local normalized = event_core.normalize_batch(batch)
  for _, event in ipairs(normalized.events) do
    local key = event_key(event)
    if state.seen[key] then
      normalized.dropped = normalized.dropped + 1
    else
      state.seen[key] = true
      state.events[#state.events + 1] = event
    end
  end
  local count = #state.events
  local excess = count - state.max
  if excess > 0 then
    table.move(state.events, excess + 1, count, 1, state.events)
    for index = state.max + 1, count do
      state.events[index] = nil
    end
    state.dropped = state.dropped + excess
  end
  M.prune(state, time, lookbehind, lookahead)
  return normalized
end

--- Return events intersecting the visible time window.
---@param state table History state from `new`.
---@param time number|nil Current timeline time.
---@param lookbehind number Window extent before `time`.
---@param lookahead number Window extent after `time`.
---@return table[] Events within the window.
---@see strdl.visualization.core.events.filter
function M.visible(state, time, lookbehind, lookahead)
  return event_core.filter(state.events, time + lookbehind, time + lookahead)
end

--- Return events that begin after a given time.
---@param state table History state from `new`.
---@param time number Cutoff time.
---@return table[] Events with `begin > time`, in insertion order.
function M.future(state, time)
  local out = {}
  for _, event in ipairs(state.events) do
    if event.begin > time then
      out[#out + 1] = event
    end
  end
  return out
end

-- Mirrors Drawer.invalidate: future haps are dropped so a following ingest can
-- repopulate them deterministically after a pattern change.
--- Drop future events after a pattern change.
--
-- Mirrors upstream Drawer.invalidate: only events beginning at or before
-- `time` are retained, and `invalidated_at` records the cutoff. A following
-- ingest can repopulate future events deterministically.
---@param state table History state from `new`.
---@param time number|nil Invalidation cutoff; non-finite values keep the
--   previous `invalidated_at`.
---@return table The same history state.
function M.invalidate(state, time)
  local kept = {}
  for _, event in ipairs(state.events) do
    if event.begin <= time then
      kept[#kept + 1] = event
    else
      state.dropped = state.dropped + 1
    end
  end
  state.events = kept
  rebuild_seen(state)
  state.invalidated_at = number(time, state.invalidated_at)
  return state
end

--- Clear all history state.
---@param state table History state from `new`.
---@return table The same history state with empty events and reset counters.
function M.cleanup(state)
  state.events = {}
  state.seen = {}
  state.dropped = 0
  state.invalidated_at = nil
  return state
end

--- Return a read-only diagnostic snapshot of history state.
---@param state table History state from `new`.
---@return table Status with `events`, `dropped`, `max` and `invalidated_at`.
function M.status(state)
  return {
    events = #state.events,
    dropped = state.dropped,
    max = state.max,
    invalidated_at = state.invalidated_at,
  }
end

return M
