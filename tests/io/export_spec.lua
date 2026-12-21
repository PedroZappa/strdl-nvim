--- Unit specs for export defaults, consent gates and audio knobs.
--
-- Covers explicit I/O and audio configuration defaults and validation,
-- disabled exports that never reach the helper, WAV/PNG/event exports through
-- the shared gate, local path boundaries via `tests.harness.export_sink`, and
-- forwarding of audio knobs in the handshake and connect envelopes. The spec
-- is deterministic and local: it uses a fake helper and temp-path sinks, with
-- no real export, browser, network or file side effects outside those paths.
---@module 'tests.io.export_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local fake_runtime = require('tests.harness.fake_runtime')
local export_sink = require('tests.harness.export_sink')

local HELLO = {
  helper_version = 'fake-helper',
  protocol_version = 'strdl/1',
  strudel_packages = { ['@strudel/web'] = 'fake', ['@strudel/repl'] = 'fake' },
  chromium_version = 'fake-chromium',
  capabilities = { osc = true, midi = true, export = { 'wav', 'png', 'events' } },
}

--- Build a validated configuration from test overrides.
--
-- Fills a default `runtime.timeout_ms` so the fake transport never blocks, and
-- merges all non-`runtime` keys unchanged.
---@param overrides table|nil Partial config overrides.
---@return boolean Whether validation succeeded.
---@return table The validated config on success, or a list of errors.
---@private
local function setup_config(overrides)
  overrides = overrides or {}
  local runtime_overrides = overrides.runtime or {}
  runtime_overrides.timeout_ms = runtime_overrides.timeout_ms or 1000
  local opts = { config_version = 1, runtime = runtime_overrides }
  for key, value in pairs(overrides) do
    if key ~= 'runtime' then
      opts[key] = value
    end
  end
  return config.setup(opts)
end

--- Build a stateful auto-responder emulating an export-capable helper.
--
-- Handles handshake, consent and export/IO methods; WAV bytes are written only
-- into the configured in-memory sink, so no file outside a temp path is
-- touched. Evaluation autostart is refused until consent is granted.
---@param state table Mutable state tracking consent, export counts and the sink.
---@return callback Responder invoked as `(envelope, helper)`.
---@private
local function standard_responder(state)
  return function(envelope, helper)
    local method = envelope.method
    if method == 'hello' then
      return vim.deepcopy(HELLO)
    end
    if method == 'connect' then
      return { state = 'ready', provider = 'headless', engine = 'hidden' }
    end
    if method == 'consent' then
      state.granted = envelope.params.autoplay == true
      return { granted = state.granted, scope = 'session' }
    end
    if method == 'export.wav' then
      state.wav_count = (state.wav_count or 0) + 1
      local bytes = export_sink.wav_bytes()
      if state.sink and state.write_wav then
        state.sink:write(envelope.params.path, bytes)
      end
      return { path = envelope.params.path, bytes = #bytes, audio_reinitialized = true }
    end
    if method == 'export.png' then
      return { path = envelope.params.path, bytes = 8, source = envelope.params.source }
    end
    if method == 'export.events' then
      return { path = envelope.params.path, count = 2 }
    end
    if method == 'osc.configure' or method == 'midi.configure' then
      return { applied = envelope.params }
    end
    if method == 'quit' then
      return { state = 'absent' }
    end
    if method == 'logs' then
      return { entries = {} }
    end
    if method == 'evaluate' then
      return { ok = true, latency_ms = 1 }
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

--- Load `strdl.export` or fail the current case.
---@return table The `strdl.export` module.
---@throws Error at the caller's level when the module cannot be required.
---@private
local function export_module()
  local ok, module = pcall(require, 'strdl.export')
  if not ok then
    error('strdl.export is unavailable: ' .. tostring(module), 2)
  end
  return module
end

test.run('I/O and audio defaults are explicit and validated', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'default config validates')
  test.eq(cfg.runtime.io.osc.enable, false, 'OSC defaults off')
  test.eq(cfg.runtime.io.osc.host, '127.0.0.1', 'OSC host defaults to loopback')
  test.eq(cfg.runtime.io.osc.port, 8080, 'OSC port has a documented default')
  test.eq(cfg.runtime.io.midi.enable, false, 'WebMIDI defaults off')
  test.eq(cfg.runtime.io.export.dir, '.strdl/export', 'exports use a local relative directory')
  test.eq(cfg.runtime.io.export.wav, false, 'WAV export defaults off')
  test.eq(cfg.runtime.io.export.png, false, 'PNG export defaults off')
  test.eq(cfg.runtime.io.export.events, false, 'event export defaults off')
  test.eq(cfg.runtime.audio.max_polyphony, 16, 'max polyphony has a validated default')
  test.eq(cfg.runtime.audio.multi_channel_orbits, false, 'multi-channel orbits default off')
  test.eq(cfg.runtime.audio.audio_device_name, false, 'audio device name defaults to system output')
  test.eq(cfg.runtime.audio.disable_worklets, false, 'worklets remain enabled by default')

  local invalid_ok, errors = setup_config({ runtime = { io = { osc = { port = 70000 } } } })
  test.eq(invalid_ok, false, 'invalid OSC port is rejected')
  test.ok(#errors > 0 and errors[1]:find('osc.port', 1, true), 'the port error is actionable')
end)

test.run('disabled exports never reach the helper', function()
  local sink = export_sink.new()
  local ok, cfg = setup_config({ runtime = { io = { export = { dir = sink.root } } } })
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = standard_responder({}) })
  new_session(helper, cfg)
  local export = export_module()

  local call_err
  export.wav({ path = sink:path('off.wav') }, function(err)
    call_err = err
  end)

  test.ok(call_err ~= nil, 'disabled WAV export returns an error')
  test.eq(call_err.code, 'io_disabled', 'the error names the consent gate')
  test.eq(helper:count('export.wav'), 0, 'no helper request was sent')
  sink:close()
end)

test.run('WAV export stays local and reports audio reinitialization', function()
  local sink = export_sink.new()
  local ok, cfg = setup_config({
    runtime = { io = { export = { dir = sink.root, wav = true } } },
  })
  test.eq(ok, true, 'config setup succeeds')
  local state = { sink = sink, write_wav = true }
  local helper = fake_runtime.new({ auto_responder = standard_responder(state) })
  new_session(helper, cfg)
  local export = export_module()

  local path = sink:path('set.wav')
  local call_err, result
  export.wav({ path = path }, function(err, res)
    call_err, result = err, res
  end)

  test.eq(call_err, nil, 'WAV export succeeds')
  test.eq(helper:count('export.wav'), 1, 'one export request was sent')
  test.eq(helper:find('export.wav').params.path, path, 'the explicit local path is forwarded')
  test.eq(result.audio_reinitialized, true, 'the helper reports audio reinitialization')
  local bytes = sink:read(path)
  test.eq(bytes:sub(1, 4), 'RIFF', 'the exported bytes are a WAV file')
  test.eq(bytes:sub(9, 12), 'WAVE', 'the RIFF type is WAVE')

  local outside_err
  export.wav({ path = '/tmp/outside-strdl.wav' }, function(err)
    outside_err = err
  end)
  test.ok(outside_err ~= nil, 'an outside path is refused')
  test.eq(outside_err.code, 'path_outside_export_dir', 'the refusal names the boundary')
  test.eq(helper:count('export.wav'), 1, 'the refused export never reached the helper')
  sink:close()
end)

--- Containment must follow normalized paths, not the platform separator.
test.run('export containment uses canonical separators on every platform', function()
  local original = package.config
  local sink = export_sink.new()
  local ok_setup, cfg = setup_config({ runtime = { io = { export = { dir = sink.root, wav = true } } } })
  test.eq(ok_setup, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = standard_responder({ sink = sink, write_wav = true }) })
  new_session(helper, cfg)
  local export = export_module()

  -- vim.fs.normalize emits '/' even on Windows, so reporting '\' as the
  -- platform separator must not reject a path inside the export root.
  package.config = '\\' .. original:sub(2)
  local call_err
  local ok = pcall(function()
    export.wav({ path = sink:path('separator.wav') }, function(err)
      call_err = err
    end)
  end)
  package.config = original
  assert(ok, 'export call must not throw')
  test.eq(call_err, nil, 'a normalized child path is accepted with a Windows separator report')
  sink:close()
end)

--- Symlinks inside the export root cannot redirect a write outside it.
test.run('export containment follows symlinks inside the root', function()
  local sink = export_sink.new()
  local outside = vim.fn.tempname() .. '-outside'
  vim.fn.mkdir(outside, 'p')
  local link = sink:path('link')
  -- A directory target needs the `dir` flag on Windows; without it libuv
  -- creates a file symlink whose realpath does not resolve the escape.
  local linked = vim.uv.fs_symlink(outside, link, { dir = true })
  if not linked then
    print('SKIP: symlink fixture unavailable; export containment not checked')
    vim.fn.delete(outside, 'rf')
    sink:close()
    return
  end
  local ok, cfg = setup_config({ runtime = { io = { export = { dir = sink.root, wav = true } } } })
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = standard_responder({ sink = sink, write_wav = true }) })
  new_session(helper, cfg)
  local export = export_module()

  local escaped
  export.wav({ path = vim.fs.joinpath(link, 'escaped.wav') }, function(err)
    escaped = err
  end)
  test.ok(escaped ~= nil, 'a symlink out of the root is refused')
  test.eq(escaped.code, 'path_outside_export_dir', 'the refusal names the boundary')
  test.eq(helper:count('export.wav'), 0, 'the refused export never reached the helper')
  test.eq(vim.fn.filereadable(vim.fs.joinpath(outside, 'escaped.wav')), 0, 'nothing was written outside the root')

  local inner = sink:path('inner')
  vim.fn.mkdir(inner, 'p')
  local inner_link = sink:path('inner-link')
  local inner_linked = vim.uv.fs_symlink(inner, inner_link, { dir = true })
  test.ok(inner_linked, 'an in-root symlink was created')
  local allowed_err
  export.wav({ path = vim.fs.joinpath(inner_link, 'allowed.wav') }, function(err)
    allowed_err = err
  end)
  test.eq(allowed_err, nil, 'an in-root symlink still permits an export')

  vim.fn.delete(link)
  vim.fn.delete(inner_link)
  vim.fn.delete(outside, 'rf')
  sink:close()
end)

test.run('PNG and event exports use the shared I/O gate', function()
  local sink = export_sink.new()
  local ok, cfg = setup_config({
    runtime = { io = { export = { dir = sink.root, png = true, events = true } } },
  })
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = standard_responder({}) })
  new_session(helper, cfg)
  local export = export_module()

  local png_err, png_result
  export.png({ path = sink:path('draw.png'), source = 'draw' }, function(err, res)
    png_err, png_result = err, res
  end)
  test.eq(png_err, nil, 'PNG export succeeds')
  test.eq(helper:find('export.png').params.source, 'draw', 'the draw source is forwarded')
  test.eq(png_result.source, 'draw', 'the result keeps the source tag')

  local hydra_err, hydra_result
  export.png({
    path = sink:path('hydra.png'), source = 'hydra', window = 'strdl://visual/hydra',
  }, function(err, res)
    hydra_err, hydra_result = err, res
  end)
  test.eq(hydra_err, nil, 'Hydra PNG export succeeds')
  test.eq(helper:last('export.png').params.source, 'hydra', 'the hydra source is forwarded')
  test.eq(helper:last('export.png').params.window, 'strdl://visual/hydra',
    'the hydra window is forwarded')
  test.eq(hydra_result.source, 'hydra', 'the result keeps the hydra source tag')

  local events_err, events_result
  export.events({ path = sink:path('events.jsonl') }, function(err, res)
    events_err, events_result = err, res
  end)
  test.eq(events_err, nil, 'event-log export succeeds')
  test.eq(events_result.count, 2, 'the export reports the redacted event count')
  sink:close()
end)

test.run('audio knobs are forwarded in handshake and connect', function()
  local sink = export_sink.new()
  local ok, cfg = setup_config({
    runtime = {
      audio = {
        max_polyphony = 24,
        multi_channel_orbits = true,
        audio_device_name = 'BuiltIn',
        disable_worklets = true,
      },
    },
  })
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = standard_responder({}) })
  local session = new_session(helper, cfg)
  session:start(function(err)
    test.eq(err, nil, 'start succeeds with audio knobs configured')
  end)

  local hello = helper:find('hello')
  test.ok(hello ~= nil, 'hello was sent')
  test.eq(hello.params.engine.max_polyphony, 24, 'polyphony is in the handshake')
  test.eq(hello.params.engine.multi_channel_orbits, true, 'orbit mode is in the handshake')
  test.eq(hello.params.engine.audio_device_name, 'BuiltIn', 'device name is in the handshake')
  test.eq(hello.params.engine.disable_worklets, true, 'worklet switch is in the handshake')
  test.eq(hello.params.io.export.wav, false, 'the export gate is in the handshake')
  test.eq(hello.params.io.osc.port, 8080, 'OSC settings are in the handshake')

  local connect_err
  session:connect(function(err)
    connect_err = err
  end)
  test.eq(connect_err, nil, 'connect succeeds with I/O settings configured')
  local connect = helper:last('connect')
  test.ok(connect ~= nil, 'connect was sent')
  test.eq(connect.params.io.export.dir, cfg.runtime.io.export.dir, 'the export dir is forwarded on connect')
  test.eq(connect.params.io.midi.enable, false, 'the MIDI gate is forwarded on connect')
  session:quit()
  sink:close()
end)

test.run('audio knobs are ignored safely by providers without audio support', function()
  local adapter = {
    name = 'custom',
    hello = function(callback) callback(nil, vim.deepcopy(HELLO)) end,
    consent = function(_, callback) callback(nil, { granted = false }) end,
    connect = function(_, callback) callback(nil, { state = 'attached' }) end,
    disconnect = function(callback) callback(nil, { state = 'disconnected' }) end,
    evaluate = function(_, _, callback) callback(nil, { ok = true }) end,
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
  local ok, cfg = setup_config({
    runtime = {
      provider = 'custom',
      adapter = adapter,
      audio = { max_polyphony = 24, disable_worklets = true },
    },
  })
  test.eq(ok, true, 'custom config with audio knobs validates')
  local session = runtime.setup({ config = cfg, adapter = adapter })
  local start_err
  session:start(function(err)
    start_err = err
  end)
  test.eq(start_err, nil, 'a provider without audio support starts safely')
  session:quit()

  local noop_ok, noop_cfg = setup_config({
    runtime = { enable = false, audio = { max_polyphony = 24 } },
  })
  test.eq(noop_ok, true, 'noop config with audio knobs validates')
  local noop_session = runtime.setup({ config = noop_cfg })
  local noop_err
  noop_session:start(function(err)
    noop_err = err
  end)
  test.eq(noop_err, nil, 'noop starts safely with audio knobs configured')
  noop_session:quit()
end)

test.finish()
