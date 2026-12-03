local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

test.run('dev config uses published npm packages, not sibling checkouts', function()
  local defaults = require('strdl.config').defaults()
  local result = vim.system({ 'sh', root .. '/scripts/local-dev.sh' }, { text = true }):wait()
  test.eq(result.code, 0, 'dev config script succeeds')
  local text = result.stdout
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

test.finish()
