local M = {}

local config = require('strdl.config')
local eval_module = require('strdl.eval')
local logs_module = require('strdl.logs')
local log = require('strdl.log')
local ui = require('strdl.ui')
local runtime = require('strdl.runtime')
local snippets = require('strdl.snippets')
local samples = require('strdl.samples')
local workspace = require('strdl.workspace')
local visual = require('strdl.visual')
local export_module = require('strdl.export')
local health = require('strdl.health')
local health_report = require('strdl.health_report')
local bootstrap = require('strdl.bootstrap')
local status_module = require('strdl.status')
local perf = require('strdl.perf')
local tutorial_mod = require('strdl.tutorial')
local dashboard_mod = require('strdl.dashboard')
local sidebar_mod = require('strdl.sidebar')
local reference_picker = require('strdl.reference_picker')
local lsp = require('strdl.lsp')
local filetype = require('strdl.filetype')
local ts = require('strdl.ts')

M.ui = ui
M.snippets = snippets
M.samples = samples.pick
M.samples_available = samples.available
M.workspace = workspace
M.visual = visual
M.sidebar = sidebar_mod
M.reference_pick = reference_picker.pick
M.export = export_module
M.health = health

local muted = false

-- Keep the sidebar's Live set in step with editor-side state changes that do
-- not emit a runtime status event (visuals, auto-eval, mute).
local function refresh_sidebar()
  pcall(sidebar_mod.refresh)
end

local function cfg()
  return config.get() or config.defaults()
end

local function resolve_session(opts)
  if type(opts) == 'table' and opts.session ~= nil then
    return runtime.instance(opts.session)
  end
  return runtime.instance()
end

local function with_runtime(method, ...)
  local args = { ... }
  local session_opts = nil
  if type(args[1]) == 'table' and args[1].session ~= nil and type(args[2]) == 'function' then
    session_opts = args[1]
  elseif type(args[1]) == 'table' and args[1].session ~= nil and #args == 1 then
    session_opts = args[1]
  end
  -- heuristic: first table with session key
  for _, a in ipairs(args) do
    if type(a) == 'table' and a.session ~= nil then
      session_opts = a
      break
    end
  end
  local session = resolve_session(session_opts or {})
  if not session or type(session[method]) ~= 'function' then
    return false
  end
  -- strip session-only opts? pass through
  return session[method](session, ...)
end

function M.setup(current_cfg)
  muted = false
  perf.reset()
  log.reset()
  eval_module.setup(current_cfg)
  snippets.setup(current_cfg)
end

function M.eval(opts, callback)
  return eval_module.eval(opts, callback)
end

function M.start(opts, callback)
  if type(opts) == 'function' then
    callback = opts
    opts = nil
  end
  opts = type(opts) == 'table' and opts or {}
  local session = runtime.ensure_session(opts.session, { config = cfg() })
  if not session or type(session.start) ~= 'function' then
    return false
  end
  return session:start(callback)
end

function M.quit(callback)
  eval_module.cancel_auto_eval('quit')
  local result = with_runtime('quit', callback)
  visual.cleanup('runtime_quit')
  ui.clear_all()
  return result
end

function M.connect(callback)
  return with_runtime('connect', callback)
end

function M.disconnect(callback)
  eval_module.cancel_auto_eval('disconnect')
  local result = with_runtime('disconnect', callback)
  visual.cleanup('runtime_disconnect')
  return result
end

function M.stop(callback)
  eval_module.cancel_auto_eval('stop')
  return with_runtime('stop', callback)
end

function M.pause(callback)
  return with_runtime('pause', callback)
end

function M.hush(callback)
  return with_runtime('hush', callback)
end

function M.mute(state, callback)
  if state == nil then
    muted = not muted
  else
    muted = state == true
  end
  refresh_sidebar()
  return with_runtime('mute', muted, callback)
end

function M.muted()
  return muted
end

function M.panic(callback)
  callback = callback or function() end
  eval_module.cancel_auto_eval('panic')

  local session = runtime.instance()
  if not session then
    callback(false, { stopped = false, reason = 'runtime_unavailable' })
    return false
  end

  muted = true
  return session:panic(callback)
end

function M.tempo(bpm, callback)
  local value = tonumber(bpm)
  if not value or value <= 0 then
    local err = { code = 'invalid_tempo', message = 'Tempo must be a positive number', retryable = false }
    vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
    if callback then
      callback(err, nil)
    end
    return nil, err
  end
  return with_runtime('tempo', value, callback)
end

function M.grant_autoplay(callback)
  return with_runtime('grant_autoplay', callback)
end

-- Full first-set flow: inline visuals on, start the hidden runtime, grant this
-- session's audio consent, then evaluate the current buffer. Each stage waits
-- for the previous one because a grant needs a ready session and eval needs a
-- ready, consented runtime. A failure stops the chain and is reported once.
function M.go(opts, callback)
  if type(opts) == 'function' then
    callback = opts
    opts = nil
  end
  opts = type(opts) == 'table' and opts or {}
  callback = callback or function() end

  local bufnr = opts.bufnr or vim.api.nvim_get_current_buf()
  M.set_visual(true)

  M.start(function(start_err)
    if start_err then
      callback(start_err, nil)
      return
    end
    M.grant_autoplay(function(audio_err)
      if audio_err then
        callback(audio_err, nil)
        return
      end
      local eval_opts = { scope = opts.scope or 'buffer', bufnr = bufnr }
      -- Control callbacks can arrive from Neovim's fast event context, where
      -- buffer APIs are forbidden. Defer the eval's buffer read to the main loop.
      local function run_eval()
        M.eval(eval_opts, callback)
      end
      if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
        vim.schedule(run_eval)
      else
        run_eval()
      end
    end)
  end)
end

function M.export_wav(opts, callback)
  return export_module.wav(opts, callback)
end

function M.export_png(opts, callback)
  return export_module.png(opts, callback)
end

function M.export_events(opts, callback)
  return export_module.events(opts, callback)
end

function M.configure_osc(opts, callback)
  return export_module.configure_osc(opts, callback)
end

function M.configure_midi(opts, callback)
  return export_module.configure_midi(opts, callback)
end

function M.toggle_auto_eval()
  local enabled = eval_module.toggle_auto_eval()
  refresh_sidebar()
  return enabled
end

function M.auto_eval_enabled()
  return eval_module.auto_eval_enabled()
end

function M.set_save_eval(enabled)
  return eval_module.set_save_eval(enabled)
end

function M.toggle_save_eval()
  return eval_module.toggle_save_eval()
end

function M.save_eval_enabled()
  return eval_module.save_eval_enabled()
end

function M.history(opts)
  return eval_module.history(opts)
end

function M.logs(opts)
  return logs_module.show(opts)
end

function M.status()
  return status_module.build({
    config = cfg(),
    session = runtime.instance(),
    auto_eval = eval_module.auto_eval_enabled(),
    muted = muted,
    history_count = #eval_module.history({}),
  })
end

function M.sessions()
  return runtime.sessions()
end

function M.perf()
  return perf.snapshot({
    session = runtime.instance(),
    history = eval_module.history({}),
    logs = logs_module.entries({}),
    auto_eval = eval_module.auto_eval_enabled(),
  })
end

local function visual_source(info)
  return tostring(info.backend or false)
end

function M.info()
  local current_cfg = cfg()
  local session = runtime.instance()

  return {
    session = current_cfg.runtime.default_session,
    neovim = vim.version().major .. '.' .. vim.version().minor .. '.' .. vim.version().patch,
    buffer = vim.api.nvim_get_current_buf(),
    filetype = vim.bo.filetype,
    parser = ts.status(),
    lsp = lsp.status(),
    runtime = session and session:status() or {
      enable = current_cfg.runtime.enable,
      provider = current_cfg.runtime.provider,
      state = 'absent',
      session = current_cfg.runtime.default_session,
      consent = 'not granted',
    },
    visual = visual.status({}),
    auto_eval = eval_module.auto_eval_enabled(),
    muted = muted,
  }
end

function M.show_info()
  local info = M.info()
  local lines = {
    'strdl.nvim info',
    '  session: ' .. info.session,
    '  neovim: ' .. info.neovim,
    '  buffer: ' .. tostring(info.buffer) .. ' (' .. info.filetype .. ')',
    '  parser: ' .. (info.parser.ready and 'ready' or 'unavailable') .. ' '
      .. tostring(info.parser.parser_path or info.parser.error),
    '  parser pin: ' .. info.parser.pin .. ' (detected: ' .. info.parser.parser_version .. ')',
    '  LSP: enable=' .. tostring(info.lsp.enable) .. ' pin=' .. info.lsp.pin
      .. ' clients=' .. tostring(info.lsp.client_count),
    '  runtime: provider=' .. tostring(info.runtime.provider) .. ' session=' .. tostring(info.runtime.session)
      .. ' state=' .. tostring(info.runtime.state) .. ' consent=' .. tostring(info.runtime.consent),
    '  auto-eval: ' .. tostring(info.auto_eval) .. ' muted: ' .. tostring(info.muted),
    '  visual: enable=' .. tostring(info.visual.enable) .. ' source=' .. visual_source(info.visual),
  }
  -- Keep the report visible like :StrdlLogs: quickfix by default, scratch
  -- buffer when the user prefers it. A one-shot notification disappears too
  -- fast to read the session, parser, LSP, runtime and visual state.
  local current_cfg = config.get() or config.defaults()
  ui.show_lines('strdl://info', lines, 'strdl-info')
  if current_cfg.ui.logs == 'quickfix' then
    vim.cmd('copen')
  end
  return info
end

function M.overview()
  return M.dashboard()
end

function M.dashboard()
  local info = M.info()
  local bufnr = dashboard_mod.open({})
  local st = dashboard_mod.state()
  vim.notify(table.concat({
    'strdl.nvim dashboard',
    'session=' .. tostring(st.session) .. ' state=' .. tostring(st.state),
    'provider=' .. tostring(st.provider) .. ' consent=' .. tostring(st.consent),
  }, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
  return { info = info, status = st, bufnr = bufnr }
end

function M.tutorial()
  return tutorial_mod.open({})
end

function M.set_visual(enabled)
  local result = visual.set_enabled(enabled)
  refresh_sidebar()
  return result
end

function M.toggle_visual()
  local result = visual.set_enabled(not visual.status().enable)
  refresh_sidebar()
  return result
end

function M.restart_lsp()
  return lsp.restart()
end

function M.diagnostics(action)
  return lsp.diagnostics(action)
end

function M.health()
  return health.check()
end

function M.bootstrap(opts)
  return bootstrap.run(opts)
end

function M.health_report()
  return health_report.json()
end

function M.checkhealth()
  return M.health()
end

function M.on_filetype(bufnr)
  return filetype.on_attach(bufnr or 0)
end

return M
