local M = {}

local event_core = require('strdl.visualization.core.events')

local CATCHUP = 0.1

local function number(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

local function event_key(event)
  return string.format('%.6f|%.6f|%s|%s|%s',
    event.begin, event.duration,
    tostring(event.value), tostring(event.source_start or ''), tostring(event.color or ''))
end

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

local function rebuild_seen(state)
  state.seen = {}
  for _, event in ipairs(state.events) do
    state.seen[event_key(event)] = true
  end
end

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
  while #state.events > state.max do
    table.remove(state.events, 1)
    state.dropped = state.dropped + 1
  end
  rebuild_seen(state)
  M.prune(state, time, lookbehind, lookahead)
  return normalized
end

function M.visible(state, time, lookbehind, lookahead)
  return event_core.filter(state.events, time + lookbehind, time + lookahead)
end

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

function M.cleanup(state)
  state.events = {}
  state.seen = {}
  state.dropped = 0
  state.invalidated_at = nil
  return state
end

function M.status(state)
  return {
    events = #state.events,
    dropped = state.dropped,
    max = state.max,
    invalidated_at = state.invalidated_at,
  }
end

return M
