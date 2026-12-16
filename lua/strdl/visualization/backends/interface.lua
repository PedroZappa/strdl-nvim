--- Minimal drawing backend interface for visualizers.
--
-- Defines the operation set a backend must implement and provides a validating
-- wrapper that forwards calls without rendering anything itself. Visualizers
-- emit drawing operations as data; this module keeps the core independent of
-- any image backend or Neovim window. `fake` records operations for
-- deterministic tests.
---@module 'strdl.visualization.backends.interface'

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

--- Validate that a value implements the full drawing contract.
--
-- Checks `backend` is a table and that every name in `M.OPERATIONS` is a
-- function. Returns `(true, nil)` on success or `(nil, message)` on failure,
-- where the message names the first missing operation.
---@param backend any Candidate backend implementation.
---@return boolean|nil `true` when valid, nil otherwise.
---@return string|nil Error message when invalid, nil otherwise.
---@see strdl.visualization.backends.interface.new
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
--- Wrap a backend implementation in a validating, forwarding facade.
--
-- Performs no rendering of its own: every operation delegates to `opts.impl`
-- with the implementation as the first argument so methods behave correctly.
-- Returns `(nil, error)` when the implementation fails `assert_backend`. The
-- facade exposes the same `M.OPERATIONS` plus an `impl` field for introspection.
---@param opts table|nil Options: `impl` is the backend table to wrap.
---@return table|nil The forwarding backend, or nil on validation failure.
---@return string|nil Validation error when the backend is missing or invalid.
---@see strdl.visualization.backends.interface.assert_backend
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

--- Build a recording backend for tests and adapters.
--
-- Each operation appends `{ operation = name, value = value }` to `records` and
-- returns true. Nothing is rendered and no Neovim state is touched. The
-- accumulator is returned as a second value so callers can assert on the
-- emitted drawing operations.
---@param records table|nil Optional accumulator; a new table is used when nil.
---@return table A backend whose methods record operations.
---@return table The same `records` accumulator holding emitted operations.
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
