--- Deterministic checks for the anchored bottom-right live console float.
--
-- Verifies placement relative to the code buffer, live updates from the bounded
-- runtime log ring buffer, and clean shutdown without a real helper process.
---@module 'tests.visual.console_float_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local float = require('strdl.console_float')
local logs = require('strdl.logs')
local api = require('strdl.api')

local INSET = 1
local BORDER_COLS = 2
local BORDER_ROWS = 2
local NS = vim.api.nvim_create_namespace('strdl_console_float')

--- Compute the bottom edge of a code window in 0-based editor rows.
---@param win window Window to measure.
---@return number Exclusive 0-based bottom edge.
---@private
local function bottom_edge(win)
  local screen = vim.fn.win_screenpos(win)
  return (screen[1] - 1) + vim.api.nvim_win_get_height(win)
end

--- Compute the inset between a float's bottom border and a window.
---@param cfg table Float window configuration.
---@param win window Anchor window.
---@return number Number of rows between the float border and window bottom.
---@private
local function inset_from_bottom(cfg, win)
  return bottom_edge(win) - (cfg.row + cfg.height + BORDER_ROWS)
end

--- Compute the right edge of a code window in 0-based editor columns.
---@param win window Window to measure.
---@return number Exclusive 0-based right edge.
---@private
local function right_edge(win)
  local screen = vim.fn.win_screenpos(win)
  return (screen[2] - 1) + vim.api.nvim_win_get_width(win)
end

--- Compute the inset between a float's right border and a window.
---@param cfg table Float window configuration.
---@param win window Anchor window.
---@return number Number of columns between the float border and window edge.
---@private
local function inset_from_right(cfg, win)
  return right_edge(win) - (cfg.col + cfg.width + BORDER_COLS)
end

--- Console float stays anchored bottom-right across sidebar toggles.
test.run('console float keeps the same insets with the sidebar open and closed', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local original_win = vim.api.nvim_get_current_win()
  local original_entries = logs.entries
  logs.entries = function() return { { level = 'info', message = 'hello' } } end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 's("bd sd")' })
  vim.api.nvim_set_current_buf(bufnr)
  local code_win = vim.api.nvim_get_current_win()
  test.ok(float.open(bufnr), 'console float opens for a code buffer')

  local status = float.status()
  test.eq(status.open, true, 'status reports open')
  local console_win = status.win
  test.eq(float.reposition(), true, 'console float window is valid')
  local cfg = vim.api.nvim_win_get_config(console_win)
  test.eq(cfg.relative, 'editor', 'console float is editor-relative')
  test.eq(cfg.focusable, false, 'console float never steals focus')
  test.eq(cfg.mouse, false, 'console float passes mouse events through')
  local title = type(cfg.title) == 'string' and cfg.title
    or (type(cfg.title[1]) == 'string' and cfg.title[1] or cfg.title[1][1])
  test.eq(title, ' console ', 'console float is titled')
  test.eq(inset_from_right(cfg, code_win), INSET,
    'console float sits INSET columns from the buffer right edge')
  test.eq(inset_from_bottom(cfg, code_win), INSET,
    'console float sits INSET rows above the buffer bottom edge')
  test.ok(cfg.row + cfg.height + BORDER_ROWS <= vim.o.lines - vim.o.cmdheight,
    'console float stays above the command line')
  local closed_col = cfg.col
  local closed_row = cfg.row

  vim.cmd('noautocmd botright vsplit')
  local sidebar_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(sidebar_win, 30)
  test.eq(float.reposition(), true, 'console float survives opening the sidebar')
  cfg = vim.api.nvim_win_get_config(console_win)
  test.eq(inset_from_right(cfg, code_win), INSET,
    'console float keeps its right inset with the sidebar open')
  test.eq(inset_from_bottom(cfg, code_win), INSET,
    'console float keeps its bottom inset with the sidebar open')
  test.ok(cfg.col < closed_col, 'console float moves left when the sidebar opens')
  test.eq(cfg.row, closed_row, 'console float does not shift vertically')

  pcall(vim.api.nvim_win_close, sidebar_win, true)
  test.eq(float.reposition(), true, 'console float survives closing the sidebar')
  cfg = vim.api.nvim_win_get_config(console_win)
  test.eq(inset_from_right(cfg, code_win), INSET,
    'console float keeps its right inset with the sidebar closed')
  test.eq(inset_from_bottom(cfg, code_win), INSET,
    'console float keeps its bottom inset with the sidebar closed')
  test.eq(cfg.col, closed_col, 'console float returns to its pre-sidebar position')

  float.shutdown()
  logs.entries = original_entries
  pcall(vim.api.nvim_set_current_win, original_win)
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

--- Console float streams bounded log events and highlights severity prefixes.
test.run('console float updates live on StrdlLog and bounds visible lines', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local original_win = vim.api.nvim_get_current_win()
  local original_entries = logs.entries
  local entries = {}
  logs.entries = function(opts)
    local limit = opts and opts.limit or #entries
    return #entries > limit and vim.list_slice(entries, #entries - limit + 1)
      or vim.list_slice(entries)
  end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 's("bd sd")' })
  vim.api.nvim_set_current_buf(bufnr)

  test.ok(api.console(), 'api.console opens the float')
  local console_win = float.status().win
  local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(console_win), 0, -1, false)
  test.eq(lines[1], '  waiting for console output', 'empty snapshot shows a waiting line')

  for index = 1, 12 do
    entries[#entries + 1] = { level = index == 12 and 'error' or 'info',
      message = 'line ' .. index }
  end
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlLog', data = { level = 'error', message = 'line 12' },
  })
  vim.wait(200, function() return #float.status().lines == 8 end)
  lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(console_win), 0, -1, false)
  test.eq(#lines, 8, 'float shows the newest eight lines only')
  test.ok(lines[1]:find('line 5', 1, true) ~= nil, 'oldest visible line is line 5')
  test.ok(lines[8]:find('[error] line 12', 1, true) ~= nil,
    'newest error line appears at the bottom')
  local marks = vim.api.nvim_buf_get_extmarks(
    vim.api.nvim_win_get_buf(console_win), NS, 0, -1, { details = true })
  local highlighted = nil
  for _, mark in ipairs(marks) do
    if mark[2] == 7 and mark[4].hl_group == 'ErrorMsg' then
      highlighted = lines[8]:sub(mark[3] + 1, mark[4].end_col)
    end
  end
  test.eq(highlighted, 'error', 'error level prefix is highlighted exactly')
  test.eq(vim.api.nvim_win_is_valid(console_win), true,
    'live refresh reuses the float window')

  test.eq(api.console(), false, 'api.console closes the open float')
  test.eq(float.status().open, false, 'status reports closed')
  test.eq(vim.api.nvim_win_is_valid(console_win), false,
    'console float window is gone after close')
  test.eq(api.console(), true, 'api.console reopens the float')

  float.shutdown()
  logs.entries = original_entries
  pcall(vim.api.nvim_set_current_win, original_win)
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

--- Reconfiguration must avoid Neovim 0.11's open-only `noautocmd` key.
test.run('console float reposition works under Neovim 0.11 config rules', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local original_win = vim.api.nvim_get_current_win()
  local original_entries = logs.entries
  logs.entries = function() return {} end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  test.ok(float.open(bufnr), 'console float opens')
  local console_win = float.status().win
  local closed_col = vim.api.nvim_win_get_config(console_win).col

  local original_set_config = vim.api.nvim_win_set_config
  local rejected = 0
  vim.api.nvim_win_set_config = function(win, config)
    if config.noautocmd then
      rejected = rejected + 1
      error("'noautocmd' cannot be used with existing windows", 2)
    end
    return original_set_config(win, config)
  end
  local ok, err = pcall(function()
    vim.cmd('noautocmd botright vsplit')
    local sidebar_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_width(sidebar_win, 30)
    test.eq(float.reposition(), true, 'console float survives the sidebar split')
    test.ok(vim.api.nvim_win_get_config(console_win).col < closed_col,
      'console float moves left with the sidebar')
    pcall(vim.api.nvim_win_close, sidebar_win, true)
    test.eq(float.reposition(), true, 'console float survives the sidebar close')
    test.eq(vim.api.nvim_win_get_config(console_win).col, closed_col,
      'console float returns to its pre-sidebar position')
  end)
  vim.api.nvim_win_set_config = original_set_config
  test.eq(ok, true, 'reposition block completes')
  test.eq(err, nil, 'no restricted config key is used')
  test.eq(rejected, 0, 'reconfiguration omits open-only noautocmd')

  float.shutdown()
  logs.entries = original_entries
  pcall(vim.api.nvim_set_current_win, original_win)
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

test.finish()
