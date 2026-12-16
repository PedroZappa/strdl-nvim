--- Stateful collector that turns helper events into per-painter frame outputs.
--
-- Owns the event history, painter registry and timeline for one visual session.
-- Ingest or update marks the collector dirty; `draw` produces one frame per
-- enabled painter from a single shared event view and clears the dirty flag.
-- No renderer, window or image backend is involved: painters receive data and
-- return backend-agnostic results. A failing painter is counted and reported
-- through an optional callback without aborting the frame.
---@module 'strdl.visualization.core.collector'

local M = {}

local history = require('strdl.visualization.core.history')
local painters = require('strdl.visualization.core.painters')
local timeline = require('strdl.visualization.core.timeline')

--- Coerce a finite number or fall back.
--
-- Rejects non-numbers, NaN and infinities so malformed transport values never
-- reach the timeline.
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

--- Create a fresh collector state.
--
-- Initialises empty history, painter registry and outputs with zeroed frame and
-- error counters. `opts.on_error` is retained for painter failure reporting;
-- the remaining options are forwarded to history and timeline construction.
---@param opts table|nil Options forwarded to history/timeline plus `on_error`.
---@return table Collector state with `history`, `painters`, `timeline`,
--   `dirty`, `frames`, `errors`, `outputs` and `on_error`.
---@see strdl.visualization.core.history.new
---@see strdl.visualization.core.painters.new
---@see strdl.visualization.core.timeline.new
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  return {
    history = history.new(opts),
    painters = painters.new(),
    timeline = timeline.new(opts),
    dirty = false,
    frames = 0,
    errors = 0,
    outputs = {},
    on_error = opts.on_error,
  }
end

--- Register a named painter callback on a collector.
--
-- Forwards to the painter registry; painters are invoked by `draw` in priority
-- order. Invalid or duplicate ids are rejected by the registry.
---@param state table Collector state from `new`.
---@param id string Non-empty painter identifier.
---@param callback function Called with the shared frame payload.
---@param opts table|nil Registration options: `priority`, `enabled`.
---@return boolean True when registered, false otherwise.
---@return string|nil Error reason: `invalid_painter` or `duplicate_painter`.
---@see strdl.visualization.core.painters.register
function M.register_painter(state, id, callback, opts)
  return painters.register(state.painters, id, callback, opts)
end

--- Remove a painter from the collector registry.
---@param state table Collector state from `new`.
---@param id string Painter identifier to remove.
---@return boolean True when a painter was removed, false for an unknown id.
---@see strdl.visualization.core.painters.unregister
function M.unregister_painter(state, id)
  return painters.unregister(state.painters, id)
end

--- Ingest a helper event batch and mark the collector dirty.
--
-- Updates the timeline from `batch.time`, `batch.cycle` and `batch.phase`, then
-- adds events to history using the timeline's lookbehind/lookahead window.
-- A non-finite `time` falls back to the current timeline time.
---@param state table Collector state from `new`.
---@param batch table|nil Raw event batch with `time`, `cycle`, `phase` and `events`.
---@return boolean The new `dirty` flag, always true after ingest.
---@see strdl.visualization.core.history.ingest
function M.ingest(state, batch)
  local params = type(batch) == 'table' and batch or {}
  local time = number(params.time, state.timeline.time)
  timeline.update(state.timeline, { time = time, cycle = params.cycle, phase = params.phase })
  history.ingest(state.history, params, time,
    state.timeline.lookbehind, state.timeline.lookahead)
  state.dirty = true
  return state.dirty
end

--- Advance the timeline without ingesting new events.
--
-- Updates time, cycle and phase, prunes history to the visible window and marks
-- the collector dirty so the next `draw` reflects the new position.
---@param state table Collector state from `new`.
---@param params table|nil Timing parameters: `time`, `cycle`, `phase`.
---@return boolean The new `dirty` flag, always true after update.
function M.update(state, params)
  params = type(params) == 'table' and params or {}
  local time = number(params.time, state.timeline.time)
  timeline.update(state.timeline, { time = time, cycle = params.cycle, phase = params.phase })
  history.prune(state.history, time, state.timeline.lookbehind, state.timeline.lookahead)
  state.dirty = true
  return state.dirty
end

--- Drop future events after a pattern change and mark the collector dirty.
--
-- Mirrors upstream Drawer.invalidate: events beginning after `time` are removed
-- so a following ingest can repopulate them deterministically.
---@param state table Collector state from `new`.
---@param time number|nil Cutoff time; non-finite values use the current timeline time.
---@return table The same collector state.
---@see strdl.visualization.core.history.invalidate
function M.invalidate(state, time)
  history.invalidate(state.history, number(time, state.timeline.time))
  state.dirty = true
  return state
end

-- Produces one frame per enabled painter from a single shared event view. No
-- renderer, window, or image backend is involved.
--- Produce one frame per enabled painter from the shared event view.
--
-- Returns cached `outputs` unchanged while clean. Otherwise builds a payload
-- with visible events, timeline position, draw window and history status, then
-- calls each enabled painter under `pcall`. Results are keyed by painter id;
-- failures increment `errors` and are reported to `state.on_error` without
-- aborting the frame. Clears `dirty` and increments the frame count. No
-- renderer, window or image backend is involved.
---@param state table Collector state from `new`.
---@return table<string,any> Map of painter id to painter result.
---@see strdl.visualization.core.painters.collect
function M.draw(state)
  if not state.dirty then
    return state.outputs
  end
  local current = state.timeline
  local events = history.visible(state.history, current.time,
    current.lookbehind, current.lookahead)
  local payload = {
    events = events,
    time = current.time,
    cycle = current.cycle,
    phase = current.phase,
    draw_time = { current.lookbehind, current.lookahead },
    history = history.status(state.history),
  }
  local outputs = {}
  for _, painter in ipairs(painters.collect(state.painters)) do
    local ok, result = pcall(painter.callback, payload)
    if ok then
      outputs[painter.id] = result
    else
      state.errors = state.errors + 1
      if state.on_error then
        pcall(state.on_error, painter.id, result)
      end
    end
  end
  state.outputs = outputs
  state.dirty = false
  state.frames = state.frames + 1
  return outputs
end

--- Clear collector history, painters and cached outputs.
--
-- Resets the dirty flag; frame and error counters are left intact for
-- diagnostics.
---@param state table Collector state from `new`.
---@return table The same collector state.
function M.cleanup(state)
  history.cleanup(state.history)
  painters.clear(state.painters)
  state.outputs = {}
  state.dirty = false
  return state
end

--- Return a read-only diagnostic snapshot of collector state.
---@param state table Collector state from `new`.
---@return table Status with `dirty`, `frames`, `errors`, `timeline` and `history`.
function M.status(state)
  return {
    dirty = state.dirty,
    frames = state.frames,
    errors = state.errors,
    timeline = {
      time = state.timeline.time,
      cycle = state.timeline.cycle,
      phase = state.timeline.phase,
    },
    history = history.status(state.history),
    painters = painters.status(state.painters),
  }
end

return M
