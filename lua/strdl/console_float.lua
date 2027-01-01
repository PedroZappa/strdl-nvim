--- Anchored bottom-right console float for live Strudel runtime output.
--
-- Streams bounded `StrdlLog` entries from the active session's local ring
-- buffer into a non-focusable, mouse-transparent float anchored to the code
-- buffer's bottom-right edge. Opening or closing the sidebar, resizing and
-- splits move the float with the buffer. No network access or telemetry is
-- involved.
---@module 'strdl.console_float'

local M = {}

local logs = require('strdl.logs')

local NS = vim.api.nvim_create_namespace('strdl_console_float')
local AUGROUP = 'strdl_console_float'
local BORDER = 'rounded'
local BORDER_COLS = 2
local BORDER_ROWS = 2
local INSET = 1
local MIN_WIDTH = 20
local MAX_WIDTH = 64
local MAX_LINES = 8
local ZINDEX = 40

local LEVEL_HL = {
  info = 'DiagnosticInfo',
  warn = 'WarningMsg',
  error = 'ErrorMsg',
  debug = 'Comment',
}

local state = {
  win = nil,
  bufnr = nil,
  anchor = nil,
  lines = {},
  width = 0,
  height = 0,
  placement = nil,
  augroup = nil,
}

--- Resolve the window currently displaying a code buffer.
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

--- Truncate one display line to a maximum width with an ellipsis.
---@param line string Line to truncate.
---@param max_width number Maximum display columns.
---@return string Truncated line.
---@private
local function truncate_line(line, max_width)
  if vim.fn.strdisplaywidth(line) <= max_width then
    return line
  end
  local out, used = '', 0
  local limit = math.max(0, max_width - 1)
  for index = 1, #line do
    local char = line:sub(index, index)
    local char_width = vim.fn.strdisplaywidth(char)
    if used + char_width > limit then
      break
    end
    out = out .. char
    used = used + char_width
  end
  return out .. '…'
end

--- Compute the float geometry from the code buffer window's bottom-right edge.
---
--- Both the right and bottom border stay `INSET` inside the buffer window,
--- whether a right-hand sidebar is open or closed.
---@param bufnr bufnr Code buffer whose window anchors the float.
---@param width number Content width in display columns.
---@param height number Content height in rows.
---@return table|nil Geometry `{ row, col, width, height, win }`, or nil if too small.
function M.placement(bufnr, width, height)
  local win = buffer_window(bufnr)
  if not win then return nil end
  local screen = vim.fn.win_screenpos(win)
  if type(screen) ~= 'table' or type(screen[1]) ~= 'number'
    or type(screen[2]) ~= 'number' then
    return nil
  end
  local win_width = vim.api.nvim_win_get_width(win)
  local win_height = vim.api.nvim_win_get_height(win)
  local content_width = math.min(math.floor(width), win_width - BORDER_COLS - INSET)
  if content_width < MIN_WIDTH then return nil end
  local total_height = height + BORDER_ROWS
  local bottom = vim.o.lines - (tonumber(vim.o.cmdheight) or 0)
  local row = (screen[1] - 1) + win_height - total_height - INSET
  if row + total_height > bottom then
    row = bottom - total_height
  end
  if row < screen[1] - 1 then return nil end
  local right = (screen[2] - 1) + win_width
  local col = math.max(screen[2] - 1,
    right - content_width - BORDER_COLS - INSET)
  return { row = row, col = col, width = content_width,
    height = height, win = win }
end

--- Format bounded console lines and their required content width.
---
--- Reuses `strdl.logs.format_entry` and keeps the newest `MAX_LINES` entries,
--- oldest first so live output scrolls naturally down the float.
---@param entries table[] Structured log entries, oldest first.
---@return string[] Display lines.
---@return number Content width in display columns.
---@private
local function format_lines(entries)
  local shown = #entries > MAX_LINES
    and vim.list_slice(entries, #entries - MAX_LINES + 1)
    or entries
  local lines = {}
  for _, entry in ipairs(shown) do
    local line = truncate_line(logs.format_entry(entry):gsub('[\r\n]', ' '), MAX_WIDTH - 4)
    lines[#lines + 1] = ' ' .. line
  end
  if #lines == 0 then
    lines[1] = '  waiting for console output'
  end
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, vim.fn.strdisplaywidth(line))
  end
  return lines, math.max(MIN_WIDTH, math.min(MAX_WIDTH, width + 2))
end

--- Build the `nvim_open_win` configuration for a computed placement.
---
--- `noautocmd` is only valid when creating a window on Neovim 0.11, so it is
--- omitted when reconfiguring an existing float window.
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
    title = ' console ',
    title_pos = 'left',
  }
  if opening then config.noautocmd = true end
  return config
end

--- Paint the console lines and level prefixes inside the float buffer.
---@param bufnr bufnr Console scratch buffer.
---@param lines string[] Rendered lines.
---@return nil Nothing; updates buffer lines and extmarks.
---@private
local function render_buffer(bufnr, lines)
  local was_modifiable = vim.bo[bufnr].modifiable
  vim.bo[bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, lines)
  vim.bo[bufnr].modifiable = was_modifiable
  vim.api.nvim_buf_clear_namespace(bufnr, NS, 0, -1)
  for row, line in ipairs(lines) do
    local level = line:match('^%s*%[([%w]+)%]')
    local group = level and LEVEL_HL[level]
    if group and vim.fn.hlexists(group) == 1 then
      local start = line:find('[%w]+', 1, false)
      if start then
        vim.api.nvim_buf_set_extmark(bufnr, NS, row - 1, start - 1, {
          end_col = start - 1 + #level,
          hl_group = group,
        })
      end
    elseif #lines == 1 and line:find('waiting for console output', 1, true)
      and vim.fn.hlexists('Comment') == 1 then
      vim.api.nvim_buf_set_extmark(bufnr, NS, 0, 0, {
        end_col = #line,
        hl_group = 'Comment',
      })
    end
  end
end

--- Install layout and live-log autocmds for the console float.
---
--- The `StrdlLog` handler refreshes the float only while it is open; it never
--- opens a float on its own.
---@return nil Nothing; creates the `strdl_console_float` augroup.
---@note Side effect: registers VimResized, WinResized, BufWinEnter, TabEnter,
---   WinClosed, User StrdlLog and VimLeavePre handlers.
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
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlLog',
    callback = function()
      vim.schedule(function() M.refresh() end)
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function() M.shutdown() end,
  })
end

--- Refresh the float from the active session's bounded log ring buffer.
---
--- No-op when the float is closed. New entries may change the float height, so
--- placement is recomputed as well as content.
---@return boolean Whether the float is open after the refresh.
function M.refresh()
  if not state.win or not vim.api.nvim_win_is_valid(state.win) then
    return false
  end
  local entries = logs.entries({ limit = MAX_LINES }) or {}
  local lines, width = format_lines(entries)
  local placement = M.placement(state.anchor, width, #lines)
  if not placement then
    M.close()
    return false
  end
  local bufnr = vim.api.nvim_win_get_buf(state.win)
  if not vim.deep_equal(state.lines, lines) then
    render_buffer(bufnr, lines)
  end
  local ok, err = pcall(vim.api.nvim_win_set_config, state.win,
    window_config(placement))
  if not ok then
    vim.notify('strdl.nvim console float layout failed: ' .. tostring(err),
      vim.log.levels.WARN)
    return false
  end
  state.lines = lines
  state.width = width
  state.height = #lines
  state.placement = placement
  return true
end

--- Open the anchored console float for one code buffer.
---
--- Reads a snapshot of the bounded log ring buffer and installs the autocmds
--- on first use. Calling `M.open` while already open refreshes in place.
---@param bufnr bufnr Code buffer whose window anchors the float.
---@return boolean Whether the float is open after the call.
function M.open(bufnr)
  if not state.augroup then M.setup() end
  local entries = logs.entries({ limit = MAX_LINES }) or {}
  local lines, width = format_lines(entries)
  local placement = M.placement(bufnr, width, #lines)
  if not placement then return false end
  if state.win and vim.api.nvim_win_is_valid(state.win)
    and state.anchor == bufnr then
    return M.refresh()
  end
  M.close()
  local console = vim.api.nvim_create_buf(false, true)
  vim.bo[console].bufhidden = 'wipe'
  vim.bo[console].modifiable = false
  render_buffer(console, lines)
  local win = vim.api.nvim_open_win(console, false, window_config(placement, true))
  if not win or win == 0 then
    vim.api.nvim_buf_delete(console, { force = true })
    return false
  end
  state.win = win
  state.anchor = bufnr
  state.bufnr = console
  state.lines = lines
  state.width = width
  state.height = #lines
  state.placement = placement
  return true
end

--- Close the console float while keeping its live-log subscription active.
---@return nil Nothing; closes the float window if it is still valid.
function M.close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    pcall(vim.api.nvim_win_close, state.win, true)
  end
  state.win = nil
  state.bufnr = nil
  state.anchor = nil
  state.lines = {}
  state.width = 0
  state.height = 0
  state.placement = nil
end

--- Toggle the anchored console float for one code buffer.
---@param bufnr bufnr Code buffer whose window anchors the float.
---@return boolean Whether the float is open after the call.
function M.toggle(bufnr)
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    M.close()
    return false
  end
  return M.open(bufnr)
end

--- Recompute the float position after a window or terminal resize.
---@return boolean Whether the float remains open and anchored.
function M.reposition()
  if not state.win or not vim.api.nvim_win_is_valid(state.win) then
    return false
  end
  local placement = M.placement(state.anchor, state.width, state.height)
  if not placement then
    M.close()
    return false
  end
  local ok, err = pcall(vim.api.nvim_win_set_config, state.win,
    window_config(placement))
  if not ok then
    vim.notify('strdl.nvim console float layout failed: ' .. tostring(err),
      vim.log.levels.WARN)
    return false
  end
  state.placement = placement
  return true
end

--- Report the console float's current state and geometry.
---@return table Status with `open`, `win`, `bufnr`, `anchor`, `lines`, `row`,
---   `col`, `width` and `height`.
function M.status()
  local open = state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
  return {
    open = open,
    win = open and state.win or nil,
    bufnr = state.bufnr,
    anchor = state.anchor,
    lines = vim.list_slice(state.lines),
    row = state.placement and state.placement.row or nil,
    col = state.placement and state.placement.col or nil,
    width = state.placement and state.placement.width or nil,
    height = state.placement and state.placement.height or nil,
  }
end

--- Tear down the console float and its autocmds.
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
