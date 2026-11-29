local M = {}

local config = require('strdl.config')
local protocol = require('strdl.runtime.protocol')
local headless = require('strdl.runtime.headless')
local custom = require('strdl.runtime.custom')
local noop = require('strdl.runtime.noop')

M.protocol = protocol
M.headless = headless
M.custom = custom
M.noop = noop

local unpack_fn = table.unpack or unpack

local current = nil

local function runtime_error(code, message, retryable)
  return { code = code, message = message, retryable = retryable == true }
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
  local data = vim.deepcopy(payload)
  data.version = protocol.VERSION
  vim.api.nvim_exec_autocmds('User', { pattern = name, data = data })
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
    logs = {},
    recent_events = {},
    last_error = nil,
    unsubscribe = nil,
    autoplay_prompt = options.autoplay_prompt or default_autoplay_prompt,
    consent_prompt_active = false,
    consent_prompt_waiters = {},
    closed = false,
  }, Session)

  session.unsubscribe = provider.subscribe_events(function(event)
    session:handle_provider_event(event)
  end)

  return session
end

function Session:log(level, message, data)
  local entry = {
    level = level or 'info',
    message = tostring(message),
    data = data,
    session = self.name,
    time = os.time(),
  }
  self.logs[#self.logs + 1] = entry
  local limit = self.config.runtime.history.max_entries
  while #self.logs > limit do
    table.remove(self.logs, 1)
  end
  emit_user('StrdlLog', entry)
end

function Session:transition(state, extra)
  if self.state == state and not extra then
    return
  end
  local previous = self.state
  self.state = state
  emit_user('StrdlStatusChanged', {
    component = 'runtime',
    state = state,
    previous = previous,
    session = self.name,
    provider = self.provider.name,
    reason = extra and extra.reason or nil,
  })
end

function Session:handle_provider_event(event)
  local params = event.params or {}
  self.recent_events[#self.recent_events + 1] = {
    type = event.type,
    params = params,
    session = self.name,
  }
  local limit = self.config.runtime.history.max_entries
  while #self.recent_events > limit do
    table.remove(self.recent_events, 1)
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
  end
end

function Session:control(method, args, callback)
  args = args or {}
  callback = callback or function() end

  local fn = self.provider[method]
  if type(fn) ~= 'function' then
    callback(runtime_error('provider_method_unavailable', 'Provider has no ' .. method, false), nil)
    return
  end

  self.control_queue[#self.control_queue + 1] = { fn = fn, args = args, callback = callback }
  if self.control_busy then
    return
  end

  self.control_busy = true
  local function advance()
    local entry = table.remove(self.control_queue, 1)
    if not entry then
      self.control_busy = false
      return
    end

    local called = false
    local function done(err, result)
      if called then
        return
      end
      called = true
      local ok, handler_err = pcall(entry.callback, err, result)
      if not ok then
        self:log('error', 'runtime control callback failed: ' .. tostring(handler_err))
      end
      advance()
    end

    local call_args = {}
    for _, value in ipairs(entry.args) do
      call_args[#call_args + 1] = value
    end
    call_args[#call_args + 1] = done

    local ok, call_err = pcall(entry.fn, unpack_fn(call_args, 1, #call_args))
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

  self:transition('starting')
  self:control('hello', {}, function(err, info)
    if err then
      self.last_error = err
      self:transition('error')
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
      self:transition('error')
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

  self:control('connect', { { provider = self.provider.name } }, function(err, result)
    if err then
      self.last_error = err
      self:transition('error')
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
    self:transition('absent')
    if err then
      self:log('warn', 'runtime quit reported an error: ' .. (err.message or tostring(err)))
    end
    callback(err, result)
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
    end
    callback(nil, result)
  end)
end

function Session:prompt_for_autoplay(callback)
  callback = callback or function() end

  if self.consent == 'granted' then
    callback(nil, true)
    return
  end

  if self.config.runtime.engine.autoplay_gesture ~= 'prompt' then
    callback(runtime_error(
      'autoplay_consent_required',
      'Explicit autoplay consent is required before a user gesture.',
      true
    ), false)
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
      finish(runtime_error(
        'autoplay_consent_required',
        'Explicit autoplay consent is required before a user gesture.',
        true
      ), false)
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
    self.pending_eval = { code = code, meta = meta, callback = callback }
    return
  end

  self.eval_in_flight = true
  local entry = { callback = callback, superseded = false, notified = false }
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
    log_count = #self.logs,
    last_error = self.last_error and vim.deepcopy(self.last_error) or nil,
    provider_status = type(self.provider.status) == 'function' and self.provider.status() or nil,
  }
end

function Session:logs()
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
  })

  vim.api.nvim_create_augroup('strdl_runtime_cleanup', { clear = true })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = 'strdl_runtime_cleanup',
    callback = function()
      if current then
        current:quit()
      end
    end,
    desc = 'strdl.nvim runtime cleanup',
  })

  return current
end

function M.instance()
  return current
end

function M.sessions()
  if not current then
    return {}
  end
  return { current.name }
end

return M
