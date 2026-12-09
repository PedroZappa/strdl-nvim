local M = {}

local history = require('strdl.visualization.core.history')
local painters = require('strdl.visualization.core.painters')
local timeline = require('strdl.visualization.core.timeline')

local function number(value, fallback)
  if type(value) ~= 'number' or value ~= value
    or value == math.huge or value == -math.huge then
    return fallback
  end
  return value
end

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

function M.register_painter(state, id, callback, opts)
  return painters.register(state.painters, id, callback, opts)
end

function M.unregister_painter(state, id)
  return painters.unregister(state.painters, id)
end

function M.ingest(state, batch)
  local params = type(batch) == 'table' and batch or {}
  local time = number(params.time, state.timeline.time)
  timeline.update(state.timeline, { time = time, cycle = params.cycle, phase = params.phase })
  history.ingest(state.history, params, time,
    state.timeline.lookbehind, state.timeline.lookahead)
  state.dirty = true
  return state.dirty
end

function M.update(state, params)
  params = type(params) == 'table' and params or {}
  local time = number(params.time, state.timeline.time)
  timeline.update(state.timeline, { time = time, cycle = params.cycle, phase = params.phase })
  history.prune(state.history, time, state.timeline.lookbehind, state.timeline.lookahead)
  state.dirty = true
  return state.dirty
end

function M.invalidate(state, time)
  history.invalidate(state.history, number(time, state.timeline.time))
  state.dirty = true
  return state
end

-- Produces one frame per enabled painter from a single shared event view. No
-- renderer, window, or image backend is involved.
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

function M.cleanup(state)
  history.cleanup(state.history)
  painters.clear(state.painters)
  state.outputs = {}
  state.dirty = false
  return state
end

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
