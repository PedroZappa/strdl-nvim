local M = {}

local MAX_WIDTH = 100
local MAX_HEIGHT = 24
local PIXELS_PER_COLUMN = 10
local PIXELS_PER_ROW = 20
local AUGROUP = 'strdl_native_img'
local NS = vim.api.nvim_create_namespace('strdl_native_img')

local state = {
  enabled = false,
  api = nil,
  images = {},
  refresh_pending = false,
  augroup = nil,
  send_wrapped = false,
  suspended = false,
}

local function image_size(opts)
  local pixel_width = tonumber(opts.pixel_width)
  local pixel_height = tonumber(opts.pixel_height)
  if pixel_width and pixel_height and pixel_width > 0 and pixel_height > 0 then
    local scale = math.max(
      pixel_width / (PIXELS_PER_COLUMN * MAX_WIDTH),
      pixel_height / (PIXELS_PER_ROW * MAX_HEIGHT),
      1
    )
    local width = math.floor(pixel_width / (PIXELS_PER_COLUMN * scale) + 0.5)
    local height = math.floor(pixel_height / (PIXELS_PER_ROW * scale) + 0.5)
    return math.max(1, math.min(MAX_WIDTH, width)), math.max(1, math.min(MAX_HEIGHT, height))
  end
  local width = tonumber(opts.width) or 50
  local height = tonumber(opts.height) or 6
  return math.max(1, math.min(MAX_WIDTH, math.floor(width))),
    math.max(1, math.min(MAX_HEIGHT, math.floor(height)))
end

local function image_key(bufnr, widget_key)
  return tostring(bufnr) .. ':' .. tostring(widget_key or 'default')
end

local function in_tmux()
  return type(vim.env.TMUX) == 'string' and vim.env.TMUX ~= ''
end

-- Kitty placements are cursor-anchored. tmux passthrough forwards the cursor
-- move to the outer terminal, so pane-local screen coordinates must be shifted
-- by the pane's absolute offset in the tmux window.
local pane_offset = { left = 0, top = 0, at = 0 }
-- systemlist raises E475 when the tmux binary is missing or unexecutable.
-- Treat that like any other failed pane query so placement can keep the last
-- known offset instead of propagating an error into every render.
local function tmux_systemlist(command)
  local ok, lines = pcall(vim.fn.systemlist, command)
  return ok and type(lines) == 'table' and lines or {}
end
local function tmux_offset()
  if not in_tmux() then
    return 0, 0
  end
  local now = os.time()
  if now - pane_offset.at < 2 then
    return pane_offset.left, pane_offset.top
  end
  -- Without -t, tmux reports the currently selected pane, not the pane that
  -- owns Neovim; switching panes would otherwise snap the image to column one.
  local target = vim.env.TMUX_PANE
  local command = type(target) == 'string' and target ~= ''
    and { 'tmux', 'display-message', '-p', '-t', target, '#{pane_left} #{pane_top}' }
    or { 'tmux', 'display-message', '-p', '#{pane_left} #{pane_top}' }
  local lines = tmux_systemlist(command)
  local left, top = (lines[1] or ''):match('(%d+)%s+(%d+)')
  if left and top then
    -- A top pane-border-status adds a title row above the pane's content that
    -- pane_top does not include; without this, images cover their source line.
    local border = tmux_systemlist({ 'tmux', 'show-options', '-gv', 'pane-border-status' })
    local shift = (border[1] == 'top' or border[1] == 'top-floating') and 1 or 0
    pane_offset = { left = tonumber(left), top = tonumber(top) + shift, at = now }
  end
  -- A failed query must not turn a right-hand pane into column one.
  return pane_offset.left, pane_offset.top
end

local function invalidate_pane_offset()
  pane_offset.at = 0
end

local function read_png(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local file = io.open(path, 'rb')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  return content
end

local function placement(bufnr, row, width, height)
  local window = vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win()
  if not window or vim.api.nvim_win_is_valid(window) ~= true then
    return nil
  end
  local line = math.max(1, math.floor(tonumber(row) or 0) + 1)
  if line > vim.api.nvim_buf_line_count(bufnr) then
    line = vim.api.nvim_buf_line_count(bufnr)
  end
  local position = vim.fn.screenpos(window, line, 1)
  local screen_row = tonumber(position.row) or 0
  local screen_col = tonumber(position.col) or 1
  if screen_row <= 0 then
    return nil
  end
  local pane_left, pane_top = tmux_offset()
  return {
    row = screen_row + 1 + pane_top,
    -- screenpos includes the sign/number columns; column one would put the
    -- image several cells left of the pattern in a numbered buffer.
    col = screen_col + pane_left,
    width = width,
    height = height,
    zindex = 10,
  }
end

-- Neovim's vim.ui.img sends bare Kitty APC sequences. tmux consumes bare APC
-- even with allow-passthrough. Keep one wrapper installed for the session so
-- every backend send is covered, including vim.ui.img's own VimLeavePre
-- delete-all; otherwise images leak into the outer terminal across sessions.
local function wrap_tmux_send()
  if state.send_wrapped then
    return
  end
  local original_send = vim.api.nvim_ui_send
  vim.api.nvim_ui_send = function(data, ...)
    if in_tmux() and type(data) == 'string'
      and data:sub(1, 7) ~= '\27Ptmux;'
      and data:find('\27_G', 1, true) then
      data = '\27Ptmux;' .. data:gsub('\27', '\27\27') .. '\27\\'
    end
    return original_send(data, ...)
  end
  state.send_wrapped = true
end

-- Virtual rows give each frame its own vertical space, so a later source line
-- is pushed below the image instead of being covered by it. This does not
-- change buffer text.
local function reserve_rows(record)
  if not vim.api.nvim_buf_is_valid(record.bufnr) then
    return nil
  end
  -- Extmarks follow line insertions and deletions. Reuse the current position
  -- so editing lines above a pattern moves its reserved rows with it.
  local line = record.row
  if record.extmark then
    local position = vim.api.nvim_buf_get_extmark_by_id(record.bufnr, NS, record.extmark, {})
    if position then
      line = position[1]
    end
  end
  line = math.min(math.max(0, line), math.max(0, vim.api.nvim_buf_line_count(record.bufnr) - 1))
  local lines = {}
  for _ = 1, record.height do
    lines[#lines + 1] = { { '', 'None' } }
  end
  record.extmark = vim.api.nvim_buf_set_extmark(record.bufnr, NS, line, 0, {
    id = record.extmark,
    virt_lines = lines,
    virt_lines_above = false,
  })
  record.row = line
  return line
end

local function release_rows(record)
  if record.extmark and vim.api.nvim_buf_is_valid(record.bufnr) then
    pcall(vim.api.nvim_buf_del_extmark, record.bufnr, NS, record.extmark)
  end
  record.extmark = nil
end

local function apply(record)
  if state.suspended then
    return true
  end
  local source_row = reserve_rows(record)
  if not source_row then
    return false
  end
  local geometry = placement(record.bufnr, source_row, record.width, record.height)
  if not geometry then
    -- The source line is scrolled out of the window. Remove any placement that
    -- is still on screen, but keep the frame so a later scroll can restore it.
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
    record.id = nil
    record.sent_bytes = nil
    return true
  end
  -- vim.ui.img.set(id, opts) only repositions an existing image; it never
  -- sends new pixels. A new frame must be transmitted as a fresh image, then
  -- the previous one deleted. Unchanged frames only need a reposition.
  if record.id and record.sent_bytes == record.bytes then
    if pcall(state.api.set, record.id, geometry) then
      return true
    end
    release_rows(record)
    return false
  end
  local ok, id = pcall(state.api.set, record.bytes, geometry)
  if not ok or type(id) ~= 'number' then
    release_rows(record)
    return false
  end
  local previous = record.id
  record.id = id
  record.sent_bytes = record.bytes
  if previous then
    pcall(state.api.del, previous)
  end
  return true
end

function M.setup(opts, api_module)
  opts = type(opts) == 'table' and opts or {}
  invalidate_pane_offset()
  state.suspended = false
  state.enabled = opts.backend == 'vim.ui.img'
  if state.enabled and in_tmux() then
    wrap_tmux_send()
  end
  if api_module ~= nil then
    state.api = api_module
  elseif state.enabled and not state.api then
    local ok, api = pcall(require, 'vim.ui.img')
    state.api = ok and type(api) == 'table' and api or nil
  end
  return state.enabled and M.available()
end

function M.available()
  return state.enabled and type(state.api) == 'table'
    and type(state.api.set) == 'function'
    and type(state.api.del) == 'function'
end

function M.render(bufnr, row, opts)
  if not M.available() or type(bufnr) ~= 'number'
    or vim.api.nvim_buf_is_valid(bufnr) ~= true then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  local bytes = read_png(opts.path)
  if not bytes then
    return false
  end
  local width, height = image_size(opts)
  local widget_key = type(opts.widget_key) == 'string' and opts.widget_key
    or type(opts.widget_type) == 'string' and opts.widget_type or 'default'
  local key = image_key(bufnr, widget_key)
  local record = state.images[key]
  if not record then
    record = { bufnr = bufnr, widget_key = widget_key, bytes = bytes }
    state.images[key] = record
  else
    record.bytes = bytes
  end
  record.row = math.max(0, math.floor(tonumber(row) or 0))
  record.width = width
  record.height = height
  if not apply(record) then
    state.images[key] = nil
    return false
  end
  return true
end

function M.clear(bufnr, widget_key)
  local key = image_key(bufnr, widget_key)
  local record = state.images[key]
  state.images[key] = nil
  if record then
    release_rows(record)
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
  end
  return record ~= nil
end

function M.clear_all()
  for _, record in pairs(state.images) do
    release_rows(record)
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
  end
  state.images = {}
end

function M.refresh()
  if not M.available() then
    return
  end
  invalidate_pane_offset()
  for _, record in pairs(state.images) do
    if vim.api.nvim_buf_is_valid(record.bufnr) then
      apply(record)
    end
  end
end

function M.schedule_refresh()
  if state.refresh_pending or not state.enabled then
    return
  end
  state.refresh_pending = true
  vim.schedule(function()
    state.refresh_pending = false
    M.refresh()
  end)
end

-- Kitty placements belong to the outer terminal, not tmux. Without this,
-- switching tmux windows leaves our images visible in the new window. Focus
-- events are delivered when tmux `focus-events` is on.
function M.suspend()
  if not in_tmux() or state.suspended then
    return false
  end
  state.suspended = true
  for _, record in pairs(state.images) do
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
    record.id = nil
    record.sent_bytes = nil
  end
  return true
end

function M.resume()
  if not state.suspended then
    return false
  end
  state.suspended = false
  for _, record in pairs(state.images) do
    if vim.api.nvim_buf_is_valid(record.bufnr) then
      apply(record)
    end
  end
  return true
end

function M.install_autocmds()
  if state.augroup then
    return
  end
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({
    'WinScrolled', 'VimResized', 'WinClosed', 'BufWinEnter', 'TextChanged', 'CursorMoved',
  }, {
    group = state.augroup,
    callback = function() M.schedule_refresh() end,
    desc = 'strdl.nvim native inline image placement refresh',
  })
  vim.api.nvim_create_autocmd('FocusLost', {
    group = state.augroup,
    callback = function() M.suspend() end,
    desc = 'strdl.nvim clear native images when leaving the tmux window',
  })
  vim.api.nvim_create_autocmd('FocusGained', {
    group = state.augroup,
    callback = function() M.resume() end,
    desc = 'strdl.nvim restore native images when returning to the tmux window',
  })
end

function M.shutdown()
  state.suspended = false
  M.clear_all()
  if state.augroup then
    pcall(vim.api.nvim_clear_autocmds, { group = state.augroup })
    state.augroup = nil
  end
  state.enabled = false
  state.api = nil
end

function M.status()
  return {
    enable = state.enabled,
    available = M.available(),
    images = vim.tbl_count(state.images),
  }
end

return M
