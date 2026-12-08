local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')

local function notify(message, level)
  vim.notify('strdl.nvim: ' .. message, level or vim.log.levels.INFO, { title = 'strdl.nvim' })
end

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
function M.lsp_bin()
  local bin = M.paths().lsp_bin
  return vim.fn.executable(bin) == 1 and bin or nil
end

-- The published server has no --version flag; read the installed package
-- metadata instead so a stale binary is not mistaken for the pin.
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

function M.plan(installed_version)
  local cfg = config.get() or config.defaults()
  local paths = M.paths()
  local parser = ts.status()
  local version = installed_version ~= nil and installed_version or M.installed_version()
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
    prerequisites = {
      node = vim.fn.executable('node') == 1,
      npm = vim.fn.executable('npm') == 1,
      tar = vim.fn.executable('tar') == 1,
      tree_sitter = vim.fn.executable('tree-sitter') == 1,
    },
  }
end

function M.summary()
  local plan = M.plan()
  local lines = {
    'Install Strudel tooling into ' .. plan.lsp.bin:gsub('/node_modules/.bin/.*$', ''),
    'LSP: ' .. table.concat(plan.lsp.cmd, ' '),
    'Parser: tree-sitter-strudel@' .. plan.parser.pin .. ' via npm pack + tree-sitter build',
    'Requires tree-sitter >= 0.25, npm, tar and node. npm contacts the registry; no plugin telemetry.',
  }
  return table.concat(lines, '\n')
end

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
  return table.concat(lines, '\n')
end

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

    if result.ok then
      pcall(restart)
    end
    result.message = message_for(result)
    notify(result.message, result.ok and vim.log.levels.INFO or vim.log.levels.ERROR)
    return result
  end

  if opts.assume_yes then
    return execute()
  end

  vim.ui.select({ 'Install', 'Cancel' }, { prompt = M.summary() }, function(choice)
    if choice ~= 'Install' then
      notify('Bootstrap cancelled', vim.log.levels.WARN)
      return
    end
    execute()
  end)
  return { ok = true, pending = true, message = 'Awaiting confirmation' }
end

return M
