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
    test.eq(text:find('strudel%-lsp%-server[@ ]1.8.0', 1, false), nil,
      path .. ' has no previous LSP requirement')
    test.ok(text:find('tree-sitter-strudel@2.1.1', 1, true) == nil,
      path .. ' has no stale parser requirement')
    test.ok(text:find('tree-sitter-strudel@2.2.1', 1, true) == nil,
      path .. ' has no previous parser requirement')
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
  test.eq(#names, 59, 'all 59 registered commands exist')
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

--- Return whether a repository-relative file exists without leaking its handle.
---@param rel string Path relative to the repository root.
---@return boolean True when the file can be opened.
---@private
local function exists(rel)
  local fh = io.open(root .. '/' .. rel, 'r')
  if not fh then
    return false
  end
  fh:close()
  return true
end

--- Release status has one owner and historical plans are physically separated.
test.run('release status owner and historical plan separation stay consistent', function()
  local release = read('docs/RELEASE.md')
  local status = release:match('%*%*Status:%*%* ([^\n]+)') or ''
  local current = status:match('(v%d+%.%d+%.%d+)')
  test.ok(current ~= nil, 'RELEASE.md status line names the current release')

  for _, path in ipairs({ 'README.md', 'docs/VERSIONING.md', 'doc/strdl.txt' }) do
    local text = read(path)
    test.ok(text:find('RELEASE.md', 1, true) ~= nil,
      path .. ' points to the single release-status owner')
    test.eq(text:find('is the current release', 1, true), nil,
      path .. ' does not claim a competing current release')
    test.eq(text:find('is the current published', 1, true), nil,
      path .. ' does not claim a competing published release')
  end
  local help = read('doc/strdl.txt')
  local published = help:match('(v%d+%.%d+%.%d+) is published')
  if published then
    test.eq(published, current, 'Vim help publication evidence matches RELEASE.md')
  end

  local plans = {
    'BACKEND_CAPABILITIES', 'IMAGE_ONLY_VISUAL_PLAN', 'INLINE_ANIMATION_PLAN',
    'INLINE_LOOK_PARITY_PLAN', 'JS_TYPED_ANNOTATIONS_PLAN',
    'LUA_TYPED_ANNOTATIONS_PLAN', 'NATIVE_IMAGE_BACKEND_PLAN',
    'REAL_CANVAS_INLINE_PLAN', 'SIDEBAR_TABS_PLAN', 'SIDEBAR_TREE_PLAN',
    'STRDL_INSTALL_RUNTIME_PLAN', 'STRDL_SIDEBAR_PLAN',
    'STRUDEL_1_4_0_PIN_STUDY', 'STRUDEL_REFERENCE_PLAN',
    'VISUAL_ENGINE_PHASE0', 'VISUALIZATION_ENGINE_PLAN',
    'VISUALIZATION_INTEGRATION',
  }
  for _, name in ipairs(plans) do
    test.eq(exists('docs/' .. name .. '.md'), false,
      name .. ' is not at docs/ root')
    test.eq(exists('docs/archive/plans/' .. name .. '.md'), true,
      name .. ' lives under docs/archive/plans/')
  end
  local index = read('docs/README.md')
  test.ok(index:find('archive/plans/', 1, true) ~= nil,
    'docs/README.md indexes the historical plans directory')
end)

--- Public module re-exports every API function proxied by user commands.
---
--- `commands.setup` receives the `strdl` module table, so a proxied API name
--- missing from `init.lua`'s `api_names` fails only when the command runs.
test.run('public module re-exports every API proxied by commands', function()
  local strdl = require('strdl')
  local source = read('lua/strdl/commands.lua')
  local seen = {}
  for name in source:gmatch('[^.%w]api%.([%a_][%w_]*)') do
    if not seen[name] then
      seen[name] = true
      test.ok(strdl[name] ~= nil,
        'strdl exposes ' .. name .. ' proxied by commands.lua')
    end
  end
  test.ok(seen.mixer, 'commands.lua proxies mixer')
  test.eq(type(strdl.mixer), 'function', 'strdl.mixer is callable')
  test.eq(type(strdl.preview), 'function', 'strdl.preview is callable')
end)

test.finish()
