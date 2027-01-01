--- Public Lua API and command-surface specs for strdl.nvim.
--
-- Exercises `strdl.api` delegation, `strdl` re-exports, the `:Strdl*`
-- commands, and the ordered `go` first-set chain using injected fakes.
-- Deterministic and local: no real LSP server, browser, network, or visible
-- window is involved.
---@module 'tests.unit.api_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local real_api = require('strdl.api')

local calls = {}

--- Build a call recorder that stores arguments under a name.
--
-- Returns a closure that captures its arguments into the module-local `calls`
-- table and returns `true`, so fake API methods can be asserted later.
---@param name string Key under which arguments are stored in `calls`.
---@return callback Recorder closure suitable for a fake API method.
---@private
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

  rawset(eval, 'eval', function(opts, callback)
    captured = opts
    return true, nil
  end)
  local result = api.eval({ scope = 'buffer', bufnr = 9 }, function() end)
  eval.eval = original

  test.eq(result, true, 'api.eval forwards the eval result')
  test.eq(captured.scope, 'buffer', 'eval opts reach the eval module')
  test.eq(captured.bufnr, 9, 'explicit bufnr reaches the eval module')
end)

test.run('hush clears source-highlight marks after a successful runtime hush', function()
  local api = require('strdl.api')
  local runtime = require('strdl.runtime')
  local highlight = require('strdl.visual.source_highlight')
  local original_instance = runtime.instance
  local original_clear = highlight.clear
  local current = vim.api.nvim_get_current_buf()
  local cleared = {}
  runtime.instance = function()
    return {
      hush = function(_, callback)
        if type(callback) == 'function' then callback(nil, { ok = true }) end
        return true
      end,
    }
  end
  highlight.clear = function(bufnr)
    cleared[#cleared + 1] = bufnr
    return true
  end
  local original_schedule = vim.schedule
  local scheduled
  vim.schedule = function(fn)
    scheduled = fn
  end
  local done = false
  api.hush(function()
    done = true
  end)
  test.eq(done, true, 'the caller callback still runs')
  test.ok(scheduled ~= nil, 'hush defers the clear out of the fast event')
  test.eq(#cleared, 0, 'no buffer API call happens inside the callback')
  if scheduled then scheduled() end
  vim.schedule = original_schedule
  runtime.instance = original_instance
  highlight.clear = original_clear
  test.eq(#cleared, 1, 'source highlights are cleared on hush')
  test.eq(cleared[1], current, 'clear targets the buffer captured at call time')
end)

test.run('selecting a visual source while disabled emits a non-modal notice', function()
  local visual = require('strdl.visual')
  local original_notify = vim.notify
  local notices = {}
  vim.notify = function(message, level)
    notices[#notices + 1] = { message = message, level = level }
  end
  visual.set_enabled(false)
  local ok = visual.set_source({ source = 'hydra', presentation = 'background' })
  vim.notify = original_notify
  test.eq(ok, false, 'source selection is refused while visuals are disabled')
  test.eq(#notices, 1, 'one non-modal notice is raised')
  test.ok(notices[1].message:find(':StrdlVisual on', 1, true) ~= nil,
    'the notice names the enabling command')
end)

test.run('stop, pause, hush and panic clear full-window backgrounds', function()
  local api = require('strdl.api')
  local runtime = require('strdl.runtime')
  local visual = require('strdl.visual')
  local original_instance = runtime.instance
  local original_clear = visual.clear_backgrounds
  local cleared = 0
  local calls = {}
  runtime.instance = function()
    return {
      stop = function(_, cb) calls[#calls + 1] = 'stop'; if cb then cb(nil, {}) end end,
      pause = function(_, cb) calls[#calls + 1] = 'pause'; if cb then cb(nil, {}) end end,
      hush = function(_, cb) calls[#calls + 1] = 'hush'; if cb then cb(nil, {}) end end,
      panic = function(_, cb) calls[#calls + 1] = 'panic'; if cb then cb(false, {}) end end,
    }
  end
  visual.clear_backgrounds = function()
    cleared = cleared + 1
    return true
  end
  api.stop()
  api.pause()
  api.hush()
  api.panic()
  runtime.instance = original_instance
  visual.clear_backgrounds = original_clear
  test.eq(cleared, 4, 'every control path clears background placements')
  test.eq(table.concat(calls, ','), 'stop,pause,hush,panic',
    'all four control requests still reach the runtime')
end)

test.run('show_info renders a highlighted scratch buffer instead of quickfix', function()
  local api = require('strdl.api')
  local config = require('strdl.config')
  -- The default quickfix preference must not redirect this report.
  config.setup({ config_version = 1 })
  vim.fn.setqflist({}, ' ')
  local notices = {}
  local original_notify = vim.notify
  rawset(vim, 'notify', function(message, level, opts)
    notices[#notices + 1] = { message = message, level = level, opts = opts }
  end)
  local info = api.show_info()
  vim.notify = original_notify

  test.eq(type(info), 'table', 'show_info still returns the info table')
  test.eq(#notices, 0, 'info is not a disappearing notification')
  local bufnr = vim.fn.bufnr('strdl://info')
  test.ok(bufnr > 0, 'info report uses the named scratch buffer')
  test.eq(vim.bo[bufnr].buftype, 'nofile', 'info buffer is a scratch buffer')
  test.eq(vim.bo[bufnr].modifiable, false, 'info buffer is read-only')
  test.eq(vim.bo[bufnr].filetype, 'strdl-info', 'info buffer has its own filetype')
  test.eq(vim.api.nvim_win_get_buf(0), bufnr, 'info buffer is shown in the current window')
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(lines[1], 'strdl.nvim info', 'report starts with a title')
  local found_runtime = false
  for _, line in ipairs(lines) do
    if line:find('runtime:', 1, true) then
      found_runtime = true
    end
  end
  test.ok(found_runtime, 'runtime state is part of the persistent report')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr,
    vim.api.nvim_get_namespaces()['strdl_dashboard'], 0, -1, { details = true })
  local title_marked, key_marked = false, false
  for _, mark in ipairs(marks) do
    if mark[2] == 0 and mark[4].hl_group == 'StrdlDashboardTitle' then
      title_marked = true
    elseif mark[4].hl_group == 'StrdlDashboardKey' then
      key_marked = true
    end
  end
  test.eq(title_marked, true, 'info title uses the dashboard title highlight')
  test.eq(key_marked, true, 'info fields use the dashboard key highlight')
  test.eq(#vim.fn.getqflist(), 0, 'info does not touch the quickfix list')
  test.eq(vim.fn.win_gettype(), '', 'no quickfix window is opened')
end)

test.run('info_lines formats the report without opening a buffer', function()
  local api = require('strdl.api')
  local before = vim.fn.bufnr('strdl://info')
  local info = api.info()
  local lines = api.info_lines(info)
  test.eq(lines[1], 'strdl.nvim info', 'report starts with a title')
  local found_runtime = false
  for _, line in ipairs(lines) do
    if line:find('runtime:', 1, true) then
      found_runtime = true
    end
  end
  test.ok(found_runtime, 'runtime state is formatted')
  test.eq(vim.fn.bufnr('strdl://info'), before, 'no scratch buffer is opened')
  test.eq(type(api.info_lines()), 'table', 'info_lines defaults to a fresh snapshot')
end)

test.run('show_info maps q back to the code buffer it replaced', function()
  local api = require('strdl.api')
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code_buf, 'strdl://test-info-code')
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  vim.api.nvim_set_current_buf(code_buf)

  api.show_info()
  local info_buf = vim.fn.bufnr('strdl://info')
  test.ok(info_buf > 0, 'info buffer is open')
  local back
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(info_buf, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      back = mapping.callback
      break
    end
  end
  test.ok(back ~= nil, 'info buffer offers a return mapping')
  if back then
    back()
    test.eq(vim.api.nvim_get_current_buf(), code_buf, 'q restores the code buffer')
  end
  vim.api.nvim_buf_delete(code_buf, { force = true })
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
  set_slider = recorder('set_slider'),
  grant_audio_capture = recorder('grant_audio_capture'),
  audio_devices = recorder('audio_devices'),
  start = recorder('start'),
  quit = recorder('quit'),
  connect = recorder('connect'),
  disconnect = recorder('disconnect'),
  grant_autoplay = recorder('grant_autoplay'),
  go = recorder('go'),
  logs = recorder('logs'),
  console = recorder('console'),
  status = recorder('status'),
  transport_info = recorder('transport_info'),
  transport = recorder('transport'),
  sessions = recorder('sessions'),
  perf = function()
    calls.perf = { true }
    return {
      budgets = { eval_ms = 16, frame_ms = 4, track_metrics = true },
      counters = { history = 1, logs = 0 },
    }
  end,
  restart_lsp = recorder('restart_lsp'),
  bootstrap = recorder('bootstrap'),
  install_runtime = recorder('install_runtime'),
  diagnostics = recorder('diagnostics'),
  toggle_auto_eval = function()
    calls.toggle_auto_eval = { true }
    return true
  end,
  auto_eval_enabled = recorder('auto_eval_enabled'),
  set_save_eval = recorder('set_save_eval'),
  toggle_save_eval = function()
    calls.toggle_save_eval = { true }
    return true
  end,
  save_eval_enabled = recorder('save_eval_enabled'),
  history = function(opts)
    calls.history = { opts }
    return { { scope = 'buffer' } }
  end,
  info = recorder('info'),
  show_info = recorder('show_info'),
  overview = recorder('overview'),
  tutorial = recorder('tutorial'),
  set_visual = recorder('set_visual'),
  set_visual_source = recorder('set_visual_source'),
  toggle_visual = recorder('toggle_visual'),
  health = recorder('health'),
  health_report = recorder('health_report'),
  checkhealth = recorder('checkhealth'),
  on_filetype = recorder('on_filetype'),
  new_buffer = recorder('new_buffer'),
  metadata = recorder('metadata'),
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
    open = recorder('sidebar.open'),
    focus = recorder('sidebar.focus'),
    set_section = recorder('sidebar.set_section'),
    show_word = recorder('sidebar.show_word'),
  },
  reference_pick = recorder('reference_pick'),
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

test.run('api.install_runtime delegates to the runtime dependency installer', function()
  local api = require('strdl.api')
  local deps = require('strdl.runtime_deps')
  local original = deps.run
  local seen = nil
  rawset(deps, 'run', function(opts)
    seen = opts
    return { ok = true, installed = true }
  end)
  local result = api.install_runtime({ assume_yes = true })
  rawset(deps, 'run', original)
  test.eq(seen.assume_yes, true, 'options reach the installer')
  test.eq(result.installed, true, 'installer result is returned')
end)

test.run('public strdl surface delegates to the canonical API', function()
  package.loaded['strdl.api'] = fake_api
  local strdl = require('strdl')

  local names = {
    'eval', 'stop', 'pause', 'hush', 'panic', 'tempo', 'mute', 'set_slider',
    'grant_audio_capture', 'audio_devices',
    'start', 'quit', 'connect', 'disconnect', 'grant_autoplay', 'go', 'logs',
    'status', 'transport_info', 'transport', 'sessions', 'perf', 'restart_lsp', 'diagnostics',
    'toggle_auto_eval', 'set_save_eval', 'toggle_save_eval', 'save_eval_enabled',
    'history', 'reference_pick', 'set_visual', 'toggle_visual', 'health', 'health_report',
    'metadata', 'bootstrap', 'install_runtime', 'mcp_lookup', 'mcp_inspect', 'mcp_doc',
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

test.run('transport introspection reads clock fields read-only', function()
  local runtime = require('strdl.runtime')
  local original_instance = runtime.instance
  local control_calls = {}
  local session = {
    status = function() return { state = 'ready', session = 'test' } end,
    control = function(_, method, args, callback)
      control_calls[#control_calls + 1] = { method = method, args = args }
      callback(nil, { clock = {
        cps = 1.5, time = 2, started = true, pattern = true,
      } })
    end,
  }
  rawset(runtime, 'instance', function() return session end)

  local err, snapshot
  real_api.transport_info(function(e, result)
    err, snapshot = e, result
  end)
  runtime.instance = original_instance

  test.eq(err, nil, 'read succeeds')
  test.eq(snapshot.version, 'strdl/transport-info/1', 'schema version recorded')
  test.eq(snapshot.state, 'ready', 'local state recorded')
  test.eq(snapshot.cps, 1.5, 'bounded cps forwarded')
  test.eq(snapshot.time, 2, 'bounded clock time forwarded')
  test.eq(snapshot.started, true, 'started flag forwarded')
  test.eq(snapshot.pattern, true, 'pattern flag forwarded')
  test.eq(#control_calls, 1, 'one status control request')
  test.eq(control_calls[1].method, 'status', 'existing status method reused')

  local cached = real_api.transport()
  test.eq(cached.cps, 1.5, 'sync accessor sees the cached read')
  cached.cps = 9
  test.eq(real_api.transport().cps, 1.5, 'sync accessor returns a copy')
end)

test.run('transport introspection reports unavailable fields without a session', function()
  local runtime = require('strdl.runtime')
  local original_instance = runtime.instance
  rawset(runtime, 'instance', function() return nil end)
  local err, snapshot
  real_api.transport_info(function(e, result)
    err, snapshot = e, result
  end)
  runtime.instance = original_instance
  test.eq(err, nil, 'absent session is not an error')
  test.eq(snapshot.version, 'strdl/transport-info/1', 'schema is stable')
  test.eq(snapshot.state, 'absent', 'absent state reported')
  test.eq(snapshot.cps, nil, 'unavailable cps is nil')
  test.eq(snapshot.time, nil, 'unavailable time is nil')
  test.eq(snapshot.started, nil, 'unavailable started is nil')
  test.eq(snapshot.pattern, nil, 'unavailable pattern is nil')
end)

test.run('WP5 and WP6 commands are thin wrappers over the canonical API', function()
  local commands = require('strdl.commands')
  commands.setup(fake_api)

  local expected = {
    'Strdl', 'StrdlInfo', 'StrdlEval', 'StrdlStop', 'StrdlPause',
    'StrdlHush', 'StrdlPanic', 'StrdlTempo', 'StrdlMute',
    'StrdlRestartLsp', 'StrdlDiagnostics', 'StrdlStart', 'StrdlQuit',
    'StrdlConnect', 'StrdlDisconnect', 'StrdlEnableAudio', 'StrdlGo',
    'StrdlToggleAutoEval', 'StrdlToggleSaveEval', 'StrdlHistory', 'StrdlLogs',
    'StrdlConsole', 'StrdlPerf',
    'StrdlTutorial', 'StrdlHealth', 'StrdlSnippets', 'StrdlSidebar', 'StrdlReference', 'StrdlVisual',
    'StrdlVisualStop', 'StrdlVisualSummary', 'StrdlVisualSnapshot', 'StrdlNew', 'StrdlMetadata',
    'StrdlBootstrap', 'StrdlInstallRuntime',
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
  vim.cmd('StrdlGo')
  test.eq(type(calls.go[1]), 'function', 'go command supplies a completion callback')
  vim.cmd('StrdlToggleAutoEval')
  vim.cmd('StrdlToggleSaveEval')
  test.ok(calls.toggle_save_eval ~= nil, 'toggle save eval reaches the API')
  vim.cmd('StrdlHistory')
  vim.cmd('StrdlLogs')
  vim.cmd('StrdlConsole')
  test.ok(calls.console ~= nil, 'console command toggles the live float through the API')
  vim.cmd('StrdlPerf')
  vim.cmd('StrdlTutorial')
  vim.cmd('StrdlInfo')
  vim.cmd('StrdlNew')
  test.ok(calls.new_buffer ~= nil, 'StrdlNew reaches the API')
  vim.cmd('StrdlMetadata')
  test.ok(calls.metadata ~= nil, 'metadata command reaches the API')
  vim.cmd('StrdlHealth')
  vim.cmd('StrdlBootstrap')
  vim.cmd('StrdlInstallRuntime')
  test.ok(calls.install_runtime ~= nil, 'install command reaches the API')
  vim.cmd('Strdl')
  vim.cmd('StrdlSnippets drums')
  test.eq(calls['snippets.pick'][1].filter, 'drums', 'snippet filter reaches the API')
  vim.cmd('StrdlSidebar')
  test.eq(calls['sidebar.toggle'][1], nil, 'bare command toggles the sidebar')
  test.ok(calls['sidebar.focus'] ~= nil, 'bare command focuses the opened sidebar')
  calls['sidebar.focus'] = nil
  vim.cmd('StrdlSidebar note')
  test.eq(calls['sidebar.show_word'][1], 'note', 'reference word shows a compact popup')
  test.eq(calls['sidebar.focus'], nil, 'word popup does not focus a sidebar')
  vim.cmd('StrdlSidebar settings')
  test.ok(calls['sidebar.open'] ~= nil, 'section command opens the sidebar')
  test.eq(calls['sidebar.set_section'][1], 'settings', 'section name switches through the sidebar API')
  test.ok(calls['sidebar.focus'] ~= nil, 'section command focuses the opened sidebar')
  vim.cmd('StrdlReference note')
  test.eq(calls.reference_pick[1].filter, 'note', 'reference command opens the picker with a filter')

  vim.cmd('StrdlVisual')
  test.ok(calls.toggle_visual ~= nil, 'bare visual command toggles inline visuals')
  vim.cmd('StrdlVisual on')
  test.eq(calls.set_visual[1], true, 'on enables inline visuals')
  vim.cmd('StrdlVisual off')
  vim.cmd('StrdlVisual hydra background')
  test.eq(calls.set_visual_source[1].source, 'hydra', 'hydra source reaches the API')
  test.eq(calls.set_visual_source[1].presentation, 'background',
    'background presentation reaches the API')
  test.eq(calls.set_visual[1], false, 'off disables inline visuals')
  vim.cmd('StrdlVisualStop hydra')
  test.eq(calls['visual.stop'][1].source, 'hydra', 'visual stop target reaches the API')
  vim.cmd('StrdlVisualSummary')
  vim.cmd('StrdlVisualSnapshot /tmp/strdl-snapshot.png')
  test.eq(calls['visual.snapshot'][1].path, '/tmp/strdl-snapshot.png', 'snapshot path reaches the API')

  for _, name in ipairs({
    'stop', 'pause', 'hush', 'panic', 'restart_lsp', 'start', 'quit',
    'connect', 'disconnect', 'grant_autoplay', 'go', 'toggle_auto_eval',
    'ui.show_history', 'logs', 'perf', 'tutorial', 'show_info', 'health',
    'overview', 'visual.summary', 'metadata',
  }) do
    test.ok(calls[name] ~= nil, name .. ' was invoked by its command')
  end
end)

test.run('StrdlSidebar command delegates through the public strdl surface', function()
  local commands = require('strdl.commands')
  local strdl = require('strdl')
  pcall(vim.api.nvim_del_user_command, 'StrdlSidebar')
  commands.setup(strdl)
  vim.cmd('StrdlSidebar gain')
  test.eq(calls['sidebar.show_word'][1], 'gain', 'word reaches the public sidebar namespace')
end)

test.run('strdl.go chains start, audio consent, and buffer eval with visuals on', function()
  local api = real_api
  local real = {
    set_visual = api.set_visual,
    start = api.start,
    grant_autoplay = api.grant_autoplay,
    eval = api.eval,
  }
  local order = {}
  local bufnr = vim.api.nvim_get_current_buf()
  local done_err, done_result

  rawset(api, 'set_visual', function(enabled)
    order[#order + 1] = 'visual:' .. tostring(enabled)
    return enabled
  end)
  rawset(api, 'start', function(callback)
    order[#order + 1] = 'start'
    callback(nil, { state = 'ready' })
  end)
  rawset(api, 'grant_autoplay', function(callback)
    order[#order + 1] = 'audio'
    callback(nil, { granted = true })
  end)
  rawset(api, 'eval', function(opts, callback)
    order[#order + 1] = 'eval'
    test.eq(opts.scope, 'buffer', 'go evaluates the whole buffer')
    test.eq(opts.bufnr, bufnr, 'go passes an explicit buffer number')
    callback(nil, { ok = true })
  end)

  api.go(nil, function(err, result)
    done_err, done_result = err, result
  end)

  api.set_visual, api.start = real.set_visual, real.start
  api.grant_autoplay, api.eval = real.grant_autoplay, real.eval

  test.eq(table.concat(order, ','), 'visual:true,start,audio,eval', 'go stages run in order with visuals enabled')
  test.eq(done_err, nil, 'go completes without an error')
  test.eq(done_result.ok, true, 'go forwards the eval result')
end)

test.run('strdl.go stops the chain when a stage fails', function()
  local api = real_api
  local real = {
    set_visual = api.set_visual,
    start = api.start,
    grant_autoplay = api.grant_autoplay,
    eval = api.eval,
  }
  local start_err = { code = 'handshake_failed', message = 'start failed' }
  local audio_err = { code = 'consent_denied', message = 'audio denied' }
  local order, received = {}, nil

  rawset(api, 'set_visual', function(enabled) return enabled end)
  rawset(api, 'eval', function(_, callback)
    order[#order + 1] = 'eval'
    callback(nil, { ok = true })
  end)
  rawset(api, 'start', function(callback)
    order[#order + 1] = 'start'
    callback(start_err, nil)
  end)
  rawset(api, 'grant_autoplay', function(callback)
    order[#order + 1] = 'audio'
    callback(audio_err, nil)
  end)

  api.go(function(err) received = err end)
  test.eq(received, start_err, 'go reports the start failure')
  test.eq(table.concat(order, ','), 'start', 'go skips audio and eval after a start failure')

  order, received = {}, nil
  rawset(api, 'start', function(callback)
    order[#order + 1] = 'start'
    callback(nil, { state = 'ready' })
  end)
  api.go(function(err) received = err end)

  api.set_visual, api.start = real.set_visual, real.start
  api.grant_autoplay, api.eval = real.grant_autoplay, real.eval

  test.eq(received, audio_err, 'go reports the audio failure')
  test.eq(table.concat(order, ','), 'start,audio', 'go skips eval after an audio failure')
end)

test.run('new_buffer opens an unnamed strudel buffer ready for scaffold and mixer', function()
  local scaffold = require('strdl.scaffold')
  local mixer = require('strdl.mixer')
  local original_cwd = vim.fn.getcwd()
  local eval_count = 0
  local group = vim.api.nvim_create_augroup('StrdlNewBufferSpec', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = group,
    pattern = 'StrdlEvalPre',
    callback = function() eval_count = eval_count + 1 end,
  })
  vim.cmd('enew!')
  local bufnr = real_api.new_buffer()

  test.eq(vim.api.nvim_get_current_buf(), bufnr, 'new buffer is current')
  test.eq(vim.api.nvim_buf_get_name(bufnr), '', 'buffer has no file name yet')
  test.eq(vim.bo[bufnr].buftype, '', 'buffer is a normal file buffer')
  test.eq(vim.bo[bufnr].buflisted, true, 'buffer is listed')
  test.eq(vim.bo[bufnr].filetype, 'strudel', 'buffer has the strudel filetype')

  local scaffold_result, scaffold_err = scaffold.apply(bufnr, { row = 0 })
  test.eq(scaffold_err, nil, 'scaffold accepts the unnamed buffer')
  test.eq(scaffold_result.changed, true, 'scaffold inserts lines')

  local mixer_result, mixer_err = mixer.apply(bufnr, 'studio')
  test.eq(mixer_err, nil, 'mixer accepts the unnamed buffer')
  test.eq(mixer_result.applied, true, 'mixer inserts a block')
  local joined = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n')
  test.ok(joined:find(mixer.BEGIN_PREFIX, 1, true) ~= nil,
    'mixer markers appear in the unnamed buffer')
  test.eq(eval_count, 0, 'no evaluation was triggered')

  vim.api.nvim_del_augroup_by_id(group)
  vim.cmd('lcd ' .. vim.fn.fnameescape(original_cwd))
  vim.cmd('enew!')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('new_buffer sets a window-local vault cwd for default saves', function()
  local config = require('strdl.config')
  local original_cwd = vim.fn.getcwd()
  local original_env = vim.env.STRUDEL_VAULT_PATH
  local vault = vim.fn.tempname() .. '-vault'
  local env_dir = vim.fn.tempname() .. '-env-vault'
  vim.fn.mkdir(vault, 'p')
  vim.fn.mkdir(env_dir, 'p')
  vim.env.STRUDEL_VAULT_PATH = env_dir
  test.eq(config.setup({ workspace = { vault_dir = vault } }), true,
    'vault_dir config validates')

  local bufnr = real_api.new_buffer()
  test.eq(vim.fn.resolve(vim.fn.getcwd()), vim.fn.resolve(vault),
    'window cwd follows configured vault over env')
  test.eq(vim.api.nvim_buf_get_name(bufnr), '', 'new buffer stays unnamed')
  test.eq(vim.bo[bufnr].filetype, 'strudel', 'new buffer has the strudel filetype')

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("bd")' })
  vim.cmd('write ' .. vim.fn.fnameescape('beat.strdl'))
  test.eq(vim.fn.filereadable(vault .. '/beat.strdl'), 1,
    'relative :w writes into the Strudel Vault')
  test.eq(vim.fn.filereadable(env_dir .. '/beat.strdl'), 0,
    'relative :w does not write into the env directory')

  config.setup({})
  vim.env.STRUDEL_VAULT_PATH = env_dir
  local env_bufnr = real_api.new_buffer()
  test.eq(vim.fn.resolve(vim.fn.getcwd()), vim.fn.resolve(env_dir),
    'env vault is used when vault_dir is false')

  vim.env.STRUDEL_VAULT_PATH = vim.fn.tempname() .. '-missing'
  local missing_bufnr = real_api.new_buffer()
  test.eq(vim.fn.resolve(vim.fn.getcwd()), vim.fn.resolve(env_dir),
    'missing vault leaves cwd unchanged')
  test.eq(vim.bo[missing_bufnr].filetype, 'strudel', 'buffer still opens when vault is missing')

  vim.cmd('lcd ' .. vim.fn.fnameescape(original_cwd))
  vim.env.STRUDEL_VAULT_PATH = original_env
  vim.api.nvim_buf_delete(bufnr, { force = true })
  vim.api.nvim_buf_delete(env_bufnr, { force = true })
  vim.api.nvim_buf_delete(missing_bufnr, { force = true })
  vim.fn.delete(vault, 'rf')
  vim.fn.delete(env_dir, 'rf')
end)

test.finish()
