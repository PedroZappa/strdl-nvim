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
  test.eq(config.get().reference.sidebar.width, 56, 'default width')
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

test.run('sidebar file icons are enabled by default and validated', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().reference.sidebar.icons, true, 'file icons on by default')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { icons = false },
  } }), true, 'icons can be disabled')
  test.eq(config.setup({ config_version = 1, reference = {
    sidebar = { icons = 'yes' },
  } }), false, 'non-boolean icons are rejected')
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
  test.eq(contains(lines, 'sidebar width: 56'), true, 'editable values show current config')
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
  local popup_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  test.eq(first:sub(1, 2), '# ', 'popup title is a markdown heading')
  test.eq(popup_lines[2], '', 'a blank line separates the title from the detail')
  test.eq(contains(popup_lines, '## Params'), true, 'params have a section heading')
  test.eq(contains(popup_lines, '## Aliases'), true, 'aliases have a section heading')
  test.eq(contains(popup_lines, '## Examples'), true, 'examples have a section heading')
  sidebar.close_word()
  test.eq(vim.api.nvim_win_is_valid(popup), false, 'popup closes')
end)

test.run('patterns tree expands and collapses without losing state', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = '/tmp/strdl-tree'
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function()
    return { base .. '/a/one.strudel', base .. '/a/b/two.strdl', base .. '/top.strudel' }
  end

  sidebar.setup({ enable = true, width = 40 })
  sidebar.set_section('patterns')
  local lines = sidebar.build()
  test.eq(contains(lines, 'top.strudel'), true, 'root-level file is visible')
  test.eq(contains(lines, 'one.strudel'), false, 'collapsed directory hides children')

  test.eq(sidebar.toggle_node('a'), true, 'directory expands')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), true, 'expanded directory shows children')
  test.eq(contains(lines, 'two.strdl'), false, 'nested collapsed directory stays hidden')

  sidebar.set_section('reference')
  sidebar.set_section('patterns')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), true, 'expansion survives a section switch')

  test.eq(sidebar.toggle_node('a'), false, 'directory collapses')
  lines = sidebar.build()
  test.eq(contains(lines, 'one.strudel'), false, 'collapse hides children again')
  test.ok(#lines <= 80, 'tree output stays bounded')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('patterns extras use one local git call and open-buffer diagnostics', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_systemlist = vim.fn.systemlist
  local base = '/tmp/strdl-extras'
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function() return { base .. '/one.strudel', base .. '/two.strdl' } end
  local commands = {}
  vim.fn.systemlist = function(command)
    commands[#commands + 1] = command
    return { ' M one.strudel', '?? two.strdl' }
  end

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(buf, base .. '/two.strdl')
  local ns = vim.api.nvim_create_namespace('strdl_sidebar_test_diag')
  vim.diagnostic.set(ns, buf, {
    { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = 'diagnostic' },
  })

  sidebar.setup({ enable = true, width = 40 })
  sidebar.set_section('patterns')
  local lines = sidebar.build()
  test.eq(#commands, 1, 'exactly one local subprocess is used')
  test.eq(type(commands[1]) == 'table' and commands[1][1], 'git', 'the subprocess is git')
  test.eq(contains(lines, '[M]'), true, 'modified marker is rendered')
  test.eq(contains(lines, '[?]'), true, 'untracked marker is rendered')
  test.eq(contains(lines, '[E]'), true, 'open-buffer diagnostic marker is rendered')
  local has_icon = contains(lines, '◆') or contains(lines, '*')
  test.eq(has_icon, true, 'file icon is rendered')

  vim.api.nvim_buf_delete(buf, { force = true })
  lines = sidebar.build()
  test.eq(contains(lines, '[E]'), false, 'diagnostic marker clears with the buffer')

  vim.fn.systemlist = function() error('git unavailable') end
  local ok = pcall(function() return sidebar.build() end)
  test.eq(ok, true, 'git failure does not break rendering')

  sidebar.shutdown()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  vim.fn.systemlist = original_systemlist
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('patterns file rows use optional nvim-web-devicons and fall back cleanly', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_devicons = package.loaded['nvim-web-devicons']
  local base = '/tmp/strdl-icons'
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function() return { base .. '/top.strudel', base .. '/a/nested.strdl' } end
  local requested = {}
  package.loaded['nvim-web-devicons'] = {
    get_icon = function(name, extension, opts)
      requested[#requested + 1] = { name = name, extension = extension, opts = opts }
      return 'IC', 'DevIconStrudel'
    end,
  }

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns', icons = true })
  local lines = sidebar.build()
  test.eq(contains(lines, 'IC top.strudel'), true, 'devicon replaces the built-in file glyph')
  test.eq(contains(lines, '◆'), false, 'built-in glyph is not rendered when devicons are active')
  test.ok(#requested > 0 and requested[1].opts and requested[1].opts.default == true,
    'default icon lookup is requested')
  test.eq(requested[1].extension, 'strudel', 'file extension is passed to devicons')

  local winid = sidebar.open()
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'icon namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.ok(#marks > 0, 'icon highlight extmarks are applied')
  test.eq(marks[1][4].hl_group, 'DevIconStrudel', 'devicon highlight group is used')
  sidebar.close()

  package.loaded['nvim-web-devicons'] = nil
  lines = sidebar.build()
  test.eq(contains(lines, '◆ top.strudel') or contains(lines, '* top.strudel'), true,
    'built-in glyph returns when devicons are absent')

  package.loaded['nvim-web-devicons'] = {
    get_icon = function() error('devicons broken') end,
  }
  local ok = pcall(function() return sidebar.build() end)
  test.eq(ok, true, 'a failing devicons lookup does not break rendering')

  sidebar.setup({ enable = true, width = 40, default_section = 'patterns', icons = false })
  lines = sidebar.build()
  test.eq(contains(lines, '◆ top.strudel') or contains(lines, '* top.strudel'), true,
    'icons=false keeps the built-in glyph')

  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('sidebar settings toggle file icons without writing config', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local original_devicons = package.loaded['nvim-web-devicons']
  package.loaded['nvim-web-devicons'] = {
    get_icon = function() return 'IC', 'DevIconStrudel' end,
  }
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'settings' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened on settings')
  vim.api.nvim_set_current_win(winid)
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local row
  for index, line in ipairs(sidebar.build()) do
    if line:find('sidebar file icons: true', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'file icons setting row is available')
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(sidebar.status().icons, false, 'sidebar state follows the toggle')
  test.eq(config.get().reference.sidebar.icons, false, 'session config is updated')
  test.eq(contains(sidebar.build(), 'sidebar file icons: false'), true, 'setting row shows the new value')
  sidebar.close()
  sidebar.shutdown()
  package.loaded['nvim-web-devicons'] = original_devicons
  config.setup({ config_version = 1 })
end)

test.run('sidebar restores focus and opens files in the code window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/pattern.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function() return { pattern_path } end
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local origin = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  test.eq(vim.wo[winid].winfixwidth, true, 'winfixwidth is set')
  vim.api.nvim_set_current_win(winid)
  sidebar.close()
  test.eq(vim.api.nvim_get_current_win(), origin, 'focus returns to the origin window')

  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  winid = sidebar.open()
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find(vim.fs.basename(pattern_path), 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), origin, 'file opens in the code window')
  test.eq(vim.api.nvim_buf_get_name(0):find(vim.fs.basename(pattern_path), 1, true) ~= nil, true,
    'file is loaded in the code window')
  sidebar.close()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  local loaded = vim.api.nvim_get_current_buf()
  vim.cmd('enew')
  if vim.api.nvim_buf_is_valid(loaded) then
    vim.api.nvim_buf_delete(loaded, { force = true })
  end
  os.remove(pattern_path)
end)

test.run('resources open in the code window and q returns to the sidebar', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local origin = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('Image backend setup', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'image backend resource row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), origin, 'guide opens in the code window')
  test.eq(sidebar.is_open(), true, 'sidebar survives resource activation')
  local guide = vim.api.nvim_win_get_buf(origin)
  test.eq(vim.api.nvim_buf_get_name(guide), 'strdl://image-backend',
    'image backend guide is shown in the code window')
  local returned = false
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(guide, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      returned = true
      break
    end
  end
  test.eq(returned, true, 'guide has a q return mapping')
  test.eq(vim.api.nvim_get_current_win(), winid, 'q returns focus to the sidebar')
  test.eq(sidebar.is_open(), true, 'sidebar remains open after returning')
  sidebar.close()
end)

test.run('cursor hover opens only for reference rows', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local header_row, resource_row
  for index, line in ipairs(lines) do
    if line == '## Current' and not header_row then
      header_row = index
    end
    if line:find('Tutorial', 1, true) and not resource_row then
      resource_row = index
    end
  end
  test.ok(header_row ~= nil, 'section header row is available')
  test.ok(resource_row ~= nil, 'resource row is available')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)

  local function expect_no_hover(row)
    vim.api.nvim_win_set_cursor(winid, { row, 1 })
    local before = vim.api.nvim_tabpage_list_wins(0)
    vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
    local appeared = vim.wait(250, function()
      for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        local seen = false
        for _, existing in ipairs(before) do
          if existing == candidate then seen = true end
        end
        if not seen then return true end
      end
      return false
    end, 10)
    test.eq(appeared, false, 'no cursor hover on row ' .. row)
  end

  expect_no_hover(header_row)
  expect_no_hover(resource_row)

  vim.api.nvim_win_set_cursor(winid, { header_row, 1 })
  test.eq(sidebar.hover(), true, 'explicit hover still shows section details')
  sidebar.close()
end)

test.run('< and > move between sidebar sections', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  local function callback_for(lhs)
    local canonical = lhs == '<' and '<lt>' or lhs
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
      if (mapping.lhs == lhs or mapping.lhs == canonical)
        and type(mapping.callback) == 'function' then
        return mapping.callback
      end
    end
    return nil
  end
  local next_section = callback_for('>')
  local previous_section = callback_for('<')
  test.ok(next_section ~= nil, '> is mapped')
  test.ok(previous_section ~= nil, '< is mapped')

  test.eq(sidebar.status().section, 'reference', 'starts on reference')
  next_section()
  test.eq(sidebar.status().section, 'console', '> moves to console')
  next_section()
  test.eq(sidebar.status().section, 'settings', '> moves to settings')
  next_section()
  test.eq(sidebar.status().section, 'patterns', '> wraps to patterns')
  previous_section()
  test.eq(sidebar.status().section, 'settings', '< wraps to settings')
  previous_section()
  test.eq(sidebar.status().section, 'console', '< moves backward')
  previous_section()
  test.eq(sidebar.status().section, 'reference', '< keeps wrapping backward')
  sidebar.close()
end)

test.run('? shows the implemented sidebar keybinds in a float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local bufnr = vim.api.nvim_win_get_buf(winid)
  vim.api.nvim_set_current_win(winid)
  local before = vim.api.nvim_tabpage_list_wins(0)
  local help_callback
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs == '?' and type(mapping.callback) == 'function' then
      help_callback = mapping.callback
    end
  end
  test.ok(help_callback ~= nil, '? is mapped')
  help_callback()
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'help float opens')
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
  test.eq(lines[1], '# StrdlSidebar keys', 'help has a title')
  local has_question, has_split = false, false
  for _, line in ipairs(lines) do
    if line:find('?', 1, true) and line:find('key', 1, true) then has_question = true end
    if line:find('S', 1, true) and line:find('split', 1, true) then has_split = true end
  end
  test.eq(has_question, true, 'help lists ?')
  test.eq(has_split, true, 'help lists S')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(float), 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_win_is_valid(float), false, 'help closes with q')
  test.eq(vim.api.nvim_get_current_win(), winid, 'focus returns to the sidebar')
  sidebar.close()
end)

test.run('S opens the pattern under the cursor in a vertical split', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local base = vim.fn.tempname() .. '-dir'
  vim.fn.mkdir(base, 'p')
  local pattern_path = base .. '/pattern.strudel'
  local handle = io.open(pattern_path, 'w')
  if handle then
    handle:write('note("c4")\n')
    handle:close()
  end
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function() return { pattern_path } end

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'patterns' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local row
  for index, line in ipairs(lines) do
    if line:find('pattern.strudel', 1, true) then
      row = index
      break
    end
  end
  test.ok(row ~= nil, 'pattern row is available')
  vim.api.nvim_set_current_win(winid)
  vim.api.nvim_win_set_cursor(winid, { row, 4 })
  local before = #vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'S' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(#vim.api.nvim_tabpage_list_wins(0), before + 1, 'a split window opens')
  test.eq(vim.api.nvim_buf_get_name(0):find('pattern.strudel', 1, true) ~= nil, true,
    'pattern is shown in the new window')
  test.eq(sidebar.is_open(), true, 'sidebar stays open')

  sidebar.close()
  local current = vim.api.nvim_get_current_buf()
  vim.cmd('enew')
  if vim.api.nvim_buf_is_valid(current) and current ~= vim.api.nvim_get_current_buf() then
    vim.api.nvim_buf_delete(current, { force = true })
  end
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  workspace.is_trusted = original_trusted
  workspace.root = original_root
  os.remove(pattern_path)
end)

test.run('keybind help closes on cursor movement', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  vim.api.nvim_set_current_win(winid)
  local before = vim.api.nvim_tabpage_list_wins(0)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '?' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'help float opens')
  local float_buf = vim.api.nvim_win_get_buf(float)
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = float_buf })
  test.eq(vim.api.nvim_win_is_valid(float), false, 'cursor movement closes the help float')
  test.eq(sidebar.is_open(), true, 'sidebar remains open')
  sidebar.close()
end)

test.run('console advisory counters render one per line', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'console' })
  local lines = sidebar.build()
  local eval_line, frame_line, event_line
  for _, line in ipairs(lines) do
    if line:match('^%s+eval: ') then eval_line = line end
    if line:match('^%s+frame: ') then frame_line = line end
    if line:match('^%s+event: ') then event_line = line end
  end
  test.ok(eval_line ~= nil, 'eval counter has its own line')
  test.ok(frame_line ~= nil, 'frame counter has its own line')
  test.ok(event_line ~= nil, 'event counter has its own line')
  test.eq(eval_line and eval_line:find('frame:', 1, true), nil, 'eval line holds no other counter')
  test.eq(frame_line and frame_line:find('eval:', 1, true), nil, 'frame line holds no other counter')
  sidebar.shutdown()
end)

test.run('<S-Tab> moves to the previous sidebar section', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 40, default_section = 'reference' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local previous
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<S-Tab>' and type(mapping.callback) == 'function' then
      previous = mapping.callback
    end
  end
  test.ok(previous ~= nil, '<S-Tab> is mapped')
  previous()
  test.eq(sidebar.status().section, 'sounds', '<S-Tab> moves backward from reference')
  previous()
  test.eq(sidebar.status().section, 'patterns', '<S-Tab> keeps moving backward')
  previous()
  test.eq(sidebar.status().section, 'settings', '<S-Tab> wraps at the first section')
  sidebar.close()
end)

test.run('default width fits the tab row and a separator divides the header', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  test.eq(config.get().reference.sidebar.width, 56, 'default width fits the tab row')
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local lines = sidebar.build()
  test.eq(sidebar.status().width, 56, 'sidebar uses the config default width')
  test.ok(#lines[1] <= sidebar.status().width, 'tab row fits the default width')
  local separator = lines[2] or ''
  test.ok(separator:match('^[─-]+$') ~= nil, 'second line is a separator')
  test.ok(#separator >= #lines[1], 'separator spans the header')
  sidebar.shutdown()
end)

test.run('follow cursor stops its timer without errors', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, follow_cursor = true })
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'follow.strudel')
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4")' })
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_set_current_buf(bufnr)
  sidebar.open()
  vim.api.nvim_win_set_cursor(0, { 1, 1 })

  vim.v.errmsg = ''
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  test.eq(vim.v.errmsg, '', 'first cursor move does not error')
  vim.v.errmsg = ''
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = bufnr })
  test.eq(vim.v.errmsg, '', 'stopping a pending follow timer does not error')
  vim.wait(400, function() return false end, 20)

  vim.v.errmsg = ''
  test.eq(sidebar.close(), true, 'close succeeds after a follow update')
  test.eq(vim.v.errmsg, '', 'closing does not leave a timer error')
  sidebar.shutdown()
end)

test.run('mouse clicks switch tabs without re-feeding the click', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56 })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local lines = sidebar.build()
  local col = lines[1]:find('sounds', 1, true)
  test.ok(col ~= nil, 'sounds tab is on the header row')

  local original_mouse = vim.fn.getmousepos
  local original_feed = vim.api.nvim_feedkeys
  local fed = false
  vim.api.nvim_feedkeys = function() fed = true end
  local click
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<LeftMouse>' and type(mapping.callback) == 'function' then
      click = mapping.callback
    end
  end
  test.ok(click ~= nil, 'left mouse is mapped')

  vim.fn.getmousepos = function() return { winid = winid, lnum = 1, col = col } end
  click()
  test.eq(sidebar.status().section, 'sounds', 'clicking a tab switches the section')
  test.eq(fed, false, 'handled click does not re-feed the mouse key')

  fed = false
  vim.fn.getmousepos = function() return { winid = winid, lnum = 3, col = 1 } end
  click()
  test.eq(fed, false, 'a non-tab click does not recurse through feedkeys')
  test.eq(vim.api.nvim_win_get_cursor(winid)[1], 3, 'a non-tab click moves the cursor')

  vim.fn.getmousepos = original_mouse
  vim.api.nvim_feedkeys = original_feed
  sidebar.close()
end)

test.run('git markers use distinct highlight groups', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local workspace = require('strdl.workspace')
  local original_glob = vim.fn.glob
  local original_trusted = workspace.is_trusted
  local original_readable = vim.fn.filereadable
  local original_root = workspace.root
  local original_systemlist = vim.fn.systemlist
  local base = '/tmp/strdl-git-colors'
  workspace.root = function() return base end
  workspace.is_trusted = function() return true end
  vim.fn.filereadable = function() return 1 end
  vim.fn.glob = function() return { base .. '/top.strudel', base .. '/new.strdl' } end
  vim.fn.systemlist = function()
    return { ' M top.strudel', '?? new.strdl' }
  end

  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'patterns' })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
  local ns = vim.api.nvim_get_namespaces()['strdl_sidebar_icons']
  test.ok(ns ~= nil, 'icon namespace exists')
  local marks = vim.api.nvim_buf_get_extmarks(vim.api.nvim_win_get_buf(winid), ns, 0, -1,
    { details = true })
  local groups = {}
  for _, mark in ipairs(marks) do
    groups[mark[4].hl_group] = true
  end
  test.eq(groups.StrdlGitModified, true, 'modified marker is highlighted')
  test.eq(groups.StrdlGitUntracked, true, 'untracked marker is highlighted')
  test.eq(vim.fn.hlexists('StrdlGitModified'), 1, 'modified highlight group is defined')
  test.eq(vim.fn.hlexists('StrdlGitUntracked'), 1, 'untracked highlight group is defined')

  sidebar.close()
  vim.fn.glob = original_glob
  vim.fn.filereadable = original_readable
  vim.fn.systemlist = original_systemlist
  workspace.is_trusted = original_trusted
  workspace.root = original_root
end)

test.run('console renders one labeled value per line', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true, width = 56, default_section = 'console' })
  local lines = sidebar.build()
  for _, key in ipairs({ 'state', 'provider', 'consent', 'session', 'evaluating', 'pending', 'logs' }) do
    local found = false
    for _, line in ipairs(lines) do
      if line:match('^%s+' .. key .. ': ') then found = true end
    end
    test.eq(found, true, key .. ' has its own labeled line')
  end
  sidebar.shutdown()
end)

test.run('long example content wraps inside the float', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local original_lookup = reference.lookup
  local long_example = string.rep('note("c4") ', 24)
  reference.lookup = function(word)
    return { name = word, examples = { long_example } }
  end

  local before = vim.api.nvim_tabpage_list_wins(0)
  test.eq(sidebar.example('note'), true, 'example float opens')
  local float
  for _, candidate in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local seen = false
    for _, existing in ipairs(before) do
      if existing == candidate then seen = true end
    end
    if not seen then float = candidate end
  end
  test.ok(float ~= nil, 'example float exists')
  local cfg = vim.api.nvim_win_get_config(float)
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
  test.ok(#lines > 1, 'long example is wrapped into multiple lines')
  for _, line in ipairs(lines) do
    test.ok(#line <= cfg.width, 'each line fits the float width')
  end
  test.ok(table.concat(lines, ' '):find('note("c4")', 1, true) ~= nil,
    'example content is preserved')

  reference.lookup = original_lookup
  sidebar.close()
end)

test.run('<CR> opens the full reference doc in the code window', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local code = vim.api.nvim_get_current_win()
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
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
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == '<CR>' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), code, 'doc opens in the code window')
  test.eq(vim.api.nvim_buf_get_name(0), 'strdl://reference/detail', 'full doc buffer is shown')
  test.eq(sidebar.is_open(), true, 'sidebar stays open')
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(0, 'n')) do
    if mapping.lhs == 'q' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), winid, 'q returns to the sidebar')
  sidebar.close()
end)

test.run('i inserts an example into the code buffer without evaluating', function()
  reference.setup({ path = fixture })
  config.setup({ config_version = 1 })
  local code_buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(code_buf, 'insert.strudel')
  vim.api.nvim_buf_set_lines(code_buf, 0, -1, false, { 'note("c4")' })
  vim.bo[code_buf].filetype = 'strudel'
  vim.api.nvim_set_current_buf(code_buf)
  local code = vim.api.nvim_get_current_win()
  sidebar.shutdown()
  sidebar.setup({ enable = true })
  local winid = sidebar.open()
  test.ok(winid ~= nil, 'sidebar opened')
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
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(vim.api.nvim_win_get_buf(winid), 'n')) do
    if mapping.lhs == 'i' and type(mapping.callback) == 'function' then
      mapping.callback()
      break
    end
  end
  test.eq(vim.api.nvim_get_current_win(), code, 'focus returns to the code window')
  local inserted = vim.api.nvim_buf_get_lines(code_buf, 0, -1, false)
  local found = false
  for _, line in ipairs(inserted) do
    if line:find('note("c a f e")', 1, true) then found = true end
  end
  test.eq(found, true, 'example is inserted into the code buffer')
  test.eq(vim.api.nvim_buf_get_name(0):find('insert.strudel', 1, true) ~= nil, true,
    'the code buffer is unchanged')
  sidebar.close()
end)

sidebar.shutdown()
test.finish()
