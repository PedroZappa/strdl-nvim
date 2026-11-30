local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local runtime = require('strdl.runtime')

local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

local function command_version(cmd, args)
  if vim.fn.executable(cmd) ~= 1 then
    return nil
  end
  local unpack_fn = table.unpack or unpack
  local result = vim.system({ cmd, unpack_fn(args or {}) }, { text = true }):wait()
  if result.code ~= 0 then
    return nil
  end
  return trim(result.stdout)
end

local function executable_info(cmd)
  local path = vim.fn.exepath(cmd)
  return path ~= '' and path or nil
end

local function find_chromium()
  for _, name in ipairs({ 'chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable' }) do
    local path = executable_info(name)
    if path then
      return path
    end
  end
  return nil
end

local function image_backends()
  local backends = {}
  if vim.ui and vim.ui.img then
    backends[#backends + 1] = 'vim.ui.img'
  end
  if pcall(require, 'image') then
    backends[#backends + 1] = 'image.nvim'
  end
  if executable_info('ueberzugpp') then
    backends[#backends + 1] = 'ueberzugpp'
  end
  backends[#backends + 1] = 'ansi'
  backends[#backends + 1] = 'ascii'
  return backends
end

local function consent_state(cfg)
  local session = runtime.instance()
  if session and session.consent == 'granted' then
    return 'granted'
  end
  if vim.g.strdl_autoplay_granted then
    return 'granted'
  end
  if cfg.runtime.engine.autoplay_gesture == 'prompt' then
    return 'prompt configured'
  end
  return 'not granted'
end

function M.report()
  local cfg = config.get() or config.defaults()
  local parser = ts.status()
  local session = runtime.instance()
  local session_status = session and session:status() or nil
  local helper_path = vim.fs.joinpath(ts.plugin_root(), 'runtime-helper', 'index.mjs')

  return {
    neovim = {
      version = vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch,
      supported = vim.version().major > 0 or vim.version().minor >= 11,
    },
    abi = {
      required = 15,
      parser_abi = parser.abi,
      mismatch = parser.abi_mismatch,
    },
    parser = parser,
    config = {
      version = cfg.config_version,
      errors = config.errors(),
      valid = #config.errors() == 0,
    },
    protocol = {
      version = config.PROTOCOL_VERSION,
    },
    lsp = {
      executable = executable_info('strudel-lsp-server'),
      version = command_version('strudel-lsp-server', { '--version' }),
      pin = cfg.lsp.pin,
      enable = cfg.lsp.enable,
      settings = config.lsp_settings(),
      status = lsp.status(),
    },
    node = {
      executable = executable_info('node'),
      version = command_version('node', { '--version' }),
      npm_executable = executable_info('npm'),
      npm_version = command_version('npm', { '--version' }),
    },
    runtime = {
      enable = cfg.runtime.enable,
      provider = cfg.runtime.provider,
      state = session_status and session_status.state or 'absent',
      session = session_status and session_status.session or cfg.runtime.default_session,
      handshake = session_status and session_status.handshake or nil,
      last_error = session_status and session_status.last_error or nil,
      helper_path = helper_path,
      helper_present = vim.fn.filereadable(helper_path) == 1,
      hidden_chromium = find_chromium(),
      consent = consent_state(cfg),
    },
    visual = {
      enable = cfg.visual.enable,
      backends = image_backends(),
      sources = vim.deepcopy(cfg.visual.sources),
      default_source = cfg.visual.default_source,
      layout = cfg.visual.layout,
    },
    io = {
      osc = vim.deepcopy(cfg.runtime.io.osc),
      midi = vim.deepcopy(cfg.runtime.io.midi),
      export = vim.deepcopy(cfg.runtime.io.export),
      audio = vim.deepcopy(cfg.runtime.audio),
    },
  }
end

local function health_value(value)
  if value == nil or value == false then
    return 'missing'
  end
  return tostring(value)
end

local function unresolved_version(value)
  local text = health_value(value)
  return text == 'missing' or text == '' or text == 'unknown' or text == 'unavailable'
end

local function format_capability(value)
  if type(value) ~= 'table' then
    return health_value(value)
  end

  local entries = {}
  for _, item in ipairs(value) do
    entries[#entries + 1] = health_value(item)
  end
  if #entries == 0 then
    for key, item in pairs(value) do
      entries[#entries + 1] = key .. '=' .. health_value(item)
    end
    table.sort(entries)
  end
  return '[' .. table.concat(entries, ', ') .. ']'
end

function M.check()
  local report = M.report()
  local vim_health = vim.health

  vim_health.start('strdl')

  if report.neovim.supported then
    vim_health.ok('Neovim ' .. report.neovim.version .. ' supports the 0.11+ contract')
  else
    vim_health.error('Neovim ' .. report.neovim.version .. ' is too old; 0.11+ is required')
  end

  if report.config.valid then
    vim_health.ok('config_version ' .. tostring(report.config.version))
  else
    vim_health.error('Invalid config: ' .. table.concat(report.config.errors, '; '))
  end
  vim_health.info('Protocol version: ' .. report.protocol.version .. '; no telemetry is emitted')

  if report.abi.mismatch then
    vim_health.error('Parser ABI mismatch: expected ABI 15')
  elseif report.parser.ready then
    vim_health.ok('ABI 15 parser loaded from ' .. tostring(report.parser.parser_path))
  else
    vim_health.error('Strudel parser unavailable: ' .. tostring(report.parser.error))
  end

  if report.parser.parser_version_ok then
    vim_health.ok('Parser pin ' .. report.parser.pin .. ' verified')
  else
    vim_health.warn('Parser version is ' .. report.parser.parser_version .. '; expected ' .. report.parser.pin)
  end

  for _, name in ipairs({ 'highlights', 'locals' }) do
    local query = report.parser.queries[name]
    if query and query.ok then
      vim_health.ok('Query ' .. name .. '.scm loaded')
    else
      vim_health.error('Query ' .. name .. '.scm unavailable: ' .. tostring(query and query.error or 'not checked'))
    end
  end

  if report.node.executable then
    vim_health.ok('Node ' .. health_value(report.node.version) .. ' at ' .. report.node.executable)
  else
    vim_health.error('Node is not on PATH')
  end
  if report.node.npm_executable then
    vim_health.ok('npm ' .. health_value(report.node.npm_version))
  else
    vim_health.warn('npm is not on PATH; parser installation is unavailable')
  end

  if report.lsp.executable then
    vim_health.ok('strudel-lsp-server found at ' .. report.lsp.executable .. ' (' .. health_value(report.lsp.version) .. ')')
  else
    vim_health.warn('strudel-lsp-server not found; editing and Tree-sitter still work')
  end
  vim_health.info('LSP pin ' .. report.lsp.pin .. '; enable=' .. tostring(report.lsp.enable)
    .. '; clients=' .. tostring(report.lsp.status.client_count)
    .. '; diagnostics=' .. report.lsp.status.diagnostics)

  if report.runtime.helper_present then
    vim_health.ok('Local runtime helper file is present')
  else
    vim_health.warn('Local runtime helper is missing')
  end
  if report.runtime.hidden_chromium then
    vim_health.ok('Hidden Chromium candidate: ' .. report.runtime.hidden_chromium)
  else
    vim_health.warn('No hidden Chromium executable found')
  end
  vim_health.info('No visible browser window is expected by design')
  vim_health.info('Runtime provider: ' .. report.runtime.provider
    .. '; session: ' .. report.runtime.session
    .. '; state: ' .. report.runtime.state
    .. '; consent: ' .. report.runtime.consent)
  if report.runtime.last_error then
    vim_health.warn('Runtime error: ' .. tostring(report.runtime.last_error.message))
  end

  local handshake = report.runtime.handshake
  if handshake then
    local unresolved = {}
    if unresolved_version(handshake.protocol_version) then
      unresolved[#unresolved + 1] = 'protocol'
    end
    if unresolved_version(handshake.helper_version) then
      unresolved[#unresolved + 1] = 'helper'
    end

    vim_health.info('Handshake protocol: ' .. health_value(handshake.protocol_version))
    vim_health.info('Helper version: ' .. health_value(handshake.helper_version))
    local packages = handshake.strudel_packages or {}
    local package_names = {}
    for _, name in ipairs({ '@strudel/web', '@strudel/repl', '@strudel/draw' }) do
      package_names[#package_names + 1] = name .. '=' .. health_value(packages[name])
      if unresolved_version(packages[name]) then
        unresolved[#unresolved + 1] = name
      end
    end
    vim_health.info('Strudel packages: ' .. table.concat(package_names, ', '))
    if unresolved_version(handshake.chromium_version) then
      unresolved[#unresolved + 1] = 'chromium'
    end
    vim_health.info('Chromium version: ' .. health_value(handshake.chromium_version))
    if #unresolved > 0 then
      vim_health.warn('Handshake versions unavailable: ' .. table.concat(unresolved, ', '))
    end

    local capabilities = {}
    for key, value in pairs(handshake.capabilities or {}) do
      capabilities[#capabilities + 1] = key .. '=' .. format_capability(value)
    end
    table.sort(capabilities)
    vim_health.info('Handshake capabilities: ' .. (#capabilities > 0 and table.concat(capabilities, ', ') or 'none'))
  else
    vim_health.info('Runtime handshake: not negotiated')
  end

  vim_health.info('Image backends: ' .. table.concat(report.visual.backends, ', '))
  vim_health.info('Visual sources: ' .. table.concat(report.visual.sources, ', ') .. '; layout: ' .. report.visual.layout)
  local enabled_exports = {}
  for _, kind in ipairs({ 'wav', 'png', 'events' }) do
    if report.io.export[kind] then
      enabled_exports[#enabled_exports + 1] = kind
    end
  end
  vim_health.info('I/O: osc=' .. tostring(report.io.osc.enable)
    .. ' midi=' .. tostring(report.io.midi.enable)
    .. ' export=' .. table.concat(enabled_exports, ',')
    .. ' dir=' .. report.io.export.dir)
end

return M
