--- Opt-in tooling bootstrap specs for strdl.nvim.
--
-- Covers `strdl.bootstrap` plan construction, pinned install commands,
-- prerequisite gating, failure reporting, confirmation cancellation and use
-- of a bootstrapped LSP binary. Install actions are confined to explicit
-- `bootstrap.run` calls with injected commands; `config.setup` only publishes
-- configuration and never provisions tools. Deterministic and local: no real
-- LSP, browser, network, or visible window is involved.
---@module 'tests.unit.bootstrap_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local bootstrap = require('strdl.bootstrap')
local config = require('strdl.config')
local lsp = require('strdl.lsp')

local original_notify = vim.notify
--- Silence notifications while bootstrap scenarios run.
--
-- Global stub replaced for the spec and restored at the end; arguments are
-- discarded and no value is produced.
---@note Anonymous stub with no declared parameters or return values.
---@private
---@return nil Nothing; the function acts through side effects.
rawset(vim, 'notify', function() end)

--- Build a deterministic bootstrap plan with fake paths and pins.
--
-- Mirrors `bootstrap.plan()` using config pins under a fake user data prefix so
-- install commands can be asserted without touching the filesystem.
---@return table Plan with `lsp`, `parser` and `prerequisites` fields.
---@private
local function fake_plan()
  return {
    lsp = {
      installed = false,
      bin = '/fake/strdl/npm/node_modules/.bin/strudel-lsp-server',
      prefix = '/fake/strdl/npm',
      pin = config.defaults().lsp.pin,
      cmd = { 'npm', 'install', '--prefix', '/fake/strdl/npm', 'strudel-lsp-server@' .. config.defaults().lsp.pin },
    },
    parser = { installed = false, pin = config.defaults().parser.pin },
    prerequisites = { node = true, npm = true, tar = true, tree_sitter = true },
  }
end

test.run('plan uses config pins and the user data prefix', function()
  local plan = bootstrap.plan()
  local defaults = config.defaults()
  test.eq(plan.lsp.pin, defaults.lsp.pin, 'LSP pin comes from config')
  test.eq(plan.parser.pin, defaults.parser.pin, 'parser pin comes from config')
  test.ok(table.concat(plan.lsp.cmd, ' '):find('strudel-lsp-server@' .. defaults.lsp.pin, 1, true) ~= nil,
    'npm install command uses the configured pin')
  test.ok(plan.lsp.prefix:find(vim.fs.joinpath('strdl', 'npm'), 1, true) ~= nil,
    'LSP installs below the Neovim data directory')
end)

test.run('plan treats a stale installed LSP as not installed', function()
  local pin = config.defaults().lsp.pin
  test.eq(bootstrap.plan(pin).lsp.installed, true, 'matching version is installed')
  test.eq(bootstrap.plan('1.3.0').lsp.installed, false,
    'a stale binary is reinstalled rather than reported ready')
end)

test.run('run installs LSP and parser with injected commands', function()
  local commands = {}
  local raw_command = nil
  local parser_calls = 0
  local restart_calls = 0
  local result = bootstrap.run({
    plan = fake_plan(),
    assume_yes = true,
    mkdir = function() end,
    verify_lsp = function() return '/fake/strdl/npm/node_modules/.bin/strudel-lsp-server' end,
    runner = function(cmd)
      raw_command = cmd
      commands[#commands + 1] = table.concat(cmd, ' ')
      return 0, '', ''
    end,
    parser_install = function()
      parser_calls = parser_calls + 1
      return true
    end,
    restart = function()
      restart_calls = restart_calls + 1
    end,
  })
  test.eq(result.ok, true, 'bootstrap succeeds')
  test.eq(#commands, 1, 'one npm command is run')
  test.eq(type(raw_command), 'table', 'npm command is an argument array, not a shell string')
  test.ok(#raw_command >= 5, 'npm command has explicit arguments')
  test.eq(parser_calls, 1, 'parser install is run once')
  test.eq(restart_calls, 1, 'LSP is restarted after success')
end)

test.run('run refuses to install without prerequisites', function()
  local plan = fake_plan()
  plan.prerequisites.tree_sitter = false
  local called = false
  local result = bootstrap.run({
    plan = plan,
    assume_yes = true,
    mkdir = function() end,
    runner = function()
      called = true
      return 0, '', ''
    end,
    parser_install = function() return true end,
    restart = function() end,
  })
  test.eq(result.ok, false, 'missing prerequisite fails the run')
  test.eq(called, false, 'no install command is run')
  test.ok(result.message:find('tree_sitter', 1, true) ~= nil, 'message names the missing prerequisite')
end)

test.run('run surfaces npm failures', function()
  local result = bootstrap.run({
    plan = fake_plan(),
    assume_yes = true,
    mkdir = function() end,
    runner = function()
      return 1, '', 'registry error'
    end,
    parser_install = function() return true end,
    restart = function() end,
  })
  test.eq(result.ok, false, 'npm failure fails the run')
  test.ok(result.lsp.error:find('registry error', 1, true) ~= nil, 'stderr is reported')
end)

test.run('confirmation cancel performs no install', function()
  local original_select = vim.ui.select
  local called = false
  rawset(vim.ui, 'select', function(_, _, callback)
    callback('Cancel')
  end)
  local result = bootstrap.run({
    plan = fake_plan(),
    runner = function()
      called = true
      return 0, '', ''
    end,
    parser_install = function() return true end,
    restart = function() end,
  })
  vim.ui.select = original_select
  test.eq(result.pending, true, 'run waits for confirmation')
  test.eq(called, false, 'cancel skips the npm command')
end)

test.run('LSP config uses a bootstrapped server when present', function()
  local original = bootstrap.lsp_bin
  rawset(bootstrap, 'lsp_bin', function() return '/fake/strdl/npm/node_modules/.bin/strudel-lsp-server' end)
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(lsp.config().cmd[1], '/fake/strdl/npm/node_modules/.bin/strudel-lsp-server',
    'bootstrapped executable replaces the bare command')
  bootstrap.lsp_bin = original
end)

vim.notify = original_notify
test.finish()
