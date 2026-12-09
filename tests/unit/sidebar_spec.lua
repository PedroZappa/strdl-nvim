local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local reference = require('strdl.reference')
local sidebar = require('strdl.sidebar')

local fixture = root .. '/tests/fixtures/reference.json'

local function contains(lines, needle)
  for _, line in ipairs(lines or {}) do
    if line:find(needle, 1, true) then
      return true
    end
  end
  return false
end

test.run('sidebar config is opt-in and validated', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().reference.sidebar.enable, false, 'sidebar off by default')
  test.eq(config.get().reference.sidebar.width, 40, 'default width')
  test.eq(config.get().reference.sidebar.follow_cursor, false, 'cursor follow off by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 24, follow_cursor = true },
  } }), true, 'sidebar config is accepted')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 4 },
  } }), false, 'out-of-range width is rejected')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = 'yes' },
  } }), false, 'non-boolean enable is rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar build renders bounded sections from real data', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local lines, entry_at, resource_at = sidebar.build()
  test.eq(contains(lines, '## Current'), true, 'current section')
  test.eq(contains(lines, '## Reference'), true, 'reference section')
  test.eq(contains(lines, '## Resources'), true, 'resources section')
  test.eq(contains(lines, '## Live set'), true, 'live section')
  test.eq(contains(lines, ':StrdlTutorial'), true, 'resource links are present')
  test.eq(contains(lines, 'Image backend setup'), true, 'image setup guidance is reachable')
  local found = false
  for _, entry in pairs(entry_at or {}) do
    if entry.name == 'note' then
      found = true
    end
  end
  test.eq(found, true, 'reference rows map to entries')
  test.eq(next(resource_at) ~= nil, true, 'resource rows map to commands')
  test.eq(#lines < 120, true, 'output is bounded')
end)

test.run('sidebar pin and filter change the rendered data', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true })
  sidebar.pin('note')
  local lines = sidebar.build()
  test.eq(contains(lines, 'note'), true, 'pinned word appears in Current')
  sidebar.filter('gain')
  lines = sidebar.build()
  test.eq(contains(lines, 'filter: gain'), true, 'filter is shown')
  test.eq(contains(lines, '    note'), false, 'non-matching entry is hidden')
  sidebar.filter('')
  sidebar.pin(nil)
end)

test.run('sidebar opens right without taking focus and cleans up', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local before = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil and sidebar.is_open(), 'sidebar window opens')
  test.eq(vim.api.nvim_get_current_win(), before, 'focus stays in the code window')
  local config = vim.api.nvim_win_get_config(winid)
  test.eq(config.relative, 'editor', 'window is editor-relative')
  test.ok(config.col >= 0, 'window is positioned on the right')
  test.eq(sidebar.close(), true, 'close succeeds')
  test.eq(sidebar.is_open(), false, 'window is gone')
end)

test.run('sidebar refuses to open when disabled and actions reject unknown words', function()
  sidebar.setup({ enable = false })
  test.eq(sidebar.open(), false, 'disabled sidebar does not open')
  test.eq(sidebar.detail('missing'), false, 'unknown word has no detail')
  test.eq(sidebar.example('missing'), false, 'unknown word has no example')
end)

sidebar.shutdown()
test.finish()
