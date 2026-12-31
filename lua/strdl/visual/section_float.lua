--- Anchored top-right section HUD for active `arrange(...)` timelines.
--
-- Shows the live section name and its cycle progress in a non-focusable,
-- mouse-transparent float anchored to the code buffer's right edge with a
-- fixed inset. Opening or closing the native right-hand sidebar therefore
-- moves the float together with the buffer (ADR-0088).
---@module 'strdl.visual.section_float'

local M = {}

local NS = vim.api.nvim_create_namespace('strdl_section_float')
local AUGROUP = 'strdl_section_float'
local BORDER = 'rounded'
local BORDER_COLS = 2
local BORDER_ROWS = 2
local INSET = 1
local TOP_OFFSET = 1
local MIN_WIDTH = 6
local ZINDEX = 40

local state = {
  win = nil,
  bufnr = nil,
  info = nil,
  width = 0,
  height = 0,
  placement = nil,
  augroup = nil,
}

--- Resolve the window currently displaying a Strudel code buffer.
---@param bufnr bufnr Buffer to locate.
---@return window|nil Window in the current tab, or nil when not visible.
---@private
local function buffer_window(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local win = vim.fn.bufwinid(bufnr)
  if type(win) == 'number' and win > 0 and vim.api.nvim_win_is_valid(win) then
    return win
  end
  return nil
end

--- Compute the float geometry from the code buffer window's right edge.
---
--- The float's right border stays `INSET` columns inside the buffer window's
--- right edge whether the sidebar is open or closed.
---@param bufnr bufnr Code buffer whose window anchors the float.
---@param width number Content width in display columns.
---@param height number Content height in rows.
---@return table|nil Geometry `{ row, col, width, height, win }`, or nil if too narrow.
function M.placement(bufnr, width, height)
  local win = buffer_window(bufnr)
  if not win then return nil end
  local screen = vim.fn.win_screenpos(win)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' then
    return nil
  end
  local win_width = vim.api.nvim_win_get_width(win)
  local content_width = math.min(math.floor(width), win_width - BORDER_COLS - INSET)
  if content_width < MIN_WIDTH then return nil end
  local right = (screen[2] - 1) + win_width
  local col = math.max(0, right - content_width - BORDER_COLS - INSET)
  local total_height = height + BORDER_ROWS
  local row = (screen[1] - 1) + TOP_OFFSET
  if row + total_height > vim.o.lines then
    row = math.max(screen[1] - 1, vim.o.lines - total_height)
  end
  return { row = row, col = col, width = content_width,
    height = height, win = win }
end

--- Format the HUD lines and their required content width for one section.
---@param info table Active section details `{ name, cycles, cycle_in_section }`.
---@return string[] Two display lines.
---@return number Content width in display columns.
---@private
local function format_lines(info)
  local name = tostring(info.name or '')
  local position = string.format('%d/%d cycles',
    tonumber(info.cycle_in_section) or 1, tonumber(info.cycles) or 1)
  local lines = { ' ◀ ' .. name, ' ' .. position }
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  return lines, width + 2
end

--- Build the `nvim_open_win` configuration for a computed placement.
---
--- `noautocmd` is only valid when creating a window on Neovim 0.11, so it is
--- omitted when reconfiguring an existing HUD window.
---@param placement table Geometry from `M.placement`.
---@param opening boolean|nil Whether the config is for `nvim_open_win`.
---@return table Window configuration for `nvim_open_win` / `nvim_win_set_config`.
---@private
local function window_config(placement, opening)
  local config = {
    relative = 'editor',
    row = placement.row,
    col = placement.col,
    width = placement.width,
    height = placement.height,
    border = BORDER,
    style = 'minimal',
    focusable = false,
    mouse = false,
    zindex = ZINDEX,
    title = ' arrange ',
    title_pos = 'left',
  }
  if opening then config.noautocmd = true end
  return config
end

--- Paint the section and progress lines inside the HUD buffer.
---@param bufnr bufnr HUD scratch buffer.
---@param info table Active section details.
---@param lines string[] Rendered lines.
---@return nil Nothing; updates buffer lines and extmarks.
---@private
local function render_buffer(bufnr, info, lines)
  local was_modifiable = vim.bo[bufnr].modifiable
  vim.bo[bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = was_modifiable
  vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
  local group = vim.fn.hlexists('StrdlVisualArrange') == 1
    and 'StrdlVisualArrange' or 'Special'
  local name = tostring(info.name or '')
  local name_start = lines[1]:find(name, 1, true)
  if name_start then
    vim.api.nvim_buf_set_extmark(bufnr, NS, 0, name_start - 1, {
      end_col = name_start - 1 + #name,
      hl_group = group,
    })
  end
  vim.api.nvim_buf_set_extmark(bufnr, NS, 1, 0, {
    end_col = #lines[2],
    hl_group = 'Comment',
  })
end

--- Install window-layout autocmds that keep the HUD anchored to its buffer.
---@return nil Nothing; creates the `strdl_section_float` augroup.
---@note Side effect: registers VimResized, WinResized, WinClosed, BufWinEnter
---   and TabEnter handlers.
function M.setup()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
  end
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ 'VimResized', 'WinResized',
    'BufWinEnter', 'TabEnter' }, {
    group = state.augroup,
    callback = function()
      vim.schedule(function() M.reposition() end)
    end,
  })
  vim.api.nvim_create_autocmd('WinClosed', {
    group = state.augroup,
    callback = function(args)
      if state.win and tostring(args.match) == tostring(state.win) then
        state.win = nil
        state.placement = nil
        return
      end
      vim.schedule(function() M.reposition() end)
    end,
  })
end

--- Show or update the anchored section HUD for one code buffer.
---
--- Passing `info = nil` closes the HUD. Position and content are recomputed on
--- every section change so sidebar toggles and splits are reflected.
---@param bufnr bufnr Code buffer whose window anchors the HUD.
---@param info table|nil Active section details, or nil when no section is live.
---@return boolean Whether the HUD is open after the update.
function M.update(bufnr, info)
  if not info or type(info.name) ~= 'string' or info.name == '' then
    M.close()
    return false
  end
  local lines, width = format_lines(info)
  local placement = M.placement(bufnr, width, #lines)
  if not placement then
    M.close()
    return false
  end
  local same = state.info and state.bufnr == bufnr
    and state.info.name == info.name
    and state.info.cycles == info.cycles
    and state.info.cycle_in_section == info.cycle_in_section
  local same_placement = state.placement
    and state.placement.row == placement.row
    and state.placement.col == placement.col
    and state.placement.width == placement.width
    and state.placement.height == placement.height
    and state.placement.win == placement.win

  if state.win and vim.api.nvim_win_is_valid(state.win)
    and state.bufnr == bufnr then
    if not same then
      render_buffer(vim.api.nvim_win_get_buf(state.win), info, lines)
    end
    if not same_placement then
      local ok, err = pcall(vim.api.nvim_win_set_config, state.win,
        window_config(placement))
      if not ok then
        vim.notify('strdl.nvim section HUD layout failed: ' .. tostring(err),
          vim.log.levels.WARN)
        return false
      end
    end
    state.info = info
    state.width = width
    state.height = #lines
    state.placement = placement
    return true
  end

  M.close()
  if not state.augroup then M.setup() end
  local hud = vim.api.nvim_create_buf(false, true)
  vim.bo[hud].bufhidden = 'wipe'
  vim.bo[hud].modifiable = false
  render_buffer(hud, info, lines)
  local win = vim.api.nvim_open_win(hud, false, window_config(placement, true))
  if not win or win == 0 then
    vim.api.nvim_buf_delete(hud, { force = true })
    return false
  end
  state.win = win
  state.bufnr = bufnr
  state.info = info
  state.width = width
  state.height = #lines
  state.placement = placement
  return true
end

--- Recompute the HUD position after a window or terminal resize.
---@return boolean Whether the HUD remains open and anchored.
function M.reposition()
  if not state.win or not vim.api.nvim_win_is_valid(state.win) then
    return false
  end
  local placement = M.placement(state.bufnr, state.width, state.height)
  if not placement then
    M.close()
    return false
  end
  local ok, err = pcall(vim.api.nvim_win_set_config, state.win,
    window_config(placement))
  if not ok then
    vim.notify('strdl.nvim section HUD layout failed: ' .. tostring(err),
      vim.log.levels.WARN)
    return false
  end
  state.placement = placement
  return true
end

--- Close the HUD without removing its layout autocmds.
---@return nil Nothing; closes the float window if it is still valid.
function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  state.win = nil
  state.bufnr = nil
  state.info = nil
  state.placement = nil
end

--- Report the HUD's current state and geometry.
---@return table Status with `open`, `win`, `bufnr`, `section`, `row`, `col`,
---   `width` and `height`.
function M.status()
  local open = state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
  return {
    open = open,
    win = open and state.win or nil,
    bufnr = state.bufnr,
    section = state.info and state.info.name or nil,
    row = state.placement and state.placement.row or nil,
    col = state.placement and state.placement.col or nil,
    width = state.placement and state.placement.width or nil,
    height = state.placement and state.placement.height or nil,
  }
end

--- Tear down the HUD and its layout autocmds.
---@return nil Nothing; closes the float and deletes the augroup.
---@note Side effect: removes autocmds and the float window.
function M.shutdown()
  M.close()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
end

return M
