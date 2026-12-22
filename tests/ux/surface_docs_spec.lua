--- Drift checks for the short surface docs against the implementation.
--
-- Verifies that pins, the command index and the in-editor cheatsheet agree with
-- `lua/strdl/config.lua`, `runtime-helper/package.json`, `lua/strdl/commands.lua`
-- and `lua/strdl/keymaps.lua`. Read-only and deterministic: no runtime, LSP,
-- network or user configuration is involved.
---@module 'tests.ux.surface_docs_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local api = require('strdl.api')
local tutorial = require('strdl.tutorial')

--- Read a repository file as UTF-8 text.
---
--- Missing or unreadable files raise an error so the gate cannot pass with a
--- silently skipped surface check.
---@param rel string Path relative to the repository root.
---@return string File contents.
---@throws If the file cannot be read.
local function read(rel)
  local fh = assert(io.open(root .. '/' .. rel, 'r'), rel .. ' is readable')
  local text = fh:read('*a')
  fh:close()
  return text
end

--- Assert that every version occurrence for a named pin matches the code.
---
--- Catches both stale hard-coded pins and accidental version drift in either
--- directive or prose form without tolerating an old release alongside the new
--- one.
---@param text string Surface document text.
---@param pattern string Lua pattern capturing one version after a package name.
---@param expected string Version from the authoritative source.
---@param label string Human-readable check label.
---@return nil Nothing; records assertions through `test.eq`.
local function assert_pin_versions(text, pattern, expected, label)
  for version in text:gmatch(pattern) do
    test.eq(version, expected, label .. ' matches ' .. expected)
  end
end

test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')

--- Surface-doc pins agree with config defaults and helper dependencies.
test.run('surface-doc pins match config and helper dependencies', function()
  local defaults = config.defaults()
  local lsp_pin = defaults.lsp.pin
  local parser_pin = defaults.parser.pin
  local package_json = read('runtime-helper/package.json')
  local web_pin = assert(package_json:match('"@strudel/web": "([%d.]+)"'),
    'helper package.json declares @strudel/web')
  local readme = read('README.md')
  local help = read('doc/strdl.txt')

  for _, path in ipairs({ 'README.md', 'doc/strdl.txt' }) do
    local text = path == 'README.md' and readme or help
    test.ok(text:find('strudel-lsp-server@' .. lsp_pin, 1, true) ~= nil,
      path .. ' carries the current LSP install pin')
    test.ok(text:find(lsp_pin, 1, true) ~= nil,
      path .. ' states the current LSP pin')
    test.ok(text:find(parser_pin, 1, true) ~= nil,
      path .. ' states the current parser pin')
    test.ok(text:find('strudel-lsp-server 1.6.0', 1, true) == nil,
      path .. ' has no stale LSP requirement')
    test.ok(text:find('tree-sitter-strudel@2.1.1', 1, true) == nil,
      path .. ' has no stale parser requirement')
    assert_pin_versions(text, 'strudel%-lsp%-server[@ ]([%d.]+)',
      lsp_pin, path .. ' LSP version')
    assert_pin_versions(text, 'tree%-sitter%-strudel[@ ]([%d.]+)',
      parser_pin, path .. ' parser version')
    if path == 'doc/strdl.txt' then
      test.ok(text:find("pin = '" .. parser_pin .. "'", 1, true) ~= nil,
        path .. ' defaults block carries the current parser pin')
      test.ok(text:find("pin = '" .. lsp_pin .. "'", 1, true) ~= nil,
        path .. ' defaults block carries the current LSP pin')
      for version in text:gmatch("pin = '([%d.]+)'") do
        test.ok(version == lsp_pin or version == parser_pin,
          path .. ' defaults pin is current')
      end
    end
  end
  test.ok(help:find('@strudel/web@' .. web_pin, 1, true) ~= nil,
    'Vim help states the pinned @strudel/web version')
end)

--- All registered commands appear in the three short surface indexes.
test.run('surface command indexes cover every registered command', function()
  local commands = require('strdl.commands')
  commands.setup(api)
  local names = {}
  for name in pairs(vim.api.nvim_get_commands({})) do
    if name:match('^Strdl') then
      names[#names + 1] = name
    end
  end
  table.sort(names)
  test.eq(#names, 44, 'all 44 registered commands exist')
  test.ok(read('lua/strdl/commands.lua'):find("local SCOPES = .*'mini'", 1, false) ~= nil,
    'command scope completion includes mini')

  local readme = read('README.md')
  local help = read('doc/strdl.txt')
  local index = read('docs/COMMANDS.md')
  test.ok(readme:find(':StrdlEval .*mini', 1, false) ~= nil,
    'README lists the mini eval scope')
  for _, text in ipairs({ readme, help, index }) do
    test.ok(text:find(tostring(#names), 1, true) ~= nil,
      'surface index states the command count')
    for _, name in ipairs(names) do
      test.ok(text:find(':' .. name, 1, true) ~= nil,
        'index lists :' .. name)
    end
  end
end)

--- The in-editor cheatsheet describes actions accurately.
test.run('tutorial descriptions match command and keymap contracts', function()
  local lines = tutorial.lines()
  local by_key = {}
  for _, section in ipairs(tutorial.sections) do
    for _, row in ipairs(section.rows) do
      by_key[row[1]] = row[2]
    end
  end

  test.eq(by_key['<leader>ss'], 'start + grant session audio',
    '<leader>ss grants audio')
  test.eq(by_key[':StrdlStart'], 'start hidden runtime, no audio',
    ':StrdlStart stays silent')
  test.ok(by_key[':StrdlEval [scope] / <leader>se']:find('default: buffer', 1, true) ~= nil,
    'tutorial states the buffer default for :StrdlEval')
  test.ok(by_key[':StrdlVisual <action> / <leader>sv']:find('hydra', 1, true) ~= nil,
    'tutorial lists the Hydra visual action')
  test.ok(by_key[':StrdlSamples [filter]']:find('network', 1, true) ~= nil,
    'tutorial describes the full sample picker')
  test.ok(table.concat(lines, '\n'):find('hydra', 1, true) ~= nil,
    'rendered cheatsheet includes Hydra')
end)

--- The vim.ui.img-only boundary is stated clearly on every short surface.
test.run('visual backend boundary is explicit with no fallback claims', function()
  local docs = {
    'README.md', 'doc/strdl.txt', 'docs/USER_MANUAL.md',
  }
  for _, path in ipairs(docs) do
    local text = read(path)
    test.ok(text:find('vim.ui.img', 1, true) ~= nil,
      path .. ' names vim.ui.img as the visual backend')
    test.ok(text:find('0.13', 1, true) ~= nil,
      path .. ' states the Neovim 0.13+ requirement')
    test.ok(text:find('text fallback', 1, true) ~= nil,
      path .. ' states there is no text fallback')
  end
  local spec = read('SPEC.md')
  test.ok(spec:find('Operator-confirmed permanent non-goal', 1, true) ~= nil,
    'SPEC.md records the operator-confirmed non-goal')
end)

test.finish()
