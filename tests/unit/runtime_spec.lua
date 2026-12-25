--- Unit specs for the hidden/headless runtime session and wire protocol.
--
-- Exercises `strdl.runtime`, `strdl.runtime.protocol` and their session
-- lifecycle against `tests.harness.fake_runtime`: handshake and version
-- rejection, connect/disconnect/quit, explicit per-session audio consent,
-- bounded reconnection, latest-only evaluation coalescing and the
-- `runtime.enable = false` / `provider = 'noop'` first-class modes. The spec is
-- deterministic and local: it uses in-memory fakes, no real helper, browser or
-- network, and observes reason-bearing status events and structured logs only
-- through Neovim autocmds.
---@module 'tests.unit.runtime_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local protocol = require('strdl.runtime.protocol')
local fake_runtime = require('tests.harness.fake_runtime')

local HELLO = {
  helper_version = 'fake-helper',
  protocol_version = 'strdl/1',
  strudel_packages = { ['@strudel/web'] = 'fake', ['@strudel/repl'] = 'fake' },
  chromium_version = 'fake-chromium',
  capabilities = { visual_sources = { 'draw', 'hydra', 'native' } },
}

--- Build and assert a valid configuration from test overrides.
--
-- Merges non-`runtime` keys unchanged and fills a default `timeout_ms` so the
-- fake transport never blocks. Fails the current case when setup is rejected.
---@param overrides table|nil Partial config overrides.
---@return table The validated config table from `config.setup`.
---@throws Error from `test.ok` when configuration setup fails.
---@private
local function setup_config(overrides)
  local runtime_overrides = overrides and overrides.runtime or {}
  runtime_overrides.timeout_ms = runtime_overrides.timeout_ms or 1000
  local opts = {
    config_version = 1,
    runtime = runtime_overrides,
  }
  if overrides then
    for key, value in pairs(overrides) do
      if key ~= 'runtime' then
        opts[key] = value
      end
    end
  end
  local ok, cfg = config.setup(opts)
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  return cfg
end

--- Build a stateful auto-responder emulating the helper handshake.
--
-- Handles hello, connect, consent, evaluate, disconnect, quit and logs.
-- Records consent in `state`, lets a forced hello version simulate a protocol
-- mismatch, and refuses autostart evaluation until consent is granted.
---@param state table Mutable state for consent, hello version and results.
---@return fun(table): any, table|nil Responder returning `(result, err)`.
---@private
local function standard_responder(state)
  return function(envelope)
    local method = envelope.method
    if method == 'hello' then
      local reply = vim.deepcopy(HELLO)
      if state.hello_version then
        reply.protocol_version = state.hello_version
      end
      return reply
    end
    if method == 'connect' then
      return { state = 'ready', provider = 'headless', engine = 'hidden' }
    end
    if method == 'consent' then
      state.granted = envelope.params.autoplay == true
      return { granted = state.granted, scope = 'session' }
    end
    if method == 'evaluate' then
      if envelope.params.meta.autostart == true and not state.granted then
        return nil, {
          code = 'autoplay_consent_required',
          message = 'Explicit autoplay consent is required before a user gesture.',
          retryable = true,
        }
      end
      return { ok = true, latency_ms = 1 }
    end
    if method == 'disconnect' then
      return { state = 'disconnected' }
    end
    if method == 'quit' then
      return { state = 'absent' }
    end
    if method == 'logs' then
      return { entries = {} }
    end
    return {}
  end
end

--- Create a runtime session bound to the fake helper's transport.
---@param helper table Fake helper exposing a `transport`.
---@param cfg table Validated configuration.
---@return table The session returned by `runtime.setup`.
---@private
local function new_session(helper, cfg)
  return runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
  })
end

--- Collect payloads from a Neovim `User` autocmd until cleanup.
--
-- Returns an array that is appended to in emission order and a cleanup
-- closure. Autocmd creation errors are raised at the caller; cleanup is safe to
-- call through `pcall` even if the autocmd was already deleted.
---@param name string Autocmd pattern, e.g. `'StrdlStatusChanged'`.
---@return table[] Collected `args.data` payloads.
---@return callback Cleanup closure that deletes the autocmd.
---@throws Error when autocmd creation fails.
---@private
local function capture(name)
  local entries = {}
  local ok, id = pcall(vim.api.nvim_create_autocmd, 'User', {
    pattern = name,
    callback = function(args)
      entries[#entries + 1] = args.data
    end,
  })
  if not ok then
    error(id, 2)
  end
  return entries, function()
    pcall(vim.api.nvim_del_autocmd, id)
  end
end

test.run('protocol validates versioned JSON-lines envelopes', function()
  test.eq(protocol.VERSION, 'strdl/1', 'protocol version')

  local encoded, encode_err = protocol.encode(protocol.request(7, 'hello', {}))
  test.eq(encode_err, nil, 'encoding succeeds')
  local request_message = assert(vim.json.decode(encoded), 'encoded request decodes')
  test.eq(request_message.version, 'strdl/1', 'request version')
  test.eq(request_message.id, 7, 'request id')
  test.eq(request_message.method, 'hello', 'request method')
  test.eq(type(request_message.params), 'table', 'request params is an object')
  encoded = assert(encoded, 'encoded is available')
  test.ok(encoded:find('"params":{}', 1, true) ~= nil, 'empty params encode as an object')

  local message, decode_err = protocol.decode(encoded)
  test.eq(decode_err, nil, 'decoding succeeds')
  message = assert(message, 'message is available')
  test.eq(message.id, 7, 'request id is preserved')
  message = assert(message, 'message is available')
  test.eq(message.method, 'hello', 'method is preserved')

  local _, malformed = protocol.decode('{not json')
  malformed = assert(malformed, 'malformed is available')
  test.eq(malformed.code, 'malformed_message', 'malformed line code')

  local _, mismatch = protocol.decode('{"version":"strdl/2","id":1}')
  mismatch = assert(mismatch, 'mismatch is available')
  test.eq(mismatch.code, 'protocol_version_mismatch', 'unknown version code')
end)

test.run('an unexpected client close is retryable', function()
  local transport = {
    write = function() end,
    on_line = function() end,
  }
  local client = protocol.new_client(transport)
  local close_err
  client:request('hello', {}, function(err)
    close_err = err
  end)
  client:close('connection_lost')

  test.eq(close_err.code, 'connection_lost', 'unexpected close code')
  test.eq(close_err.retryable, true, 'unexpected close is retryable')
end)

test.run('fake helper handshake reaches ready without audio', function()
  local cfg = setup_config()
  local state = { granted = false }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local statuses, stop = capture('StrdlStatusChanged')
  local session = new_session(helper, cfg)

  local call_err, result
  session:start(function(err, info)
    call_err = err
    result = info
  end)
  stop()

  test.eq(call_err, nil, 'start succeeds')
  test.eq(session:status().state, 'ready', 'session reaches ready')
  test.eq(session:status().handshake.protocol_version, 'strdl/1', 'handshake version reported')
  test.eq(result.helper_version, 'fake-helper', 'handshake helper version')
  test.eq(helper:count('consent'), 0, 'no consent request during start')
  test.eq(helper:count('evaluate'), 0, 'no evaluation during start')

  local saw_ready = false
  for _, payload in ipairs(statuses) do
    if payload.state == 'ready' then
      saw_ready = true
    end
  end
  test.ok(saw_ready, 'StrdlStatusChanged emitted for ready')
end)

test.run('headless handshake sends engine options for version resolution', function()
  local cfg = setup_config({
    runtime = { engine = { chromium = '/tmp/test-chromium', launch_args = { '--enable-webgl' } } },
  })
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = new_session(helper, cfg)

  local call_err
  session:start(function(err)
    call_err = err
  end)

  test.eq(call_err, nil, 'start succeeds')
  local hello = helper:find('hello')
  test.ok(hello ~= nil, 'hello was sent')
  test.eq(hello.params.engine.chromium, '/tmp/test-chromium', 'configured Chromium is in handshake')
  test.eq(hello.params.engine.launch_args[1], '--enable-webgl', 'launch args are in handshake')
  session:quit()
end)

test.run('unknown protocol version fails before ready', function()
  local cfg = setup_config()
  local state = { granted = false, hello_version = 'strdl/2' }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  local session = new_session(helper, cfg)

  local call_err
  session:start(function(err)
    call_err = err
  end)
  stop_status()
  stop_logs()

  test.ok(call_err ~= nil, 'handshake mismatch returns an error')
  test.eq(call_err.code, 'protocol_version_mismatch', 'mismatch error code')
  test.eq(session:status().state, 'error', 'session enters error state')
  test.eq(helper:find('connect'), nil, 'connect is not attempted')

  local saw_mismatch = false
  for _, payload in ipairs(statuses) do
    if payload.state == 'error' and payload.reason == 'protocol_version_mismatch' then
      saw_mismatch = true
    end
  end
  test.ok(saw_mismatch, 'mismatch emits a reason-bearing status event')
  test.eq(#logs, 1, 'mismatch emits one structured log')
  test.eq(logs[1].data.code, 'protocol_version_mismatch', 'mismatch log code')
  test.eq(logs[1].data.reason, 'protocol_version_mismatch', 'mismatch log reason')
end)

test.run('protocol errors are logged with a reason-bearing status', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = new_session(helper, cfg)
  session:start()

  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  helper:event('protocol_error', { code = 'malformed_message', message = 'bad line' })
  stop_status()
  stop_logs()

  test.eq(session:status().last_error.code, 'malformed_message', 'protocol error recorded')
  test.eq(#logs, 1, 'protocol error emits one structured log')
  test.eq(logs[1].data.code, 'malformed_message', 'protocol error log code')
  test.eq(logs[1].data.reason, 'protocol_error', 'protocol error log reason')

  local saw_reason = false
  for _, payload in ipairs(statuses) do
    if payload.reason == 'protocol_error' and payload.code == 'malformed_message' then
      saw_reason = true
    end
  end
  test.ok(saw_reason, 'protocol error emits a reason-bearing status event')
end)

test.run('a disconnected eval is recorded as failed', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = new_session(helper, cfg)
  session:start()
  session:disconnect()

  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  local eval_err
  session:evaluate('note("bd")', { bufnr = 7 }, function(err)
    eval_err = err
  end)
  stop_status()
  stop_logs()

  test.ok(eval_err ~= nil, 'disconnected eval returns an error')
  test.eq(eval_err.code, 'session_not_ready', 'disconnected eval error code')
  test.eq(helper:count('evaluate'), 0, 'disconnected eval is not sent to the helper')
  test.eq(#logs, 1, 'disconnected eval emits one structured log')
  test.eq(logs[1].data.code, 'session_not_ready', 'disconnected eval log code')
  test.eq(logs[1].data.reason, 'eval_rejected', 'disconnected eval log reason')

  local saw_rejection = false
  for _, payload in ipairs(statuses) do
    if payload.reason == 'eval_rejected' then
      saw_rejection = true
    end
  end
  test.ok(saw_rejection, 'disconnected eval emits a rejection status')
end)

test.run('unexpected helper exit reconnects with re-handshake and reattach', function()
  local cfg = setup_config()
  local state = { granted = false }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local delays = {}
  local session = runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
    reconnect_delays = { 5, 5 },
    reconnect_scheduler = function(fn, delay)
      delays[#delays + 1] = delay
      fn()
      return nil
    end,
  })
  session:start()
  test.eq(helper:count('hello'), 1, 'initial handshake completed')
  test.eq(helper:count('connect'), 1, 'initial connect completed')

  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  helper:event('exit', { code = 1, signal = nil })
  stop_status()
  stop_logs()

  test.eq(helper:count('hello'), 2, 'reconnect performs a new handshake')
  test.eq(helper:count('connect'), 2, 'reconnect reattaches the transport')
  test.eq(session:status().state, 'ready', 'session returns to ready')
  test.eq(session:status().reconnecting, false, 'reconnect completes')
  test.eq(#delays, 1, 'one bounded delay was used')

  local saw_attempt = false
  local saw_reconnected = false
  for _, payload in ipairs(statuses) do
    if payload.reason == 'reconnect_attempt' then
      saw_attempt = true
    elseif payload.reason == 'reconnected' then
      saw_reconnected = true
    end
  end
  test.ok(saw_attempt, 'reconnect attempt status emitted')
  test.ok(saw_reconnected, 'reconnected status emitted')

  local log_reasons = {}
  for _, entry in ipairs(logs) do
    log_reasons[entry.data.reason] = true
  end
  test.ok(log_reasons.helper_exit, 'helper exit log reason emitted')
  test.ok(log_reasons.reconnect_attempt, 'reconnect attempt log reason emitted')
  test.ok(log_reasons.reconnected, 'reconnected log reason emitted')
end)

test.run('reconnect attempts are bounded', function()
  local cfg = setup_config()
  local state = { granted = false, hello_count = 0 }
  local helper = fake_runtime.new({
    auto_responder = function(envelope)
      if envelope.method == 'hello' then
        state.hello_count = state.hello_count + 1
        if state.hello_count > 1 then
          return nil, { code = 'handshake_failed', message = 'boom', retryable = true }
        end
        return vim.deepcopy(HELLO)
      end
      local responder = standard_responder(state)
      return responder(envelope)
    end,
  })
  local session = runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
    reconnect_delays = { 5, 5, 5 },
    reconnect_scheduler = function(fn)
      fn()
      return nil
    end,
  })
  session:start()

  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  helper:event('exit', { code = 1 })
  stop_status()
  stop_logs()

  test.eq(state.hello_count, 4, 'initial handshake plus three bounded retries')
  test.eq(session:status().state, 'error', 'exhausted reconnect enters error')
  test.eq(session:status().reconnecting, false, 'reconnect is no longer active')

  local saw_exhausted = false
  for _, payload in ipairs(statuses) do
    if payload.reason == 'reconnect_exhausted' then
      saw_exhausted = true
    end
  end
  test.ok(saw_exhausted, 'reconnect exhaustion emits a status reason')

  local saw_retry_log = false
  local saw_exhausted_log = false
  for _, entry in ipairs(logs) do
    if entry.data.reason == 'reconnect_retry' then
      saw_retry_log = true
    elseif entry.data.reason == 'reconnect_exhausted' then
      saw_exhausted_log = true
    end
  end
  test.ok(saw_retry_log, 'reconnect retry log reason emitted')
  test.ok(saw_exhausted_log, 'reconnect exhaustion log reason emitted')
end)

test.run('an explicit disconnect suppresses reconnect after helper exit', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
    reconnect_scheduler = function(fn)
      fn()
      return nil
    end,
  })
  session:start()
  session:disconnect()
  local hello_count = helper:count('hello')

  helper:event('exit', { code = 1 })

  test.eq(helper:count('hello'), hello_count, 'intentional disconnect does not trigger reconnect')
  test.eq(session:status().state, 'disconnected', 'session stays disconnected')
end)

test.run('audio evaluation requires explicit consent', function()
  local cfg = setup_config()
  local state = { granted = false }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local session = new_session(helper, cfg)

  local started
  session:start(function(err)
    started = err
  end)
  test.eq(started, nil, 'start succeeds')

  local eval_err
  session:evaluate('note("bd sd")', {
    bufnr = 42,
    scope = 'buffer',
    autostart = true,
    should_hush = true,
  }, function(err)
    eval_err = err
  end)
  test.ok(eval_err ~= nil, 'audio start is refused')
  test.eq(eval_err.code, 'autoplay_consent_required', 'consent error code')
  test.eq(session:status().state, 'ready', 'session remains ready after denial')

  local grant_statuses, stop_grant_status = capture('StrdlStatusChanged')
  local grant_logs, stop_grant_logs = capture('StrdlLog')
  local grant_err, grant_result
  session:grant_autoplay(function(err, result)
    grant_err = err
    grant_result = result
  end)
  stop_grant_status()
  stop_grant_logs()
  test.eq(grant_err, nil, 'grant succeeds')
  test.eq(grant_result.granted, true, 'grant result')
  test.eq(session:status().consent, 'granted', 'session consent state')
  test.eq(#grant_logs, 1, 'grant emits one structured log')
  test.eq(grant_logs[1].data.reason, 'consent_granted', 'grant log reason')

  local saw_grant = false
  for _, payload in ipairs(grant_statuses) do
    if payload.reason == 'consent_granted' then
      saw_grant = true
    end
  end
  test.ok(saw_grant, 'grant emits a reason-bearing status')

  local second_err, eval_result
  session:evaluate('note("bd sd")', {
    bufnr = 42,
    scope = 'buffer',
    autostart = true,
    should_hush = true,
  }, function(err, result)
    second_err = err
    eval_result = result
  end)
  test.eq(second_err, nil, 'evaluation succeeds after grant')
  test.eq(eval_result.ok, true, 'evaluation result')
  test.eq(helper:last('evaluate').params.meta.bufnr, 42, 'explicit bufnr is forwarded')
  test.eq(helper:count('consent'), 1, 'consent request is explicit')
end)

test.run('prompt mode asks once and grants per session', function()
  local cfg = setup_config({ runtime = { engine = { autoplay_gesture = 'prompt' } } })
  local state = { granted = false }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local prompt_calls = 0
  local session = runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
    autoplay_prompt = function(callback)
      prompt_calls = prompt_calls + 1
      callback(true)
    end,
  })
  session:start()

  local first_err
  session:evaluate('note("bd")', { bufnr = 42, autostart = true }, function(err)
    first_err = err
  end)
  test.eq(first_err, nil, 'prompted eval succeeds')
  test.eq(prompt_calls, 1, 'prompt is shown once')
  test.eq(helper:count('consent'), 1, 'prompt leads to an explicit grant')
  test.eq(session:status().consent, 'granted', 'consent is granted for the session')

  local second_err
  session:evaluate('note("sd")', { bufnr = 42, autostart = true }, function(err)
    second_err = err
  end)
  test.eq(second_err, nil, 'later audio eval succeeds without another prompt')
  test.eq(prompt_calls, 1, 'prompt is not repeated')
  test.eq(helper:count('evaluate'), 2, 'both evals reached the helper')
end)

test.run('declining the autoplay prompt refuses audio evaluation', function()
  local cfg = setup_config({ runtime = { engine = { autoplay_gesture = 'prompt' } } })
  local state = { granted = false }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local prompt_calls = 0
  local session = runtime.setup({
    config = cfg,
    transport_factory = function()
      return helper.transport
    end,
    autoplay_prompt = function(callback)
      prompt_calls = prompt_calls + 1
      callback(false)
    end,
  })
  session:start()

  local statuses, stop_status = capture('StrdlStatusChanged')
  local logs, stop_logs = capture('StrdlLog')
  local eval_err
  session:evaluate('note("bd")', { bufnr = 42, autostart = true }, function(err)
    eval_err = err
  end)
  stop_status()
  stop_logs()

  test.ok(eval_err ~= nil, 'declined prompt refuses evaluation')
  test.eq(eval_err.code, 'autoplay_consent_required', 'declined prompt error code')
  test.eq(prompt_calls, 1, 'prompt was shown')
  test.eq(helper:count('consent'), 0, 'no grant request after decline')
  test.eq(helper:count('evaluate'), 0, 'no audio evaluation after decline')
  test.eq(session:status().consent, 'not granted', 'consent remains ungranted')
  test.eq(#logs, 1, 'declined consent emits one structured log')
  test.eq(logs[1].data.reason, 'consent_denied', 'declined consent log reason')

  local saw_denial = false
  for _, payload in ipairs(statuses) do
    if payload.reason == 'consent_denied' then
      saw_denial = true
    end
  end
  test.ok(saw_denial, 'declined consent emits a reason-bearing status')
end)

test.run('disconnect preserves helper and quit reaps it', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = new_session(helper, cfg)

  session:start()
  session:disconnect()
  test.eq(session:status().state, 'disconnected', 'transport detached')
  test.eq(helper.close_count, 0, 'disconnect does not kill the helper')

  session:quit()
  test.eq(session:status().state, 'absent', 'quit reaches absent')
  test.ok(helper:is_closed(), 'quit closes the helper transport')
end)

test.run('ensure_session replaces a closed session so it can start again', function()
  local cfg = setup_config()
  local name = 'restart-after-quit'
  --- Build a minimal custom provider for session-replacement checks.
  --
  -- Exposes only event subscription and quit so a session can be torn down
  -- and replaced without a helper.
  ---@return table Provider stub with `subscribe_events` and `quit`.
  ---@private
  local function provider()
    return {
      subscribe_events = function() return function() end end,
      quit = function(_, callback) callback(nil, {}) end,
    }
  end
  local first = runtime.ensure_session(name, { config = cfg, provider = provider() })
  first:quit()
  test.eq(first.closed, true, 'quit closes the first session')
  local second = runtime.ensure_session(name, { config = cfg, provider = provider() })
  test.ok(second ~= first, 'a closed session is not reused')
  test.eq(second.closed, false, 'the replacement session is usable')
  test.eq(runtime.instance(name), second, 'the replacement is registered under the same name')
end)

test.run('VimLeavePre quits an owned runtime', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({ auto_responder = standard_responder({ granted = false }) })
  local session = new_session(helper, cfg)

  session:start()
  test.eq(session:status().state, 'ready', 'session started')
  vim.api.nvim_exec_autocmds('VimLeavePre', {})
  test.eq(session:status().state, 'absent', 'VimLeavePre cleanup transitions to absent')
  test.ok(helper:is_closed(), 'VimLeavePre closes the helper transport')
end)

test.run('latest eval coalescing supersedes older requests', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({
    auto_responder = function(envelope)
      if envelope.method == 'hello' then
        return vim.deepcopy(HELLO)
      elseif envelope.method == 'connect' then
        return { state = 'ready' }
      elseif envelope.method == 'consent' then
        return { granted = true, scope = 'session' }
      elseif envelope.method == 'evaluate' then
        return nil
      elseif envelope.method == 'quit' then
        return { state = 'absent' }
      end
      return {}
    end,
  })
  local session = new_session(helper, cfg)
  session:start()
  session:grant_autoplay()

  local first_err
  session:evaluate('first', { bufnr = 1, autostart = false }, function(err)
    first_err = err
  end)
  local second_err, second_result
  session:evaluate('second', { bufnr = 2, autostart = false }, function(err, result)
    second_err = err
    second_result = result
  end)

  test.ok(first_err ~= nil, 'older eval is cancelled')
  test.eq(first_err.code, 'eval_superseded', 'superseded error code')
  test.eq(session:status().pending_eval, true, 'newest eval is pending')
  test.eq(helper:count('evaluate'), 1, 'only one eval is in flight')

  local first_id = helper:last('evaluate').id
  helper:respond(first_id, { ok = true, latency_ms = 1 })
  test.eq(helper:count('evaluate'), 2, 'pending eval starts after in-flight completes')
  test.eq(helper:last('evaluate').params.code, 'second', 'newest code is sent')

  local second_id = helper:last('evaluate').id
  helper:respond(second_id, { ok = true, latency_ms = 1 })
  test.eq(second_err, nil, 'newest eval succeeds')
  test.eq(second_result.ok, true, 'newest eval result')
  test.eq(session:status().state, 'ready', 'session returns to ready')
end)

test.run('a burst of evals notifies each superseded callback once', function()
  local cfg = setup_config()
  local helper = fake_runtime.new({
    auto_responder = function(envelope)
      if envelope.method == 'hello' then
        return vim.deepcopy(HELLO)
      elseif envelope.method == 'connect' then
        return { state = 'ready' }
      elseif envelope.method == 'evaluate' then
        return nil
      elseif envelope.method == 'quit' then
        return { state = 'absent' }
      end
      return {}
    end,
  })
  local session = new_session(helper, cfg)
  session:start()

  local first_calls = 0
  session:evaluate('first', { bufnr = 1 }, function()
    first_calls = first_calls + 1
  end)
  local second_calls = 0
  session:evaluate('second', { bufnr = 2 }, function()
    second_calls = second_calls + 1
  end)
  local third_err, third_result
  session:evaluate('third', { bufnr = 3 }, function(err, result)
    third_err = err
    third_result = result
  end)

  test.eq(first_calls, 1, 'in-flight eval is superseded once')
  test.eq(second_calls, 1, 'queued eval is superseded once')
  test.eq(helper:count('evaluate'), 1, 'only the first eval reached the helper')
  test.eq(helper:last('evaluate').params.code, 'first', 'in-flight code is unchanged')

  helper:respond(helper:last('evaluate').id, { ok = true })
  test.eq(first_calls, 1, 'late first response does not re-enter its callback')
  test.eq(helper:count('evaluate'), 2, 'latest eval starts after in-flight completes')
  test.eq(helper:last('evaluate').params.code, 'third', 'stale queued eval was skipped')

  helper:respond(helper:last('evaluate').id, { ok = true })
  test.eq(third_err, nil, 'latest eval succeeds')
  test.eq(third_result.ok, true, 'latest result is returned')
end)

test.run('evalError emits one runtime error and one structured log', function()
  local cfg = setup_config()
  local helper
  helper = fake_runtime.new({
    auto_responder = function(envelope, peer)
      if envelope.method == 'hello' then
        return vim.deepcopy(HELLO)
      elseif envelope.method == 'connect' then
        return { state = 'ready' }
      elseif envelope.method == 'evaluate' then
        peer:event('eval_error', { message = 'boom', code = 'eval_error', session = 'default' })
        return nil, { code = 'eval_error', message = 'boom', retryable = false }
      elseif envelope.method == 'quit' then
        return { state = 'absent' }
      end
      return {}
    end,
  })
  local session = new_session(helper, cfg)
  session:start()

  local runtime_errors, stop_errors = capture('StrdlRuntimeError')
  local logs, stop_logs = capture('StrdlLog')
  local eval_err
  session:evaluate('note("oops")', { bufnr = 9, autostart = false }, function(err)
    eval_err = err
  end)
  stop_errors()
  stop_logs()

  test.ok(eval_err ~= nil, 'evaluation error returned')
  test.eq(eval_err.code, 'eval_error', 'eval error code')
  test.eq(#runtime_errors, 1, 'one StrdlRuntimeError')
  test.eq(#logs, 1, 'one StrdlLog')
  test.eq(runtime_errors[1].message, 'boom', 'runtime error payload')
  test.eq(logs[1].level, 'error', 'structured log level')
end)

test.run('disabled runtime is a first-class noop mode', function()
  local cfg = setup_config({ runtime = { enable = false } })
  local session = runtime.setup({ config = cfg })
  test.eq(session.provider.name, 'noop', 'disabled runtime uses noop provider')

  local start_err
  session:start(function(err)
    start_err = err
  end)
  test.eq(start_err, nil, 'noop start succeeds')
  test.eq(session:status().state, 'ready', 'noop reaches ready')

  local eval_err, result
  session:evaluate('note("bd")', { bufnr = 3 }, function(err, eval_result)
    eval_err = err
    result = eval_result
  end)
  test.eq(eval_err, nil, 'noop eval succeeds')
  test.eq(result.skipped, true, 'noop eval is explicitly skipped')
end)

test.run('custom provider adapter delegates lifecycle calls', function()
  local adapter = {
    name = 'custom',
    hello = function(callback) callback(nil, vim.deepcopy(HELLO)) end,
    consent = function(opts, callback) callback(nil, { granted = opts.autoplay, scope = 'session' }) end,
    connect = function(_, callback) callback(nil, { state = 'attached' }) end,
    disconnect = function(callback) callback(nil, { state = 'disconnected' }) end,
    evaluate = function(_, _, callback) callback(nil, { ok = true, custom = true }) end,
    stop = function(callback) callback(nil, {}) end,
    pause = function(callback) callback(nil, {}) end,
    hush = function(callback) callback(nil, {}) end,
    tempo = function(_, callback) callback(nil, {}) end,
    mute = function(_, callback) callback(nil, {}) end,
    logs = function(callback) callback(nil, { entries = {} }) end,
    status = function() return { state = 'custom' } end,
    subscribe_events = function() return function() end end,
    quit = function(callback) callback(nil, { state = 'absent' }) end,
  }
  local cfg = setup_config({ runtime = { provider = 'custom', adapter = adapter } })
  local session = runtime.setup({ config = cfg, adapter = adapter })

  local start_err
  session:start(function(err)
    start_err = err
  end)
  test.eq(start_err, nil, 'custom start succeeds')
  test.eq(session:status().state, 'ready', 'custom session reaches ready')

  local eval_err, result
  session:evaluate('note("bd")', { bufnr = 11 }, function(err, eval_result)
    eval_err = err
    result = eval_result
  end)
  test.eq(eval_err, nil, 'custom eval succeeds')
  test.eq(result.custom, true, 'custom adapter response used')
end)

test.run('public runtime API and commands are wired', function()
  local strdl = require('strdl')
  test.ok(strdl.setup({ config_version = 1, runtime = { enable = false } }) ~= false, 'strdl setup succeeds')

  for _, name in ipairs({ 'start', 'quit', 'connect', 'disconnect', 'grant_autoplay', 'status', 'sessions' }) do
    test.eq(type(strdl[name]), 'function', name .. ' API exists')
  end

  local commands = vim.api.nvim_get_commands({})
  for _, name in ipairs({ 'StrdlStart', 'StrdlQuit', 'StrdlConnect', 'StrdlDisconnect', 'StrdlEnableAudio' }) do
    test.ok(commands[name] ~= nil, name .. ' command exists')
  end
  test.eq(type(strdl.status()), 'table', 'status returns a table')
end)

test.run('helper stdout accumulator is bounded against oversized chunks', function()
  local fh = assert(io.open(root .. '/lua/strdl/runtime/headless.lua', 'r'))
  local source = fh:read('*a')
  fh:close()
  test.ok(source:find('MAX_OUTPUT_BUFFER = 8 %* 1024 %* 1024', 1, false) ~= nil,
    'a bounded stdout accumulator constant exists')
  test.ok(source:find('dropped oversized helper stdout chunk', 1, true) ~= nil,
    'overflow is reported rather than silently buffered')
end)

test.run('slider and audio device controls use real provider methods', function()
  local cfg = setup_config()
  local state = { granted = true }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  local session = new_session(helper, cfg)

  local start_err
  session:start(function(err)
    start_err = err
  end)
  test.eq(start_err, nil, 'start succeeds')

  local slider_err
  session:set_slider('slider_buf_10', 0.9, function(err)
    slider_err = err
  end)
  test.eq(slider_err, nil, 'slider.set succeeds instead of provider_method_unavailable')
  local slider = helper:find('slider.set')
  test.ok(slider ~= nil, 'slider.set request reached the helper')
  test.eq(slider.params.id, 'slider_buf_10', 'slider id is forwarded')
  test.eq(slider.params.value, 0.9, 'slider value is forwarded')

  local capture_err, devices_err
  session:grant_audio_capture(function(err)
    capture_err = err
  end)
  session:audio_devices(function(err)
    devices_err = err
  end)
  test.eq(capture_err, nil, 'audio.capture_consent succeeds')
  test.eq(devices_err, nil, 'audio.devices succeeds')
  local capture = helper:find('audio.capture_consent')
  test.ok(capture ~= nil, 'capture consent reached the helper')
  test.eq(type(capture.params.grant), 'boolean',
    'capture consent sends the boolean required by the helper dispatcher')
  test.eq(capture.params.grant, true, 'capture consent grants explicitly')
  test.ok(helper:find('audio.devices') ~= nil, 'audio device enumeration reached the helper')
  session:quit()
end)

test.finish()
