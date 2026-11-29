local M = {}

M.NAME = 'custom'

local REQUIRED_METHODS = {
  'hello',
  'consent',
  'connect',
  'disconnect',
  'evaluate',
  'stop',
  'pause',
  'hush',
  'tempo',
  'mute',
  'logs',
  'status',
  'subscribe_events',
}

function M.new(adapter)
  if type(adapter) ~= 'table' then
    error('custom runtime adapter must be a table', 2)
  end
  if adapter.name == nil then
    adapter.name = M.NAME
  end

  for _, method in ipairs(REQUIRED_METHODS) do
    if type(adapter[method]) ~= 'function' then
      error('custom runtime adapter is missing ' .. method, 2)
    end
  end

  if type(adapter.quit) ~= 'function' then
    adapter.quit = adapter.disconnect
  end

  return adapter
end

return M
