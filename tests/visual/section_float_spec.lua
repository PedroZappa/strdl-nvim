--- Deterministic checks for the anchored arrange section HUD float.
--
-- Verifies that the HUD stays a fixed inset from the code buffer's right edge
-- whether a right-hand sidebar split is open or closed, and that it closes on
-- shutdown or when no arrange section is active (ADR-0088).
---@module 'tests.visual.section_float_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local float = require('strdl.visual.section_float')

local INSET = 1
local BORDER_COLS = 2
vim.api.nvim_set_hl(0, 'StrdlVisualArrange', { link = 'Special' })

--- Compute the right edge of a code window in 0-based editor columns.
---@param win window Window to measure.
---@return number Exclusive 0-based right edge.
---@private
local function right_edge(win)
  local screen = vim.fn.win_screenpos(win)
  return (screen[2] - 1) + vim.api.nvim_win_get_width(win)
end

--- Compute the remaining inset between a float's right border and a window.
---@param cfg table Float window configuration.
---@param win window Anchor window.
---@return number Number of columns between the float border and window edge.
---@private
local function inset_from_right(cfg, win)
  return right_edge(win) - (cfg.col + cfg.width + BORDER_COLS)
end

--- Section HUD stays anchored to the buffer edge across sidebar toggles.
test.run('section HUD keeps the same inset with the sidebar open and closed', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local original_win = vim.api.nvim_get_current_win()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'arrange([4, intro])' })
  vim.api.nvim_set_current_buf(bufnr)
  local code_win = vim.api.nvim_get_current_win()
  local info = { name = 'intro', cycles = 4, cycle_in_section = 2,
    index = 1, total = 4 }
  test.ok(float.update(bufnr, info), 'HUD opens for a live section')

  local status = float.status()
  test.eq(status.open, true, 'HUD reports open')
  test.eq(status.section, 'intro', 'HUD reports the active section')
  local hud_win = float.status().win
  test.eq(float.reposition(), true, 'HUD window is valid')
  local cfg = vim.api.nvim_win_get_config(hud_win)
  test.eq(cfg.relative, 'editor', 'HUD is editor-relative')
  test.eq(cfg.focusable, false, 'HUD never steals focus')
  test.eq(cfg.mouse, false, 'HUD passes mouse events through to sliders')
  test.eq(inset_from_right(cfg, code_win), INSET,
    'HUD sits INSET columns from the buffer edge with no sidebar')
  local screen = vim.fn.win_screenpos(code_win)
  test.eq(cfg.row, (screen[1] - 1) + 1, 'HUD sits at the top of the buffer')
  local hud_buf = vim.api.nvim_win_get_buf(hud_win)
  local lines = vim.api.nvim_buf_get_lines(hud_buf, 0, -1, false)
  test.ok(lines[1]:find('intro', 1, true) ~= nil, 'HUD displays the section name')
  test.ok(lines[2]:find('2/4 cycles', 1, true) ~= nil,
    'HUD displays cycle progress')
  local closed_col = cfg.col

  vim.cmd('noautocmd botright vsplit')
  local sidebar_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(sidebar_win, 30)
  test.eq(float.reposition(), true, 'HUD survives opening the sidebar')
  cfg = vim.api.nvim_win_get_config(hud_win)
  test.eq(inset_from_right(cfg, code_win), INSET,
    'HUD keeps the same inset from the narrower buffer edge')
  test.ok(cfg.col < closed_col, 'HUD moves left when the sidebar opens')
  test.eq(cfg.row, (screen[1] - 1) + 1, 'HUD remains at the top of the buffer')

  pcall(vim.api.nvim_win_close, sidebar_win, true)
  test.eq(float.reposition(), true, 'HUD survives closing the sidebar')
  cfg = vim.api.nvim_win_get_config(hud_win)
  test.eq(cfg.col, closed_col, 'HUD returns to its pre-sidebar position')
  test.eq(inset_from_right(cfg, code_win), INSET,
    'HUD keeps the same inset with the sidebar closed')

  float.shutdown()
  pcall(vim.api.nvim_set_current_win, original_win)
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

--- HUD content follows section updates and clears when no section is live.
test.run('section HUD updates in place and closes when inactive', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'arrange([4, intro])' })
  vim.api.nvim_set_current_buf(bufnr)
  test.ok(float.update(bufnr, { name = 'intro', cycles = 4,
    cycle_in_section = 1, index = 1, total = 4 }), 'intro HUD opens')
  local hud_win = float.status().win
  test.ok(float.update(bufnr, { name = 'verse', cycles = 4,
    cycle_in_section = 3, index = 2, total = 4 }), 'verse HUD updates')
  test.eq(float.status().section, 'verse', 'HUD reports the updated section')
  test.eq(vim.api.nvim_win_is_valid(hud_win), true,
    'HUD reuses its window across section changes')
  local hud_buf = vim.api.nvim_win_get_buf(hud_win)
  local lines = vim.api.nvim_buf_get_lines(hud_buf, 0, -1, false)
  test.ok(lines[1]:find('verse', 1, true) ~= nil, 'lines show the new section')
  test.ok(lines[2]:find('3/4 cycles', 1, true) ~= nil,
    'lines show the new cycle progress')
  local hud_ns = vim.api.nvim_create_namespace('strdl_section_float')
  local function highlighted_name()
    local marks = vim.api.nvim_buf_get_extmarks(hud_buf, hud_ns, 0, -1,
      { details = true })
    for _, mark in ipairs(marks) do
      if mark[2] == 0 and mark[4].hl_group == 'StrdlVisualArrange' then
        return lines[1]:sub(mark[3] + 1, mark[4].end_col)
      end
    end
    return nil
  end
  test.eq(highlighted_name(), 'verse',
    'verse highlight spans exactly the section name bytes')
  test.ok(float.update(bufnr, { name = 'chorus', cycles = 6,
    cycle_in_section = 2, index = 3, total = 4 }), 'chorus HUD updates')
  lines = vim.api.nvim_buf_get_lines(hud_buf, 0, -1, false)
  test.eq(highlighted_name(), 'chorus',
    'chorus highlight spans exactly the longer section name bytes')
  test.eq(float.update(bufnr, nil), false, 'nil section closes the HUD')
  test.eq(float.status().open, false, 'HUD reports closed')
  test.eq(vim.api.nvim_win_is_valid(hud_win), false,
    'HUD window is gone after close')

  float.shutdown()
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

--- Reconfiguration must avoid Neovim 0.11's open-only `noautocmd` key.
test.run('section HUD reposition works under Neovim 0.11 config rules', function()
  local original_buf = vim.api.nvim_get_current_buf()
  local original_win = vim.api.nvim_get_current_win()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'arrange([4, intro])' })
  vim.api.nvim_set_current_buf(bufnr)
  test.ok(float.update(bufnr, { name = 'intro', cycles = 4,
    cycle_in_section = 1, index = 1, total = 4 }), 'HUD opens')
  local hud_win = float.status().win
  local closed_col = vim.api.nvim_win_get_config(hud_win).col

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
    test.eq(float.reposition(), true, 'HUD survives the sidebar split')
    test.ok(vim.api.nvim_win_get_config(hud_win).col < closed_col,
      'HUD moves left with 0.11 config rules')
    pcall(vim.api.nvim_win_close, sidebar_win, true)
    test.eq(float.reposition(), true, 'HUD survives the sidebar close')
    test.eq(vim.api.nvim_win_get_config(hud_win).col, closed_col,
      'HUD returns to its pre-sidebar position')
  end)
  vim.api.nvim_win_set_config = original_set_config
  test.eq(ok, true, 'reposition block completes')
  test.eq(err, nil, 'no restricted config key is used')
  test.eq(rejected, 0, 'reconfiguration omits open-only noautocmd')

  float.shutdown()
  pcall(vim.api.nvim_set_current_win, original_win)
  pcall(vim.api.nvim_set_current_buf, original_buf)
  pcall(vim.api.nvim_buf_delete, bufnr, { force = true })
end)

test.finish()
