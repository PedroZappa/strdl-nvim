local M = {}

local SCOPES = { 'auto', 'buffer', 'node', 'line', 'selection' }

local function define(name, callback, opts)
  if vim.api.nvim_get_commands({})[name] == nil then
    vim.api.nvim_create_user_command(name, callback, opts)
  end
end

local function notify_error(err)
  if err and err.message then
    vim.notify(err.message, vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
end

local function perf_lines(perf)
  return {
    'strdl.nvim performance',
    '  eval budget: ' .. tostring(perf.budgets.eval_ms) .. 'ms',
    '  frame budget: ' .. tostring(perf.budgets.frame_ms) .. 'ms',
    '  metrics tracking: ' .. tostring(perf.budgets.track_metrics),
    '  collected counters: history=' .. tostring(perf.counters.history)
      .. ' logs=' .. tostring(perf.counters.logs),
    '  note: extended metrics are implemented in a later work package',
  }
end

function M.setup(api)
  define('Strdl', function()
    api.overview()
  end, { nargs = 0, desc = 'Show strdl.nvim command and API overview' })

  define('StrdlInfo', function()
    api.show_info()
  end, { nargs = 0, desc = 'Show strdl.nvim buffer, parser, LSP, runtime, and visual state' })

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
    api.grant_autoplay()
  end, { nargs = 0, desc = 'Grant autoplay consent for this session' })

  define('StrdlToggleAutoEval', function()
    local enabled = api.toggle_auto_eval()
    vim.notify('strdl.nvim auto-eval ' .. (enabled and 'enabled' or 'disabled'), vim.log.levels.INFO, {
      title = 'strdl.nvim',
    })
  end, { nargs = 0, desc = 'Toggle debounced auto-eval' })

  define('StrdlHistory', function()
    local entries = api.history({})
    api.ui.show_history(entries)
  end, { nargs = 0, desc = 'Show bounded evaluation history' })

  define('StrdlLogs', function()
    api.logs({})
  end, { nargs = 0, desc = 'Open captured runtime logs and errors' })

  define('StrdlPerf', function()
    vim.notify(table.concat(perf_lines(api.perf()), '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
  end, { nargs = 0, desc = 'Show evaluation and frame budgets' })

  define('StrdlTutorial', function()
    api.tutorial()
  end, { nargs = 0, desc = 'Open the strdl.nvim quick-start buffer' })

  define('StrdlHealth', function()
    api.health()
  end, { nargs = 0, desc = 'Run :checkhealth strdl' })

  define('StrdlSnippets', function(args)
    local filter = args.args ~= '' and args.args or nil
    api.snippets.pick({ filter = filter })
  end, { nargs = '?', desc = 'Browse snippets with Telescope or the vim.ui.select fallback' })

  define('StrdlVisual', function(args)
    local parts = vim.split(args.args, '%s+', { trim = true })
    local opts = {}
    if parts[1] and parts[1] ~= '' then
      opts.source = parts[1]
    end
    if parts[2] and parts[2] ~= '' then
      opts.layout = parts[2]
    end
    api.visual.show(opts)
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
      vim.notify(table.concat(summary.text, '\n'), vim.log.levels.INFO, { title = 'strdl.nvim' })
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
      vim.notify('saved snapshot: ' .. result.path, vim.log.levels.INFO, { title = 'strdl.nvim' })
    end
  end, { nargs = '?', desc = 'Save a PNG snapshot of the active Strudel visual' })
end

return M
