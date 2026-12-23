--- In-editor installation for hidden-runtime helper npm dependencies.
--
-- Owns the opt-in `npm ci --prefix runtime-helper` workflow: plan, confirm,
-- run and verify. Separate from `strdl.bootstrap`, which installs the LSP and
-- parser. Never called from `setup()`, the test gate, or the runtime start path
-- (ADR-0056). No telemetry is emitted.
---@module 'strdl.runtime_deps'

local M = {}

local ts = require('strdl.ts')

--- Build the helper install plan for a plugin checkout.
--
-- Reads filesystem metadata only; no process is spawned. `installed` reflects
-- the pinned `playwright-core` manifest, the only package the Node helper needs
-- from npm.
---@param plugin_root string|nil Directory containing `runtime-helper/`; defaults to the plugin root.
---@return table Plan with `plugin_root`, `helper_root`, `cmd`, `manifest`, `installed` and `prerequisites`.
---@see strdl.runtime_deps.run
function M.plan(plugin_root)
  local root = plugin_root or ts.plugin_root()
  local helper_root = vim.fs.joinpath(root, 'runtime-helper')
  local manifest = vim.fs.joinpath(helper_root, 'node_modules',
    'playwright-core', 'package.json')
  return {
    plugin_root = root,
    helper_root = helper_root,
    cmd = { 'npm', 'ci', '--ignore-scripts', '--prefix', helper_root },
    manifest = manifest,
    installed = vim.fn.filereadable(manifest) == 1,
    prerequisites = {
      npm = vim.fn.executable('npm') == 1,
      helper = vim.fn.filereadable(vim.fs.joinpath(helper_root, 'package.json')) == 1,
      writable = vim.fn.filewritable(helper_root) == 2,
    },
  }
end

--- Build the confirmation text shown before an install.
--
-- Names the exact command and target so the operation stays auditable.
---@param plan table|nil Plan from `M.plan()`.
---@return string Multi-line confirmation text.
---@see strdl.runtime_deps.run
function M.summary(plan)
  local current = plan or M.plan()
  local lines = {
    'Install hidden-runtime helper dependencies into ' .. current.helper_root,
    'Command: ' .. table.concat(current.cmd, ' '),
    'Requires npm on PATH and a writable plugin directory. npm contacts the registry; no plugin telemetry.',
  }
  return table.concat(lines, '\n')
end

--- Run a provisioning command to completion without npm noise.
---@param cmd string[] Command and arguments to execute.
---@return number Process exit code.
---@return string Standard output.
---@return string Standard error.
---@private
local function default_runner(cmd)
  local result = vim.system(cmd, {
    text = true,
    env = {
      npm_config_update_notifier = 'false',
      npm_config_audit = 'false',
      npm_config_fund = 'false',
    },
  }):wait()
  return result.code, result.stdout, result.stderr
end

--- Verify that the helper dependency manifest is readable.
---@param plan table Plan from `M.plan()`.
---@return boolean True when `playwright-core` is installed.
---@private
local function default_verify(plan)
  return vim.fn.filereadable(plan.manifest) == 1
end

--- Emit a non-modal notice through `vim.notify`.
---@param message string Text to show.
---@param level number One of the `vim.log.levels` values.
---@return nil Nothing; the function acts through side effects.
---@private
local function notify(message, level)
  vim.notify('strdl.nvim: ' .. message, level)
end

--- Build the one-line result message for an install attempt.
---@param result table Result with `ok`, `installed` and an optional `error`.
---@param plan table Plan from `M.plan()`.
---@return string Human-readable outcome.
---@private
local function message_for(result, plan)
  if not result.ok then
    return 'Helper dependency install failed: ' .. tostring(result.error or 'unknown error')
  end
  if result.installed then
    return 'Helper dependencies ready: playwright-core installed in '
      .. plan.helper_root
  end
  return 'Helper dependencies ready'
end

--- Install helper dependencies after explicit user confirmation.
--
-- Unless `assume_yes` is true, `vim.ui.select` requires Install; cancellation
-- warns and changes nothing. Checks prerequisites, skips npm when the manifest
-- is present, runs the exact pinned command, verifies the result and reports a
-- non-modal outcome. Every side effect is injectable for deterministic tests.
-- Never called from `setup()` or the required gate (ADR-0056).
---@param opts table|nil Options: `assume_yes`, `plan`, `runner`, `verify`, `select`, `notify`.
---@return table Result with `ok`, `installed`, `message` and optional `error`, or `pending` while awaiting confirmation.
---@see strdl.runtime_deps.plan
---@see strdl.runtime_deps.summary
function M.run(opts)
  opts = opts or {}
  local plan = opts.plan or M.plan()
  local runner = opts.runner or default_runner
  local verify = opts.verify or default_verify
  local select_fn = opts.select or vim.ui.select
  local notify_fn = opts.notify or notify

  --- Execute the confirmed install steps.
  --
  -- Reports missing prerequisites, skips an already-installed manifest, runs
  -- npm once, verifies the result and notifies the outcome. May contact the
  -- registry and mutate `node_modules` in the plugin directory.
  ---@return table Final result with `ok`, `installed`, `message` and optional `error`.
  ---@private
  local function execute()
    local missing = {}
    for name, present in pairs(plan.prerequisites or {}) do
      if not present then
        missing[#missing + 1] = name
      end
    end
    if #missing > 0 then
      table.sort(missing)
      local result = {
        ok = false,
        installed = false,
        error = 'Missing prerequisites: ' .. table.concat(missing, ', '),
      }
      result.message = message_for(result, plan)
      notify_fn(result.message, vim.log.levels.ERROR)
      return result
    end

    if verify(plan) then
      local result = { ok = true, installed = true }
      result.message = message_for(result, plan)
      notify_fn(result.message, vim.log.levels.INFO)
      return result
    end

    local code, stdout, stderr = runner(plan.cmd)
    local result = { ok = false, installed = false }
    if code == 0 then
      result.installed = verify(plan) == true
      if result.installed then
        result.ok = true
      else
        result.error = 'playwright-core manifest missing after npm ci'
      end
    else
      local detail = stderr ~= '' and stderr or stdout
      result.error = detail ~= '' and detail
        or 'npm ci exited with code ' .. tostring(code)
    end
    result.message = message_for(result, plan)
    notify_fn(result.message, result.ok and vim.log.levels.INFO or vim.log.levels.ERROR)
    return result
  end

  if opts.assume_yes then
    return execute()
  end

  select_fn({ 'Install', 'Cancel' }, { prompt = M.summary(plan) }, function(choice)
    if choice ~= 'Install' then
      notify_fn('Helper dependency install cancelled', vim.log.levels.WARN)
      return
    end
    execute()
  end)
  return { ok = true, pending = true, message = 'Awaiting confirmation' }
end

return M
