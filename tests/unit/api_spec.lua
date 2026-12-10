local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

local calls = {}

local function recorder(name)
  return function(...)
    calls[name] = { ... }
    return true
  end
end

test.run('strdl.eval delegates to the canonical eval module', function()
  local api = require('strdl.api')
  local eval = require('strdl.eval')
  local original = eval.eval
  local captured

  eval.eval = function(opts, callback)
    captured = opts
    return true, nil
  end
  local result = api.eval({ scope = 'buffer', bufnr = 9 }, function() end)
  eval.eval = original

  test.eq(result, true, 'api.eval forwards the eval result')
  test.eq(captured.scope, 'buffer', 'eval opts reach the eval module')
  test.eq(captured.bufnr, 9, 'explicit bufnr reaches the eval module')
end)

local fake_api = {
  setup = recorder('setup'),
  eval = recorder('eval'),
  stop = recorder('stop'),
  pause = recorder('pause'),
  hush = recorder('hush'),
  panic = recorder('panic'),
  tempo = recorder('tempo'),
  mute = recorder('mute'),
  start = recorder('start'),
  quit = recorder('quit'),
  connect = recorder('connect'),
  disconnect = recorder('disconnect'),
  grant_autoplay = recorder('grant_autoplay'),
  logs = recorder('logs'),
  status = recorder('status'),
  sessions = recorder('sessions'),
  perf = function()
    calls.perf = { true }
    return {
      budgets = { eval_ms = 16, frame_ms = 4, track_metrics = true },
      counters = { history = 1, logs = 0 },
    }
  end,
  restart_lsp = recorder('restart_lsp'),
  diagnostics = recorder('diagnostics'),
  toggle_auto_eval = function()
    calls.toggle_auto_eval = { true }
    return true
  end,
  auto_eval_enabled = recorder('auto_eval_enabled'),
  history = function(opts)
    calls.history = { opts }
    return { { scope = 'buffer' } }
  end,
  info = recorder('info'),
  show_info = recorder('show_info'),
  overview = recorder('overview'),
  tutorial = recorder('tutorial'),
  toggle_visual = recorder('toggle_visual'),
  health = recorder('health'),
  health_report = recorder('health_report'),
  checkhealth = recorder('checkhealth'),
  on_filetype = recorder('on_filetype'),
  snippets = {
    pick = recorder('snippets.pick'),
    available = recorder('snippets.available'),
    register_dirs = recorder('snippets.register_dirs'),
  },
  samples = recorder('samples'),
  samples_available = recorder('samples_available'),
  workspace = {
    setup = recorder('workspace.setup'),
    reload = recorder('workspace.reload'),
    accept_external = recorder('workspace.accept_external'),
    state = recorder('workspace.state'),
  },
  ui = { show_history = recorder('ui.show_history') },
  sidebar = {
    toggle = recorder('sidebar.toggle'),
    set_section = recorder('sidebar.set_section'),
  },
  visual = {
    show = recorder('visual.show'),
    stop = recorder('visual.stop'),
    status = recorder('visual.status'),
    summary = function(opts)
      calls['visual.summary'] = { opts }
      return { text = { 'summary' } }, nil
    end,
    snapshot = function(opts)
      calls['visual.snapshot'] = { opts }
      return { path = opts.path or 'snapshot.png' }, nil
    end,
  },
}

test.run('public strdl surface delegates to the canonical API', function()
  package.loaded['strdl.api'] = fake_api
  local strdl = require('strdl')

  local names = {
    'eval', 'stop', 'pause', 'hush', 'panic', 'tempo', 'mute',
    'start', 'quit', 'connect', 'disconnect', 'grant_autoplay', 'logs',
    'status', 'sessions', 'perf', 'restart_lsp', 'diagnostics',
    'toggle_auto_eval', 'history', 'health', 'health_report',
  }
  for _, name in ipairs(names) do
    test.eq(strdl[name], fake_api[name], 'strdl.' .. name .. ' uses the canonical API')
  end
  test.eq(strdl.visual, fake_api.visual, 'strdl.visual is the canonical namespace')
  test.eq(strdl.ui, fake_api.ui, 'strdl.ui is the canonical namespace')
  test.eq(strdl.sidebar, fake_api.sidebar, 'strdl.sidebar is the canonical namespace')
  test.eq(strdl.snippets, fake_api.snippets, 'strdl.snippets is the canonical namespace')
  test.eq(strdl.workspace, fake_api.workspace, 'strdl.workspace is the canonical namespace')
  test.eq(strdl.samples, fake_api.samples, 'strdl.samples uses the canonical API')
  test.eq(strdl.samples_available, fake_api.samples_available, 'strdl.samples_available uses the canonical API')
end)

test.run('WP5 and WP6 commands are thin wrappers over the canonical API', function()
  local commands = require('strdl.commands')
  commands.setup(fake_api)

  local expected = {
    'Strdl', 'StrdlInfo', 'StrdlEval', 'StrdlStop', 'StrdlPause',
    'StrdlHush', 'StrdlPanic', 'StrdlTempo', 'StrdlMute',
    'StrdlRestartLsp', 'StrdlDiagnostics', 'StrdlStart', 'StrdlQuit',
    'StrdlConnect', 'StrdlDisconnect', 'StrdlEnableAudio',
    'StrdlToggleAutoEval', 'StrdlHistory', 'StrdlLogs', 'StrdlPerf',
    'StrdlTutorial', 'StrdlHealth', 'StrdlSnippets', 'StrdlReference', 'StrdlVisual',
    'StrdlVisualStop', 'StrdlVisualSummary', 'StrdlVisualSnapshot',
  }
  local registered = vim.api.nvim_get_commands({})
  for _, name in ipairs(expected) do
    test.ok(registered[name] ~= nil, name .. ' is registered')
  end

  vim.cmd('StrdlEval buffer 7')
  test.eq(calls.eval[1].scope, 'buffer', 'eval scope reaches the API')
  test.eq(calls.eval[1].bufnr, 7, 'eval bufnr reaches the API')

  vim.cmd('StrdlStop')
  vim.cmd('StrdlPause')
  vim.cmd('StrdlHush')
  vim.cmd('StrdlPanic')
  vim.cmd('StrdlTempo 124')
  vim.cmd('StrdlMute')
  test.eq(calls.tempo[1], '124', 'tempo reaches the API')
  test.eq(calls.mute[1], nil, 'mute command toggles through the API')

  vim.cmd('StrdlRestartLsp')
  vim.cmd('StrdlDiagnostics toggle')
  test.eq(calls.diagnostics[1], 'toggle', 'diagnostics action reaches the API')

  vim.cmd('StrdlStart')
  vim.cmd('StrdlQuit')
  vim.cmd('StrdlConnect')
  vim.cmd('StrdlDisconnect')
  vim.cmd('StrdlEnableAudio')
  test.eq(type(calls.grant_autoplay[1]), 'function', 'audio command supplies an error callback')
  vim.cmd('StrdlToggleAutoEval')
  vim.cmd('StrdlHistory')
  vim.cmd('StrdlLogs')
  vim.cmd('StrdlPerf')
  vim.cmd('StrdlTutorial')
  vim.cmd('StrdlInfo')
  vim.cmd('StrdlHealth')
  vim.cmd('Strdl')
  vim.cmd('StrdlSnippets drums')
  test.eq(calls['snippets.pick'][1].filter, 'drums', 'snippet filter reaches the API')
  vim.cmd('StrdlReference note')
  test.eq(calls['sidebar.toggle'][1], 'note', 'reference word reaches the sidebar API')
  vim.cmd('StrdlReference console')
  test.eq(calls['sidebar.set_section'][1], 'console', 'section name switches through the sidebar API')

  vim.cmd('StrdlVisual draw split')
  test.eq(calls['visual.show'][1].source, 'draw', 'visual source reaches the API')
  test.eq(calls['visual.show'][1].layout, 'split', 'visual layout reaches the API')
  vim.cmd('StrdlVisualStop hydra')
  test.eq(calls['visual.stop'][1].source, 'hydra', 'visual stop target reaches the API')
  vim.cmd('StrdlVisualSummary')
  vim.cmd('StrdlVisualSnapshot /tmp/strdl-snapshot.png')
  test.eq(calls['visual.snapshot'][1].path, '/tmp/strdl-snapshot.png', 'snapshot path reaches the API')

  for _, name in ipairs({
    'stop', 'pause', 'hush', 'panic', 'restart_lsp', 'start', 'quit',
    'connect', 'disconnect', 'grant_autoplay', 'toggle_auto_eval',
    'ui.show_history', 'logs', 'perf', 'tutorial', 'show_info', 'health',
    'overview', 'visual.summary',
  }) do
    test.ok(calls[name] ~= nil, name .. ' was invoked by its command')
  end
end)

test.run('StrdlReference command delegates through the public strdl surface', function()
  local commands = require('strdl.commands')
  local strdl = require('strdl')
  pcall(vim.api.nvim_del_user_command, 'StrdlReference')
  commands.setup(strdl)
  vim.cmd('StrdlReference gain')
  test.eq(calls['sidebar.toggle'][1], 'gain', 'word reaches the public sidebar namespace')
end)

test.finish()
