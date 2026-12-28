--- Environment and configuration diagnostics for strdl.nvim.
--
-- Builds a structured, read-only report of Neovim, parser ABI, configuration,
-- protocol, LSP, Node, runtime, visuals, conflicts and I/O settings, and
-- renders it through `vim.health`. No installs are performed and no telemetry
-- is emitted; the report only observes current state.
---@module 'strdl.health'

local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')
local lsp = require('strdl.lsp')
local runtime = require('strdl.runtime')
local bootstrap = require('strdl.bootstrap')

--- Strip leading and trailing whitespace from a value.
---@param value any Value converted to a string before trimming.
---@return string The trimmed text.
---@private
local function trim(value)
  return (tostring(value or ''):gsub('^%s+', ''):gsub('%s+$', ''))
end

--- Run a version command and return its trimmed output.
--
-- Returns nil when the command is not executable or exits non-zero, so a
-- missing tool is reported without raising.
---@param cmd string Executable name.
---@param args string[]|nil Arguments to pass to the command.
---@return string|nil Trimmed standard output, or nil on failure.
---@private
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

--- Resolve a command name to an absolute executable path.
---@param cmd string Executable name to look up.
---@return string|nil The resolved path, or nil when not found.
---@private
local function executable_info(cmd)
  local path = vim.fn.exepath(cmd)
  return path ~= '' and path or nil
end

-- The published server has no --version flag; probing it would start a stdio
-- session that never exits. Read package metadata from the configured command
-- instead, so a local checkout is reported without invoking the server.
--- Find the installed LSP version by reading `package.json`.
--
-- Walks up to eight parent directories from the given path. This avoids
-- probing the server binary, which would start a stdio session that never
-- exits.
---@param path string|nil Starting executable or script path.
---@return string|nil The `version` field of `strudel-lsp-server`, or nil.
---@private
local function package_version_from_path(path)
  if not path or path == '' then
    return nil
  end
  local current = vim.fs.dirname(path)
  for _ = 1, 8 do
    local file = io.open(vim.fs.joinpath(current, 'package.json'), 'r')
    if file then
      local content = file:read('*a')
      file:close()
      local ok, data = pcall(vim.json.decode, content)
      if ok and type(data) == 'table' and data.name == 'strudel-lsp-server'
        and type(data.version) == 'string' then
        return data.version
      end
    end
    local parent = vim.fs.dirname(current)
    if parent == current then
      break
    end
    current = parent
  end
  return nil
end

--- Resolve the configured LSP command and its package version.
--
-- Handles both a bare executable and a command whose second element is a
-- readable script path. Returns two nils for an invalid command table.
---@param cmd table Configured LSP command.
---@return string|nil Absolute executable path.
---@return string|nil Installed package version, or nil.
---@private
local function lsp_command_info(cmd)
  local first = type(cmd) == 'table' and cmd[1] or nil
  if type(first) ~= 'string' or first == '' then
    return nil, nil
  end
  local script = type(cmd[2]) == 'string' and cmd[2] or nil
  if script and vim.fn.filereadable(script) == 1 then
    local absolute = vim.fn.resolve(vim.fn.fnamemodify(script, ':p'))
    return executable_info(first), package_version_from_path(absolute)
  end
  local path = executable_info(first)
  return path, package_version_from_path(path and vim.fn.resolve(path) or nil)
end

--- Find the first available hidden-Chromium executable.
--
-- Probes common Chromium command names in order without launching a browser.
---@return string|nil Path to the first executable found, or nil.
---@private
local function find_chromium()
  for _, name in ipairs({ 'chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable' }) do
    local path = executable_info(name)
    if path then
      return path
    end
  end
  return nil
end

--- List helper Node packages that are absent from the plugin checkout.
--
-- Reads package manifests without loading modules, spawning processes or
-- contacting the network. Only `playwright-core` is needed by the Node helper;
-- the Strudel and Hydra packages are vendored under `public/vendor/` and travel
-- with the repository.
---@param plugin_root string Directory containing `runtime-helper/`.
---@return string[] Names of missing helper packages.
---@private
local function missing_helper_deps(plugin_root)
  local missing = {}
  local manifest = vim.fs.joinpath(plugin_root, 'runtime-helper', 'node_modules',
    'playwright-core', 'package.json')
  if vim.fn.filereadable(manifest) ~= 1 then
    missing[#missing + 1] = 'playwright-core'
  end
  return missing
end

--- Check whether Neovim's native image API is usable.
---@return boolean True when `vim.ui.img` exposes both `set` and `del`.
---@private
local function native_img_available()
  local ok, img = pcall(require, 'vim.ui.img')
  return ok and type(img) == 'table' and type(img.set) == 'function'
    and type(img.del) == 'function'
end

--- Read the native renderer's last placement outcome per frame.
--
-- Returns an empty table when the renderer or its status is unavailable. The
-- map keys are `bufnr:widget_key` and values are short reasons such as
-- `placed`, `offscreen` or `set_failed`. Read-only; no rendering is triggered.
---@return table Frame outcome map.
---@private
local function native_img_outcomes()
  local ok, status = pcall(function()
    return require('strdl.visual.native_img').status()
  end)
  if not ok or type(status) ~= 'table' or type(status.frames) ~= 'table' then
    return {}
  end
  return status.frames
end

--- List available inline image backends.
---@return string[] Backend names, empty when none is available.
---@see strdl.health.image_backend_guidance
---@private
local function image_backends()
  if native_img_available() then
    return { 'vim.ui.img' }
  end
  return {}
end

--- Explain the configured inline image backend and any gaps.
--
-- Reports what is configured, what is available and a short guidance string.
-- Neovim versions without `vim.ui.img` get a notice that audio and editing
-- still work; no text fallback is rendered for inline visuals.
---@param cfg table Active plugin configuration.
---@return table With `configured`, `available` and `guidance` fields.
---@private
local function image_backend_guidance(cfg)
  local configured = (cfg.visual.inline or {}).image_backend or false
  local available = native_img_available()
  local guidance
  if configured ~= 'vim.ui.img' then
    guidance = 'Inline visuals are disabled; set visual.inline.image_backend = "vim.ui.img". No text fallback is rendered.'
  elseif not available then
    guidance = 'vim.ui.img requires Neovim 0.13+. Audio and editing still work on older versions; inline visuals are unavailable. No text fallback is rendered.'
  else
    guidance = 'vim.ui.img is available; use :checkhealth vim.health to confirm terminal image support (Kitty protocol, tmux passthrough). No text fallback is rendered.'
  end
  return { configured = configured, available = available, guidance = guidance }
end

--- Report local Hydra/WebGL capability from vendored assets and Chromium.
---
--- Read-only: checks local files and executables without launching a browser,
--- contacting a network or probing WebGL. The background flag only reports the
--- image API; negative z-index support remains terminal-dependent and opt-in.
---@param plugin_root string Directory containing `runtime-helper/`.
---@param chromium string|nil Path to a hidden Chromium executable.
---@return table With `assets`, `browser`, `available`, `background` and `guidance`.
---@private
local function hydra_capability(plugin_root, chromium)
  local assets_ready = true
  for _, relative in ipairs({
    'runtime-helper/public/vendor/@strudel/hydra/dist/index.mjs',
    'runtime-helper/public/vendor/hydra-synth/dist/hydra-synth.js',
  }) do
    if vim.fn.filereadable(vim.fs.joinpath(plugin_root, relative)) ~= 1 then
      assets_ready = false
    end
  end
  local browser = chromium ~= nil
  local guidance
  if not assets_ready then
    guidance = 'Hydra assets are missing; run the opt-in make install-runtime. No Hydra visual is rendered.'
  elseif not browser then
    guidance = 'No hidden Chromium was found; Hydra capture is unavailable. Editing and audio still work.'
  else
    guidance = 'Local Hydra assets and a hidden Chromium are available; capture is opt-in via :StrdlVisual hydra.'
  end
  return {
    assets = assets_ready,
    browser = browser,
    available = assets_ready and browser,
    background = native_img_available(),
    guidance = guidance,
  }
end

--- Determine the current audio autoplay consent state.
--
-- Considers an active granted session, a global autoplay grant and the
-- configured `autoplay_gesture` prompt before defaulting to not granted.
---@param cfg table Active plugin configuration.
---@return string One of `granted`, `prompt configured` or `not granted`.
---@private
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

--- Detect loaded plugins and mappings that may conflict with strdl.nvim.
--
-- Inspects `package.loaded` and current keymaps only; nothing is changed or
-- auto-fixed.
---@return table With `completion`, `diagnostics`, `image`, `telescope`, `mappings` lists and an `omnifunc` string.
---@private
local function plugin_conflicts()
  local found = {
    completion = {},
    diagnostics = {},
    image = {},
    telescope = {},
    mappings = {},
    omnifunc = nil,
  }
  for _, name in ipairs({ 'cmp', 'blink', 'coc' }) do
    if package.loaded[name] then
      found.completion[#found.completion + 1] = name
    end
  end
  for _, name in ipairs({ 'trouble', 'lspsaga' }) do
    if package.loaded[name] then
      found.diagnostics[#found.diagnostics + 1] = name
    end
  end
  for _, name in ipairs({ 'image', 'images', 'nvim-image' }) do
    if package.loaded[name] then
      found.image[#found.image + 1] = name
    end
  end

  local own_extension = vim.fs.joinpath(ts.plugin_root(), 'lua', 'telescope', '_extensions', 'strdl.lua')
  for _, path in ipairs(vim.api.nvim_get_runtime_file('lua/telescope/_extensions/strdl.lua', true)) do
    if path ~= own_extension then
      found.telescope[#found.telescope + 1] = path
    end
  end

  local leader = vim.g.mapleader or '\\'
  for _, mapping in ipairs(vim.api.nvim_get_keymap('n')) do
    local lhs = tostring(mapping.lhs or '')
    local desc = tostring(mapping.desc or '')
    if lhs:find(leader .. 's', 1, true) == 1 and not desc:lower():find('strudel', 1, true) then
      found.mappings[#found.mappings + 1] = lhs
    end
  end

  local omnifunc = vim.bo[vim.api.nvim_get_current_buf()].omnifunc
  if omnifunc ~= '' and omnifunc ~= 'v:lua.vim.lsp.omnifunc' then
    found.omnifunc = omnifunc
  end
  return found
end

--- Collect a structured, read-only health report.
--
-- Gathers Neovim version, ABI and parser state, configuration validity,
-- protocol version, LSP command and version, Node/npm executables, runtime
-- status, helper dependency presence, consent, visual backends and last frame
-- outcomes, editor conflicts and I/O settings. A bootstrapped server path
-- replaces the default command for inspection only; configuration and PATH are
-- not modified. No telemetry is emitted.
---@return table A report consumed by `check()` and the health-report module.
---@see strdl.health.check
function M.report()
  local cfg = vim.tbl_deep_extend('force', config.defaults(), config.get() or {})
  local parser = ts.status()
  local session = runtime.instance()
  local session_status = session and session:status() or nil
  local plugin_root = ts.plugin_root()
  local helper_path = vim.fs.joinpath(plugin_root, 'runtime-helper', 'index.mjs')
  local helper_deps_missing = missing_helper_deps(plugin_root)
  local chromium = find_chromium()
  local lsp_cmd = vim.deepcopy((cfg.lsp or {}).cmd or config.defaults().lsp.cmd)
  if lsp_cmd[1] == 'strudel-lsp-server' then
    local bootstrapped = bootstrap.lsp_bin()
    if bootstrapped then
      lsp_cmd[1] = bootstrapped
    end
  end
  local lsp_executable, lsp_version = lsp_command_info(lsp_cmd)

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
      cmd = lsp_cmd,
      executable = lsp_executable,
      version = lsp_version,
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
      helper_deps_missing = helper_deps_missing,
      helper_deps_ready = #helper_deps_missing == 0,
      hidden_chromium = chromium,
      consent = consent_state(cfg),
    },
    mcp_runtime = require('strdl.mcp_runtime').status(),
    visual = {
      enable = cfg.visual.enable,
      backends = image_backends(),
      image = image_backend_guidance(cfg),
      frames = native_img_outcomes(),
      hydra = hydra_capability(plugin_root, chromium),
    },
    conflicts = plugin_conflicts(),
    io = {
      osc = vim.deepcopy(cfg.runtime.io.osc),
      midi = vim.deepcopy(cfg.runtime.io.midi),
      export = vim.deepcopy(cfg.runtime.io.export),
      audio = vim.deepcopy(cfg.runtime.audio),
    },
  }
end

--- Normalise a health value for display.
---@param value any Value to render; nil and false become `missing`.
---@return string A display-safe representation.
---@private
local function health_value(value)
  if value == nil or value == false then
    return 'missing'
  end
  return tostring(value)
end

--- Check whether a reported version is unresolved.
---@param value any Version value to inspect.
---@return boolean True when the value is missing, empty, unknown or unavailable.
---@private
local function unresolved_version(value)
  local text = health_value(value)
  return text == 'missing' or text == '' or text == 'unknown' or text == 'unavailable'
end

--- Format a handshake capability value for display.
--
-- Arrays render as a bracketed list of health values; other tables render as
-- a sorted list of `key=value` pairs.
---@param value any Capability value from the runtime handshake.
---@return string A compact human-readable representation.
---@private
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

--- Run the `:checkhealth` integration and emit diagnostics.
--
-- Renders the report from `report()` through `vim.health`, covering Neovim
-- support, config validity, ABI and parser queries, Node/npm, LSP and pin,
-- editor conflicts, runtime helper, helper dependencies and Chromium, handshake
-- versions and capabilities, visual backends, Hydra/WebGL capability and last
-- frame outcomes, and
-- enabled I/O.
-- Purely observational: no installation, state mutation or telemetry occurs.
---@see strdl.health.report
---@return nil Nothing; the function acts through side effects.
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
    vim_health.warn('Parser version is ' .. report.parser.parser_version .. '; expected ' .. report.parser.pin
      .. '. Remove stdpath("data")/strdl/parser and re-run :StrdlBootstrap')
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

  local lsp_command = table.concat(report.lsp.cmd or {}, ' ')
  if report.lsp.executable then
    vim_health.ok('LSP command ' .. lsp_command .. ' found at ' .. report.lsp.executable
      .. ' (version ' .. health_value(report.lsp.version) .. ')')
  else
    vim_health.warn('LSP command ' .. lsp_command .. ' not found; editing and Tree-sitter still work. '
      .. 'Run :StrdlBootstrap or npm install --global strudel-lsp-server@' .. report.lsp.pin)
  end
  vim_health.info('LSP pin ' .. report.lsp.pin .. '; enable=' .. tostring(report.lsp.enable)
    .. '; clients=' .. tostring(report.lsp.status.client_count)
    .. '; diagnostics=' .. report.lsp.status.diagnostics)
  local cfg = config.get() or config.defaults()
  local completion_cfg = (cfg.lsp or {}).completion or {}
  vim_health.info('Completion: autotrigger=' .. tostring(completion_cfg.autotrigger)
    .. '; identifier_trigger=' .. tostring(completion_cfg.identifier_trigger)
    .. ' (built-in omnifunc; no completion plugin required)')
  local sample_maps = ((cfg.runtime or {}).network or {}).sample_maps
  vim_health.info('Network sample maps: ' .. (sample_maps and 'enabled' or 'disabled')
    .. ' (startup-only runtime.network.sample_maps; '
    .. (sample_maps and 'raw.githubusercontent.com' or 'offline') .. ')')
  if report.lsp.version and report.lsp.version ~= report.lsp.pin then
    vim_health.warn('LSP version ' .. report.lsp.version .. ' does not match pin ' .. report.lsp.pin
      .. '. Remove stdpath("data")/strdl/npm and re-run :StrdlBootstrap')
  end

  local conflicts = report.conflicts or {}
  conflicts.completion = conflicts.completion or {}
  conflicts.diagnostics = conflicts.diagnostics or {}
  conflicts.image = conflicts.image or {}
  conflicts.telescope = conflicts.telescope or {}
  conflicts.mappings = conflicts.mappings or {}
  local conflict_notes = {}
  if #conflicts.completion > 0 then
    conflict_notes[#conflict_notes + 1] = 'possible completion engines: ' .. table.concat(conflicts.completion, ', ')
  end
  if conflicts.omnifunc then
    conflict_notes[#conflict_notes + 1] = 'buffer omnifunc: ' .. conflicts.omnifunc
  end
  if #conflicts.diagnostics > 0 then
    conflict_notes[#conflict_notes + 1] = 'possible diagnostic consumers: ' .. table.concat(conflicts.diagnostics, ', ')
  end
  if #conflicts.image > 0 then
    conflict_notes[#conflict_notes + 1] = 'possible image plugins: ' .. table.concat(conflicts.image, ', ')
  end
  if #conflicts.telescope > 0 then
    conflict_notes[#conflict_notes + 1] = 'other strdl Telescope extension: ' .. table.concat(conflicts.telescope, ', ')
  end
  if #conflicts.mappings > 0 then
    conflict_notes[#conflict_notes + 1] = 'other <leader>s* mappings: ' .. table.concat(conflicts.mappings, ', ')
  end
  if #conflict_notes > 0 then
    vim_health.warn('Editor conflicts (not auto-fixed): ' .. table.concat(conflict_notes, '; '))
  else
    vim_health.ok('No known editor conflicts detected')
  end

  if report.runtime.helper_present then
    vim_health.ok('Local runtime helper file is present')
  else
    vim_health.warn('Local runtime helper is missing')
  end
  if report.runtime.enable and report.runtime.provider == 'headless' then
    if report.runtime.helper_deps_ready then
      vim_health.ok('Hidden runtime helper dependencies are installed')
    else
      vim_health.warn('Missing hidden runtime helper dependencies: '
        .. table.concat(report.runtime.helper_deps_missing, ', ')
        .. '. Run :StrdlInstallRuntime from Neovim, or "npm ci --prefix'
        .. ' runtime-helper" (or "make install-runtime") in the plugin'
        .. ' directory')
    end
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
  local muted = report.mcp_runtime or {}
  vim_health.info('Muted MCP runtime: enable=' .. tostring(muted.enabled)
    .. '; endpoint=' .. health_value(muted.endpoint)
    .. '; granted=' .. tostring(muted.granted)
    .. '; generation=' .. tostring(muted.generation))
  if muted.last_error then
    vim_health.warn('Muted MCP runtime error: ' .. tostring(muted.last_error))
  end

  vim_health.info('Image backends: ' .. table.concat(report.visual.backends, ', '))
  vim_health.info('Inline image backend: ' .. tostring(report.visual.image.configured)
    .. ' — ' .. report.visual.image.guidance)
  local frame_notes = {}
  for key, reason in pairs(report.visual.frames or {}) do
    if reason ~= 'placed' then
      frame_notes[#frame_notes + 1] = key .. '=' .. tostring(reason)
    end
  end
  table.sort(frame_notes)
  if #frame_notes > 0 then
    vim_health.warn('Inline frames not placed: ' .. table.concat(frame_notes, ', '))
  end
  vim_health.info('Visual mode: image-only inline and full-window background (ADR-0060/0068); no text fallback')
  vim_health.info('Hydra/WebGL: assets=' .. tostring(report.visual.hydra.assets)
    .. ' browser=' .. tostring(report.visual.hydra.browser)
    .. ' background=' .. tostring(report.visual.hydra.background)
    .. ' — ' .. report.visual.hydra.guidance)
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
  local bootstrap_plan = bootstrap.plan()
  if not bootstrap_plan.lsp.installed or not bootstrap_plan.parser.installed
    or not bootstrap_plan.helper.installed then
    vim_health.info('One-step setup: run :StrdlBootstrap once to install any missing '
      .. 'LSP, parser and helper dependencies after confirmation')
  end
end

return M
