--- Statusline rendering and local history presentation.
--
-- Checks the tokens rendered from session, performance and visual state,
-- consent prompts, configuration disablement and history output. All notices
-- are local and non-modal, and no telemetry or network access is performed, so
-- the spec stays deterministic and independent of the user's environment.
---@module 'tests.ux.statusline_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local ui = require('strdl.ui')
local statusline = require('strdl.statusline')

test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')

--- Statusline renders live-set tokens from plugin state.
test.run('statusline renders live-set tokens from plugin state', function()
  local text = ui.statusline({
    state = {
      state = 'ready',
      provider = 'headless',
      consent = 'granted',
      evaluating = true,
      pending_eval = true,
      reconnecting = true,
      reconnect_attempts = 2,
      muted = true,
      last_error = { message = 'boom' },
    },
    perf_snapshot = { counters = { eval = { avg_ms = 1.5 }, frame = { count = 3 } } },
    visual = true,
  })

  for _, token in ipairs({
    'strdl: ready', 'headless', 'lsp:', 'eval', 'pending', 'reconnect:2',
    'error', 'eval:1.5ms', 'frames:3', 'audio', 'muted', 'visual:image',
  }) do
    test.ok(text:find(token, 1, true) ~= nil, 'statusline contains ' .. token)
  end
end)

--- Statusline accepts a state string and shows consent prompts.
test.run('statusline accepts a state string and consent prompt', function()
  local disconnected = ui.statusline({
    state = 'disconnected',
    perf_snapshot = { counters = {} },
  })
  local prompting = ui.statusline({
    state = { state = 'ready', provider = 'headless', consent = 'prompt configured' },
    perf_snapshot = { counters = {} },
  })

  test.ok(disconnected:find('strdl: disconnected', 1, true) ~= nil, 'string state is normalized')
  test.ok(prompting:find('audio:prompt', 1, true) ~= nil, 'prompt consent is visible')
  test.eq(prompting:find(' audio ', 1, true), nil, 'prompt is not shown as a grant')
end)

--- Statusline can be disabled in configuration.
test.run('statusline can be disabled in configuration', function()
  test.eq(config.setup({ config_version = 1, ui = { statusline = false } }), true, 'disabled config succeeds')
  local text = ui.statusline({ state = 'ready', perf_snapshot = { counters = {} } })
  test.eq(text, '', 'disabled statusline renders nothing')
  test.eq(config.setup({ config_version = 1 }), true, 'config is restored')
end)

--- statusline.render delegates to the ui component.
test.run('statusline.render delegates to the ui component', function()
  local original = ui.statusline
  local captured
  ui.statusline = function(opts)
    captured = opts
    return 'rendered by ui'
  end
  local text = statusline.render({ state = 'ready' })
  ui.statusline = original

  test.eq(text, 'rendered by ui', 'render returns the ui component output')
  test.eq(captured.state, 'ready', 'render forwards options')
end)

--- History uses quickfix by default and a scratch buffer when opted in.
test.run('history view uses quickfix by default and a scratch buffer when opted in', function()
  local entries = {
    { scope = 'buffer', resolved_scope = 'buffer', success = true, bufnr = 7, latency_ms = 4 },
    { scope = 'line', resolved_scope = 'fragment', success = false, bufnr = 7, latency_ms = 1 },
  }

  ui.show_history(entries)
  local quickfix = vim.fn.getqflist()
  test.eq(#quickfix, 2, 'quickfix lists every history entry')
  test.ok(tostring(quickfix[1].text):find('scope=buffer', 1, true) ~= nil, 'quickfix text is formatted')

  test.eq(config.setup({ config_version = 1, ui = { logs = 'scratch' } }), true, 'scratch config succeeds')
  local bufnr = ui.show_history(entries)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  test.eq(vim.api.nvim_buf_get_name(bufnr), 'strdl://history', 'scratch history uses a stable URI')
  test.eq(vim.api.nvim_buf_get_option(bufnr, 'filetype'), 'strdl-history', 'scratch history has its own filetype')
  test.ok(lines[1]:find('scope=buffer', 1, true) ~= nil, 'scratch history is formatted')
  test.eq(config.setup({ config_version = 1 }), true, 'config is restored')
end)

test.finish()
