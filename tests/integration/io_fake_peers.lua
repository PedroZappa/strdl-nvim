--- Opt-in fake-peer smoke for OSC, MIDI and export gates.
--
-- Not a `*_spec.lua` file: `tests/run.sh` never loads it. Run only through the
-- `io-fake-peers` Makefile target with `STRDL_IO_PEERS=1`. Uses the in-memory
-- fake helper, so no real socket, device, file, network or browser is touched.
---@module 'tests.integration.io_fake_peers'

if (os.getenv('STRDL_IO_PEERS') or '') ~= '1' then
  print('SKIP: fake I/O peer smoke is disabled; set STRDL_IO_PEERS=1')
  return
end

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local export = require('strdl.export')
local fake_runtime = require('tests.harness.fake_runtime')

local HELLO = {
  helper_version = 'fake-helper',
  protocol_version = 'strdl/1',
  strudel_packages = { ['@strudel/web'] = 'fake', ['@strudel/repl'] = 'fake' },
  chromium_version = 'fake-chromium',
  capabilities = { osc = true, midi = true, export = { 'wav', 'png', 'events' } },
}

--- Assert a condition with a labelled PASS line.
---@param condition boolean Truthy value to check.
---@param label string Human-readable assertion name.
---@throws Error when the condition is false.
---@private
---@return nil Nothing; the function acts through side effects.
local function check(condition, label)
  assert(condition, label)
  print('PASS: ' .. label)
end

--- Build a validated configuration with a short fake-helper timeout.
---@param overrides table|nil Partial config overrides.
---@return boolean Whether validation succeeded.
---@return table Validated config, or a list of errors.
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

--- Answer fake-helper envelopes without contacting any real peer.
---@param envelope table Decoded request envelope.
---@return table Canned result for the requested method.
---@private
local function responder(envelope)
  if envelope.method == 'hello' then
    return vim.deepcopy(HELLO)
  end
  if envelope.method == 'connect' then
    return { state = 'ready', provider = 'headless', engine = 'hidden' }
  end
  if envelope.method == 'osc.configure' or envelope.method == 'midi.configure'
      or envelope.method == 'export.wav' then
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

--- Create a runtime session bound to the fake helper transport.
---@param helper table Fake helper exposing a transport.
---@param cfg table Validated configuration.
---@return table The session returned by `runtime.setup`.
---@private
local function new_session(helper, cfg)
  return runtime.setup({
    config = cfg,
    transport_factory = function() return helper.transport end,
  })
end

print('INFO: fake OSC/MIDI/export peer smoke (no real device or file)')

local ok, default_cfg = setup_config({
  runtime = { io = { osc = { enable = false }, midi = { enable = false },
    export = { wav = false, png = false, events = false } } },
})
check(ok == true, 'default I/O configuration validates')
local helper = fake_runtime.new({ auto_responder = responder })
local session = new_session(helper, default_cfg)

local osc_err, midi_err, wav_err, wav_result
export.configure_osc({}, function(err) osc_err = err end)
export.configure_midi({}, function(err) midi_err = err end)
export.wav({ path = vim.fs.abspath('.strdl/export/off.wav') }, function(err, result)
  wav_err, wav_result = err, result
end)
check(osc_err == nil and midi_err == nil, 'empty OSC/MIDI configuration is a safe no-op')
check(helper:count('osc.configure') == 0 and helper:count('midi.configure') == 0,
  'default-off I/O sends no peer configuration')
check(type(wav_err) == 'table' and wav_err.code == 'io_disabled' and wav_result == nil,
  'disabled WAV export is refused before the helper')

local request_err
export.configure_osc({ enable = true, host = '127.0.0.1', port = 9001 }, function(err)
  request_err = err
end)
check(request_err == nil, 'explicit OSC enable is accepted')
local osc_request = helper:find('osc.configure')
check(osc_request ~= nil and osc_request.params.enable == true
  and osc_request.params.host == '127.0.0.1' and osc_request.params.port == 9001,
  'explicit OSC configuration reaches the fake peer')
export.configure_midi({ enable = true }, function(err) request_err = err end)
check(request_err == nil and helper:count('midi.configure') == 1,
  'explicit MIDI enable reaches the fake peer')

local enabled_ok, enabled_cfg = setup_config({
  runtime = { io = { osc = { enable = false }, midi = { enable = false },
    export = { wav = true, png = false, events = false, dir = '.strdl/export' } } },
})
check(enabled_ok == true, 'enabled WAV export configuration validates')
session:quit()
local enabled_helper = fake_runtime.new({ auto_responder = responder })
local enabled_session = new_session(enabled_helper, enabled_cfg)
local export_err, export_result
export.wav({ path = vim.fs.abspath('.strdl/export/enabled.wav') }, function(err, result)
  export_err, export_result = err, result
end)
check(export_err == nil and export_result ~= nil and enabled_helper:count('export.wav') == 1,
  'enabled WAV export reaches the fake helper with a confined path')

enabled_session:quit()
print('PASS: fake I/O peers record attempts only when explicitly enabled')
