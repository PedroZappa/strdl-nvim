--- Onboarding surfaces: tutorial, dashboard and text objects.
--
-- Checks the offline tutorial and dashboard scratch buffers, their status
-- rendering and the opt-in text objects. Lessons and notices are local and
-- non-modal; the spec emits no telemetry and never contacts the network, so
-- results are deterministic and isolated from the user's configuration.
---@module 'tests.ux.onboarding_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local api = require('strdl.api')
local tutorial = require('strdl.tutorial')
local dashboard = require('strdl.dashboard')
local textobjects = require('strdl.textobjects')

test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')

--- The tutorial is an offline command and shortcut cheatsheet.
test.run('tutorial is an offline command and shortcut cheatsheet', function()
  local lines = tutorial.lines()
  local text = table.concat(lines, '\n')
  test.ok(lines[1]:find('cheatsheet', 1, true) ~= nil, 'cheatsheet has a heading')
  for _, token in ipairs({ ':StrdlEnableAudio', ':StrdlEval', ':StrdlGo', '<leader>sg' }) do
    test.ok(text:find(token, 1, true) ~= nil, 'cheatsheet lists ' .. token)
  end
  test.ok(text:find('sidebar key list (in the sidebar)', 1, true) ~= nil,
    'sidebar keys point to ? instead of being duplicated')
  for _, token in ipairs({
    ':StrdlInstallRuntime', ':StrdlBootstrap', ':checkhealth strdl',
    'visuals need 0.13+ Kitty',
  }) do
    test.ok(text:find(token, 1, true) ~= nil, 'cheatsheet first-set guidance names ' .. token)
  end

  local bufnr = tutorial.open({})
  test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://tutorial', 'tutorial uses a stable URI')
  test.eq(vim.bo[bufnr].filetype, 'strdl-tutorial', 'tutorial has its own filetype')
  test.eq(vim.bo[bufnr].buftype, 'nofile', 'tutorial is scratch')
  test.eq(vim.bo[bufnr].modifiable, false, 'tutorial is read-only')
  test.eq(vim.api.nvim_buf_line_count(bufnr), #lines, 'buffer contains the whole cheatsheet')
  test.eq(tutorial.open({}), bufnr, 'reopening reuses the same buffer')
end)

--- The cheatsheet must stay complete as commands and mappings are added.
test.run('cheatsheet covers every registered command and default shortcut', function()
  local commands = require('strdl.commands')
  commands.setup(api)
  local text = table.concat(tutorial.lines(), '\n')
  local checked = 0
  for name in pairs(vim.api.nvim_get_commands({})) do
    if name:match('^Strdl') then
      checked = checked + 1
      test.ok(text:find(':' .. name, 1, true) ~= nil, 'cheatsheet lists :' .. name)
    end
  end
  test.ok(checked > 0, 'commands were registered for the coverage check')

  local bufnr = vim.api.nvim_create_buf(false, true)
  local created = require('strdl.keymaps').setup(bufnr, nil)
  test.ok(#created > 0, 'default keymaps were installed for the coverage check')
  for _, mapping in ipairs(created) do
    test.ok(text:find(mapping.lhs, 1, true) ~= nil, 'cheatsheet lists ' .. mapping.lhs)
  end
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

--- The dashboard reports session state and common actions.
test.run('dashboard reports session state and common actions', function()
  local lines = dashboard.lines()
  local text = table.concat(lines, '\n')
  test.ok(text:find('strdl.nvim dashboard', 1, true) ~= nil, 'dashboard has a heading')
  for _, field in ipairs({ 'Session:', 'State:', 'Provider:', 'Consent:', 'Auto-eval:', 'Muted:' }) do
    test.ok(text:find(field, 1, true) ~= nil, 'dashboard shows ' .. field)
  end
  test.ok(text:find(':StrdlEnableAudio / :StrdlEval / :StrdlPanic', 1, true) ~= nil, 'common actions are listed')
  test.ok(text:find('First set:', 1, true) ~= nil, 'dashboard has a first-set checklist')
  for _, token in ipairs({
    ':StrdlInstallRuntime', ':StrdlBootstrap', ':checkhealth strdl',
    ':StrdlGo', 'Neovim 0.13+',
  }) do
    test.ok(text:find(token, 1, true) ~= nil, 'first-set checklist names ' .. token)
  end

  local bufnr = dashboard.open({})
  test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://dashboard', 'dashboard uses a stable URI')
  test.eq(dashboard.open({}), bufnr, 'reopening reuses the dashboard buffer')
end)

--- Dashboard highlights structure and status values for scanning.
test.run('dashboard colors structure and status values for scanning', function()
  local bufnr = dashboard.open({})
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, dashboard.NS, 0, -1, { details = true })
  test.ok(#marks > 0, 'dashboard applies highlight extmarks')

  local groups = {}
  for _, mark in ipairs(marks) do
    groups[mark[4].hl_group] = true
  end
  for _, group in ipairs({
    'StrdlDashboardTitle', 'StrdlDashboardSection', 'StrdlDashboardKey',
    'StrdlDashboardValue', 'StrdlDashboardCommand', 'StrdlDashboardNote',
  }) do
    test.ok(groups[group], 'dashboard uses ' .. group)
  end
  for _, name in ipairs({
    'StrdlDashboardTitle', 'StrdlDashboardSection', 'StrdlDashboardKey',
    'StrdlDashboardValue', 'StrdlDashboardGood', 'StrdlDashboardWarn',
    'StrdlDashboardBad', 'StrdlDashboardOff', 'StrdlDashboardCommand',
    'StrdlDashboardNote',
  }) do
    test.eq(vim.fn.hlexists(name), 1, name .. ' is an overridable highlight group')
  end

  test.eq(dashboard.value_group('consent', 'granted'), 'StrdlDashboardGood',
    'granted consent reads as good')
  test.eq(dashboard.value_group('consent', 'not granted'), 'StrdlDashboardWarn',
    'missing consent reads as needing attention')
  test.eq(dashboard.value_group('state', 'error'), 'StrdlDashboardBad',
    'an error state reads as bad')
  test.eq(dashboard.value_group('state', 'absent'), 'StrdlDashboardOff',
    'an absent state reads as inactive')
  test.eq(dashboard.value_group('auto_eval', 'false'), 'StrdlDashboardOff',
    'a disabled toggle reads as inactive')
end)

--- API onboarding entry points delegate to the tutorial and dashboard.
test.run('api onboarding entry points delegate to tutorial and dashboard', function()
  local tutorial_open = tutorial.open
  local dashboard_open = dashboard.open
  local dashboard_state = dashboard.state
  local api_info = api.info
  local api_tutorial = api.tutorial
  local api_dashboard = api.dashboard
  local tutorial_opts
  local dashboard_opts

  rawset(tutorial, 'open', function(opts)
    tutorial_opts = opts
    return 91
  end)
  rawset(dashboard, 'open', function(opts)
    dashboard_opts = opts
    return 92
  end)
  rawset(dashboard, 'state', function()
    return { session = 'default', state = 'ready', provider = 'noop', consent = 'not granted' }
  end)
  rawset(api, 'info', function()
    return { session = 'default' }
  end)

  local tutorial_bufnr = api.tutorial()
  local result = api.dashboard()

  rawset(api, 'dashboard', function()
    return 'overview called'
  end)
  local overview = api.overview()

  api.tutorial = api_tutorial
  api.dashboard = api_dashboard
  api.info = api_info
  tutorial.open = tutorial_open
  dashboard.open = dashboard_open
  dashboard.state = dashboard_state

  test.eq(tutorial_bufnr, 91, 'api.tutorial returns the tutorial buffer')
  test.eq(type(tutorial_opts), 'table', 'tutorial receives opts')
  test.eq(result.bufnr, 92, 'api.dashboard returns the dashboard buffer')
  test.eq(result.status.state, 'ready', 'api.dashboard includes the status snapshot')
  test.eq(type(dashboard_opts), 'table', 'dashboard receives opts')
  test.eq(overview, 'overview called', 'api.overview delegates to dashboard')
end)

--- Text objects find inner and around composition fragments.
test.run('text objects find inner and around composition fragments', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, {
    'note("bd sd")',
    '  .slow(2)',
    '',
    'note("hh")',
    '  .degradeBy(0.2)',
    '',
    'note("cp")',
  })
  local previous = vim.api.nvim_get_current_buf()
  vim.api.nvim_win_set_buf(0, bufnr)
  vim.api.nvim_win_set_cursor(0, { 4, 0 })

  local inner = textobjects.inner(bufnr)
  local around = textobjects.around(bufnr)
  local selected = textobjects.select('inner', bufnr)
  local mode = vim.fn.mode()

  vim.api.nvim_win_set_buf(0, previous)
  vim.api.nvim_buf_delete(bufnr, { force = true })

  inner = assert(inner, 'inner is available')
  test.eq(inner.start_row, 3, 'inner fragment starts at the first non-empty line')
  inner = assert(inner, 'inner is available')
  test.eq(inner.end_row, 4, 'inner fragment ends at the last non-empty line')
  around = assert(around, 'around is available')
  test.eq(around.start_row, 2, 'around fragment includes the preceding blank line')
  around = assert(around, 'around is available')
  test.eq(around.end_row, 5, 'around fragment includes the following blank line')
  test.eq(selected, true, 'select succeeds on a valid buffer')
  test.eq(mode, 'V', 'select leaves a linewise visual selection active')
end)

--- Text objects are opt-in and preserve existing mappings.
test.run('text objects are opt-in and do not clobber existing mappings', function()
  local created_off = textobjects.setup({ enable = false })
  test.eq(#created_off, 0, 'disabled setup creates no mappings')

  vim.keymap.set('x', 'ic', function() end, { desc = 'Preexisting inner mapping' })
  local created_on = textobjects.setup({ enable = true })
  local existing = vim.fn.maparg('ic', 'x', false, true)
  local created_ac = vim.tbl_contains(created_on, 'ac')
  local created_ic = vim.tbl_contains(created_on, 'ic')

  pcall(vim.keymap.del, 'x', 'ic')
  pcall(vim.keymap.del, 'x', 'ac')
  pcall(vim.keymap.del, 'o', 'ac')

  test.eq(created_ic, false, 'an existing ic mapping is not overwritten')
  test.eq(existing.desc, 'Preexisting inner mapping', 'the preexisting mapping survives')
  test.eq(created_ac, true, 'an unused ac mapping is created')
end)

test.finish()
