local M = {}

local config = require('strdl.config')
local protocol = require('strdl.runtime.protocol')
local headless = require('strdl.runtime.headless')
local custom = require('strdl.runtime.custom')
local noop = require('strdl.runtime.noop')
local events = require('strdl.events')
local log = require('strdl.log')
local perf = require('strdl.perf')

M.protocol = protocol
M.headless = headless
M.custom = custom
M.noop = noop

local unpack_fn = table.unpack or unpack

local current = nil
local sessions = {}

local RECONNECT_MAX_ATTEMPTS = 3
local RECONNECT_BASE_DELAY_MS = 50
local RECONNECT_MAX_DELAY_MS = 1000
local EVENT_QUEUE_MAX = 64
local CONTROL_PRIORITY = { panic = 0, stop = 1, hush = 2, pause = 3 }

local function runtime_error(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
end

local function default_reconnect_delay(attempt)
  return math.min(RECONNECT_BASE_DELAY_MS * 2 ^ (attempt - 1), RECONNECT_MAX_DELAY_MS)
end

local function default_scheduler(fn, delay)
  if delay <= 0 then
    fn()
    return nil
  end
  return vim.defer_fn(fn, delay)
end

local function stop_timer(timer)
  if timer == nil then
    return
  end
  if type(timer) == 'number' then
    pcall(vim.fn.timer_stop, timer)
    return
  end
  if type(timer) == 'userdata' then
    if type(timer.stop) == 'function' then
      pcall(timer.stop, timer)
    end
    if type(timer.close) == 'function' then
      pcall(timer.close, timer)
    end
  end
end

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

local function emit_user(name, payload)
  local data = events.emit(name, payload)
  perf.record_event('user_emitted')
  return data
end

local Session = {}
Session.__index = Session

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

function Session:stop_reconnect_timer()
  if self.reconnect_timer == nil then
    return
  end
  stop_timer(self.reconnect_timer)
  self.reconnect_timer = nil
end

function Session:cancel_reconnect()
  self:stop_reconnect_timer()
  self.reconnecting = false
  self.reconnect_attempts = 0
end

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
    self:attempt_reconnect(reason, attempt)
  end, delay)
  if not fired and timer ~= nil then
    self.reconnect_timer = timer
  end
end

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
  local function advance()
    local current_entry = table.remove(self.control_queue, 1)
    if not current_entry then
      self.control_busy = false
      return
    end
    perf.record_control('executed')

    local called = false
    local function done(err, result)
      if called then
        return
      end
      called = true
      if current_entry.barrier then
        self.control_barrier = math.max(0, self.control_barrier - 1)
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

function Session:cancel_eval(reason, bufnr)
  local err = runtime_error('eval_cancelled', 'Evaluation was cancelled: ' .. (reason or 'explicit'), true)
  local cancelled = false
  local function matches(entry)
    return entry ~= nil and (bufnr == nil or (entry.meta and entry.meta.bufnr == bufnr))
  end

  if matches(self.eval_current) then
    if not self.eval_current.notified then
      self.eval_current.notified = true
      cancelled = true
      self.eval_current.callback(err, nil)
    end
    self.eval_current = nil
  end

  if matches(self.pending_eval) then
    if not self.pending_eval.notified then
      self.pending_eval.notified = true
      cancelled = true
      self.pending_eval.callback(err, nil)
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

function Session:stop(callback)
  self:cancel_eval('stop')
  self:control('stop', {}, callback, { priority = CONTROL_PRIORITY.stop })
end

function Session:pause(callback)
  self:cancel_eval('pause')
  self:control('pause', {}, callback, { priority = CONTROL_PRIORITY.pause })
end

function Session:hush(callback)
  self:cancel_eval('hush')
  self:control('hush', {}, callback, { priority = CONTROL_PRIORITY.hush })
end

function Session:panic(callback)
  callback = callback or function() end
  self:cancel_eval('panic')

  local results = { mute = false, stop = false, hush = false }
  local completed = 0
  local reported = false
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

function Session:tempo(bpm, callback)
  self:control('tempo', { bpm }, callback)
end

function Session:mute(state, callback)
  self:control('mute', { state == true }, callback)
end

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

function Session:record_consent_denial(err)
  self.last_error = err
  self:log('warn', err.message or 'autoplay consent denied', { reason = 'consent_denied', code = err.code })
  self:transition(self.state, { reason = 'consent_denied', code = err.code })
end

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
  local function finish(err, granted)
    if settled then
      return
    end
    settled = true
    self.consent_prompt_active = false

    local waiters = self.consent_prompt_waiters
    self.consent_prompt_waiters = {}
    for _, waiter in ipairs(waiters) do
      waiter(err, granted)
    end
    callback(err, granted)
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

  local function superseded()
    return runtime_error('eval_superseded', 'A newer evaluation superseded this request.', true)
  end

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

  self.provider.evaluate(code, meta, function(err, result)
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
      entry.callback(err, result)
    end

    if self.pending_eval then
      local pending = self.pending_eval
      self.pending_eval = nil
      self:evaluate(pending.code, pending.meta, pending.callback)
    end
  end)
end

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

function Session:local_logs()
  return vim.deepcopy(self.logs)
end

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
    callback = function()
      for _, session in pairs(sessions) do
        if session and type(session.quit) == 'function' then
          session:quit()
        end
      end
    end,
    desc = 'strdl.nvim runtime cleanup',
  })

  return current
end

function M.instance(name)
  if name ~= nil then
    return sessions[name]
  end
  return current
end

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
