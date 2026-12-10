local M = {}

local MAX_WIDTH = 100
local MAX_HEIGHT = 24
-- Terminal cells are roughly twice as tall as they are wide.
local PIXELS_PER_COLUMN = 10
local PIXELS_PER_ROW = 20

local state = { enabled = false, api = nil, images = {} }

-- Event-driven frames carry pixel dimensions; direct callers keep the legacy
-- cell dimensions. Both are clamped, and pixel frames keep their aspect ratio.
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

function M.setup(opts, api_module)
  opts = type(opts) == 'table' and opts or {}
  state.enabled = opts.backend == 'image.nvim'
  if api_module ~= nil then
    state.api = api_module
  elseif state.enabled and not state.api then
    local ok, api = pcall(require, 'image')
    state.api = ok and api or nil
  end
  return state.enabled and state.api ~= nil
end

function M.available()
  return state.enabled and type(state.api) == 'table'
    and type(state.api.from_file) == 'function'
end

local function image_key(bufnr, widget_type, widget_key)
  return tostring(bufnr) .. ':' .. tostring(widget_key or widget_type or 'default')
end

local function release(record)
  state.images[image_key(record.bufnr, record.widget_type, record.widget_key)] = nil
  if type(record.image.clear) == 'function' then
    pcall(function()
      record.image:clear()
    end)
  end
end

function M.clear(bufnr, widget_type)
  if widget_type then
    local key = image_key(bufnr, nil, widget_type)
    local record = state.images[key]
    state.images[key] = nil
    if not record then
      return false
    end
    if type(record.image.clear) == 'function' then
      pcall(function()
        record.image:clear()
      end)
    end
    return true
  end
  local cleared = false
  for key, record in pairs(state.images) do
    if record.bufnr == bufnr then
      state.images[key] = nil
      if type(record.image.clear) == 'function' then
        pcall(function()
          record.image:clear()
        end)
      end
      cleared = true
    end
  end
  return cleared
end

function M.clear_all()
  for _, record in pairs(state.images) do
    release(record)
  end
end

-- image.nvim binds images to a buffer/window and an extmark; inline = true
-- keeps it anchored below the source line without opening a new window.
function M.render(bufnr, row, opts)
  if not M.available() or type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  if type(opts.path) ~= 'string' or opts.path == '' then
    return false
  end
  local widget_type = type(opts.widget_type) == 'string' and opts.widget_type or 'default'
  local widget_key = type(opts.widget_key) == 'string' and opts.widget_key or widget_type
  local key = image_key(bufnr, widget_type, widget_key)
  local y = math.max(0, math.floor(tonumber(row) or 0))
  local width, height = image_size(opts)
  local record = state.images[key]

  -- The helper rewrites one stable local path per widget. Keep the same
  -- image.nvim object: from_file() returns a cached object for a reused id,
  -- so recreating it after an edit redisplays the old frame. Invalidate the
  -- backend's transmit cache for a new sequence instead of clearing the
  -- placement; kitty then replaces the pixels in place without a
  -- delete/display gap, which is what caused visible flicker.
  if record and type(record.image.render) == 'function' then
    local changed = record.path ~= opts.path or record.y ~= y
      or record.width ~= width or record.height ~= height or record.seq ~= opts.seq
    if changed then
      local image = record.image
      local backend = type(image.global_state) == 'table' and image.global_state.backend or nil
      if type(backend) == 'table' and type(backend.invalidate) == 'function' then
        pcall(function()
          backend.invalidate(image.id)
        end)
      end
    end
    local ok = pcall(function()
      record.image:render({ x = 0, y = y, width = width, height = height })
    end)
    if ok then
      record.path = opts.path
      record.y = y
      record.width = width
      record.height = height
      record.seq = opts.seq
      return true
    end
    release(record)
  end

  local window = vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win()
  local ok, image = pcall(state.api.from_file, opts.path, {
    id = 'strdl-inline-' .. tostring(bufnr) .. '-'
      .. (widget_key:gsub('[^%w_]', '_')),
    window = window,
    buffer = bufnr,
    inline = true,
    with_virtual_padding = true,
    -- image.nvim renders at the anchor row's screen position by default, so
    -- tall frames can cover the source line. Shift one row down and let it
    -- reserve the matching extra virtual row.
    render_offset_top = 1,
    x = 0,
    y = y,
    width = width,
    height = height,
  })
  if not ok or not image then
    return false
  end
  if type(image.render) == 'function' then
    pcall(function()
      image:render()
    end)
  end
  state.images[key] = {
    image = image, bufnr = bufnr, widget_type = widget_type, widget_key = widget_key,
    path = opts.path, y = y, width = width, height = height,
  }
  return true
end

function M.status()
  local count = 0
  for _ in pairs(state.images) do
    count = count + 1
  end
  return { enable = state.enabled, available = M.available(), images = count }
end

function M.shutdown()
  M.clear_all()
  state.enabled = false
  state.api = nil
end

return M
