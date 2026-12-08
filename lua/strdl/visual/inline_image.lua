local M = {}

local state = { enabled = false, api = nil, images = {} }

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
  local ok, image = pcall(state.api.from_file, opts.path, {
    id = 'strdl-inline-' .. tostring(bufnr),
    window = window,
    buffer = bufnr,
    inline = true,
    with_virtual_padding = false,
    x = 0,
    y = math.max(0, math.floor(tonumber(row) or 0)),
    width = math.max(1, math.min(opts.width or 50, 100)),
    height = math.max(1, math.min(opts.height or 6, 24)),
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
