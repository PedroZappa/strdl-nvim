local M = {}

local notify = require('strdl.notify')

local SCOPES = { 'auto', 'buffer', 'node', 'line', 'selection' }

local function define(name, callback, opts)
  if vim.api.nvim_get_commands({})[name] == nil then
    vim.api.nvim_create_user_command(name, callback, opts)
  end
end

local function notify_error(err)
  if err and err.message then
    notify.safe(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
end

local function perf_lines(perf)
  local budgets = perf.budgets or {}
  local counters = perf.counters or {}
  local function value(key, fallback)
    return type(counters[key]) == 'number' and counters[key] or fallback
  end
  local function nested(group, key)
    local entry = counters[group]
    return type(entry) == 'table' and type(entry[key]) == 'number' and entry[key] or 0
  end

  return {
    'strdl.nvim performance',
    '  eval budget: ' .. tostring(budgets.eval_ms) .. 'ms',
    '  frame budget: ' .. tostring(budgets.frame_ms) .. 'ms',
    '  metrics tracking: ' .. tostring(budgets.track_metrics),
    '  history: ' .. tostring(value('history', 0)) .. ' logs: ' .. tostring(value('logs', 0)),
    '  eval: triggered=' .. tostring(nested('eval', 'triggered'))
      .. ' completed=' .. tostring(nested('eval', 'completed'))
      .. ' cancelled=' .. tostring(nested('eval', 'cancelled'))
      .. ' avg_ms=' .. string.format('%.2f', nested('eval', 'avg_ms'))
      .. ' max_ms=' .. string.format('%.2f', nested('eval', 'max_ms'))
      .. ' budget_exceeded=' .. tostring(nested('eval', 'budget_exceeded')),
    '  frames: queued=' .. tostring(nested('frame', 'queued'))
      .. ' dropped=' .. tostring(nested('frame', 'dropped'))
      .. ' invalid=' .. tostring(nested('frame', 'invalid'))
      .. ' avg_ms=' .. string.format('%.2f', nested('frame', 'avg_ms'))
      .. ' max_ms=' .. string.format('%.2f', nested('frame', 'max_ms'))
      .. ' budget_exceeded=' .. tostring(nested('frame', 'budget_exceeded')),
    '  events: received=' .. tostring(nested('events', 'received'))
      .. ' dispatched=' .. tostring(nested('events', 'dispatched'))
      .. ' dropped=' .. tostring(nested('events', 'dropped')),
    '  controls: queued=' .. tostring(nested('controls', 'queued'))
      .. ' executed=' .. tostring(nested('controls', 'executed')),
    '  samples: eval=' .. tostring((perf.samples or {}).eval or 0)
      .. ' frame=' .. tostring((perf.samples or {}).frame or 0)
      .. ' events=' .. tostring((perf.samples or {}).events or 0),
    '  observed: event_depth=' .. tostring((perf.observed or {}).event_queue_depth or 0)
      .. ' control_depth=' .. tostring((perf.observed or {}).control_queue_depth or 0)
      .. ' auto_eval=' .. tostring((perf.observed or {}).auto_eval == true),
  }
end

function M.setup(api)
  define('Strdl', function()
    api.overview()
  end, { nargs = 0, desc = 'Show strdl.nvim command and API overview' })

  define('StrdlInfo', function()
    api.show_info()
  end, { nargs = 0, desc = 'Show strdl.nvim buffer, parser, LSP, runtime, and visual state' })

  define('StrdlSidebar', function(args)
    local sections = { patterns = true, sounds = true, reference = true, console = true, settings = true }
    if sections[args.args] then
      api.sidebar.open()
      api.sidebar.set_section(args.args)
      api.sidebar.focus()
    elseif args.args ~= '' then
      api.sidebar.show_word(args.args)
    elseif api.sidebar.toggle() then
      api.sidebar.focus()
    end
  end, { nargs = '?', desc = 'Toggle the sidebar, switch a section tab, or show a reference word popup' })

  define('StrdlReference', function(args)
    api.reference_pick({ filter = args.args ~= '' and args.args or nil })
  end, { nargs = '?', desc = 'Search Strudel reference entries with Telescope or the fallback picker' })

  define('StrdlEval', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local scope = parts[1] and parts[1] ~= '' and parts[1] or 'buffer'
    local bufnr = tonumber(parts[2]) or vim.api.nvim_get_current_buf()
    api.eval({ scope = scope, bufnr = bufnr }, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '*',
    complete = function()
      return SCOPES
    end,
    desc = 'Evaluate auto/node/line/selection/buffer in an explicit buffer',
  })

  define('StrdlStop', function()
    api.stop()
  end, { nargs = 0, desc = 'Stop the scheduler' })

  define('StrdlPause', function()
    api.pause()
  end, { nargs = 0, desc = 'Pause while preserving phase where possible' })

  define('StrdlHush', function()
    api.hush()
  end, { nargs = 0, desc = 'Clear named patterns and transforms' })

  define('StrdlPanic', function()
    api.panic()
  end, { nargs = 0, desc = 'Stop, hush, and mute immediately' })

  define('StrdlTempo', function(args)
    api.tempo(args.args)
  end, { nargs = 1, desc = 'Set tempo in BPM' })

  define('StrdlMute', function()
    api.mute(nil)
  end, { nargs = 0, desc = 'Toggle mute' })

  define('StrdlRestartLsp', function()
    api.restart_lsp()
  end, { nargs = 0, desc = 'Restart the strudel language server' })

  define('StrdlDiagnostics', function(args)
    api.diagnostics(args.args)
  end, {
    nargs = 1,
    complete = function()
      return { 'mute', 'unmute', 'toggle' }
    end,
    desc = 'Mute, unmute, or toggle strudel diagnostic display',
  })

  define('StrdlStart', function()
    api.start()
  end, { nargs = 0, desc = 'Start the hidden strdl runtime without audio' })

  define('StrdlQuit', function()
    api.quit()
  end, { nargs = 0, desc = 'Stop and clean up the strdl runtime' })

  define('StrdlConnect', function()
    api.connect()
  end, { nargs = 0, desc = 'Attach the strdl runtime transport' })

  define('StrdlDisconnect', function()
    api.disconnect()
  end, { nargs = 0, desc = 'Detach the strdl runtime transport' })

  define('StrdlEnableAudio', function()
    api.grant_autoplay(function(err, result)
      if err then
        notify_error(err)
        return
      end
      if result and result.granted then
        notify.safe('strdl.nvim: audio enabled for this session', vim.log.levels.INFO, {
          title = 'strdl.nvim',
        })
      end
    end)
  end, { nargs = 0, desc = 'Grant autoplay consent for this session' })

  define('StrdlGo', function()
    api.go(function(err)
      if err then
        notify_error(err)
        return
      end
      notify.safe('strdl.nvim: runtime ready, audio enabled, buffer evaluated', vim.log.levels.INFO, {
        title = 'strdl.nvim',
      })
    end)
  end, { nargs = 0, desc = 'Start runtime, grant audio, enable visuals, and evaluate the buffer' })

  define('StrdlToggleAutoEval', function()
    local enabled = api.toggle_auto_eval()
    notify.safe('strdl.nvim auto-eval ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO, {
      title = 'strdl.nvim',
    })
  end, { nargs = 0, desc = 'Toggle debounced auto-eval' })

  define('StrdlToggleSaveEval', function()
    local enabled = api.toggle_save_eval()
    notify.safe('strdl.nvim save eval ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO, {
      title = 'strdl.nvim',
    })
  end, { nargs = 0, desc = 'Toggle evaluation after saving a Strudel buffer' })

  define('StrdlHistory', function()
    local entries = api.history({})
    api.ui.show_history(entries)
  end, { nargs = 0, desc = 'Show bounded evaluation history' })

  define('StrdlLogs', function()
    api.logs({})
  end, { nargs = 0, desc = 'Open captured runtime logs and errors' })

  define('StrdlPerf', function()
    notify.safe(table.concat(perf_lines(api.perf()), '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
  end, { nargs = 0, desc = 'Show evaluation and frame budgets' })

  define('StrdlTutorial', function()
    api.tutorial()
  end, { nargs = 0, desc = 'Open the strdl.nvim quick-start buffer' })

  define('StrdlHealth', function()
    api.health()
  end, { nargs = 0, desc = 'Run :checkhealth strdl' })

  define('StrdlBootstrap', function()
    api.bootstrap()
  end, { nargs = 0, desc = 'Install pinned Strudel LSP and parser into the Neovim data directory' })

  define('StrdlSnippets', function(args)
    local filter = args.args ~= '' and args.args or nil
    api.snippets.pick({ filter = filter })
  end, { nargs = '?', desc = 'Browse snippets with Telescope or the vim.ui.select fallback' })

  define('StrdlSamples', function(args)
    local filter = args.args ~= '' and args.args or nil
    api.samples('local:', { filter = filter })
  end, { nargs = '?', desc = 'Browse local samples with Telescope or the vim.ui.select fallback' })

  define('StrdlVisual', function(args)
    local action = vim.split(args.args, '%s+', { trim = true })[1] or 'toggle'
    if action == 'on' then
      api.set_visual(true)
    elseif action == 'off' then
      api.set_visual(false)
    else
      api.toggle_visual()
    end
  end, {
    nargs = '?',
    complete = function()
      return { 'on', 'off', 'toggle' }
    end,
    desc = 'Enable, disable, or toggle image-only inline visuals; eval stays audio-only',
  })

  define('StrdlVisualStop', function(args)
    api.visual.stop({ source = args.args == '' and 'all' or args.args })
  end, {
    nargs = '?',
    complete = function()
      return { 'draw', 'hydra', 'native', 'all' }
    end,
    desc = 'Stop Strudel visual streams',
  })

  define('StrdlVisualSummary', function()
    local summary, err = api.visual.summary({})
    if err then
      notify_error(err)
      return
    end
    if summary and summary.text then
      notify.safe(table.concat(summary.text, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, { nargs = 0, desc = 'Print the textual Strudel visual summary' })

  define('StrdlVisualSnapshot', function(args)
    local opts = {}
    if args.args ~= '' then
      opts.path = args.args
    end
    local result, err = api.visual.snapshot(opts)
    if err then
      notify_error(err)
      return
    end
    if result then
      notify.safe('saved snapshot: ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, { nargs = '?', desc = 'Save a PNG snapshot of the active Strudel visual' })

  local function export_command(method, label)
    return function(args)
      local opts = { path = args.args ~= '' and args.args or nil }
      api[method](opts, function(err, result)
        if err then
          notify_error(err)
          return
        end
        if result and result.path then
          notify.safe('saved ' .. label .. ': ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
        end
      end)
    end
  end

  define('StrdlExportWav', export_command('export_wav', 'WAV'), {
    nargs = '?', desc = 'Export the active pattern to a local WAV file',
  })
  define('StrdlExportPng', export_command('export_png', 'PNG'), {
    nargs = '?', desc = 'Export an active visual source to a local PNG file',
  })
  define('StrdlExportEvents', export_command('export_events', 'event log'), {
    nargs = '?', desc = 'Export redacted runtime events to a local JSONL file',
  })

  define('StrdlConfigureOsc', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local opts = {}
    if parts[1] and parts[1] ~= '' then
      opts.enable = parts[1] == 'on'
    end
    if parts[2] and parts[2] ~= '' then
      opts.host = parts[2]
    end
    if parts[3] and parts[3] ~= '' then
      opts.port = tonumber(parts[3])
    end
    api.configure_osc(opts, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '*',
    complete = function()
      return { 'on', 'off' }
    end,
    desc = 'Opt in or out of local OSC output (off by default)',
  })

  define('StrdlConfigureMidi', function(args)
    local opts = {}
    if args.args ~= '' then
      opts.enable = args.args == 'on'
    end
    api.configure_midi(opts, function(err)
      notify_error(err)
    end)
  end, {
    nargs = '?',
    complete = function()
      return { 'on', 'off' }
    end,
    desc = 'Opt in or out of WebMIDI output (off by default)',
  })
end

return M
