local M = {}

local config = require('strdl.config')
local log = require('strdl.log')

local MAX_SAMPLES = 128

local function now_ms()
  if vim.uv and vim.uv.now then
    return vim.uv.now()
  end
  if vim.loop and vim.loop.now then
    return vim.loop.now()
  end
  return os.clock() * 1000
end

local function new_counter(fields)
  local counter = { count = 0, total_ms = 0, max_ms = 0, budget_exceeded = 0 }
  for _, field in ipairs(fields or {}) do
    counter[field] = 0
  end
  return counter
end

local state = {
  eval = new_counter({ 'triggered', 'completed', 'cancelled', 'superseded' }),
  frame = new_counter({ 'received', 'queued', 'dropped', 'invalid', 'oversize', 'paused', 'decoded' }),
  events = new_counter({ 'received', 'dispatched', 'dropped', 'user_emitted' }),
  controls = new_counter({ 'queued', 'executed' }),
  samples = { eval = {}, frame = {}, events = {} },
}

local function record_duration(counter, samples, duration, budget)
  if type(duration) ~= 'number' or duration ~= duration or duration < 0 then
    return
  end
  counter.count = counter.count + 1
  counter.total_ms = counter.total_ms + duration
  if duration > counter.max_ms then
    counter.max_ms = duration
  end
  if budget and duration > budget then
    counter.budget_exceeded = counter.budget_exceeded + 1
  end
  samples[#samples + 1] = duration
  while #samples > MAX_SAMPLES do
    table.remove(samples, 1)
  end
end

local function budget(name)
  local cfg = config.get() or config.defaults()
  local performance = cfg.runtime and cfg.runtime.performance or {}
  if performance.track_metrics == false then
    return nil
  end
  return performance[name]
end

function M.now()
  return now_ms()
end

function M.record_eval_trigger()
  state.eval.triggered = state.eval.triggered + 1
end

function M.record_eval(duration, outcome)
  state.eval.completed = state.eval.completed + 1
  if outcome == 'superseded' or outcome == 'eval_superseded' then
    state.eval.superseded = state.eval.superseded + 1
  end
  record_duration(state.eval, state.samples.eval, duration, budget('eval_budget_ms'))
end

function M.record_eval_cancel()
  state.eval.cancelled = state.eval.cancelled + 1
end

function M.record_frame(outcome, duration)
  local key = state.frame[outcome] ~= nil and outcome or 'invalid'
  state.frame[key] = state.frame[key] + 1
  if key == 'queued' or key == 'decoded' then
    record_duration(state.frame, state.samples.frame, duration, budget('frame_budget_ms'))
  end
end

function M.record_event(action, duration, event_type)
  if state.events[action] == nil then
    return
  end
  state.events[action] = state.events[action] + 1
  local is_frame = event_type == 'frame' or event_type == 'visual_frame' or event_type == 'pattern_events'
  if action == 'dispatched' and is_frame then
    record_duration(state.events, state.samples.events, duration, budget('frame_budget_ms'))
  end
end

function M.record_control(action)
  if state.controls[action] ~= nil then
    state.controls[action] = state.controls[action] + 1
  end
end

local function copy_counter(counter)
  local out = vim.deepcopy(counter)
  out.avg_ms = counter.count > 0 and (counter.total_ms / counter.count) or 0
  return out
end

function M.snapshot(context)
  context = type(context) == 'table' and context or {}
  local cfg = config.get() or config.defaults()
  local performance = cfg.runtime and cfg.runtime.performance or {}
  local session = context.session
  local session_status = {}
  if session and type(session.status) == 'function' then
    local ok, value = pcall(session.status, session)
    if ok and type(value) == 'table' then
      session_status = value
    end
  end

  return {
    complete = true,
    advisory = true,
    telemetry = false,
    budgets = {
      eval_ms = performance.eval_budget_ms,
      frame_ms = performance.frame_budget_ms,
      track_metrics = performance.track_metrics,
    },
    counters = {
      history = type(context.history) == 'table' and #context.history or 0,
      logs = type(context.logs) == 'table' and #context.logs or 0,
      eval = copy_counter(state.eval),
      frame = copy_counter(state.frame),
      events = copy_counter(state.events),
      controls = copy_counter(state.controls),
      log_events = log.stats(),
    },
    samples = {
      eval = #state.samples.eval,
      frame = #state.samples.frame,
      events = #state.samples.events,
    },
    observed = {
      auto_eval = context.auto_eval == true,
      event_queue_depth = session_status.event_queue_depth or 0,
      control_queue_depth = session_status.control_queue_depth or 0,
    },
  }
end

function M.reset()
  state.eval = new_counter({ 'triggered', 'completed', 'cancelled', 'superseded' })
  state.frame = new_counter({ 'received', 'queued', 'dropped', 'invalid', 'oversize', 'paused', 'decoded' })
  state.events = new_counter({ 'received', 'dispatched', 'dropped', 'user_emitted' })
  state.controls = new_counter({ 'queued', 'executed' })
  state.samples = { eval = {}, frame = {}, events = {} }
end

return M
