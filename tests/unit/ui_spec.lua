--- Unit specs for the statusline formatter in `strdl.ui`.
--
-- Covers the documented tokens for state, LSP, evaluation latency, frame count
-- and visuals, plus disconnected and error states. The spec is deterministic
-- and local: `ui.statusline` is a pure formatter and no helper, browser or
-- network is involved.
---@module 'tests.unit.ui_spec'
local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local ui = require('strdl.ui')

test.run('statusline exposes documented tokens', function()
  test.ok(require('strdl.config').setup({ config_version = 1 }), 'config setup succeeds')
  local text = ui.statusline({
    state = 'ready',
    visual = true,
    perf_snapshot = { counters = { eval = { avg_ms = 2.5 }, frame = { count = 4 } } },
  })
  test.ok(text:find('strdl: ready', 1, true) ~= nil, 'state token')
  test.ok(text:find('lsp:off', 1, true) ~= nil, 'LSP token')
  test.ok(text:find('eval:2.5ms', 1, true) ~= nil, 'eval latency token')
  test.ok(text:find('frames:4', 1, true) ~= nil, 'frame counter token')
  test.ok(text:find('visual:', 1, true) ~= nil, 'visual token')
end)

test.run('statusline shows disconnected and error states', function()
  local disconnected = ui.statusline({ state = 'disconnected', perf_snapshot = { counters = {} } })
  test.ok(disconnected:find('strdl: disconnected', 1, true) ~= nil, 'disconnected state is readable')
  local errored = ui.statusline({
    state = { state = 'ready', last_error = { message = 'boom' } },
    perf_snapshot = { counters = {} },
  })
  test.ok(errored:find('error', 1, true) ~= nil, 'error state is readable')
end)

test.finish()
