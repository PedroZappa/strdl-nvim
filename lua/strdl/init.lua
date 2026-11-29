local M = {}

local config = require('strdl.config')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local runtime = require('strdl.runtime')
local visual = require('strdl.visual')
local health = require('strdl.health')

M.config = config
M.filetype = filetype
M.ts = ts
M.lsp = lsp
M.runtime = runtime
M.visual = visual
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

  define_command('StrdlStart', function()
    M.start()
  end, { nargs = 0, desc = 'Start the hidden strdl runtime without audio' })

  define_command('StrdlQuit', function()
    M.quit()
  end, { nargs = 0, desc = 'Stop and clean up the strdl runtime' })

  define_command('StrdlConnect', function()
    M.connect()
  end, { nargs = 0, desc = 'Attach the strdl runtime transport' })

  define_command('StrdlDisconnect', function()
    M.disconnect()
  end, { nargs = 0, desc = 'Detach the strdl runtime transport' })

  define_command('StrdlEnableAudio', function()
    M.grant_autoplay()
  end, { nargs = 0, desc = 'Grant autoplay consent for this session' })

  define_command('StrdlVisual', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local opts = {}
    if parts[1] and parts[1] ~= '' then
      opts.source = parts[1]
    end
    if parts[2] and parts[2] ~= '' then
      opts.layout = parts[2]
    end
    M.visual.show(opts)
    return nil
  end, {
    nargs = '*',
    complete = function(arg_lead)
      local sources = { 'draw', 'hydra', 'native', 'all' }
      local layouts = { 'float', 'split', 'buffer', 'focus' }
      if arg_lead:find(' ', 1, true) then
        return layouts
      end
      return vim.tbl_extend('force', sources, layouts)
    end,
    desc = 'Start or join Strudel visual streams',
  })

  define_command('StrdlVisualStop', function(args)
    M.visual.stop({ source = args.args == '' and 'all' or args.args })
    return nil
  end, {
    nargs = '?',
    complete = function()
      return { 'draw', 'hydra', 'native', 'all' }
    end,
    desc = 'Stop Strudel visual streams',
  })

  define_command('StrdlVisualSummary', function()
    local summary, err = M.visual.summary({})
    if err then
      vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if summary and summary.text then
      vim.notify(table.concat(summary.text, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
    return nil
  end, { nargs = 0, desc = 'Print the textual Strudel visual summary' })

  define_command('StrdlVisualSnapshot', function(args)
    local opts = {}
    if args.args ~= '' then
      opts.path = args.args
    end
    local result, err = M.visual.snapshot(opts)
    if err then
      vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
      return
    end
    if result then
      vim.notify('saved snapshot: ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
    return nil
  end, { nargs = '?', desc = 'Save a PNG snapshot of the active Strudel visual' })
end

function M.setup(opts)
  if not version_supported() then
    vim.notify('strdl.nvim requires Neovim 0.11 or newer', vim.log.levels.ERROR, { title = 'strdl.nvim' })
    return false
  end

  local ok, cfg = config.setup(opts or {})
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

  local runtime_ok, runtime_err = pcall(runtime.setup, {
    config = cfg,
    helper_path = type(cfg.runtime.helper) == 'table' and cfg.runtime.helper.path or nil,
  })
  if not runtime_ok then
    vim.notify('strdl.nvim runtime not initialized: ' .. tostring(runtime_err), vim.log.levels.ERROR, {
      title = 'strdl.nvim',
    })
    return false
  end

  visual.setup(cfg)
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
    runtime = runtime.instance() and runtime.instance():status() or {
      enable = cfg.runtime.enable,
      provider = cfg.runtime.provider,
      state = 'absent',
      session = cfg.runtime.default_session,
      consent = 'not granted',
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
    '  runtime: provider=' .. tostring(info.runtime.provider) .. ' session=' .. tostring(info.runtime.session)
      .. ' state=' .. tostring(info.runtime.state) .. ' consent=' .. tostring(info.runtime.consent),
    '  protocol: ' .. tostring(info.runtime.handshake and info.runtime.handshake.protocol_version or 'not handshaked'),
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

local function with_runtime(method, ...)
  local session = runtime.instance()
  if not session then
    return false
  end
  return session[method](session, ...)
end

function M.start(callback)
  return with_runtime('start', callback)
end

function M.quit(callback)
  local result = with_runtime('quit', callback)
  visual.cleanup('runtime_quit')
  return result
end

function M.connect(callback)
  return with_runtime('connect', callback)
end

function M.disconnect(callback)
  local result = with_runtime('disconnect', callback)
  visual.cleanup('runtime_disconnect')
  return result
end

function M.grant_autoplay(callback)
  return with_runtime('grant_autoplay', callback)
end

function M.status()
  local session = runtime.instance()
  return session and session:status() or { state = 'absent', session = 'default', provider = 'noop' }
end

function M.sessions()
  return runtime.sessions()
end

function M.health_report()
  return health.report()
end

function M.checkhealth()
  health.check()
end

return M
