local M = {}

local config = require('strdl.config')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local health = require('strdl.health')

M.config = config
M.filetype = filetype
M.ts = ts
M.lsp = lsp
M.health = health

local setup_complete = false

local function version_supported()
  local v = vim.version()
  return v.major > 0 or v.minor >= 11
end

local function define_command(name, callback, opts)
  if vim.api.nvim_get_commands({})[name] == nil then
    vim.api.nvim_create_user_command(name, callback, opts)
  end
end

local function define_commands()
  define_command('StrdlInfo', function()
    M.show_info()
  end, { nargs = 0, desc = 'Show strdl.nvim buffer, parser, LSP, runtime, and visual state' })

  define_command('StrdlRestartLsp', function()
    M.restart_lsp()
  end, { nargs = 0, desc = 'Restart the strudel language server' })

  define_command('StrdlDiagnostics', function(args)
    M.diagnostics(args.args)
  end, {
    nargs = 1,
    complete = function()
      return { 'mute', 'unmute', 'toggle' }
    end,
    desc = 'Mute, unmute, or toggle strudel diagnostic display',
  })
end

function M.setup(opts)
  if not version_supported() then
    vim.notify('strdl.nvim requires Neovim 0.11 or newer', vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end

  local ok = config.setup(opts or {})
  if not ok then
    return false
  end

  filetype.setup(config.get())
  local ts_ok, ts_err = ts.setup(config.get())
  if not ts_ok then
    vim.notify('strdl.nvim parser not registered: ' .. tostring(ts_err), vim.log.levels.WARN, { title = 'strdl.nvim' })
  end

  local lsp_ok, lsp_err = pcall(lsp.setup)
  if not lsp_ok then
    vim.notify('strdl.nvim LSP not registered: ' .. tostring(lsp_err), vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end
  lsp.sync_settings()

  define_commands()
  setup_complete = true
  return M
end

function M.is_setup()
  return setup_complete
end

function M.on_filetype(bufnr)
  filetype.on_attach(bufnr or 0)
end

function M.info()
  local cfg = config.get() or config.defaults()

  return {
    session = 'default',
    neovim = vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch,
    buffer = vim.api.nvim_get_current_buf(),
    filetype = vim.bo.filetype,
    parser = ts.status(),
    lsp = lsp.status(),
    runtime = {
      enable = cfg.runtime.enable,
      provider = cfg.runtime.provider,
      consent = health.report().runtime.consent,
    },
    visual = {
      enable = cfg.visual.enable,
      sources = vim.deepcopy(cfg.visual.sources),
      default_source = cfg.visual.default_source,
      layout = cfg.visual.layout,
    },
  }
end

function M.show_info()
  local info = M.info()
  local lines = {
    'strdl.nvim info',
    '  session: ' .. info.session,
    '  neovim: ' .. info.neovim,
    '  buffer: ' .. tostring(info.buffer) .. ' (' .. info.filetype .. ')',
    '  parser: ' .. (info.parser.ready and 'ready' or 'unavailable') .. ' ' .. tostring(info.parser.parser_path or info.parser.error),
    '  parser pin: ' .. info.parser.pin .. ' (detected: ' .. info.parser.parser_version .. ')',
    '  queries: highlights=' .. tostring(info.parser.queries.highlights and info.parser.queries.highlights.ok)
      .. ' locals=' .. tostring(info.parser.queries.locals and info.parser.queries.locals.ok),
    '  LSP: enable=' .. tostring(info.lsp.enable) .. ' pin=' .. info.lsp.pin
      .. ' clients=' .. tostring(info.lsp.client_count) .. ' diagnostics=' .. info.lsp.diagnostics,
    '  runtime: enable=' .. tostring(info.runtime.enable) .. ' provider=' .. info.runtime.provider
      .. ' consent=' .. info.runtime.consent,
    '  visual: enable=' .. tostring(info.visual.enable) .. ' source=' .. info.visual.default_source
      .. ' layout=' .. info.visual.layout,
  }
  vim.notify(table.concat(lines, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
end

function M.restart_lsp()
  return lsp.restart()
end

function M.diagnostics(action)
  return lsp.diagnostics(action)
end

function M.health_report()
  return health.report()
end

function M.checkhealth()
  health.check()
end

return M
