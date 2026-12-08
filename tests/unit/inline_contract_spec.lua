local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

local function read(path)
  local file = io.open(path, 'r')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  return content
end

local function normalized(path)
  local content = read(path)
  if not content then
    return ''
  end
  return content:gsub('%s+', ' ')
end

test.run('inline fixture corpus defines at least six target patterns', function()
  local directory = root .. '/tests/fixtures/inline/'
  local files = vim.fn.glob(directory .. '*.strudel', false, true)
  table.sort(files)
  test.ok(#files >= 6, 'six or more fixture patterns are committed')

  local expected = vim.json.decode(read(directory .. 'expected.json') or '{}')
  test.eq(expected.contract, 'ADR-0033', 'corpus names its contract')
  test.eq(expected.version, 1, 'corpus is versioned')
  local by_file = {}
  for _, entry in ipairs(expected.fixtures or {}) do
    by_file[entry.file] = entry
  end
  for _, path in ipairs(files) do
    local name = vim.fn.fnamemodify(path, ':t')
    local entry = by_file[name]
    test.ok(entry ~= nil, name .. ' has an expected state')
    test.eq(entry.status, 'target', name .. ' is labeled target, not implemented')
    test.ok(type(entry.widget) == 'string' and entry.widget ~= '', name .. ' names a widget')
    test.eq(type(entry.steps), 'number', name .. ' declares a step count')
    test.eq(type(entry.anchors), 'number', name .. ' declares source anchors')
  end
end)

test.run('inline parity contract is recorded and indexed', function()
  test.ok(read(root .. '/docs/adr/0033-inline-visual-parity-contract.md') ~= nil,
    'ADR-0033 exists')
  local index = normalized(root .. '/docs/adr/README.md')
  test.ok(index:find('0033-inline-visual-parity-contract', 1, true) ~= nil,
    'ADR index includes the contract')
end)

test.run('user docs do not claim implemented web-REPL parity', function()
  for _, path in ipairs({
    root .. '/README.md',
    root .. '/SPEC.md',
    root .. '/doc/strdl.txt',
    root .. '/docs/USER_MANUAL.md',
  }) do
    local text = normalized(path)
    test.eq(text:find('the Neovim equivalent of', 1, true), nil,
      vim.fn.fnamemodify(path, ':t') .. ' does not claim equivalence')
    test.eq(text:find('full parity', 1, true), nil,
      vim.fn.fnamemodify(path, ':t') .. ' does not claim full parity')
    test.ok(text:find('ADR%-0033', 1, false) ~= nil or path:find('README.md', 1, true) ~= nil,
      vim.fn.fnamemodify(path, ':t') .. ' points at the contract or is the top-level readme')
  end
end)

test.finish()
