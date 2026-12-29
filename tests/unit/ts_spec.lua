--- Unit specs for the Tree-sitter contract in `strdl.ts`.
--
-- Asserts language `strudel`, scope `source.strdl`, ABI 15 and parser pin
-- `3.0.2`, that only the official `highlights.scm` and `locals.scm` queries
-- ship and parse, and that parser installation is opt-in (`auto_install`
-- defaults off). The spec is deterministic and local: it reads query files
-- from disk and reports parser status without building or downloading a
-- parser.
---@module 'tests.unit.ts_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local ts = require('strdl.ts')

test.run('parser contract is reported', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.ok(ts.setup(config.get()) or not ts.status().ready, 'setup result matches status')
  local status = ts.status()
  test.eq(status.language, 'strudel', 'language')
  test.eq(status.scope, 'source.strdl', 'scope')
  test.eq(status.abi, 15, 'ABI')
  test.eq(status.pin, '3.0.2', 'parser pin')
  test.eq(status.abi_mismatch, false, 'no ABI mismatch with a loadable parser')
end)

test.run('plugin query files resolve', function()
  local root_path = ts.plugin_root()
  test.eq(vim.fn.filereadable(root_path .. '/queries/strudel/highlights.scm'), 1, 'highlights.scm exists')
  test.eq(vim.fn.filereadable(root_path .. '/queries/strudel/locals.scm'), 1, 'locals.scm exists')
end)

test.run('shipped highlight query matches the official 3.0.2 method capture', function()
  local path = ts.plugin_root() .. '/queries/strudel/highlights.scm'
  local file = assert(io.open(path, 'r'), 'missing highlights.scm')
  local highlights = file:read('*a')
  file:close()
  test.ok(highlights:find('property: (identifier) @function.method', 1, true) ~= nil,
    'method capture targets the property identifier')
  test.ok(highlights:find('(#set! priority 110)', 1, true) ~= nil,
    'official priority directive is shipped')
  test.eq(highlights:find('(#set! "priority" 110)', 1, true), nil,
    'no local priority directive variant remains')
  test.ok(highlights:find('(template_chars) @string', 1, true) ~= nil,
    'backtick template literal text is captured as a string')
  for _, operator in ipairs({
    '%', '&&', '||', '??', '+=', '-=', '*=', '/=', '%=', '&&=', '||=', '??=',
  }) do
    test.ok(highlights:find('  "' .. operator .. '"\n', 1, true) ~= nil,
      '3.0.2 operator token is captured: ' .. operator)
  end
end)

test.run('query status follows parser availability', function()
  local status = ts.status()
  for _, name in ipairs({ 'highlights', 'locals' }) do
    local query = status.queries[name]
    test.ok(query ~= nil, name .. ' status exists')
    if status.ready then
      test.eq(query.ok, true, name .. ' parses with the pinned parser')
    else
      test.eq(query.ok, false, name .. ' cannot parse without a parser')
    end
  end
end)

test.run('install is opt-in', function()
  local cfg = config.defaults()
  test.eq(cfg.parser.auto_install, false, 'auto_install defaults off')
end)

test.finish()
