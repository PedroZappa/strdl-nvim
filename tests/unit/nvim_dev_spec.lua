--- Deterministic unit spec for the `nvim-dev.sh` development launcher.
--
-- Launches a headless child Neovim whose runtimepath is reset by a simulated
-- plugin manager, then asserts that the dev checkout wins over a published
-- plugin and that the load guard prevents default setup. Uses only local
-- scripts and temporary files.
---@module 'tests.unit.nvim_dev_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

--- Normalize path separators for cross-platform assertions.
--
-- Neovim prints source paths with the platform separator, while the test root
-- comes from the shell runner. Only the separator is compared here.
---@param path string Path printed by Neovim or computed by the test.
---@return string Path with forward slashes.
---@private
local function portable_path(path)
  return (path:gsub('\\', '/'))
end

--- Read a local repository file into a string.
---@param path string Absolute path of the file to read.
---@return string File contents.
---@throws Raises an assertion error when the file cannot be opened.
---@private
local function read(path)
  local file = assert(io.open(path, 'r'), 'missing launcher: ' .. path)
  local content = file:read('*a')
  file:close()
  return content
end

local init_file = vim.fn.tempname() .. '.lua'
local check = table.concat({
  "lua print('DEV_SOURCE=' .. tostring(debug.getinfo(require('strdl').setup).source));",
  "print('DEV_ROOT=' .. require('strdl.ts').plugin_root());",
  "print('LOADED_GUARD=' .. tostring(vim.g.loaded_strdl))",
}, '')

--- Native Windows Neovim needs drive-qualified paths, not Git Bash MSYS paths.
test.run('nvim-dev translates MSYS paths for native Neovim', function()
  local launcher = read(root .. '/scripts/nvim-dev.sh')
  test.ok(launcher:find('command -v cygpath', 1, true) ~= nil,
    'the launcher detects the path converter')
  test.ok(launcher:find('cygpath -m', 1, true) ~= nil,
    'MSYS paths become drive-qualified paths')
  test.ok(launcher:find('native_path "$plugin_root"', 1, true) ~= nil,
    'the Lua bootstrap receives a native plugin root')
  test.ok(launcher:find('native_path "$bootstrap"', 1, true) ~= nil,
    'Neovim receives a native bootstrap path')
end)

test.run('nvim-dev overrides the published plugin after a manager-style rtp reset', function()
  local init = assert(io.open(init_file, 'w'))
  -- Simulate a plugin manager that resets runtimepath during setup() and then
  -- configures the plugin from a published checkout on that new path.
  init:write(table.concat({
    'vim.opt.rtp = { vim.env.VIMRUNTIME }',
    'require("strdl").setup({ config_version = 1 })',
  }, '\n'))
  init:close()

  local result = vim.system({
    'sh', root .. '/scripts/nvim-dev.sh', '--headless', '-u', init_file,
    '-c', check, '-c', 'qa!',
  }, { text = true }):wait()
  vim.fn.delete(init_file)
  local output = result.stdout .. result.stderr

  test.eq(result.code, 0, 'dev Neovim launch succeeds')
  local printed = portable_path(output)
  local expected_root = portable_path(root)
  test.ok(printed:find('DEV_SOURCE=@' .. expected_root .. '/lua/strdl/init.lua', 1, true) ~= nil,
    'setup comes from the dev checkout, not the published plugin: ' .. output)
  test.ok(printed:find('DEV_ROOT=' .. expected_root, 1, true) ~= nil,
    'plugin root resolves to the dev checkout: ' .. output)
  test.ok(output:find('LOADED_GUARD=1', 1, true) ~= nil,
    'published plugin/strdl.lua cannot set up with defaults first')
end)

test.finish()
