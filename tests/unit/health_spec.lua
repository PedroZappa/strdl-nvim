--- Deterministic unit spec for the health and `:checkhealth` subsystem.
--
-- Checks the structure of the machine-readable health report, configured LSP
-- command reporting without probing a binary, editor-conflict detection,
-- distinct autoplay consent states and the human-readable check output. The
-- bootstrap LSP lookup is stubbed so no installed tool is required.
---@module 'tests.unit.health_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local strdl = require('strdl')
local health = require('strdl.health')
local runtime = require('strdl.runtime')

-- Deterministic gate: never depend on a bootstrapped binary on this machine.
rawset(require('strdl.bootstrap'), 'lsp_bin', function()
  return nil
end)

test.run('health report has stable fields', function()
  require('strdl.config').setup({ config_version = 1 })
  local report = health.report()
  test.eq(report.protocol.version, 'strdl/1', 'protocol version')
  test.eq(report.config.version, 1, 'config version')
  test.eq(report.config.valid, true, 'config valid')
  test.eq(report.abi.required, 15, 'ABI requirement')
  test.eq(report.runtime.provider, 'headless', 'default provider')
  test.eq(report.runtime.consent, 'not granted', 'default consent')
  test.eq(#report.visual.backends <= 1, true, 'only vim.ui.img can be reported')
  test.ok(test.contains(report.visual.backends, 'vim.ui.img') == true
    or #report.visual.backends == 0, 'no ANSI or ASCII backend')
  test.eq(report.visual.image.configured, 'vim.ui.img', 'draw pixels are the default backend')
  test.ok(type(report.visual.image.guidance) == 'string'
    and report.visual.image.guidance:find('text fallback', 1, true) ~= nil,
  'health explains image-only behavior')
  test.eq(type(report.visual.frames), 'table', 'last frame outcomes are reported')
  test.eq(type(report.visual.hydra), 'table', 'Hydra capability is reported')
  test.eq(type(report.visual.hydra.assets), 'boolean', 'vendored asset state is reported')
  test.eq(type(report.visual.hydra.browser), 'boolean', 'hidden browser state is reported')
  test.eq(type(report.visual.hydra.background), 'boolean', 'background API state is reported')
  test.ok(report.visual.hydra.guidance:find('Hydra', 1, true) ~= nil,
    'Hydra guidance is human readable')
end)

test.run('health report detects missing helper dependencies', function()
  local ts = require('strdl.ts')
  local original_root = ts.plugin_root

  local installed_root = vim.fn.tempname() .. '-strdl-deps-installed'
  local package_dir = installed_root .. '/runtime-helper/node_modules/playwright-core'
  vim.fn.mkdir(package_dir, 'p')
  local manifest = io.open(package_dir .. '/package.json', 'w')
  manifest:write('{}')
  manifest:close()
  rawset(ts, 'plugin_root', function() return installed_root end)
  local installed = health.report()
  rawset(ts, 'plugin_root', original_root)
  test.eq(installed.runtime.helper_deps_ready, true, 'installed deps are ready')
  test.eq(#installed.runtime.helper_deps_missing, 0, 'nothing is missing')

  local empty_root = vim.fn.tempname() .. '-strdl-deps-empty'
  vim.fn.mkdir(empty_root .. '/runtime-helper', 'p')
  rawset(ts, 'plugin_root', function() return empty_root end)
  local missing = health.report()
  rawset(ts, 'plugin_root', original_root)
  test.eq(missing.runtime.helper_deps_ready, false, 'missing deps are reported')
  test.eq(missing.runtime.helper_deps_missing[1], 'playwright-core', 'missing package is named')
end)

test.run('health reports the configured LSP command without probing --version', function()
  local fixture = root .. '/tests/fixtures/lsp/dev-server/server.js'
  require('strdl.config').setup({
    config_version = 1,
    lsp = { cmd = { 'node', fixture } },
  })
  local report = health.report()
  test.eq(report.lsp.cmd[2], fixture, 'configured command is reported')
  test.ok(report.lsp.executable ~= nil, 'executable comes from the configured command')
  test.eq(report.lsp.version, '9.9.9', 'version comes from local package metadata')
  test.eq(report.lsp.pin, '1.9.4', 'published pin is unchanged')
end)

test.run('health reports editor conflicts without auto-fixing', function()
  package.loaded['cmp'] = true
  local original_leader = vim.g.mapleader
  vim.g.mapleader = 'ZZ' -- avoid matching the plugin's own <leader>s* mappings
  local report = health.report()
  test.ok(vim.tbl_contains(report.conflicts.completion, 'cmp'), 'loaded completion engine is reported')
  test.eq(report.conflicts.omnifunc, nil, 'no foreign omnifunc is invented')
  package.loaded['cmp'] = nil
  vim.g.mapleader = original_leader
end)

test.run('checkhealth surfaces conflict details', function()
  package.loaded['cmp'] = true
  local original_leader = vim.g.mapleader
  vim.g.mapleader = 'ZZ'
  local messages = {}
  local original = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(message) messages[#messages + 1] = message end,
    error = function() end,
    info = function() end,
  }
  local checked, err = pcall(health.check)
  vim.health = original
  package.loaded['cmp'] = nil
  vim.g.mapleader = original_leader
  test.ok(checked, 'health.check should not throw: ' .. tostring(err))
  test.ok(table.concat(messages, '\n'):find('possible completion engines: cmp', 1, true) ~= nil,
    'conflict details are printed')
end)

test.run('consent states are distinct', function()
  require('strdl.config').setup({ config_version = 1, runtime = { engine = { autoplay_gesture = 'prompt' } } })
  test.eq(health.report().runtime.consent, 'prompt configured', 'prompt state')
  vim.g.strdl_autoplay_granted = true
  test.eq(health.report().runtime.consent, 'granted', 'granted state')
  vim.g.strdl_autoplay_granted = nil
end)

test.run('checkhealth emits complete status', function()
  local ok, cfg = require('strdl.config').setup({ config_version = 1 })
  test.ok(ok, 'config setup succeeds')
  runtime.setup({ config = cfg })
  local session = runtime.instance()
  test.ok(session ~= nil, 'runtime instance exists')
  session.handshake = {
    helper_version = '0.1.0',
    protocol_version = 'strdl/1',
    strudel_packages = {
      ['@strudel/web'] = '1.2.3',
      ['@strudel/repl'] = '1.2.3',
      ['@strudel/draw'] = '1.2.3',
    },
    chromium_version = 'test-chromium',
    capabilities = { visual_sources = { 'draw' }, layouts = { 'float' } },
  }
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
  test.ok(joined:find('Handshake protocol: strdl/1', 1, true) ~= nil, 'handshake protocol reported')
  test.ok(joined:find('Helper version: 0%.1%.0', 1, false) ~= nil, 'helper version reported')
  test.ok(joined:find('%@strudel/web=1%.2%.3', 1, false) ~= nil, 'package versions reported')
  test.ok(joined:find('Chromium version: test-chromium', 1, true) ~= nil, 'chromium version reported')
  test.ok(joined:find('Hydra/WebGL: assets=', 1, true) ~= nil, 'Hydra capability reported')
  test.ok(joined:find('Visual mode: image-only inline and full-window background (ADR-0060/0068)', 1, true) ~= nil,
    'visual mode wording matches ADR-0060/0068')
  test.eq(joined:find('no text fallback and no visual windows', 1, true), nil,
    'health has no stale no-visual-windows wording')
  test.ok(joined:find('Handshake capabilities:', 1, true) ~= nil, 'capabilities reported')
  test.ok(joined:find('visual_sources=%[draw%]', 1, false) ~= nil, 'capability values reported')
  test.ok(joined:find('layouts=%[float%]', 1, false) ~= nil, 'layout capability values reported')
  local muted = health.report().mcp_runtime
  test.eq(type(muted), 'table', 'muted MCP runtime status in health report')
  test.eq(muted.enabled, false, 'muted runtime default-off reported')
  test.eq(muted.token, nil, 'health report never contains the grant token')
  test.ok(joined:find('Muted MCP runtime: enable=false; endpoint=missing; granted=false',
    1, true) ~= nil, 'muted MCP runtime endpoint and status reported')
end)

test.run('checkhealth survives an uninstalled config without throwing', function()
  local config = require('strdl.config')
  local original_get = config.get
  local messages = {}
  local original_health = vim.health
  config.get = function() return nil end
  vim.health = {
    start = function(name) messages[#messages + 1] = 'start:' .. name end,
    ok = function(message) messages[#messages + 1] = 'ok:' .. message end,
    warn = function(message) messages[#messages + 1] = 'warn:' .. message end,
    error = function(message) messages[#messages + 1] = 'error:' .. message end,
    info = function(message) messages[#messages + 1] = 'info:' .. message end,
  }
  local ok, err = pcall(health.check)
  vim.health = original_health
  config.get = original_get
  test.ok(ok, 'health.check does not throw with nil config: ' .. tostring(err))
  test.ok(table.concat(messages, '\n'):find('Completion: autotrigger=', 1, true) ~= nil,
    'health still reports defaults')
end)

test.run('checkhealth survives an invalid config with missing lsp/network sections', function()
  local config = require('strdl.config')
  local original_get = config.get
  local messages = {}
  local original_health = vim.health
  config.get = function()
    return { config_version = 1, lsp = {}, runtime = {} }
  end
  vim.health = {
    start = function(name) messages[#messages + 1] = 'start:' .. name end,
    ok = function(message) messages[#messages + 1] = 'ok:' .. message end,
    warn = function(message) messages[#messages + 1] = 'warn:' .. message end,
    error = function(message) messages[#messages + 1] = 'error:' .. message end,
    info = function(message) messages[#messages + 1] = 'info:' .. message end,
  }
  local ok, err = pcall(health.check)
  vim.health = original_health
  config.get = original_get
  test.ok(ok, 'health.check does not throw on invalid config: ' .. tostring(err))
  test.ok(table.concat(messages, '\n'):find('Completion: autotrigger=', 1, true) ~= nil,
    'completion status still reported')
end)

test.run('health flags version mismatches with recovery guidance', function()
  local original_report = health.report
  rawset(health, 'report', function()
    local report = original_report()
    report.lsp.version = '0.0.0'
    report.parser.parser_version = '0.0.0'
    report.parser.parser_version_ok = false
    return report
  end)
  local messages = {}
  local original_health = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(message) messages[#messages + 1] = message end,
    error = function() end,
    info = function() end,
  }
  local checked = pcall(health.check)
  vim.health = original_health
  health.report = original_report
  local text = table.concat(messages, '\n')
  test.ok(checked, 'health.check should not throw')
  test.ok(text:find('re%-run :StrdlBootstrap', 1, false) ~= nil, 'recovery guidance is printed')
end)

test.run('checkhealth warns about missing helper dependencies', function()
  local original_report = health.report
  rawset(health, 'report', function()
    local report = original_report()
    report.runtime.enable = true
    report.runtime.provider = 'headless'
    report.runtime.helper_deps_ready = false
    report.runtime.helper_deps_missing = { 'playwright-core' }
    return report
  end)
  local messages = {}
  local original_health = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(message) messages[#messages + 1] = message end,
    error = function() end,
    info = function() end,
  }
  local checked, err = pcall(health.check)
  vim.health = original_health
  rawset(health, 'report', original_report)
  test.ok(checked, 'health.check should not throw: ' .. tostring(err))
  local text = table.concat(messages, '\n')
  test.ok(text:find('Missing hidden runtime helper dependencies: playwright-core', 1, true) ~= nil,
    'missing deps are named')
  test.ok(text:find(':StrdlInstallRuntime', 1, true) ~= nil,
    'in-editor installer is named')
  test.ok(text:find('npm ci %-%-prefix runtime%-helper', 1, false) ~= nil,
    'shell fallback is printed')
end)

test.run('checkhealth ignores helper deps when the runtime is disabled', function()
  local original_report = health.report
  rawset(health, 'report', function()
    local report = original_report()
    report.runtime.enable = false
    report.runtime.helper_deps_ready = false
    report.runtime.helper_deps_missing = { 'playwright-core' }
    return report
  end)
  local messages = {}
  local original_health = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(message) messages[#messages + 1] = message end,
    error = function() end,
    info = function() end,
  }
  local checked, err = pcall(health.check)
  vim.health = original_health
  rawset(health, 'report', original_report)
  test.ok(checked, 'health.check should not throw: ' .. tostring(err))
  test.eq(table.concat(messages, '\n'):find('Missing hidden runtime helper dependencies', 1, true),
    nil, 'editing-only users are not warned')
end)

test.run('health flags unresolved handshake versions', function()
  local ok, cfg = require('strdl.config').setup({ config_version = 1 })
  test.ok(ok, 'config setup succeeds')
  runtime.setup({ config = cfg })
  local session = runtime.instance()
  session.handshake = {
    helper_version = '0.1.0',
    protocol_version = 'strdl/1',
    strudel_packages = {},
    chromium_version = 'unknown',
    capabilities = {},
  }

  local messages = {}
  local original = vim.health
  vim.health = {
    start = function() end,
    ok = function() end,
    warn = function(message) messages[#messages + 1] = message end,
    error = function() end,
    info = function() end,
  }
  local checked, err = pcall(health.check)
  vim.health = original
  test.ok(checked, 'health.check should not throw: ' .. tostring(err))
  test.ok(table.concat(messages, '\n'):find('Handshake versions unavailable', 1, true) ~= nil,
    'unresolved handshake values are surfaced')
end)

test.run('public health helpers are exposed', function()
  test.eq(type(strdl.health_report), 'function', 'health_report')
  test.eq(type(strdl.checkhealth), 'function', 'checkhealth')
end)

test.run('exported health reports redact runtime last_error messages', function()
  local health = require('strdl.health')
  local health_report = require('strdl.health_report')
  local original = health.report
  local secret = 'token-from-evaluated-js'
  rawset(health, 'report', function()
    local result = original()
    result.runtime.last_error = {
      code = 'eval_error', retryable = false, message = secret,
    }
    return result
  end)
  local ok, err = pcall(function()
    local built = health_report.build()
    test.eq(built.health.runtime.last_error.code, 'eval_error',
      'machine-readable error code survives redaction')
    test.eq(built.health.runtime.last_error.message, '[redacted]',
      'free-form error text is redacted')
    local encoded = vim.json.encode(built)
    test.eq(encoded:find(secret, 1, true), nil,
      'exported JSON contains no evaluated error text')
  end)
  health.report = original
  test.ok(ok, 'health report redaction succeeds: ' .. tostring(err))
end)

test.finish()
