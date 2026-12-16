--- Unit specs for WebMIDI configuration and consent.
--
-- Covers that MIDI access is never requested by default, that explicit enable
-- reaches the helper, that an in-memory fake MIDI peer records access only
-- through an explicit adapter request, and that the `runtime.enable = false`
-- / noop provider ignores configuration safely. The spec is deterministic and
-- local: no real WebMIDI device or browser is involved.
---@module 'tests.io.midi_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local fake_runtime = require('tests.harness.fake_runtime')
local midi_peer = require('tests.harness.midi_peer')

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

--- Answer fake-helper envelopes for handshake and I/O configuration.
--
-- Returns canned results for hello, connect and configure methods and an empty
-- table for anything else; no real WebMIDI device is ever contacted.
---@param envelope table Decoded request envelope.
---@return table The canned result for the requested method.
---@private
local function responder(envelope)
  if envelope.method == 'hello' then
    return vim.deepcopy(HELLO)
  end
  if envelope.method == 'connect' then
    return { state = 'ready', provider = 'headless', engine = 'hidden' }
  end
  if envelope.method == 'osc.configure' or envelope.method == 'midi.configure' then
    return { applied = envelope.params }
  end
  if envelope.method == 'quit' then
    return { state = 'absent' }
  end
  if envelope.method == 'logs' then
    return { entries = {} }
  end
  return {}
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

--- Build a custom runtime adapter backed by an in-memory MIDI peer.
--
-- Lifecycle methods are no-op callbacks. Only `midi.configure` records an
-- access request on the peer, so a request is observable only when a caller
-- explicitly enables MIDI.
---@param peer table Fake MIDI peer from `tests.harness.midi_peer`.
---@return table Runtime adapter with a `midi.configure` method.
---@private
local function adapter_for(peer)
  return {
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
    ['midi.configure'] = function(opts, callback)
      peer:request_access(opts)
      callback(nil, { applied = opts })
    end,
  }
end

test.run('WebMIDI access is never requested by default', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = responder })
  new_session(helper, cfg)
  local export = export_module()

  local call_err
  export.configure_midi({}, function(err)
    call_err = err
  end)

  test.eq(call_err, nil, 'a no-op configure succeeds')
  test.eq(helper:count('midi.configure'), 0, 'no MIDI configuration was sent')
end)

test.run('explicit WebMIDI enable reaches the helper', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = responder })
  new_session(helper, cfg)
  local export = export_module()

  local call_err, result
  export.configure_midi({ enable = true }, function(err, res)
    call_err, result = err, res
  end)

  test.eq(call_err, nil, 'explicit MIDI enable succeeds')
  local request = helper:find('midi.configure')
  test.ok(request ~= nil, 'the helper received the MIDI configuration')
  test.eq(request.params.enable, true, 'enable is forwarded')
  test.eq(result.applied.enable, true, 'the applied result is returned')
end)

test.run('fake MIDI peer records access only through an explicit adapter request', function()
  local peer = midi_peer.new()
  local adapter = adapter_for(peer)
  local ok, cfg = setup_config({ runtime = { provider = 'custom', adapter = adapter } })
  test.eq(ok, true, 'custom config setup succeeds')
  runtime.setup({ config = cfg, adapter = adapter })
  local export = export_module()

  export.configure_midi({}, function() end)
  test.eq(#peer.access_requests, 0, 'no access request with an empty configure')

  local enable_err
  export.configure_midi({ enable = true }, function(err)
    enable_err = err
  end)
  test.eq(enable_err, nil, 'explicit custom MIDI enable succeeds')
  test.eq(#peer.access_requests, 1, 'the fake peer recorded one access request')
  test.eq(peer.access_requests[1].enable, true, 'the peer saw the explicit enable flag')
  peer:close()
  test.eq(peer.closed, 1, 'the fake peer can be closed')
end)

test.run('noop provider ignores MIDI configuration safely', function()
  local ok, cfg = setup_config({ runtime = { enable = false } })
  test.eq(ok, true, 'noop config setup succeeds')
  runtime.setup({ config = cfg })
  local export = export_module()

  local call_err, result
  export.configure_midi({ enable = true }, function(err, res)
    call_err, result = err, res
  end)
  test.eq(call_err, nil, 'noop ignores MIDI configuration without failing')
  test.eq(result.applied.enable, false, 'noop reports that nothing was applied')
end)

test.finish()
