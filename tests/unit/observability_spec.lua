--- Deterministic unit spec for the observability layer.
--
-- Covers fast-context deferral, versioned event schemas, redacted structured
-- logs, advisory-only performance snapshots, control ordering and barriers,
-- bounded event backpressure, and the status/health report schemas. All
-- providers are fakes; the spec emits no telemetry and needs no real helper.
---@module 'tests.unit.observability_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local events = require('strdl.events')
local ui = require('strdl.ui')
local log = require('strdl.log')
local perf = require('strdl.perf')
local status = require('strdl.status')
local health_report = require('strdl.health_report')
local eval_module = require('strdl.eval')


--- Apply a `config_version = 1` setup with optional overrides and assert it.
--
-- Merges `overrides` into the root options, requires setup to succeed and
-- returns the resolved configuration for the subsystems under test.
---@param overrides table|nil Root-level config keys to override.
---@return table The resolved, validated configuration.
---@private
local function setup_config(overrides)
  local options = { config_version = 1 }
  if overrides then
    for key, value in pairs(overrides) do
      options[key] = value
    end
  end
  local ok, cfg = config.setup(options)
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  return cfg
end

--- Build a runtime provider whose methods never call their callbacks.
--
-- Implements the provider surface with no-op methods and an event subscription
-- returning a no-op unsubscribe, letting tests inspect queued controls and
-- in-flight evaluation without a real helper.
---@return table A deferred runtime provider.
---@private
local function make_deferred_provider()
  local provider = { name = 'deferred' }
  for _, name in ipairs({
    'hello', 'connect', 'disconnect', 'quit', 'evaluate', 'stop', 'pause',
    'hush', 'tempo', 'mute', 'logs',
  }) do
    provider[name] = function() end
  end
  provider.subscribe_events = function()
    return function() end
  end
  provider.status = function()
    return {}
  end
  return provider
end

test.run('events and UI work from a fast context are deferred safely', function()
  config.setup({ config_version = 1 })
  local original_in_fast_event = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  rawset(vim, 'in_fast_event', function()
    return true
  end)
  rawset(vim, 'schedule', function(fn)
    scheduled[#scheduled + 1] = fn
  end)

  local payload = events.emit('StrdlLog', {
    level = 'info',
    message = 'from fast context',
    session = 'default',
    time = 1,
  })
  ui.clear_eval(1)
  ui.mark_eval(1, { start_row = 0, end_row = 0 })

  vim.in_fast_event = original_in_fast_event
  vim.schedule = original_schedule

  test.eq(#scheduled, 3, 'fast-context emission and UI work are scheduled')
  test.eq(payload.event, 'StrdlLog', 'scheduled emission still returns its payload')
  for _, fn in ipairs(scheduled) do
    local ok = pcall(fn)
    test.eq(ok, true, 'deferred callback does not raise')
  end
end)

test.run('event schemas are stable and emitted payloads validate', function()
  perf.reset()
  local schema = events.schema('StrdlLog')
  schema = assert(schema, 'schema is available')
  test.eq(schema.version, 'strdl/1', 'schemas use the protocol version')
  test.ok(events.schema('StrdlEvalPre') ~= nil, 'eval pre schema is registered')
  test.ok(events.schema('StrdlEvalPost') ~= nil, 'eval post schema is registered')
  test.ok(events.schema('StrdlRuntimeError') ~= nil, 'runtime error schema is registered')
  test.ok(events.schema('StrdlStatusChanged') ~= nil, 'status schema is registered')

  local payload = events.emit('StrdlStatusChanged', {
    component = 'runtime',
    state = 'ready',
    previous = 'starting',
    session = 'default',
    provider = 'noop',
  })
  local ok, missing = events.validate('StrdlStatusChanged', payload)
  test.ok(ok, 'emitted status payload validates: ' .. table.concat(missing, ', '))
  test.eq(payload.version, 'strdl/1', 'payload carries the protocol version')
  test.eq(payload.event, 'StrdlStatusChanged', 'payload carries its event name')
end)

test.run('structured logs redact composition and binary payloads by default', function()
  log.reset()
  local cfg = setup_config({ debug = { enable = false, include_code = false } })
  local composition = 'note("bd")\nstack(note("hh"))'
  local entry = log.make({
    level = 'error',
    message = 'evaluation failed for ' .. composition,
    data = {
      code = 'eval_error',
      composition = composition,
      base64 = string.rep('A', 96),
    },
  }, cfg)

  entry = assert(entry, 'entry is available')
  test.eq(entry.level, 'error', 'log level is preserved')
  entry = assert(entry, 'entry is available')
  test.ok(entry.message:find('redacted', 1, true) ~= nil, 'message text is redacted')
  entry = assert(entry, 'entry is available')
  test.eq(entry.data.code, 'eval_error', 'short error codes are preserved')
  entry = assert(entry, 'entry is available')
  test.ok(entry.data.composition:find('redacted', 1, true) ~= nil, 'composition is redacted')
  entry = assert(entry, 'entry is available')
  test.ok(entry.data.base64:find('redacted', 1, true) ~= nil, 'base64 payload is redacted')
  test.eq(log.stats().warnings, 0, 'default logging emits no include_code warning')
end)

test.run('include_code is explicit, warned once, and never exposes frames', function()
  log.reset()
  local cfg = setup_config({ debug = { enable = true, include_code = true } })
  local composition = 'note("bd")\nstack(note("hh"))'
  local entry = log.make({
    level = 'warn',
    message = 'debug composition',
    data = { composition = composition, png = string.rep('B', 96) },
  }, cfg)

  entry = assert(entry, 'entry is available')
  test.eq(entry.data.composition, composition, 'explicit opt-in preserves composition text')
  entry = assert(entry, 'entry is available')
  test.ok(entry.data.png:find('redacted', 1, true) ~= nil, 'binary frames stay redacted')
  test.eq(log.stats().warnings, 1, 'include_code warns once')
  log.make({ level = 'info', message = 'second' }, cfg)
  test.eq(log.stats().warnings, 1, 'include_code warning is not repeated')
end)

test.run('debug levels filter records before emission', function()
  log.reset()
  local cfg = setup_config({ debug = { enable = false, level = 'info', include_code = false } })
  test.eq(log.make({ level = 'debug', message = 'hidden' }, cfg), nil, 'debug records are suppressed by default')
  test.ok(log.make({ level = 'info', message = 'visible' }, cfg) ~= nil, 'info records are kept')
  test.eq(log.make({ level = 'info', message = 'filtered' }, {
    debug = { enable = false, level = 'warn', include_code = false },
  }), nil, 'debug.level filters below-threshold records')

  local enabled = setup_config({ debug = { enable = true, level = 'debug', include_code = false } })
  test.ok(log.make({ level = 'debug', message = 'visible' }, enabled) ~= nil, 'explicit debug mode keeps debug records')
  test.eq(log.stats().suppressed, 2, 'suppressed records are counted')
end)

test.run('eval and frame metrics are advisory and observable', function()
  perf.reset()
  local cfg = setup_config()
  eval_module.setup(cfg)
  local helper = require('tests.harness.fake_runtime').new({
    auto_responder = function(envelope)
      if envelope.method == 'hello' then
        return {
          helper_version = 'fake',
          protocol_version = 'strdl/1',
          strudel_packages = {},
          chromium_version = 'fake',
          capabilities = {},
        }
      end
      if envelope.method == 'connect' then
        return { state = 'ready' }
      end
      if envelope.method == 'consent' then
        return { granted = true }
      end
      if envelope.method == 'evaluate' then
        return { ok = true }
      end
      return {}
    end,
  })
  runtime.setup({
    config = cfg,
    provider = 'headless',
    transport_factory = function()
      return helper.transport
    end,
  })
  local session = runtime.instance()
  session = assert(session, 'session is available')
  session:start()
  session = assert(session, 'session is available')
  session:grant_autoplay()

  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { 'note("bd")' })
  local eval_err
  eval_module.eval({ bufnr = bufnr }, function(err)
    eval_err = err
  end)
  test.eq(eval_err, nil, 'evaluation succeeds: ' .. tostring(eval_err and (eval_err.code or eval_err.message)))

  local snapshot = perf.snapshot({ history = eval_module.history({}) })
  test.eq(snapshot.complete, true, 'perf report is complete')
  test.eq(snapshot.advisory, true, 'perf budgets remain advisory')
  test.eq(snapshot.telemetry, false, 'perf report emits no telemetry')
  test.eq(snapshot.counters.eval.triggered, 1, 'eval trigger is counted')
  test.eq(snapshot.counters.eval.completed, 1, 'eval completion is counted')
  test.eq(snapshot.budgets.eval_ms, 16, 'eval budget is reported')
  test.eq(snapshot.budgets.frame_ms, 4, 'frame budget is reported')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('control ordering preempts queued work', function()
  perf.reset()
  local cfg = setup_config()
  local session = runtime.new({ provider = make_deferred_provider(), config = cfg })

  session:control('tempo', { 120 }, function() end)
  session:control('logs', {}, function() end)
  session:control('pause', {}, function() end)
  test.eq(session.control_queue[1].method, 'pause', 'pause preempts default-priority controls')
  test.eq(session.control_queue[2].method, 'logs', 'same-priority controls keep insertion order')
  test.eq(perf.snapshot({}).counters.controls.queued, 3, 'queued controls are counted')
end)

test.run('stop cancels an in-flight evaluation', function()
  perf.reset()
  local cfg = setup_config()
  local session = runtime.new({ provider = make_deferred_provider(), config = cfg })
  session.state = 'ready'

  local cancel_err
  session:evaluate('note("bd")', { bufnr = 9, autostart = false }, function(err)
    cancel_err = err
  end)
  test.eq(session:status().evaluating, true, 'evaluation is in flight')
  session:stop(function() end)
  test.ok(cancel_err ~= nil, 'stop cancels the in-flight evaluation')
  test.eq(cancel_err.code, 'eval_cancelled', 'cancellation uses a stable error code')
  test.eq(perf.snapshot({}).counters.eval.cancelled, 1, 'cancellation is counted')
end)

test.run('panic uses one highest-priority barrier and blocks new evals', function()
  perf.reset()
  local cfg = setup_config()
  local session = runtime.new({ provider = make_deferred_provider(), config = cfg })
  session.state = 'ready'

  session:control('tempo', { 120 }, function() end)
  session:control('logs', {}, function() end)
  local panic_ok
  session:panic(function(ok)
    panic_ok = ok
  end)

  test.eq(session.control_queue[1].method, 'mute', 'panic mutes before pending controls')
  test.eq(session.control_queue[2].method, 'stop', 'panic stops next')
  test.eq(session.control_queue[3].method, 'hush', 'panic hushes last')
  test.eq(session.control_barrier, 3, 'panic raises a barrier for all its controls')

  local eval_err
  session:evaluate('note("bd")', { bufnr = 9, autostart = false }, function(err)
    eval_err = err
  end)
  test.ok(eval_err ~= nil, 'evaluation is refused while panic is pending')
  test.eq(eval_err.code, 'eval_cancelled', 'barrier uses a stable cancellation code')
  test.eq(panic_ok, nil, 'panic callback waits for all three controls')
end)

test.run('provider event backpressure drops the oldest queued event', function()
  perf.reset()
  local cfg = setup_config()
  local provider = require('strdl.runtime.noop').new()
  local emit
  provider.subscribe_events = function(handler)
    emit = handler
    return function()
      emit = nil
    end
  end
  local session = runtime.new({ provider = provider, config = cfg })

  local fired = false
  session:subscribe_events(function()
    if fired then
      return
    end
    fired = true
    for index = 1, 70 do
      emit({ type = 'status', params = { seq = index } })
    end
  end)
  emit({ type = 'status', params = { seq = 0 } })

  local snapshot = perf.snapshot({})
  test.ok(snapshot.counters.events.received >= 71, 'all provider events are received')
  test.ok(snapshot.counters.events.dropped > 0, 'bounded queue drops oldest events')
  test.eq(session:status().event_queue_depth, 0, 'event queue drains synchronously')
end)

test.run('status and health report expose documented schemas', function()
  perf.reset()
  local cfg = setup_config()
  local session = runtime.new({ provider = make_deferred_provider(), config = cfg })
  local value = status.build({
    config = cfg,
    session = session,
    auto_eval = true,
    muted = true,
    history_count = 2,
  })

  local schema = status.schema()
  for _, key in ipairs(schema.required) do
    test.ok(value[key] ~= nil, 'status field ' .. key .. ' is present')
  end
  test.eq(value.version, 'strdl/1', 'status uses the protocol version')
  test.eq(value.auto_eval, true, 'status reports auto-eval state')
  test.eq(value.history_count, 2, 'status reports history depth')

  local encoded, err = health_report.json()
  test.eq(err, nil, 'health report encodes to JSON: ' .. tostring(err))
  local decoded = assert(vim.json.decode(encoded), 'health report JSON decodes')
  test.eq(decoded.schema, 'strdl/health_report/1', 'health report schema is stable')
  test.eq(decoded.telemetry, false, 'health report records no telemetry')
  test.eq(decoded.perf.complete, true, 'health report includes perf counters')
  test.ok(decoded.event_schemas.StrdlLog ~= nil, 'health report includes event schemas')
  test.eq(decoded.status_schema.version, 'strdl/1', 'health report includes status schema')
end)

test.finish()
