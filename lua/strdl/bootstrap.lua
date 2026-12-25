--- Opt-in provisioning of pinned LSP and Tree-sitter tooling for strdl.nvim.
--
-- Computes installation paths under `stdpath('data')/strdl`, plans installs
-- against the configured pins and, only after explicit user confirmation,
-- installs the pinned server and builds the pinned parser. This module is the
-- sole installer: `setup()` and the test gate never call it (ADR-0023). npm
-- may contact the registry after confirmation; no plugin telemetry is sent.
---@module 'strdl.bootstrap'

local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')

--- Emit a prefixed, titled strdl notification.
---@param message string Message text without the plugin prefix.
---@param level number|nil Vim log level; defaults to INFO.
---@private
---@return nil Nothing; the function acts through side effects.
local function notify(message, level)
  vim.notify('strdl.nvim: ' .. message, level or vim.log.levels.INFO, { title = 'strdl.nvim' })
end

--- Return the bootstrap installation paths.
--
-- All paths live under `stdpath('data')/strdl`, with npm tooling in the `npm`
-- subdirectory and the LSP executable in `node_modules/.bin`.
---@return table With `data`, `npm_prefix` and `lsp_bin` absolute paths.
---@see strdl.bootstrap.lsp_bin
function M.paths()
  local data = vim.fs.joinpath(vim.fn.stdpath('data'), 'strdl')
  local npm_prefix = vim.fs.joinpath(data, 'npm')
  return {
    data = data,
    npm_prefix = npm_prefix,
    lsp_bin = vim.fs.joinpath(npm_prefix, 'node_modules', '.bin', 'strudel-lsp-server'),
  }
end

-- Used by the LSP client and health report so a bootstrapped server is found
-- without changing the user's config or mutating PATH.
--- Locate a bootstrapped LSP server binary.
--
-- Returns nil unless the pinned binary is executable. The LSP client and
-- health report use this without changing the user's config or PATH.
---@return string|nil Absolute path to the executable, or nil.
---@see strdl.bootstrap.paths
function M.lsp_bin()
  local bin = M.paths().lsp_bin
  return vim.fn.executable(bin) == 1 and bin or nil
end

-- The published server has no --version flag; read the installed package
-- metadata instead so a stale binary is not mistaken for the pin.
--- Read the installed LSP server version from package metadata.
--
-- The published server has no `--version` flag, so `package.json` is read
-- instead; probing the binary would start a stdio session that never exits.
---@return string|nil The `version` field, or nil when absent or unreadable.
---@see strdl.bootstrap.plan
function M.installed_version()
  if not M.lsp_bin() then
    return nil
  end
  local package_path = vim.fs.joinpath(M.paths().data, 'npm', 'node_modules',
    'strudel-lsp-server', 'package.json')
  local file = io.open(package_path, 'r')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  local ok, data = pcall(vim.json.decode, content)
  return ok and type(data) == 'table' and type(data.version) == 'string'
    and data.version or nil
end

--- Compute the current provisioning plan.
--
-- Compares the installed LSP version, parser status and helper dependencies
-- with the configured pins and probes required executables. This is a read-only
-- calculation: nothing is installed.
---@param installed_version string|nil Override for the LSP version; otherwise read from disk.
---@return table With `lsp`, `parser`, `helper` and `prerequisites` sub-tables.
---@see strdl.bootstrap.run
function M.plan(installed_version)
  local cfg = vim.tbl_deep_extend('force', config.defaults(), config.get() or {})
  local paths = M.paths()
  local parser = ts.status()
  local version = installed_version ~= nil and installed_version or M.installed_version()
  local helper = require('strdl.runtime_deps').plan()
  return {
    lsp = {
      installed = version == cfg.lsp.pin,
      bin = paths.lsp_bin,
      prefix = paths.npm_prefix,
      pin = cfg.lsp.pin,
      cmd = {
        'npm', 'install', '--prefix', paths.npm_prefix,
        '--no-audit', '--no-fund', 'strudel-lsp-server@' .. cfg.lsp.pin,
      },
    },
    parser = {
      installed = parser.ready == true and parser.parser_version == cfg.parser.pin,
      pin = cfg.parser.pin,
    },
    helper = helper,
    prerequisites = {
      node = vim.fn.executable('node') == 1,
      npm = vim.fn.executable('npm') == 1,
      tar = vim.fn.executable('tar') == 1,
      tree_sitter = vim.fn.executable('tree-sitter') == 1,
    },
  }
end

--- Describe the pending installation in one human-readable string.
---@param plan table|nil Plan from `M.plan()`; defaults to the current plan.
---@return string Multi-line summary shown in the confirmation prompt.
---@see strdl.bootstrap.run
function M.summary(plan)
  plan = plan or M.plan()
  local lines = {
    'Install Strudel tooling into ' .. plan.lsp.bin:gsub('/node_modules/.bin/.*$', ''),
    'LSP: ' .. table.concat(plan.lsp.cmd, ' '),
    'Parser: tree-sitter-strudel@' .. plan.parser.pin .. ' via npm pack + tree-sitter build',
  }
  if plan.helper and not plan.helper.installed then
    lines[#lines + 1] = 'Helper deps: ' .. table.concat(plan.helper.cmd, ' ')
    lines[#lines + 1] = 'Helper deps need a writable plugin directory; skipped if unavailable.'
  end
  lines[#lines + 1] =
    'Requires tree-sitter >= 0.25, npm, tar and node. npm contacts the registry; no plugin telemetry.'
  return table.concat(lines, '\n')
end

--- Run a provisioning command to completion.
--
-- Disables npm update notices, audit and funding output, then waits
-- synchronously for the process.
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

--- Build the human-readable bootstrap result message.
---@param result table Bootstrap result with `ok` and per-tool state.
---@return string One line per tool with its pin and status.
---@private
local function message_for(result)
  local lines = { result.ok and 'Bootstrap complete' or 'Bootstrap failed' }
  if result.lsp.installed then
    lines[#lines + 1] = 'LSP ' .. result.lsp.pin .. ': ready'
  else
    lines[#lines + 1] = 'LSP ' .. result.lsp.pin .. ': ' .. tostring(result.lsp.error or 'not installed')
  end
  if result.parser.installed then
    lines[#lines + 1] = 'Parser ' .. result.parser.pin .. ': ready'
  else
    lines[#lines + 1] = 'Parser ' .. result.parser.pin .. ': ' .. tostring(result.parser.error or 'not installed')
  end
  if result.helper then
    if result.helper.installed then
      lines[#lines + 1] = 'Helper deps: ready'
    else
      lines[#lines + 1] = 'Helper deps: ' .. tostring(result.helper.error or 'not installed')
    end
  end
  return table.concat(lines, '\n')
end

--- Provision pinned tooling after explicit user confirmation.
--
-- This is the only entry point that installs software. Unless `assume_yes` is
-- true, `vim.ui.select` requires the user to choose Install; cancelling warns
-- and changes nothing. On confirmation it checks prerequisites, creates the
-- npm prefix, installs the pinned LSP, builds the pinned parser, installs
-- helper dependencies when the plugin directory is writable, and restarts the
-- LSP client on success. Every step is injectable for deterministic tests.
-- Never called from `setup()` or the test gate (ADR-0023, ADR-0056).
-- Notifications are emitted and npm may contact the registry, but no plugin
-- telemetry is sent.
---@param opts table|nil Options: `assume_yes`, `plan`, `runner`, `parser_install`, `helper_install`, `restart`, `verify_lsp`, `mkdir`.
---@return table Result with `ok`, per-tool state and `message`, or `pending` when awaiting confirmation.
---@see strdl.bootstrap.plan
---@see strdl.bootstrap.summary
function M.run(opts)
  opts = opts or {}
  local plan = opts.plan or M.plan()
  local runner = opts.runner or default_runner
  local parser_install = opts.parser_install or function()
    return ts.install()
  end
  local restart = opts.restart or function()
    local ok, lsp = pcall(require, 'strdl.lsp')
    if ok and lsp.restart then
      return lsp.restart()
    end
  end
  local verify_lsp = opts.verify_lsp or function()
    return M.installed_version() == plan.lsp.pin and M.lsp_bin() or nil
  end
  local mkdir = opts.mkdir or vim.fn.mkdir
  local helper_install = opts.helper_install or function(helper_plan)
    return require('strdl.runtime_deps').run({
      assume_yes = true,
      plan = helper_plan,
      notify = function() end,
    })
  end

  --- Execute the confirmed provisioning steps.
  --
  -- Skips tools already at their pins, reports missing prerequisites, verifies
  -- the installed binary, installs the parser, restarts the LSP on success and
  -- notifies the final outcome. Mutates the filesystem and may spawn npm and
  -- tree-sitter processes.
  ---@return table Final result with `ok`, per-tool state and `message`.
  ---@private
  local function execute()
    local missing = {}
    for name, present in pairs(plan.prerequisites) do
      if not present then
        missing[#missing + 1] = name
      end
    end
    if #missing > 0 then
      table.sort(missing)
      local result = {
        ok = false,
        lsp = { installed = false, pin = plan.lsp.pin, error = 'skipped' },
        parser = { installed = false, pin = plan.parser.pin, error = 'skipped' },
        message = 'Missing prerequisites: ' .. table.concat(missing, ', '),
      }
      notify(result.message, vim.log.levels.ERROR)
      return result
    end

    local result = {
      ok = true,
      lsp = { installed = plan.lsp.installed, pin = plan.lsp.pin },
      parser = { installed = plan.parser.installed, pin = plan.parser.pin },
    }
    if plan.helper then
      result.helper = {
        installed = plan.helper.installed == true,
        root = plan.helper.helper_root,
      }
    end

    if not result.lsp.installed then
      mkdir(plan.lsp.prefix or plan.lsp.bin, 'p')
      local code, stdout, stderr = runner(plan.lsp.cmd)
      if code == 0 then
        result.lsp.installed = verify_lsp() ~= nil
        if not result.lsp.installed then
          result.ok = false
          result.lsp.error = 'npm install completed but the server executable was not found'
        end
      else
        result.ok = false
        result.lsp.error = stderr ~= '' and stderr or stdout
      end
    end

    if not result.parser.installed then
      local installed, install_err = parser_install()
      if installed then
        result.parser.installed = true
      else
        result.ok = false
        result.parser.error = install_err
      end
    end

    if plan.helper and not result.helper.installed then
      local helper_result = helper_install(plan.helper) or {}
      result.helper.installed = helper_result.installed == true
      result.helper.error = helper_result.error
      if not result.helper.installed
        and not (type(helper_result.error) == 'string'
          and helper_result.error:find('Missing prerequisites:', 1, true)) then
        result.ok = false
      end
    end

    if result.ok then
      local restarted, restart_err = pcall(restart)
      if not restarted then
        result.restart_error = tostring(restart_err)
      end
    end
    result.message = message_for(result)
    if result.restart_error then
      result.message = result.message .. '; LSP restart failed: ' .. result.restart_error
    end
    local level = not result.ok and vim.log.levels.ERROR
      or (result.restart_error and vim.log.levels.WARN or vim.log.levels.INFO)
    notify(result.message, level)
    return result
  end

  if opts.assume_yes then
    return execute()
  end

  vim.ui.select({ 'Install', 'Cancel' }, { prompt = M.summary(plan) }, function(choice)
    if choice ~= 'Install' then
      notify('Bootstrap cancelled', vim.log.levels.WARN)
      return
    end
    execute()
  end)
  return { ok = true, pending = true, message = 'Awaiting confirmation' }
end

return M
