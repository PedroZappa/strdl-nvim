--- Unit specs for OSC configuration through `strdl.export`.
--
-- Covers that OSC stays disconnected until explicitly enabled, that a valid
-- configuration forwards `enable`/`host`/`port` while invalid params are
-- refused before reaching the helper, and that noop/custom providers ignore
-- configuration safely. The spec is deterministic and local: it uses a fake
-- helper and opens no real socket, browser or network connection.
---@module 'tests.io.osc_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local fake_runtime = require('tests.harness.fake_runtime')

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
-- table for anything else; no real OSC endpoint is ever contacted.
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

test.run('OSC stays disconnected until explicitly enabled', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = responder })
  new_session(helper, cfg)
  local export = export_module()

  local call_err
  export.configure_osc({}, function(err)
    call_err = err
  end)

  test.eq(call_err, nil, 'a no-op configure succeeds')
  test.eq(helper:count('osc.configure'), 0, 'no OSC configuration was sent')
end)

test.run('explicit OSC configuration forwards host and port', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'config setup succeeds')
  local helper = fake_runtime.new({ auto_responder = responder })
  new_session(helper, cfg)
  local export = export_module()

  local call_err, result
  export.configure_osc({ enable = true, host = '127.0.0.1', port = 9001 }, function(err, res)
    call_err, result = err, res
  end)

  test.eq(call_err, nil, 'explicit OSC enable succeeds')
  local request = helper:find('osc.configure')
  test.ok(request ~= nil, 'the helper received the OSC configuration')
  test.eq(request.params.enable, true, 'enable is forwarded')
  test.eq(request.params.host, '127.0.0.1', 'loopback host is forwarded')
  test.eq(request.params.port, 9001, 'the configured port is forwarded')
  test.eq(result.applied.port, 9001, 'the applied result is returned')

  local invalid_err
  export.configure_osc({ enable = true, port = -1 }, function(err)
    invalid_err = err
  end)
  test.ok(invalid_err ~= nil, 'an invalid port is refused')
  test.eq(invalid_err.code, 'invalid_params', 'the refusal uses invalid_params')
  test.eq(helper:count('osc.configure'), 1, 'the invalid request never reached the helper')
end)

test.run('OSC host validation rejects URL syntax before forwarding', function()
  local ok, cfg = setup_config()
  test.eq(ok, true, 'config setup succeeds')
  local config = require('strdl.config')
  for _, host in ipairs({ '127.0.0.1', 'localhost', '::1', '[::1]' }) do
    test.eq(config.valid_osc_host(host), true, host .. ' is a valid host')
  end
  for _, host in ipairs({
    'user@evil.example', 'evil.example/#', '127.0.0.1:9001',
    ' localhost', 'evil.example/path', '',
  }) do
    test.eq(config.valid_osc_host(host), false, host .. ' is rejected')
  end

  local helper = fake_runtime.new({ auto_responder = responder })
  new_session(helper, cfg)
  local export = export_module()
  for _, host in ipairs({ 'user@evil.example', 'evil.example/#', '127.0.0.1:9001' }) do
    local err
    export.configure_osc({ enable = true, host = host, port = 9001 }, function(e)
      err = e
    end)
    test.ok(err ~= nil, 'configure_osc refuses ' .. host)
    test.eq(err.code, 'invalid_params', host .. ' uses invalid_params')
  end
  test.eq(helper:count('osc.configure'), 0, 'no invalid OSC request reached the helper')
end)

test.run('noop and custom providers ignore OSC configuration safely', function()
  local ok, cfg = setup_config({ runtime = { enable = false } })
  test.eq(ok, true, 'noop config setup succeeds')
  runtime.setup({ config = cfg })
  local export = export_module()

  local noop_err, noop_result
  export.configure_osc({ enable = true }, function(err, result)
    noop_err, noop_result = err, result
  end)
  test.eq(noop_err, nil, 'noop ignores OSC configuration without failing')
  test.eq(noop_result.applied.enable, false, 'noop reports that nothing was applied')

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
  local custom_ok, custom_cfg = setup_config({ runtime = { provider = 'custom', adapter = adapter } })
  test.eq(custom_ok, true, 'custom config setup succeeds')
  runtime.setup({ config = custom_cfg, adapter = adapter })

  local custom_err, custom_result
  export.configure_osc({ enable = true, host = '127.0.0.1', port = 9002 }, function(err, result)
    custom_err, custom_result = err, result
  end)
  test.eq(custom_err, nil, 'custom provider ignores OSC configuration safely')
  test.eq(custom_result.applied.enable, true, 'custom adapter records the requested state')
  test.eq(custom_result.applied.port, 9002, 'custom adapter records the requested port')
end)

test.finish()
