--- Local advisory performance counters and latency samples for strdl.nvim.
--
-- Tracks evaluation, visual frame, event and control activity in process-local
-- counters with bounded sample lists. The snapshot is read-only and advisory:
-- `telemetry` is always false and no measurement is transmitted.
---@module 'strdl.perf'

local M = {}

local config = require('strdl.config')
local log = require('strdl.log')

local MAX_SAMPLES = 128

--- Return a monotonic millisecond timestamp.
--
-- Prefers `vim.uv.now`, falls back to `vim.loop.now` and finally `os.clock`.
---@return number Current time in milliseconds.
---@private
local function now_ms()
  if vim.uv and vim.uv.now then
    return vim.uv.now()
  end
  if vim.loop and vim.loop.now then
    return vim.loop.now()
  end
  return os.clock() * 1000
end

--- Create a zeroed performance counter.
---@param fields string[]|nil Extra named fields to initialise at zero.
---@return table A counter with `count`, `total_ms`, `max_ms`, `budget_exceeded` and the extra fields.
---@private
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

--- Record one duration sample on a counter.
--
-- Ignores non-numeric, NaN and negative durations. Appends the sample to a
-- list bounded at `MAX_SAMPLES` and increments `budget_exceeded` when a budget
-- is configured and the duration exceeds it.
---@param counter table Counter to update in place.
---@param samples table Bounded sample list for this counter.
---@param duration number Elapsed milliseconds.
---@param budget number|nil Budget in milliseconds; nil disables comparison.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Resolve a configured performance budget.
--
-- Returns nil when `runtime.performance.track_metrics` is false so no budget
-- comparisons are recorded.
---@param name string Budget key, e.g. `eval_budget_ms`.
---@return number|nil The configured budget, or nil when tracking is disabled.
---@private
local function budget(name)
  local cfg = config.get() or config.defaults()
  local performance = cfg.runtime and cfg.runtime.performance or {}
  if performance.track_metrics == false then
    return nil
  end
  return performance[name]
end

--- Expose the monotonic millisecond clock.
---@return number Current time in milliseconds.
---@see strdl.perf.record_eval
function M.now()
  return now_ms()
end

--- Count one evaluation trigger.
---@see strdl.perf.record_eval
---@return nil Nothing; the function acts through side effects.
function M.record_eval_trigger()
  state.eval.triggered = state.eval.triggered + 1
end

--- Record a completed evaluation.
--
-- Increments the completion count, marks `superseded` / `eval_superseded`
-- outcomes, and records the duration against the configured eval budget.
---@param duration number Elapsed milliseconds; invalid values are ignored by the sampler.
---@param outcome string|nil Outcome; superseded values are counted separately.
---@see strdl.perf.record_duration
---@return nil Nothing; the function acts through side effects.
function M.record_eval(duration, outcome)
  state.eval.completed = state.eval.completed + 1
  if outcome == 'superseded' or outcome == 'eval_superseded' then
    state.eval.superseded = state.eval.superseded + 1
  end
  record_duration(state.eval, state.samples.eval, duration, budget('eval_budget_ms'))
end

--- Count one cancelled evaluation.
---@see strdl.perf.record_eval_trigger
---@return nil Nothing; the function acts through side effects.
function M.record_eval_cancel()
  state.eval.cancelled = state.eval.cancelled + 1
end

--- Record one visual frame outcome.
--
-- Unknown outcomes are folded into `invalid`. Durations are sampled only for
-- `queued` and `decoded` frames against the frame budget.
---@param outcome string Frame outcome key from the frame counter.
---@param duration number Elapsed milliseconds for queued or decoded frames.
---@see strdl.perf.record_duration
---@return nil Nothing; the function acts through side effects.
function M.record_frame(outcome, duration)
  local key = state.frame[outcome] ~= nil and outcome or 'invalid'
  state.frame[key] = state.frame[key] + 1
  if key == 'queued' or key == 'decoded' then
    record_duration(state.frame, state.samples.frame, duration, budget('frame_budget_ms'))
  end
end

--- Record one received or dispatched event.
--
-- Unknown actions are ignored. Dispatched frame-like events
-- (`frame`, `visual_frame`, `pattern_events`) are sampled against the frame
-- budget.
---@param action string Event action key, e.g. `received` or `dispatched`.
---@param duration number|nil Elapsed milliseconds for dispatched frame events.
---@param event_type string|nil Event type used to identify frame traffic.
---@see strdl.perf.record_duration
---@return nil Nothing; the function acts through side effects.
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

--- Count one control-queue action.
--
-- Unknown actions are ignored.
---@param action string Control action key: `queued` or `executed`.
---@return nil Nothing; the function acts through side effects.
function M.record_control(action)
  if state.controls[action] ~= nil then
    state.controls[action] = state.controls[action] + 1
  end
end

--- Copy a counter and add its mean duration.
---@param counter table Counter with `count` and `total_ms` fields.
---@return table A copy with an added `avg_ms` field (0 when count is zero).
---@private
local function copy_counter(counter)
  local out = vim.deepcopy(counter)
  out.avg_ms = counter.count > 0 and (counter.total_ms / counter.count) or 0
  return out
end

--- Build a local, advisory performance snapshot.
--
-- Copies the eval, frame, event and control counters, attaches bounded sample
-- counts, log statistics, configured budgets and observed session queue depths,
-- and includes caller-supplied history/log counts. Read-only: `telemetry` is
-- always false and nothing is transmitted.
---@param context table|nil Optional `session`, `history`, `logs` and `auto_eval` inputs.
---@return table A snapshot with `budgets`, `counters`, `samples` and `observed`.
---@see strdl.perf.reset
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

--- Reset all counters and bounded sample lists.
---@see strdl.perf.snapshot
---@return nil Nothing; the function acts through side effects.
function M.reset()
  state.eval = new_counter({ 'triggered', 'completed', 'cancelled', 'superseded' })
  state.frame = new_counter({ 'received', 'queued', 'dropped', 'invalid', 'oversize', 'paused', 'decoded' })
  state.events = new_counter({ 'received', 'dispatched', 'dropped', 'user_emitted' })
  state.controls = new_counter({ 'queued', 'executed' })
  state.samples = { eval = {}, frame = {}, events = {} }
end

return M
