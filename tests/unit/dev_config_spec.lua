--- Development configuration and launcher script specs.
--
-- Verifies that `scripts/local-dev.sh` emits published npm package pins rather
-- than sibling checkout paths, and that the dev launchers select a validated
-- Chromium/Chrome through `scripts/chromium-env.sh`. Deterministic and local:
-- only local scripts are read and run; no real LSP, browser, network, or
-- visible window is involved.
---@module 'tests.unit.dev_config_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

test.run('dev config uses published npm packages, not sibling checkouts', function()
  local defaults = require('strdl.config').defaults()
  local result = vim.system({ 'sh', root .. '/scripts/local-dev.sh' }, { text = true }):wait()
  test.eq(result.code, 0, 'dev config script succeeds')
  local text = assert(result.stdout, 'dev config stdout')
  test.ok(text:find('vim.opt.runtimepath:prepend', 1, true) ~= nil, 'config prepends the plugin runtimepath')
  test.ok(text:find('parser = { auto_install = true }', 1, true) ~= nil, 'config enables the pinned parser build')
  test.ok(text:find('strudel-lsp-server@' .. defaults.lsp.pin, 1, true) ~= nil,
    'install command uses the configured LSP pin')
  test.ok(text:find('tree-sitter-strudel@' .. defaults.parser.pin, 1, true) ~= nil,
    'install note uses the configured parser pin')
  test.eq(text:find('dist/src/server.js', 1, true), nil, 'no local server path is emitted')
  test.eq(text:find('libtree-sitter-strudel.so', 1, true), nil, 'no local parser path is emitted')
  test.eq(text:find('generated/dataset.json', 1, true), nil, 'no local atlas data path is emitted')
  test.eq(text:find('STRDL_SIBLINGS', 1, true), nil, 'no sibling environment variable is emitted')
  test.eq(text:find('%-%-root', 1, true), nil, 'no sibling root option is emitted')
end)

test.run('dev launchers select a validated browser', function()
  for _, path in ipairs({
    'scripts/nvim-dev.sh',
    'scripts/dev-session.sh',
    'scripts/visual-session.sh',
  }) do
    local file = assert(io.open(root .. '/' .. path, 'r'), 'missing ' .. path)
    local text = file:read('*a')
    file:close()
    test.ok(text:find('chromium-env.sh', 1, true) ~= nil, path .. ' sources browser selection')
  end

  local helper = assert(io.open(root .. '/scripts/chromium-env.sh', 'r'), 'missing browser helper')
  local text = helper:read('*a')
  helper:close()
  test.ok(text:find('--version', 1, true) ~= nil, 'candidates are validated with --version')
  test.ok(text:find('/Applications/Google Chrome.app', 1, true) ~= nil,
    'macOS Chrome fallback is available')
  test.eq(text:find('command -v chromium', 1, true), nil,
    'broken PATH chromium is not trusted without validation')
end)

test.finish()
