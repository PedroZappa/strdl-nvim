local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local strdl = require('strdl')
local health = require('strdl.health')

test.run('health report has stable fields', function()
  require('strdl.config').setup({ config_version = 1 })
  local report = health.report()
  test.eq(report.protocol.version, 'strdl/1', 'protocol version')
  test.eq(report.config.version, 1, 'config version')
  test.eq(report.config.valid, true, 'config valid')
  test.eq(report.abi.required, 15, 'ABI requirement')
  test.eq(report.runtime.provider, 'headless', 'default provider')
  test.eq(report.runtime.consent, 'not granted', 'default consent')
  test.eq(report.visual.default_source, 'all', 'visual default source')
  test.eq(report.visual.layout, 'float', 'visual layout')
  test.ok(test.contains(report.visual.backends, 'ansi'), 'ANSI fallback reported')
end)

test.run('consent states are distinct', function()
  require('strdl.config').setup({ config_version = 1, runtime = { engine = { autoplay_gesture = 'prompt' } } })
  test.eq(health.report().runtime.consent, 'prompt configured', 'prompt state')
  vim.g.strdl_autoplay_granted = true
  test.eq(health.report().runtime.consent, 'granted', 'granted state')
  vim.g.strdl_autoplay_granted = nil
end)

test.run('checkhealth emits complete status', function()
  require('strdl.config').setup({ config_version = 1 })
  local messages = {}
  local original = vim.health
  vim.health = {
    start = function(name) messages[#messages + 1] = 'start:' .. name end,
    ok = function(message) messages[#messages + 1] = 'ok:' .. message end,
    warn = function(message) messages[#messages + 1] = 'warn:' .. message end,
    error = function(message) messages[#messages + 1] = 'error:' .. message end,
    info = function(message) messages[#messages + 1] = 'info:' .. message end,
  }
  local ok, err = pcall(health.check)
  vim.health = original
  test.ok(ok, 'health.check should not throw: ' .. tostring(err))
  test.eq(messages[1], 'start:strdl', 'health section')
  local joined = table.concat(messages, '\n')
  test.ok(joined:find('No visible browser window is expected by design', 1, true) ~= nil, 'headless design note')
  test.ok(joined:find('highlights%.scm', 1, false) ~= nil, 'query check reported')
  test.ok(joined:find('locals%.scm', 1, false) ~= nil, 'locals check reported')
end)

test.run('public health helpers are exposed', function()
  test.eq(type(strdl.health_report), 'function', 'health_report')
  test.eq(type(strdl.checkhealth), 'function', 'checkhealth')
end)

test.finish()
