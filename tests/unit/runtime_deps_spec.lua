--- Opt-in helper dependency installer specs for strdl.nvim.
--
-- Covers plan construction, confirmation, prerequisite gating, npm failure
-- reporting, manifest verification and idempotence. Every npm invocation is
-- injected; no real npm, network, browser or install runs in the gate.
---@module 'tests.unit.runtime_deps_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local runtime_deps = require('strdl.runtime_deps')

local original_notify = vim.notify
rawset(vim, 'notify', function() end)

--- Build a deterministic install plan with fake paths.
---@param installed boolean Whether the manifest should be reported present.
---@return table Plan with injected prerequisites and command.
---@private
local function fake_plan(installed)
  local helper = '/fake/strdl/runtime-helper'
  return {
    plugin_root = '/fake/strdl',
    helper_root = helper,
    cmd = { 'npm', 'ci', '--prefix', helper },
    manifest = helper .. '/node_modules/playwright-core/package.json',
    installed = installed,
    prerequisites = { npm = true, helper = true, writable = true },
  }
end

test.run('plan names the exact pinned install command and target', function()
  local base = vim.fn.tempname() .. '-strdl-runtime-deps'
  local helper = base .. '/runtime-helper'
  vim.fn.mkdir(helper .. '/node_modules/playwright-core', 'p')
  local package_file = io.open(helper .. '/package.json', 'w')
  package_file:write('{}')
  package_file:close()
  local manifest = io.open(helper .. '/node_modules/playwright-core/package.json', 'w')
  manifest:write('{}')
  manifest:close()
  local plan = runtime_deps.plan(base)
  test.eq(table.concat(plan.cmd, ' '),
    'npm ci --ignore-scripts --prefix ' .. helper,
    'command targets the plugin helper directory without install scripts')
  test.eq(plan.installed, true, 'manifest marks dependencies ready')
  test.eq(plan.prerequisites.helper, true, 'helper manifest is found')
  test.eq(plan.prerequisites.writable, true, 'helper directory is writable')
  local empty = runtime_deps.plan(vim.fn.tempname() .. '-strdl-no-helper')
  test.eq(empty.installed, false, 'missing manifest is reported as absent')
end)

test.run('summary shows the exact command and registry notice', function()
  local text = runtime_deps.summary(fake_plan(false))
  test.ok(text:find('npm ci --prefix /fake/strdl/runtime-helper', 1, true) ~= nil,
    'exact install command is shown')
  test.ok(text:find('registry', 1, true) ~= nil, 'registry contact is disclosed')
  test.ok(text:find('no plugin telemetry', 1, true) ~= nil,
    'telemetry boundary is restated')
end)

test.run('confirmation runs npm only after Install', function()
  local calls = {}
  local prompt = nil
  local ready = false
  local result = runtime_deps.run({
    plan = fake_plan(false),
    select = function(items, opts, callback)
      test.eq(items[1], 'Install', 'Install is the first choice')
      prompt = opts.prompt
      callback('Install')
    end,
    runner = function(cmd)
      calls[#calls + 1] = table.concat(cmd, ' ')
      ready = true
      return 0, '', ''
    end,
    verify = function() return ready end,
    notify = function() end,
  })
  test.eq(result.pending, true, 'run waits for confirmation')
  test.eq(#calls, 1, 'one npm command is run')
  test.ok(prompt ~= nil and prompt:find('npm ci --prefix', 1, true) ~= nil,
    'prompt carries the plan summary')
end)

test.run('cancelling confirmation changes nothing', function()
  local calls = 0
  local notices = {}
  local result = runtime_deps.run({
    plan = fake_plan(false),
    select = function(_, _, callback) callback('Cancel') end,
    runner = function()
      calls = calls + 1
      return 0, '', ''
    end,
    verify = function() return false end,
    notify = function(message) notices[#notices + 1] = message end,
  })
  test.eq(result.pending, true, 'cancellation still returns pending')
  test.eq(calls, 0, 'no npm command is run')
  test.ok(table.concat(notices, '\n'):find('cancelled', 1, true) ~= nil,
    'cancellation is reported')
end)

for _, name in ipairs({ 'npm', 'helper', 'writable' }) do
  test.run('missing ' .. name .. ' prerequisite refuses without npm', function()
    local plan = fake_plan(false)
    plan.prerequisites[name] = false
    local calls = 0
    local result = runtime_deps.run({
      plan = plan,
      assume_yes = true,
      runner = function()
        calls = calls + 1
        return 0, '', ''
      end,
      verify = function() return false end,
      notify = function() end,
    })
    test.eq(result.ok, false, 'install is refused')
    test.eq(calls, 0, 'no npm command is run')
    test.ok(result.message:find(name, 1, true) ~= nil,
      'missing prerequisite is named')
  end)
end

test.run('non-zero npm exit reports stderr', function()
  local verifies = 0
  local result = runtime_deps.run({
    plan = fake_plan(false),
    assume_yes = true,
    runner = function() return 1, 'stdout text', 'boom' end,
    verify = function()
      verifies = verifies + 1
      if verifies > 1 then
        error('verify must not run after a failed install')
      end
      return false
    end,
    notify = function() end,
  })
  test.eq(result.ok, false, 'failure is explicit')
  test.eq(result.error, 'boom', 'stderr is preserved')
  test.ok(result.message:find('boom', 1, true) ~= nil, 'message carries stderr')
end)

test.run('npm success without the manifest fails explicitly', function()
  local result = runtime_deps.run({
    plan = fake_plan(false),
    assume_yes = true,
    runner = function() return 0, '', '' end,
    verify = function() return false end,
    notify = function() end,
  })
  test.eq(result.ok, false, 'missing manifest is a failure')
  test.eq(result.installed, false, 'dependencies are not marked ready')
  test.ok(result.error:find('playwright-core', 1, true) ~= nil,
    'missing package is named')
end)

test.run('already installed skips npm', function()
  local calls = 0
  local result = runtime_deps.run({
    plan = fake_plan(true),
    assume_yes = true,
    runner = function()
      calls = calls + 1
      return 0, '', ''
    end,
    verify = function() return true end,
    notify = function() end,
  })
  test.eq(result.ok, true, 'ready result is reported')
  test.eq(result.installed, true, 'dependencies are marked ready')
  test.eq(calls, 0, 'npm is not run again')
end)

test.run('assume_yes skips confirmation', function()
  local confirmed = false
  runtime_deps.run({
    plan = fake_plan(false),
    assume_yes = true,
    select = function() confirmed = true end,
    runner = function() return 0, '', '' end,
    verify = function() return true end,
    notify = function() end,
  })
  test.eq(confirmed, false, 'no prompt is shown')
end)

test.run('default runner disables npm notices', function()
  local captured = nil
  local ready = false
  local original_system = vim.system
  vim.system = function(cmd, opts)
    captured = { cmd = cmd, env = opts.env }
    return {
      wait = function()
        ready = true
        return { code = 0, stdout = '', stderr = '' }
      end,
    }
  end
  local result = runtime_deps.run({
    plan = fake_plan(false),
    assume_yes = true,
    verify = function() return ready end,
    notify = function() end,
  })
  vim.system = original_system
  test.eq(result.ok, true, 'default runner succeeds')
  test.eq(captured.env.npm_config_audit, 'false', 'audit output is disabled')
  test.eq(captured.env.npm_config_fund, 'false', 'fund output is disabled')
  test.eq(captured.env.npm_config_update_notifier, 'false',
    'update notice is disabled')
end)

vim.notify = original_notify
test.finish()
