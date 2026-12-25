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

test.run('confirmation text uses the injected plan', function()
  local original_select = vim.ui.select
  local prompt = nil
  rawset(vim.ui, 'select', function(_, opts, callback)
    prompt = opts.prompt
    callback('Cancel')
  end)
  local plan = fake_plan()
  plan.lsp.cmd = { 'npm', 'install', '--prefix', '/custom/prefix', 'strudel-lsp-server@1.8.0' }
  bootstrap.run({ plan = plan })
  vim.ui.select = original_select
  test.ok(prompt ~= nil and prompt:find('/custom/prefix', 1, true) ~= nil,
    'prompt reflects the injected plan commands and target')
end)

test.run('plan includes the helper dependency step', function()
  local plan = bootstrap.plan()
  test.ok(type(plan.helper) == 'table', 'helper plan is included')
  test.ok(table.concat(plan.helper.cmd, ' '):find('npm ci --ignore-scripts --prefix', 1, true) ~= nil,
    'helper install uses npm ci without lifecycle scripts')
  test.ok(bootstrap.summary():find('Helper deps:', 1, true) ~= nil
    or plan.helper.installed == true, 'summary names helper deps when pending')
end)

test.run('bootstrap installs LSP, parser and helper deps in one run', function()
  local plan = fake_plan()
  plan.helper = {
    installed = false,
    helper_root = '/fake/plugin/runtime-helper',
    cmd = { 'npm', 'ci', '--prefix', '/fake/plugin/runtime-helper' },
  }
  local helper_calls = 0
  local result = bootstrap.run({
    plan = plan,
    assume_yes = true,
    mkdir = function() end,
    verify_lsp = function() return '/fake/bin' end,
    runner = function() return 0, '', '' end,
    parser_install = function() return true end,
    helper_install = function()
      helper_calls = helper_calls + 1
      return { ok = true, installed = true }
    end,
    restart = function() end,
  })
  test.eq(result.ok, true, 'bootstrap succeeds')
  test.eq(helper_calls, 1, 'helper deps are installed once')
  test.eq(result.helper.installed, true, 'helper result is reported')
  test.ok(result.message:find('Helper deps: ready', 1, true) ~= nil,
    'final message includes helper status')
end)

test.run('unwritable plugin dir skips helper deps without failing bootstrap', function()
  local plan = fake_plan()
  plan.helper = {
    installed = false,
    helper_root = '/fake/plugin/runtime-helper',
    cmd = { 'npm', 'ci', '--prefix', '/fake/plugin/runtime-helper' },
  }
  local result = bootstrap.run({
    plan = plan,
    assume_yes = true,
    mkdir = function() end,
    verify_lsp = function() return '/fake/bin' end,
    runner = function() return 0, '', '' end,
    parser_install = function() return true end,
    helper_install = function()
      return { ok = false, installed = false, error = 'Missing prerequisites: writable' }
    end,
    restart = function() end,
  })
  test.eq(result.ok, true, 'LSP and parser still succeed')
  test.eq(result.helper.installed, false, 'helper step is skipped')
  test.ok(result.message:find('Missing prerequisites: writable', 1, true) ~= nil,
    'skip reason is reported')
end)

test.run('helper npm failure fails bootstrap', function()
  local plan = fake_plan()
  plan.helper = {
    installed = false,
    helper_root = '/fake/plugin/runtime-helper',
    cmd = { 'npm', 'ci', '--prefix', '/fake/plugin/runtime-helper' },
  }
  local result = bootstrap.run({
    plan = plan,
    assume_yes = true,
    mkdir = function() end,
    verify_lsp = function() return '/fake/bin' end,
    runner = function() return 0, '', '' end,
    parser_install = function() return true end,
    helper_install = function()
      return { ok = false, installed = false, error = 'npm ci failed' }
    end,
    restart = function() end,
  })
  test.eq(result.ok, false, 'helper npm failure fails bootstrap')
  test.ok(result.message:find('npm ci failed', 1, true) ~= nil, 'npm error is reported')
end)

vim.notify = original_notify
test.finish()
