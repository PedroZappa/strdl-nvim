--- Runtime session manager and lifecycle for strdl.nvim.
--
-- Owns named `Session` objects, each wrapping a runtime provider (headless,
-- custom or noop) and serialising control calls through a priority queue. A
-- session starts with a `hello` handshake and an optional `connect`, quits with
-- a full teardown, and disconnects by detaching the transport without killing
-- the helper. Evaluation is latest-wins with at most one in-flight request and
-- one pending request. Audio requires explicit per-session consent, and
-- `VimLeavePre` quits every registered session.
---@module 'strdl.runtime'

local M = {}

local config = require('strdl.config')
local protocol = require('strdl.runtime.protocol')
local headless = require('strdl.runtime.headless')
local custom = require('strdl.runtime.custom')
local noop = require('strdl.runtime.noop')
local events = require('strdl.events')
local log = require('strdl.log')
local perf = require('strdl.perf')
local notify = require('strdl.notify')

--- Re-exported runtime subsystems so one `require` reaches every backend.
M.protocol = protocol
M.headless = headless
M.custom = custom
M.noop = noop

--- Compatibility shim for table unpack across Lua versions.
local unpack_fn = table.unpack or unpack

--- The current default session, or nil before `setup` or `ensure_session`.
local current = nil

--- Registry of named sessions, including the current session.
local sessions = {}

--- Maximum reconnect attempts before a session enters `error`.
local RECONNECT_MAX_ATTEMPTS = 3

--- Base delay and cap, in milliseconds, for exponential reconnect backoff.
local RECONNECT_BASE_DELAY_MS = 50
local RECONNECT_MAX_DELAY_MS = 1000

--- Maximum number of buffered provider events before the oldest is dropped.
local EVENT_QUEUE_MAX = 64

--- Control priority order; lower values run first and act as evaluation barriers.
local CONTROL_PRIORITY = { panic = 0, stop = 1, hush = 2, pause = 3 }

--- Build the standard runtime error table.
---@param code string Machine-readable error code.
---@param message string Human-readable description.
---@param retryable boolean|nil Defaults to false.
---@return table Error with `code`, `message` and `retryable` fields.
---@private
local function runtime_error(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

--- Compute exponential reconnect backoff capped at one second.
---@param attempt number One-based attempt number.
---@return number Delay in milliseconds.
---@private
local function default_reconnect_delay(attempt)
  return math.min(RECONNECT_BASE_DELAY_MS * 2 ^ (attempt - 1), RECONNECT_MAX_DELAY_MS)
end

--- Run work immediately when there is no delay, otherwise defer it.
---@param fn callback Work to schedule.
---@param delay number Delay in milliseconds; zero or less runs immediately.
---@return any Timer handle from `vim.defer_fn`, or nil when `fn` ran immediately.
---@private
local function default_scheduler(fn, delay)
  if delay <= 0 then
    fn()
    return nil
  end
  return vim.defer_fn(fn, delay)
end

--- Userdata timer handle with optional cleanup methods.
---@class strdl.TimerHandle
---@field stop? fun(handle: strdl.TimerHandle)
---@field close? fun(handle: strdl.TimerHandle)

--- Stop and optionally close a timer without raising on stale handles.
-- Accepts numeric `vim.fn.timer_*` ids and userdata timers with `stop`/`close`.
---@param timer number|userdata|nil Timer handle, or nil for a no-op.
---@return nil Nothing.
---@private
local function stop_timer(timer)
  if timer == nil then
    return
  end
  if type(timer) == 'number' then
    pcall(vim.fn.timer_stop, timer)
    return
  end
  if type(timer) == 'userdata' then
    local handle = timer ---@type strdl.TimerHandle
    if type(handle.stop) == 'function' then
      pcall(handle.stop, handle)
    end
    if type(handle.close) == 'function' then
      pcall(handle.close, handle)
    end
  end
end

--- Ask the user for per-session audio consent through `vim.ui.select`.
-- Grants only when the first choice is selected. When no UI is available the
-- callback receives `false` so audio never starts implicitly.
---@param callback callback Called as `(granted)` with a boolean.
---@return nil Nothing; the answer is delivered through `callback`.
---@private
local function default_autoplay_prompt(callback)
  if type(vim.ui) ~= 'table' or type(vim.ui.select) ~= 'function' then
    callback(false)
    return
  end

  local choices = { 'Grant audio for this session', 'Cancel' }
  vim.ui.select(choices, {
    prompt = 'strdl.nvim: allow audio for this session?',
  }, function(choice)
    callback(choice == choices[1])
  end)
end

--- Emit a `User` event through `strdl.events` and record the emission.
---@param name string Event name such as `StrdlStatusChanged`.
---@param payload table Event payload normalised by `strdl.events`.
---@return table The normalised event data produced by `events.emit`.
---@private
local function emit_user(name, payload)
  local data = events.emit(name, payload)
  perf.record_event('user_emitted')
  return data
end

--- Session metatable; instances are created by `M.new`.
local Session = {}
Session.__index = Session

--- Create a session object wrapping a runtime provider.
--
-- Registers the provider's event stream, seeds the state machine at `absent`
-- with no consent, and stores the session under its name in the module registry.
-- The session is not started automatically.
---@param options table|nil Creation options: `name`, `provider`, `config`,
--   `autoplay_prompt`, `reconnect_delays` and `reconnect_scheduler`.
---@return table A new `Session` registered under `session.name`.
---@see strdl.runtime.ensure_session
function M.new(options)
  options = options or {}
  local provider = options.provider or noop.new()
  local cfg = options.config or config.get() or config.defaults()

  local session = setmetatable({
    name = options.name or cfg.runtime.default_session,
    provider = provider,
    config = cfg,
    state = 'absent',
    consent = 'not granted',
    handshake = nil,
    attached = false,
    eval_in_flight = false,
    eval_current = nil,
    pending_eval = nil,
    control_queue = {},
    control_busy = false,
    control_barrier = 0,
    logs = {},
    recent_events = {},
    event_queue = {},
    event_dispatching = false,
    control_sequence = 0,
    last_error = nil,
    unsubscribe = nil,
    autoplay_prompt = options.autoplay_prompt or default_autoplay_prompt,
    consent_prompt_active = false,
    consent_prompt_waiters = {},
    closed = false,
    intentional_disconnect = false,
    event_subscribers = {},
    reconnect_attempts = 0,
    reconnect_timer = nil,
    reconnecting = false,
    reconnect_delays = options.reconnect_delays,
    reconnect_scheduler = options.reconnect_scheduler or default_scheduler,
  }, Session)

  session.unsubscribe = provider.subscribe_events(function(event)
    session:handle_provider_event(event)
  end)

  sessions[session.name] = session
  return session
end

--- Subscribe to session events and return an idempotent unsubscribe closure.
---@param self table The session instance.
---@param handler callback Callback receiving an event table.
---@return callback Unsubscribe closure; repeated calls are no-ops.
---@throws Error when `handler` is not a function.
function Session:subscribe_events(handler)
  if type(handler) ~= 'function' then
    error('event handler must be a function', 2)
  end
  self.event_subscribers[#self.event_subscribers + 1] = handler
  local active = true
  return function()
    if not active then
      return
    end
    active = false
    for i, candidate in ipairs(self.event_subscribers) do
      if candidate == handler then
        table.remove(self.event_subscribers, i)
        break
      end
    end
  end
end

--- Append a structured log entry to this session's bounded history.
-- Delegates to `strdl.log.emit` so the global log receives the entry as well;
-- entries beyond `runtime.history.max_entries` are dropped from the front.
---@param self table The session instance.
---@param level string Level such as `info`, `warn` or `error`.
---@param message string Human-readable message.
---@param data table|nil Structured context attached to the entry.
---@return nil Nothing; the entry is stored in `self.logs`.
function Session:log(level, message, data)
  local entry = log.emit(level, message, data, {
    config = self.config,
    session = self.name,
  })
  if not entry then
    return
  end
  self.logs[#self.logs + 1] = entry
  local limit = self.config.runtime.history.max_entries
  while #self.logs > limit do
    table.remove(self.logs, 1)
  end
end

--- Move to a new state and emit a `StrdlStatusChanged` event.
-- Repeating the current state without extra fields is a no-op. The payload
-- includes the previous state, session name and provider name; `reason` stays
-- a top-level field while other extras are merged into the payload.
---@param self table The session instance.
---@param state string New state such as `ready`, `evaluating`, `disconnected`
--   or `error`.
---@param extra table|nil Transition metadata such as `reason`, `code` or `attempt`.
---@return nil Nothing; a `User` event is emitted.
function Session:transition(state, extra)
  if self.state == state and not extra then
    return
  end
  local previous = self.state
  self.state = state
  local payload = {
    component = 'runtime',
    state = state,
    previous = previous,
    session = self.name,
    provider = self.provider.name,
    reason = extra and extra.reason or nil,
  }
  for key, value in pairs(extra or {}) do
    if key ~= 'reason' then
      payload[key] = value
    end
  end
  emit_user('StrdlStatusChanged', payload)
end

--- Cancel a pending reconnect timer without changing retry counters.
---@param self table The session instance.
---@return nil Nothing.
---@private
function Session:stop_reconnect_timer()
  if self.reconnect_timer == nil then
    return
  end
  stop_timer(self.reconnect_timer)
  self.reconnect_timer = nil
end

--- Stop reconnecting and reset the attempt counter.
-- Called when an explicit `start`, `connect`, `quit` or `disconnect` supersedes
-- automatic recovery.
---@param self table The session instance.
---@return nil Nothing.
---@private
function Session:cancel_reconnect()
  self:stop_reconnect_timer()
  self.reconnecting = false
  self.reconnect_attempts = 0
end

--- Record a failed reconnect and either retry or enter `error`.
-- Keeps the session `disconnected` with reason `reconnect_retry` while attempts
-- remain, transitions to `error` with `reconnect_exhausted` on the last attempt,
-- logs the cause and schedules the next attempt when retrying.
---@param self table The session instance.
---@param attempt number The attempt number that failed.
---@param reason string Trigger such as `helper_exit`.
---@param err table Error carrying `code` and `message`.
---@return nil Nothing.
---@private
function Session:fail_reconnect(attempt, reason, err)
  self.last_error = err
  self.reconnecting = false
  self.reconnect_attempts = attempt
  local transition_reason = attempt >= RECONNECT_MAX_ATTEMPTS
    and 'reconnect_exhausted' or 'reconnect_retry'
  self:log('warn', 'Runtime reconnect attempt failed', {
    reason = transition_reason,
    attempt = attempt,
    cause = reason,
    code = err.code,
    message = err.message,
  })
  self:transition(transition_reason == 'reconnect_exhausted' and 'error' or 'disconnected', {
    reason = transition_reason,
    attempt = attempt,
    cause = reason,
  })
  if transition_reason ~= 'reconnect_exhausted' then
    self:schedule_reconnect(reason)
  end
end

--- Re-handshake and reattach the transport for one reconnect attempt.
-- Skips all work after an intentional disconnect or close. Validates the
-- helper's `protocol_version` against the pinned `strdl/1`, honours
-- `runtime.auto_connect == false` by stopping at `ready`, and otherwise issues
-- `connect` before returning to `ready`.
---@param self table The session instance.
---@param reason string Trigger recorded in the transition payload.
---@param attempt number One-based attempt number.
---@return nil Nothing; state transitions and logs are the side effects.
---@private
function Session:attempt_reconnect(reason, attempt)
  if self.closed or self.intentional_disconnect then
    self.reconnecting = false
    return
  end

  self:transition('connecting', {
    reason = 'reconnect_attempt',
    attempt = attempt,
    cause = reason,
  })
  self:control('hello', {}, function(err, info)
    if err then
      self:fail_reconnect(attempt, reason, err)
      return
    end
    if info.protocol_version ~= protocol.VERSION then
      local mismatch = runtime_error(
        'protocol_version_mismatch',
        'Expected ' .. protocol.VERSION .. ', got ' .. tostring(info.protocol_version),
        false
      )
      self:fail_reconnect(attempt, reason, mismatch)
      return
    end

    self.handshake = info
    self.last_error = nil
    if self.config.runtime.auto_connect == false then
      self.reconnecting = false
      self.reconnect_attempts = 0
      self.attached = false
      self:transition('ready', {
        reason = 'reconnected',
        attempt = attempt,
        cause = reason,
      })
      self:log('info', 'Runtime reconnected', {
        reason = 'reconnected',
        attempt = attempt,
        cause = reason,
      })
      return
    end

    self:control('connect', { { provider = self.provider.name } }, function(connect_err, result)
      if connect_err then
        self:fail_reconnect(attempt, reason, connect_err)
        return
      end
      self.reconnecting = false
      self.reconnect_attempts = 0
      self.attached = true
      self:transition('ready', {
        reason = 'reconnected',
        attempt = attempt,
        cause = reason,
      })
      self:log('info', 'Runtime reconnected', {
        reason = 'reconnected',
        attempt = attempt,
        cause = reason,
        state = result and result.state or nil,
      })
    end)
  end)
end

--- Schedule the next reconnect using exponential backoff.
-- No-ops when already reconnecting, closed, intentionally disconnected or when
-- `runtime.reconnect == false`. Attempts beyond the configured maximum put the
-- session into `error`; tests may inject delays and a scheduler.
---@param self table The session instance.
---@param reason string Trigger such as `helper_exit`.
---@return nil Nothing; a timer may be stored in `self.reconnect_timer`.
---@private
function Session:schedule_reconnect(reason)
  if self.closed or self.intentional_disconnect or self.reconnecting or self.reconnect_timer then
    return
  end
  if self.config.runtime.reconnect == false then
    self:log('warn', 'Runtime reconnect is disabled; helper was not restarted', { cause = reason })
    return
  end

  local attempt = self.reconnect_attempts + 1
  if attempt > RECONNECT_MAX_ATTEMPTS then
    self:transition('error', {
      reason = 'reconnect_exhausted',
      attempt = RECONNECT_MAX_ATTEMPTS,
      cause = reason,
    })
    return
  end

  local delay = self.reconnect_delays and self.reconnect_delays[attempt]
    or default_reconnect_delay(attempt)
  self.reconnecting = true
  self:log('info', 'Scheduling runtime reconnect', {
    reason = 'reconnect_attempt',
    attempt = attempt,
    delay_ms = delay,
    cause = reason,
  })

  local fired = false
  local timer = self.reconnect_scheduler(function()
    if fired then
      return
    end
    fired = true
    self.reconnect_timer = nil
    local ok, err = pcall(self.attempt_reconnect, self, reason, attempt)
    if not ok then
      self.reconnecting = false
      self:log('error', 'reconnect attempt failed: ' .. tostring(err),
        { reason = reason, attempt = attempt })
    end
  end, delay)
  if not fired and timer ~= nil then
    self.reconnect_timer = timer
  end
end

--- Apply one queued provider event to subscribers and session state.
-- Notifies user subscribers first inside `pcall`, then handles `log`,
-- `eval_error`, handshake `status`, `protocol_error` and unexpected `exit`
-- events. An unexpected helper exit clears `attached` and schedules reconnect
-- unless the disconnect was intentional.
---@param self table The session instance.
---@param event table Provider event with `type` and `params`.
---@return nil Nothing.
---@private
function Session:dispatch_provider_event(event)
  local params = event.params or {}

  for _, handler in ipairs(vim.deepcopy(self.event_subscribers)) do
    local ok, handler_err = pcall(handler, event)
    if not ok then
      self:log('warn', 'runtime event subscriber failed: ' .. tostring(handler_err))
    end
  end

  if event.type == 'log' then
    self:log(params.level or 'info', params.message, params.data)
  elseif event.type == 'eval_error' then
    local message = params.message or 'evaluation failed'
    self.last_error = {
      code = params.code or 'eval_error',
      message = message,
      session = self.name,
      source = params.source or 'hidden_engine',
    }
    self:log('error', message, { code = self.last_error.code, session = self.name })
    emit_user('StrdlRuntimeError', self.last_error)
  elseif event.type == 'status' and params.handshake then
    self.handshake = params.result or self.handshake
  elseif event.type == 'protocol_error' then
    local err = runtime_error(
      params.code or 'protocol_error',
      params.message or 'protocol error',
      false
    )
    self.last_error = err
    self:log('warn', err.message, { reason = 'protocol_error', code = err.code })
    self:transition(self.state, { reason = 'protocol_error', code = err.code })
  elseif event.type == 'exit' then
    self.attached = false
    self:log('warn', 'Runtime helper exited unexpectedly', {
      reason = 'helper_exit',
      code = params.code,
      signal = params.signal,
    })
    self:transition('disconnected', { reason = 'helper_exit' })
    if not self.intentional_disconnect then
      self:schedule_reconnect('helper_exit')
    end
  end
end

--- Buffer a provider event and drain the queue without re-entrancy.
-- Records the event in bounded recent history and performance counters, drops
-- the oldest queued event when the queue is full, and dispatches queued events
-- serially while guarding against recursive dispatch.
---@param self table The session instance.
---@param event table Provider event with `type` and `params`.
---@return nil Nothing.
function Session:handle_provider_event(event)
  local params = event.params or {}
  self.recent_events[#self.recent_events + 1] = {
    type = event.type,
    params = params,
    session = self.name,
  }
  local history_limit = self.config.runtime.history.max_entries
  while #self.recent_events > history_limit do
    table.remove(self.recent_events, 1)
  end

  perf.record_event('received', nil, event.type)
  if #self.event_queue >= EVENT_QUEUE_MAX then
    table.remove(self.event_queue, 1)
    perf.record_event('dropped', nil, event.type)
  end
  self.event_queue[#self.event_queue + 1] = event

  if self.event_dispatching then
    return
  end

  self.event_dispatching = true
  while #self.event_queue > 0 do
    local queued = table.remove(self.event_queue, 1)
    local started = perf.now()
    local ok, dispatch_err = pcall(self.dispatch_provider_event, self, queued)
    if not ok then
      self:log('error', 'runtime event dispatch failed: ' .. tostring(dispatch_err))
    end
    perf.record_event('dispatched', perf.now() - started, queued.type)
  end
  self.event_dispatching = false
end

--- Queue a provider control call in priority order and run the queue.
-- `panic`, `stop`, `hush` and `pause` take priority over ordinary calls and act
-- as barriers that suppress evaluation. Provider and callback errors are logged
-- rather than propagated, and every queued callback runs at most once.
---@param self table The session instance.
---@param method string Provider method name.
---@param args table|nil Positional arguments forwarded to the provider.
---@param callback callback|nil Called as `(err, result)` when the call finishes.
---@param options table|nil Optional `priority` override; lower values run first.
---@return nil Nothing; results arrive through `callback`.
---@private
function Session:control(method, args, callback, options)
  args = args or {}
  callback = callback or function() end
  options = type(options) == 'table' and options or {}

  local fn = self.provider[method]
  if type(fn) ~= 'function' then
    callback(runtime_error('provider_method_unavailable', 'Provider has no ' .. method, false), nil)
    return
  end

  local priority = options.priority or CONTROL_PRIORITY[method] or 10
  local barrier = priority < 10
  local entry = {
    fn = fn,
    args = args,
    callback = callback,
    method = method,
    priority = priority,
    barrier = barrier,
    sequence = self.control_sequence,
  }
  self.control_sequence = self.control_sequence + 1
  if barrier then
    self.control_barrier = self.control_barrier + 1
  end

  local insert_at = #self.control_queue + 1
  for index, queued in ipairs(self.control_queue) do
    if queued.priority > priority then
      insert_at = index
      break
    end
  end
  table.insert(self.control_queue, insert_at, entry)
  perf.record_control('queued')

  if self.control_busy then
    return
  end

  self.control_busy = true
  --- Run the highest-priority queued control entry, then recurse.
  -- Decrements barrier counts on completion and clears the busy flag when the
  -- queue empties; callback exceptions are logged, not propagated.
  ---@return nil Nothing.
  ---@private
  local function advance()
    local current_entry = table.remove(self.control_queue, 1)
    if not current_entry then
      self.control_busy = false
      return
    end
    perf.record_control('executed')

    local called = false
    --- Complete one control entry exactly once and advance the queue.
    ---@param err table|nil Provider error, or nil on success.
    ---@param result any Provider result forwarded to the queued callback.
    ---@return nil Nothing.
    ---@private
    local function done(err, result)
      if called then
        return
      end
      called = true
      if current_entry.barrier then
        self.control_barrier = math.max(0, self.control_barrier - 1)
      end
      if err then
        self:log('error', 'runtime control failed: '
          .. tostring((type(err) == 'table' and (err.message or err.code)) or err),
          { method = current_entry.method, code = (type(err) == 'table' and err.code) or nil })
      end
      local ok, handler_err = pcall(current_entry.callback, err, result)
      if not ok then
        self:log('error', 'runtime control callback failed: ' .. tostring(handler_err))
      end
      advance()
    end

    local call_args = {}
    for _, value in ipairs(current_entry.args) do
      call_args[#call_args + 1] = value
    end
    call_args[#call_args + 1] = done

    local ok, call_err = pcall(current_entry.fn, unpack_fn(call_args, 1, #call_args))
    if not ok then
      done(runtime_error('provider_error', tostring(call_err), false), nil)
    end
  end

  advance()
end

--- Start the session: handshake with the helper, then attach when configured.
-- Cancels pending reconnects and clears the intentional-disconnect flag, sends
-- `hello` and rejects a mismatched `protocol_version`. With
-- `runtime.auto_connect == false` it stops at `ready`; otherwise it delegates
-- to `connect`. Already-ready sessions report their status without restarting.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, status)`.
---@return nil Nothing; state changes and `User` events are emitted.
function Session:start(callback)
  callback = callback or function() end

  if self.state == 'ready' or self.state == 'evaluating' then
    callback(nil, self:status())
    return
  end

  self:cancel_reconnect()
  self.intentional_disconnect = false
  self:transition('starting')
  self:control('hello', {}, function(err, info)
    if err then
      self.last_error = err
      self:log('error', err.message or 'runtime handshake failed', {
        reason = 'handshake_failed',
        code = err.code,
      })
      self:transition('error', { reason = 'handshake_failed', code = err.code })
      callback(err, nil)
      return
    end

    if info.protocol_version ~= protocol.VERSION then
      local mismatch = runtime_error(
        'protocol_version_mismatch',
        'Expected ' .. protocol.VERSION .. ', got ' .. tostring(info.protocol_version),
        false
      )
      self.last_error = mismatch
      self:log('error', mismatch.message, { reason = 'protocol_version_mismatch', code = mismatch.code })
      self:transition('error', { reason = 'protocol_version_mismatch', code = mismatch.code })
      callback(mismatch, nil)
      return
    end

    self.handshake = info
    self:transition('handshake')

    if self.config.runtime.auto_connect == false then
      self:transition('ready')
      callback(nil, info)
      return
    end

    self:connect(callback, info)
  end)
end

--- Attach the transport and merge connect results into the handshake info.
-- Clears reconnect state and the intentional-disconnect flag, marks the session
-- `ready` on success and combines handshake and connect payloads for the
-- callback. Falls back to `status()` when both payloads are empty.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, info)`.
---@param handshake_info table|nil Result of a prior `hello` request.
---@return nil Nothing.
function Session:connect(callback, handshake_info)
  callback = callback or function() end

  self:cancel_reconnect()
  self.intentional_disconnect = false
  self:control('connect', { { provider = self.provider.name } }, function(err, result)
    if err then
      self.last_error = err
      self:log('error', err.message or 'runtime connect failed', { reason = 'connect_failed', code = err.code })
      self:transition('error', { reason = 'connect_failed', code = err.code })
      callback(err, nil)
      return
    end
    self.attached = true
    self:transition('ready')

    local combined = handshake_info and vim.deepcopy(handshake_info) or {}
    for key, value in pairs(result or {}) do
      combined[key] = value
    end
    if next(combined) == nil then
      combined = self:status()
    end
    callback(nil, combined)
  end)
end

--- Detach the transport without terminating the helper process.
-- Cancels reconnects and marks the disconnect intentional so a subsequent
-- helper exit does not trigger recovery. Already-absent or errored sessions
-- report their state immediately; otherwise a `disconnect` call is issued
-- before the session moves to `disconnected`.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing.
---@note The helper stays alive and can be reattached with `connect` or `start`.
function Session:disconnect(callback)
  callback = callback or function() end

  self:cancel_reconnect()
  self.intentional_disconnect = true
  if self.state == 'absent' or self.state == 'error' then
    callback(nil, { state = self.state })
    return
  end

  self:control('disconnect', {}, function(err, result)
    if err then
      self.last_error = err
      self:transition('error')
      callback(err, nil)
      return
    end
    self.attached = false
    self:transition('disconnected')
    callback(nil, result)
  end)
end

--- Quit the session and permanently tear down its provider subscription.
-- Cancels evaluation and reconnects, marks the disconnect intentional, then
-- unsubscribes from provider events, clears consent, handshake, evaluation and
-- subscriber state, closes the session and transitions to `absent`. Cleanup
-- runs even when the helper reports an error.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)` after cleanup.
---@return nil Nothing.
---@see strdl.runtime.setup
function Session:quit(callback)
  callback = callback or function() end

  self:cancel_eval('quit')
  self:cancel_reconnect()
  self.intentional_disconnect = true
  self:control('quit', {}, function(err, result)
    if self.unsubscribe then
      self.unsubscribe()
      self.unsubscribe = nil
    end
    self.consent = 'not granted'
    self.handshake = nil
    self.attached = false
    self.eval_in_flight = false
    self.eval_current = nil
    self.pending_eval = nil
    self.closed = true
    self.event_subscribers = {}
    self.event_queue = {}
    self:transition('absent')
    if err then
      self:log('warn', 'runtime quit reported an error: ' .. (err.message or tostring(err)))
    end
    callback(err, result)
  end)
end

--- Notify and clear pending evaluations, optionally filtered by buffer.
-- Sends a retryable `eval_cancelled` error once to each matching callback,
-- resets the in-flight flag, returns the session to `ready` when it was
-- evaluating, and records a cancellation counter and log entry.
---@param self table The session instance.
---@param reason string Cause such as `quit`, `stop` or `disconnect`.
---@param bufnr bufnr|nil When set, only evaluations for this buffer match.
---@return boolean True when at least one evaluation was cancelled.
function Session:cancel_eval(reason, bufnr)
  local err = runtime_error('eval_cancelled', 'Evaluation was cancelled: ' .. (reason or 'explicit'), true)
  local cancelled = false
  --- Test whether an evaluation entry matches the optional buffer filter.
  ---@param entry table|nil Evaluation entry carrying `meta.bufnr`.
  ---@return boolean True when the entry exists and the filter allows it.
  ---@private
  local function matches(entry)
    return entry ~= nil and (bufnr == nil or (entry.meta and entry.meta.bufnr == bufnr))
  end

  if matches(self.eval_current) then
    if not self.eval_current.notified then
      self.eval_current.notified = true
      cancelled = true
      local ok, cb_err = pcall(self.eval_current.callback, err, nil)
      if not ok then
        self:log('error', 'evaluation cancellation callback failed: ' .. tostring(cb_err))
      end
    end
    self.eval_current = nil
  end

  if matches(self.pending_eval) then
    if not self.pending_eval.notified then
      self.pending_eval.notified = true
      cancelled = true
      local ok, cb_err = pcall(self.pending_eval.callback, err, nil)
      if not ok then
        self:log('error', 'pending evaluation cancellation callback failed: ' .. tostring(cb_err))
      end
    end
    self.pending_eval = nil
  end

  if cancelled then
    self.eval_in_flight = false
  end
  if cancelled and self.state == 'evaluating' then
    self:transition('ready')
  end
  if cancelled then
    perf.record_eval_cancel()
    self:log('info', 'Evaluation cancelled', { reason = reason or 'explicit', code = err.code })
  end
  return cancelled
end

--- Cancel evaluation and request a high-priority playback stop.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)` when the control call finishes.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:stop(callback)
  self:cancel_eval('stop')
  self:control('stop', {}, callback, { priority = CONTROL_PRIORITY.stop })
end

--- Cancel evaluation and request a high-priority playback pause.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)` when the control call finishes.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:pause(callback)
  self:cancel_eval('pause')
  self:control('pause', {}, callback, { priority = CONTROL_PRIORITY.pause })
end

--- Cancel evaluation and request a high-priority hush of all sounds.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)` when the control call finishes.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:hush(callback)
  self:cancel_eval('hush')
  self:control('hush', {}, callback, { priority = CONTROL_PRIORITY.hush })
end

--- Grant explicit per-session microphone-capture consent on the helper.
---
--- Required before hidden-page `getUserMedia({ audio: true })` can enumerate
--- audio output devices via `audio.devices`. Session-only; never implicit.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:grant_audio_capture(callback)
  self:control('capture_consent', { { grant = true } }, callback)
end

--- Enumerate hidden Chromium audio output devices after capture consent.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)` with `result.devices`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:audio_devices(callback)
  self:control('audio_devices', {}, callback)
end

--- Update one live slider value on the helper without re-evaluating.
---
--- The hidden page reads `sliderValues[id]` at query time, so a running set
--- picks up the new value immediately.
---@param self table The session instance.
---@param id string Stable buffer-derived slider id (`slider_buf_<offset>`).
---@param value number Finite numeric value.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:set_slider(id, value, callback)
  self:control('set_slider', { id, value }, callback)
end

--- Coordinate mute, stop and hush at panic priority.
-- Cancels evaluation, issues all three control calls and invokes `callback`
-- once with `(all_ok, results)` after the last one completes. The immediate
-- return value is always false because completion is asynchronous.
---@param self table The session instance.
---@param callback callback|nil Called as `(ok, results)` when all calls finish.
---@return boolean Always false; the outcome is delivered to `callback`.
function Session:panic(callback)
  callback = callback or function() end
  self:cancel_eval('panic')

  local results = { mute = false, stop = false, hush = false }
  local completed = 0
  local reported = false
  --- Report the coordinated panic result once all three controls have finished.
  ---@return nil Nothing; the caller's callback runs on the third completion.
  ---@private
  local function finish()
    completed = completed + 1
    if completed < 3 or reported then
      return
    end
    reported = true
    callback(results.stop and results.hush and results.mute, results)
  end

  self:control('mute', { true }, function(err)
    results.mute = err == nil
    finish()
  end, { priority = CONTROL_PRIORITY.panic })
  self:control('stop', {}, function(err)
    results.stop = err == nil
    finish()
  end, { priority = CONTROL_PRIORITY.panic })
  self:control('hush', {}, function(err)
    results.hush = err == nil
    finish()
  end, { priority = CONTROL_PRIORITY.panic })
  return false
end

--- Forward a tempo change to the provider.
---@param self table The session instance.
---@param bpm number Beats per minute.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:tempo(bpm, callback)
  self:control('tempo', { bpm }, callback)
end

--- Forward a mute state change to the provider.
-- Only boolean true mutes; every other value unmutes.
---@param self table The session instance.
---@param state boolean True to mute.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:mute(state, callback)
  self:control('mute', { state == true }, callback)
end

--- Retrieve helper log entries, unwrapping the provider's `entries` field.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, entries)`; an empty list is
--   supplied when the provider returns no entries.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:logs(callback)
  callback = callback or function() end
  self:control('logs', {}, function(err, result)
    if err then
      callback(err, nil)
      return
    end
    callback(nil, (result and result.entries) or {})
  end)
end

--- Grant explicit per-session audio autoplay consent on the helper.
-- Requires a `ready` or `evaluating` session; otherwise a `session_not_ready`
-- error is reported. On success consent becomes `granted` and a status event
-- with reason `consent_granted` is emitted. No audio starts without this call
-- or the documented prompt flow.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, result)`.
---@return nil Nothing; the outcome arrives through `callback`.
function Session:grant_autoplay(callback)
  callback = callback or function() end

  if self.state ~= 'ready' and self.state ~= 'evaluating' then
    callback(runtime_error('session_not_ready', 'Start the runtime before granting audio consent.', false), nil)
    return
  end

  self:control('consent', { { autoplay = true } }, function(err, result)
    if err then
      self.last_error = err
      callback(err, nil)
      return
    end
    if result and result.granted then
      self.consent = 'granted'
      self:transition(self.state, { reason = 'consent_granted' })
      self:log('info', 'Autoplay consent granted for this session', { reason = 'consent_granted' })
    end
    callback(nil, result)
  end)
end

--- Record a denied or failed autoplay request without granting consent.
-- Stores the error, logs a warning and emits a status change with reason
-- `consent_denied`.
---@param self table The session instance.
---@param err table Error carrying `code` and `message`.
---@return nil Nothing.
---@private
function Session:record_consent_denial(err)
  self.last_error = err
  self:log('warn', err.message or 'autoplay consent denied', { reason = 'consent_denied', code = err.code })
  self:transition(self.state, { reason = 'consent_denied', code = err.code })
end

--- Ask for audio consent when an auto-starting evaluation needs it.
-- No-ops when consent is already granted. Without `autoplay_gesture = 'prompt'`
-- a retryable `autoplay_consent_required` error is reported. Concurrent
-- requests share one prompt through a waiter list; a denial never starts audio.
---@param self table The session instance.
---@param callback callback|nil Called as `(err, granted)`.
---@return nil Nothing; the outcome arrives through `callback`.
---@note `autoplay_gesture` is restricted to false or `'prompt'`.
function Session:prompt_for_autoplay(callback)
  callback = callback or function() end

  if self.consent == 'granted' then
    callback(nil, true)
    return
  end

  if self.config.runtime.engine.autoplay_gesture ~= 'prompt' then
    local err = runtime_error(
      'autoplay_consent_required',
      'Explicit autoplay consent is required before a user gesture.',
      true
    )
    self:record_consent_denial(err)
    callback(err, false)
    return
  end

  if self.consent_prompt_active then
    self.consent_prompt_waiters[#self.consent_prompt_waiters + 1] = callback
    return
  end

  if type(self.autoplay_prompt) ~= 'function' then
    callback(runtime_error('autoplay_prompt_unavailable', 'No autoplay prompt is available.', false), false)
    return
  end

  self.consent_prompt_active = true
  local settled = false
  --- Settle one prompt, waking every waiter exactly once.
  ---@param err table|nil Error from the prompt or consent step.
  ---@param granted boolean Whether consent was granted.
  ---@return nil Nothing; waiters and the original callback are invoked.
  ---@private
  local function finish(err, granted)
    if settled then
      return
    end
    settled = true
    self.consent_prompt_active = false

    local waiters = self.consent_prompt_waiters
    self.consent_prompt_waiters = {}
    for _, waiter in ipairs(waiters) do
      local ok, waiter_err = pcall(waiter, err, granted)
      if not ok then
        self:log('error', 'consent prompt waiter failed: ' .. tostring(waiter_err))
      end
    end
    local ok, cb_err = pcall(callback, err, granted)
    if not ok then
      self:log('error', 'consent prompt callback failed: ' .. tostring(cb_err))
    end
  end

  local ok, prompt_err = pcall(self.autoplay_prompt, function(granted)
    if granted ~= true then
      local err = runtime_error(
        'autoplay_consent_required',
        'Explicit autoplay consent is required before a user gesture.',
        true
      )
      self:record_consent_denial(err)
      finish(err, false)
      return
    end

    self:grant_autoplay(function(err)
      if err then
        finish(err, false)
      else
        finish(nil, true)
      end
    end)
  end)
  if not ok then
    finish(runtime_error('autoplay_prompt_failed', tostring(prompt_err), false), false)
  end
end

--- Evaluate Strudel source with latest-wins in-flight handling.
--
-- Rejects evaluation outside `ready`/`evaluating` and while a control barrier
-- is active. `meta` gains the current buffer and session name when missing.
-- When `meta.autostart` is set without consent the documented prompt flow runs
-- first. Only one request is in flight; a newer request supersedes the current
-- one with `eval_superseded` and becomes the single pending request.
---@param self table The session instance.
---@param code string Strudel source to evaluate.
---@param meta table|nil Metadata including `bufnr`, `range`, `scope` and `autostart`.
---@param callback callback|nil Called as `(err, result)`; superseded calls get
--   a retryable `eval_superseded` error.
---@return nil Nothing; every outcome is delivered through a callback.
function Session:evaluate(code, meta, callback)
  callback = callback or function() end
  meta = meta or {}

  if self.state ~= 'ready' and self.state ~= 'evaluating' then
    local err = runtime_error('session_not_ready', 'The runtime is not ready for evaluation.', true)
    self.last_error = err
    self:log('warn', err.message, { reason = 'eval_rejected', code = err.code })
    self:transition(self.state, { reason = 'eval_rejected', code = err.code })
    callback(err, nil)
    return
  end

  if self.control_barrier > 0 then
    local err = runtime_error('eval_cancelled', 'Evaluation was cancelled by a pending control.', true)
    perf.record_eval_cancel()
    self:log('info', err.message, { reason = 'control_barrier', code = err.code })
    callback(err, nil)
    return
  end

  if type(code) ~= 'string' then
    callback(runtime_error('invalid_params', 'evaluate requires string code.', false), nil)
    return
  end

  if meta.bufnr == nil then
    meta = vim.deepcopy(meta)
    meta.bufnr = vim.api.nvim_get_current_buf()
  end
  if meta.session == nil then
    meta = vim.deepcopy(meta)
    meta.session = self.name
  end

  if meta.autostart == true and self.consent ~= 'granted' then
    self:prompt_for_autoplay(function(err)
      if err then
        callback(err, nil)
        return
      end
      self:evaluate(code, meta, callback)
    end)
    return
  end

  --- Build the error for a request replaced by a newer evaluation.
  ---@return table Retryable `eval_superseded` error.
  ---@private
  local function superseded()
    return runtime_error('eval_superseded', 'A newer evaluation superseded this request.', true)
  end

  --- Fail one pending evaluation entry with `eval_superseded` at most once.
  ---@param entry table|nil Entry carrying `notified` and `callback`.
  ---@return nil Nothing; the entry's callback receives the error.
  ---@private
  local function supersede(entry)
    if not entry or entry.notified then
      return
    end
    entry.notified = true
    entry.callback(superseded(), nil)
  end

  if self.eval_in_flight then
    supersede(self.pending_eval)
    if self.eval_current then
      self.eval_current.superseded = true
    end
    supersede(self.eval_current)
    self.pending_eval = { code = code, meta = meta, callback = callback, notified = false }
    return
  end

  self.eval_in_flight = true
  local entry = { callback = callback, meta = meta, superseded = false, notified = false }
  self.eval_current = entry
  self:transition('evaluating')

  local function finish(err, result)
    if self.eval_current ~= entry then
      return
    end

    self.eval_current = nil
    self.eval_in_flight = false
    if self.state == 'evaluating' then
      self:transition('ready')
    end

    if not entry.superseded then
      if err then
        self.last_error = err
      end
      local ok, cb_err = pcall(entry.callback, err, result)
      if not ok then
        self:log('error', 'evaluation callback failed: ' .. tostring(cb_err))
      end
    end

    if self.pending_eval then
      local pending = self.pending_eval
      self.pending_eval = nil
      local ok, eval_err = pcall(self.evaluate, self, pending.code, pending.meta, pending.callback)
      if not ok then
        self:log('error', 'pending evaluation failed: ' .. tostring(eval_err))
        local cb_ok, cb_err = pcall(pending.callback,
          runtime_error('provider_error', tostring(eval_err), false), nil)
        if not cb_ok then
          self:log('error', 'pending evaluation callback failed: ' .. tostring(cb_err))
        end
      end
    end
  end

  local ok, call_err = pcall(self.provider.evaluate, code, meta, finish)
  if not ok then
    finish(runtime_error('provider_error', tostring(call_err), false), nil)
  end
end

--- Return a snapshot of this session's observable state.
-- Includes state, consent, a copy of the handshake, attachment flags,
-- evaluation and reconnect counters, queue depths, last error and provider
-- status. Nothing is mutated.
---@param self table The session instance.
---@return table<string,any> Status snapshot suitable for statuslines.
function Session:status()
  return {
    state = self.state,
    session = self.name,
    provider = self.provider.name,
    consent = self.consent,
    handshake = self.handshake and vim.deepcopy(self.handshake) or nil,
    attached = self.attached,
    consent_prompting = self.consent_prompt_active,
    evaluating = self.eval_in_flight,
    pending_eval = self.pending_eval ~= nil,
    reconnecting = self.reconnecting,
    reconnect_attempts = self.reconnect_attempts,
    log_count = #self.logs,
    event_queue_depth = #self.event_queue,
    control_queue_depth = #self.control_queue,
    last_error = self.last_error and vim.deepcopy(self.last_error) or nil,
    provider_status = type(self.provider.status) == 'function' and self.provider.status() or nil,
  }
end

--- Return a deep copy of this session's log history.
---@param self table The session instance.
---@return table[] Log entries in insertion order.
function Session:local_logs()
  return vim.deepcopy(self.logs)
end

--- Configure the global session and register `VimLeavePre` cleanup.
-- Selects a provider from `runtime.enable` and `runtime.provider`: disabled or
-- unknown providers use `noop`, `headless` launches the hidden helper lazily and
-- `custom` wraps the configured adapter. Replaces any existing current session
-- and recreates the cleanup autocmd group. The autocmd quits every registered
-- session on Neovim exit.
---@param options table|nil Setup options: `config`, `helper_path`,
--   `transport_factory`, `adapter`, `autoplay_prompt`, `reconnect_delays` and
--   `reconnect_scheduler`.
---@return table The new current session.
---@see strdl.runtime.ensure_session
function M.setup(options)
  options = options or {}
  local cfg = options.config or config.get() or config.defaults()

  local provider
  local provider_name = cfg.runtime.provider
  if cfg.runtime.enable == false then
    provider = noop.new()
    provider_name = 'noop'
  elseif provider_name == 'headless' then
    provider = headless.new({
      helper_path = options.helper_path,
      transport_factory = options.transport_factory,
    })
  elseif provider_name == 'custom' then
    provider = custom.new(options.adapter or cfg.runtime.adapter)
  else
    provider = noop.new()
    provider_name = 'noop'
  end

  if current then
    if current.unsubscribe then
      current.unsubscribe()
    end
    current = nil
  end

  current = M.new({
    name = cfg.runtime.default_session,
    provider = provider,
    config = cfg,
    autoplay_prompt = options.autoplay_prompt,
    reconnect_delays = options.reconnect_delays,
    reconnect_scheduler = options.reconnect_scheduler,
  })
  sessions[current.name] = current

  vim.api.nvim_create_augroup('strdl_runtime_cleanup', { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = 'strdl_runtime_cleanup',
    --- Quit every registered session when Neovim exits.
    --
    -- Invoked by the `strdl_runtime_cleanup` `VimLeavePre` autocmd so each
    -- session tears down its provider and helper process.
    ---@return nil Nothing.
    callback = function()
      for _, session in pairs(sessions) do
        if session and type(session.quit) == 'function' then
          local ok, err = pcall(session.quit, session)
          if not ok then
            notify.warn('strdl.nvim cleanup failed for session '
              .. tostring(session.name) .. ': ' .. tostring(err))
          end
        end
      end
    end,
    desc = 'strdl.nvim runtime cleanup',
  })

  return current
end

--- Look up a session by name, or return the current default session.
---@param name string|nil Session name; nil selects the current session.
---@return table|nil The session, or nil when the name is unknown.
function M.instance(name)
  if name ~= nil then
    return sessions[name]
  end
  return current
end

--- Return an existing live session or create a replacement for `name`.
-- A closed session is discarded because `quit` permanently closes its
-- provider, so a later start must build a fresh session. Provider selection
-- honours `options.provider` first and then `runtime.provider`. The new session
-- becomes current when none exists or the name matches the current session.
---@param name string|nil Session name; defaults to `runtime.default_session`.
---@param options table|nil Options: `config`, `provider`, `autoplay_prompt`,
--   `reconnect_delays` and `reconnect_scheduler`.
---@return table The live session for `name`.
function M.ensure_session(name, options)
  name = name or (config.get() or config.defaults()).runtime.default_session
  if sessions[name] and not sessions[name].closed then
    return sessions[name]
  end
  -- A quit closes the provider permanently. A later :StrdlStart must build a
  -- fresh session/provider instead of reusing the closed one.
  sessions[name] = nil
  options = type(options) == 'table' and options or {}
  local cfg = options.config or config.get() or config.defaults()
  local provider = options.provider
  if provider == nil then
    if cfg.runtime.provider == 'headless' then
      provider = headless.new(cfg)
    elseif cfg.runtime.provider == 'custom' then
      provider = custom.new(cfg)
    else
      provider = noop.new()
    end
  end
  local session = M.new({
    name = name,
    provider = provider,
    config = cfg,
    autoplay_prompt = options.autoplay_prompt,
    reconnect_delays = options.reconnect_delays,
    reconnect_scheduler = options.reconnect_scheduler,
  })
  if current == nil or current.name == name then
    current = session
  end
  return session
end

--- List registered session names in sorted order.
-- Falls back to the current session's name when no named sessions exist.
---@return string[] Sorted session names.
function M.sessions()
  local names = {}
  for name in pairs(sessions) do
    names[#names + 1] = name
  end
  table.sort(names)
  if #names == 0 and current then
    names = { current.name }
  end
  return names
end

return M
