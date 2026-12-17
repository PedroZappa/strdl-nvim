--- Backend interface contract, fake implementation and renderer-free facade.
--
-- Validates that a backend exposes the minimal operation set, that the wrapper
-- records drawing calls as payload shapes without rendering anything, and that
-- the visualization facade reports a versioned, renderer-free status. Backend
-- selection is capability-based; these specs never probe a real terminal or
-- open a `strdl://visual/draw|hydra|native` window.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.backend_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local backend = require('strdl.visualization.backends.interface')
local viz = require('strdl.visualization')

test.run('backend contract requires all minimal operations', function()
  local ok, err = backend.assert_backend({})
  test.eq(ok, nil, 'empty table rejected')
  test.ok(assert(err, 'missing operation reported'):find('backend is missing', 1, true) ~= nil,
    'missing operation reported')
  local fake = backend.fake({})
  ok, err = backend.assert_backend(fake)
  test.eq(ok, true, 'fake backend satisfies contract')
  test.eq(err, nil, 'no error')
  test.eq(vim.tbl_count(backend.OPERATIONS), 12, 'minimal operation set')
end)

test.run('wrapped backend records drawing operations without rendering', function()
  local records = {}
  local fake = backend.fake(records)
  local wrapped, err = backend.new({ impl = fake })
  test.eq(err, nil, 'wrapper created')
  wrapped = assert(wrapped, 'wrapper created')
  wrapped:begin_frame({ seq = 1 })
  wrapped:set_color({ r = 1, g = 0, b = 0, a = 1 })
  wrapped:draw_rect({ x = 1, y = 2, w = 3, h = 4 })
  wrapped:draw_text({ text = 'c4', x = 1, y = 2 })
  wrapped:end_frame({ seq = 1 })
  test.eq(#records, 5, 'all operations recorded')
  test.eq(records[1].operation, 'begin_frame', 'frame start')
  test.eq(records[3].operation, 'draw_rect', 'rectangle operation')
  test.eq(records[3].value.w, 3, 'rectangle payload preserved')
  test.eq(records[4].value.text, 'c4', 'text payload preserved')
end)

test.run('visualization facade exposes renderer-free core', function()
  local status = viz.status()
  test.eq(status.version, 1, 'versioned facade')
  test.eq(status.phase, 'foundation', 'foundation phase')
  test.eq(status.max_events, 256, 'bounded event registry')
  test.eq(status.operations, 12, 'backend operation count')
end)

test.finish()
