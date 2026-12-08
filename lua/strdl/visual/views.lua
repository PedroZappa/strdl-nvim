local M = {}

M.DRAW = { 'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope' }
M.HYDRA = { 'hydra' }
M.NATIVE = { 'steps', 'pianoroll', 'spiral', 'punchcard', 'pitchwheel', 'spectrum' }
M.BY_SOURCE = {
  draw = M.DRAW,
  hydra = M.HYDRA,
  native = M.NATIVE,
}

local function contains(list, value)
  for _, item in ipairs(list) do
    if item == value then
      return true
    end
  end
  return false
end

function M.is_view(source, view)
  local views = M.BY_SOURCE[source]
  return views ~= nil and contains(views, view)
end

function M.default(source)
  if source == 'hydra' then
    return 'hydra'
  elseif source == 'native' then
    return 'steps'
  end
  return 'pianoroll'
end

return M
