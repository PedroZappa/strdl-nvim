local M = {}

local MAX_WIDTH = 100
local MAX_HEIGHT = 24
local PIXELS_PER_COLUMN = 10
local PIXELS_PER_ROW = 20
local AUGROUP = 'strdl_native_img'

local state = {
  enabled = false,
  api = nil,
  images = {},
  refresh_pending = false,
  augroup = nil,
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
  if screen_row <= 0 then
    return nil
  end
  return {
    row = screen_row + 1,
    col = 1,
    width = width,
    height = height,
    zindex = 10,
  }
end

local function apply(record)
  local geometry = placement(record.bufnr, record.row, record.width, record.height)
  if not geometry then
    return false
  end
  local ok
  if record.id then
    ok = pcall(state.api.set, record.id, geometry)
  else
    local id
    ok, id = pcall(state.api.set, record.bytes, geometry)
    if ok and type(id) == 'number' then
      record.id = id
    end
  end
  return ok == true and record.id ~= nil
end

function M.setup(opts, api_module)
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.backend == 'vim.ui.img'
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
  if record and record.id and M.available() then
    pcall(state.api.del, record.id)
  end
  return record ~= nil
end

function M.clear_all()
  for _, record in pairs(state.images) do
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
end

function M.shutdown()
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
