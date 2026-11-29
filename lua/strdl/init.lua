local M = {}

local config = require('strdl.config')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local health = require('strdl.health')

M.config = config
M.filetype = filetype
M.ts = ts
M.health = health

local setup_complete = false

local function version_supported()
  local v = vim.version()
  return v.major > 0 or v.minor >= 11
end

local function define_commands()
  if vim.api.nvim_get_commands({})['StrdlInfo'] == nil then
    vim.api.nvim_create_user_command('StrdlInfo', function()
      M.show_info()
    end, { nargs = 0, desc = 'Show strdl.nvim buffer, parser, LSP, runtime, and visual state' })
  end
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
  local clients = {}
  if vim.lsp.get_clients then
    clients = vim.lsp.get_clients({ bufnr = 0 }) or {}
  end

  return {
    session = 'default',
    neovim = vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch,
    buffer = vim.api.nvim_get_current_buf(),
    filetype = vim.bo.filetype,
    parser = ts.status(),
    lsp = { client_count = #clients },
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
    '  LSP clients: ' .. tostring(info.lsp.client_count),
    '  runtime: enable=' .. tostring(info.runtime.enable) .. ' provider=' .. info.runtime.provider
      .. ' consent=' .. info.runtime.consent,
    '  visual: enable=' .. tostring(info.visual.enable) .. ' source=' .. info.visual.default_source
      .. ' layout=' .. info.visual.layout,
  }
  vim.notify(table.concat(lines, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
end

function M.health_report()
  return health.report()
end

function M.checkhealth()
  health.check()
end

return M
