local M = {}

-- The minimum drawing contract derived from pianoroll and punchcard needs.
-- Backends implement only these operations; visualizers emit them as data.
M.OPERATIONS = {
  begin_frame = true,
  clear_frame = true,
  draw_rect = true,
  draw_line = true,
  draw_circle = true,
  draw_ellipse = true,
  draw_text = true,
  set_color = true,
  set_alpha = true,
  end_frame = true,
  resize = true,
  cleanup = true,
}

function M.assert_backend(backend)
  if type(backend) ~= 'table' then
    return nil, 'backend must be a table'
  end
  for name in pairs(M.OPERATIONS) do
    if type(backend[name]) ~= 'function' then
      return nil, 'backend is missing ' .. name
    end
  end
  return true, nil
end

-- A validating wrapper used by tests and by adapters. It performs no rendering
-- itself and keeps the core independent of any image backend or Neovim windows.
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  local impl = opts.impl
  local ok, err = M.assert_backend(impl)
  if not ok then
    return nil, err
  end
  local backend = {}
  for name in pairs(M.OPERATIONS) do
    backend[name] = function(_, ...)
      return impl[name](impl, ...)
    end
  end
  backend.impl = impl
  return backend
end

function M.fake(records)
  records = type(records) == 'table' and records or {}
  local backend = {}
  for name in pairs(M.OPERATIONS) do
    backend[name] = function(_, value)
      records[#records + 1] = { operation = name, value = value }
      return true
    end
  end
  return backend, records
end

return M
