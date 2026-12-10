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

test.run('sidebar config is enabled by default and validated', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().reference.sidebar.enable, true, 'sidebar on by default')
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
  test.eq(config.relative, '', 'window is a normal split')
  local sidebar_col = vim.fn.win_screenpos(winid)[2]
  local code_col = vim.fn.win_screenpos(before)[2]
  test.ok(sidebar_col > code_col, 'window is positioned on the right')
  test.ok(vim.api.nvim_win_get_width(winid) >= 20, 'window has a resizable width')
  test.eq(sidebar.close(), true, 'close succeeds')
  test.eq(sidebar.is_open(), false, 'window is gone')
end)

test.run('sidebar uses current image-only guidance and bounded recent evals', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local lines = sidebar.build()
  test.eq(contains(lines, ':StrdlVisual'), false, 'no retired visual command in resources')
  test.eq(contains(lines, 'Inline visuals'), true, 'current visuals entry is present')
  test.eq(contains(lines, 'recent evaluations:'), true, 'live set shows recent evals')
  test.eq(contains(lines, '    none'), true, 'empty history stays bounded')
  test.ok(#lines < 130, 'output stays bounded')

  local handle = io.open(root .. '/lua/strdl/sidebar.lua')
  local source = handle and handle:read('*a') or ''
  if handle then
    handle:close()
  end
  test.eq(source:find('Native text remains the default', 1, true), nil, 'no native fallback claim')
  test.eq(source:find('Kitty >= 28', 1, true), nil, 'no stale backend guidance')
end)

test.run('sidebar refuses to open when disabled and actions reject unknown words', function()
  sidebar.setup({ enable = false })
  test.eq(sidebar.open(), false, 'disabled sidebar does not open')
  test.eq(sidebar.detail('missing'), false, 'unknown word has no detail')
  test.eq(sidebar.example('missing'), false, 'unknown word has no example')
end)

test.run('sidebar default_section is validated', function()
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 40, follow_cursor = false, default_section = 'console' },
  } }), true, 'known section is accepted')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { enable = true, width = 40, follow_cursor = false, default_section = 'bogus' },
  } }), false, 'unknown section is rejected')
  config.setup({ config_version = 1 })
end)

test.run('sidebar tab row switches between five sections', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local lines = sidebar.build()
  test.eq(contains(lines, '[reference]'), true, 'active tab is marked')
  test.eq(contains(lines, 'patterns'), true, 'patterns tab is rendered')
  test.eq(contains(lines, 'sounds'), true, 'sounds tab is rendered')
  test.eq(contains(lines, 'console'), true, 'console tab is rendered')
  test.eq(contains(lines, 'settings'), true, 'settings tab is rendered')
  test.eq(sidebar.set_section('unknown'), false, 'unknown section is refused')
  test.eq(sidebar.status().section, 'reference', 'invalid switch leaves the section unchanged')

  test.eq(sidebar.set_section('patterns'), true, 'patterns section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Patterns'), true, 'patterns section is rendered')
  test.eq(#lines <= 80, true, 'patterns output stays bounded')
  test.eq(sidebar.status().section, 'patterns', 'status reports the active section')

  test.eq(sidebar.set_section('sounds'), true, 'sounds section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Sounds'), true, 'local samples are listed')
  test.eq(contains(lines, 'Offline synths'), true, 'offline synth group is listed')
  test.eq(contains(lines, '    sine'), true, 'curated synth names are listed')
  test.eq(contains(lines, 'Network sample maps'), true, 'network maps are listed')
  test.eq(contains(lines, 'uzu-drumkit'), true, 'registered sample maps are shown')

  test.eq(sidebar.set_section('console'), true, 'console section opens')
  lines = sidebar.build()
  test.eq(contains(lines, '## Console'), true, 'console status is rendered')
  test.eq(contains(lines, '## Recent logs'), true, 'bounded logs are rendered')
  test.eq(contains(lines, '## Event schemas'), true, 'event schemas are rendered')

  test.eq(sidebar.set_section('settings'), true, 'settings section opens')
  local before = config.get().reference.sidebar.follow_cursor
  lines = sidebar.build()
  test.eq(contains(lines, '## Settings'), true, 'settings section is rendered')
  test.eq(contains(lines, '## Editable settings (Enter to change)'), true, 'editable settings are rendered')
  test.eq(contains(lines, 'sidebar width: 40'), true, 'editable values show current config')
  test.eq(contains(lines, '## Actions (Enter to apply)'), true, 'safe actions are rendered')
  test.eq(config.get().reference.sidebar.follow_cursor, before, 'rendering settings does not mutate config')
  sidebar.shutdown()
end)

test.run('sidebar hover shows method details like K', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local original = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for hover')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('    note', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.hover(), true, 'hover opens for the reference row')
  local hover_win
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      hover_win = candidate
    end
  end
  test.ok(hover_win ~= nil, 'hover window exists')
  local config = vim.api.nvim_win_get_config(hover_win)
  test.eq(config.relative, 'editor', 'hover is editor-relative beside the split')
  local sidebar_col = vim.fn.win_screenpos(winid)[2]
  test.ok(config.col < sidebar_col, 'hover sits left of the sidebar')
  test.ok(config.col + config.width >= sidebar_col - 2, 'hover is adjacent to the sidebar')
  local hover_buf = vim.api.nvim_win_get_buf(hover_win)
  local first = vim.api.nvim_buf_get_lines(hover_buf, 0, 1, false)[1] or ''
  test.eq(first:find('strdl reference', 1, true), nil, 'hover title omits strdl reference prefix')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_hover']
  test.ok(ns ~= nil, 'hover namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(hover_buf, ns, 0, -1, { details = true })
  test.ok(#marks > 0, 'title extmark exists')
  test.eq(marks[1][4].hl_group, 'StrdlHoverTitle', 'title highlight is applied')
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlHoverTitle' }).bold, true, 'title highlight is bold')
  vim.api.nvim_set_current_win(original)
  sidebar.close()
  test.eq(vim.api.nvim_win_is_valid(hover_win), false, 'hover closes with the sidebar')
end)

test.run('sidebar hover follows the cursor immediately', function()
  reference.setup({ path = fixture })
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('    note', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'reference row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = vim.api.nvim_tabpage_list_wins(0)
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  local appeared = vim.wait(300, function()
    for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      local seen = false
      for _, existing in ipairs(before) do
        if existing == candidate then
          seen = true
        end
      end
      if not seen then
        return true
      end
    end
    return false
  end, 20)
  test.eq(appeared, true, 'cursor movement opens the hover without waiting for updatetime')
  sidebar.close()
end)

test.run('sidebar is resizable like a normal split', function()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for resize')
  test.eq(vim.api.nvim_win_get_width(winid), 40, 'initial width applied')
  test.eq(sidebar.resize(60), true, 'resize is accepted')
  test.eq(vim.api.nvim_win_get_width(winid), 60, 'window width changed')
  test.eq(sidebar.status().width, 60, 'status tracks the resized width')
  sidebar.close()
end)

test.run('sidebar mouse mapping tolerates an empty mouse position', function()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened for click test')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local original = vim.fn.getmousepos
  vim.fn.getmousepos = function()
    return {}
  end
  local ok = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      ok = pcall(mapping.callback)
    end
  end
  vim.fn.getmousepos = original
  test.eq(ok, true, 'empty mouse position does not raise an error')
  sidebar.close()
end)

test.run('StrdlReference word shows a compact bottom-right popup', function()
  reference.setup({ path = fixture })
  sidebar.shutdown()
  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.show_word('note'), true, 'word popup opens')
  test.eq(sidebar.is_open(), false, 'full sidebar is not opened')
  local popup
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then
        seen = true
      end
    end
    if not seen then
      popup = candidate
    end
  end
  test.ok(popup ~= nil, 'popup window exists')
  local config = vim.api.nvim_win_get_config(popup)
  test.eq(config.relative, 'editor', 'popup is editor-relative')
  test.ok(config.row >= vim.o.lines - 16, 'popup is near the bottom')
  test.ok(config.col >= vim.o.columns - 55, 'popup is near the right edge')
  local bufnr = vim.api.nvim_win_get_buf(popup)
  local first = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1] or ''
  test.eq(first:find('strdl reference', 1, true), nil, 'popup title omits the prefix')
  sidebar.close_word()
  test.eq(vim.api.nvim_win_is_valid(popup), false, 'popup closes')
end)

sidebar.shutdown()
test.finish()
