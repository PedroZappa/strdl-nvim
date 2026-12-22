--- Deterministic specs for the network sample-map opt-out (R-124).
--
-- Covers startup-only `runtime.network.sample_maps` validation, the shared
-- editor map list, and health reporting. No network, browser or sample fetch is
-- involved: the hidden page is checked by static assertions in helper specs.
---@module 'tests.workspace.sample_network_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local sample_maps = require('strdl.sample_maps')

test.run('network sample maps default on and can be disabled offline', function()
  test.eq(config.setup({ config_version = 1 }), true, 'default setup succeeds')
  test.eq(config.get().runtime.network.sample_maps, true,
    'network sample maps default enabled (ADR-0031)')
  test.eq(#sample_maps.network_entries(), 7, 'seven pre-registered maps listed')

  test.eq(config.setup({
    config_version = 1,
    runtime = { network = { sample_maps = false } },
  }), true, 'offline setup succeeds')
  test.eq(config.get().runtime.network.sample_maps, false,
    'network sample maps disabled')
  test.eq(#sample_maps.network_entries(), 0,
    'no network maps advertised when offline')

  test.eq(config.setup({
    config_version = 1,
    runtime = { network = { sample_maps = 'no' } },
  }), false, 'non-boolean sample_maps refused')
  local errors = table.concat(config.errors(), '\n')
  test.ok(errors:find('runtime.network.sample_maps must be a boolean', 1, true) ~= nil,
    'validation error names the key')

  test.eq(config.set('runtime.network.sample_maps', false), false,
    'sample_maps is startup-only, not session-settable')
end)

test.run('health reports the network sample-map boundary', function()
  test.eq(config.setup({ config_version = 1, runtime = { network = { sample_maps = false } } }),
    true, 'offline setup succeeds')
  local health = require('strdl.health')
  local messages = {}
  local original = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(msg) messages[#messages + 1] = msg end,
    error = function() end,
    info = function(msg) messages[#messages + 1] = msg end,
  }
  local ok, err = pcall(health.check)
  vim.health = original
  test.ok(ok, 'health.check succeeds: ' .. tostring(err))
  local joined = table.concat(messages, '\n')
  test.ok(joined:find('Network sample maps: disabled', 1, true) ~= nil,
    'health reports offline sample-map state')
  test.ok(joined:find('runtime.network.sample_maps', 1, true) ~= nil,
    'health names the config key')
end)

test.finish()
