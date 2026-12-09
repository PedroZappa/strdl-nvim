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

function M.clear(bufnr)
  local image = state.images[bufnr]
  state.images[bufnr] = nil
  if image and type(image.clear) == 'function' then
    pcall(function()
      image:clear()
    end)
  end
  return image ~= nil
end

function M.clear_all()
  for bufnr in pairs(state.images) do
    M.clear(bufnr)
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
  M.clear(bufnr)
  local window = vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win()
  local width, height = image_size(opts)
  local ok, image = pcall(state.api.from_file, opts.path, {
    id = 'strdl-inline-' .. tostring(bufnr),
    window = window,
    buffer = bufnr,
    inline = true,
    with_virtual_padding = false,
    x = 0,
    y = math.max(0, math.floor(tonumber(row) or 0)),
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
  state.images[bufnr] = image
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
