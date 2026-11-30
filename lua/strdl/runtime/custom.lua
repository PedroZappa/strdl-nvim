local M = {}

M.NAME = 'custom'

local VISUAL_METHODS = {
  'configure_visual',
  'start_visual',
  'stop_visual',
  'visual_status',
  'visual.snapshot',
}

local IO_METHODS = {
  'export.wav',
  'export.png',
  'export.events',
  'osc.configure',
  'midi.configure',
}

local EXPORT_METHODS = {
  ['export.wav'] = true,
  ['export.png'] = true,
  ['export.events'] = true,
}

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

  if type(adapter['visual.visibility']) ~= 'function' and type(adapter.visual_visibility) == 'function' then
    adapter['visual.visibility'] = adapter.visual_visibility
  end
  if type(adapter.visual_visibility) ~= 'function' and type(adapter['visual.visibility']) == 'function' then
    adapter.visual_visibility = adapter['visual.visibility']
  end

  local function fallback(method, opts_or_callback, callback)
    local opts, cb = opts_or_callback, callback
    if type(opts) == 'function' then
      cb, opts = opts, nil
    end
    opts = type(opts) == 'table' and opts or {}
    local result
    if method == 'configure_visual' then
      result = { applied = {} }
    elseif method == 'start_visual' then
      result = {
        stream_id = (opts.source or 'visual') .. '-custom',
        window = opts.window,
      }
    elseif method == 'stop_visual' then
      result = { stopped = true }
    elseif method == 'visual.visibility' then
      result = {
        source = opts.source,
        visible = opts.visible == true,
        window = opts.window,
      }
    elseif method == 'visual.snapshot' then
      if type(cb) == 'function' then
        cb({
          code = 'method_not_found',
          message = 'custom provider does not implement visual.snapshot',
          retryable = false,
        }, nil)
      end
      return
    elseif method == 'osc.configure' or method == 'midi.configure' then
      result = { applied = opts }
    elseif EXPORT_METHODS[method] then
      if type(cb) == 'function' then
        cb({
          code = 'method_not_found',
          message = 'custom provider does not implement ' .. method,
          retryable = false,
        }, nil)
      end
      return
    else
      result = { streams = {} }
    end
    if type(cb) == 'function' then
      cb(nil, result)
    end
  end

  for _, method in ipairs(VISUAL_METHODS) do
    if type(adapter[method]) ~= 'function' then
      adapter[method] = function(opts, cb)
        fallback(method, opts, cb)
      end
    end
  end
  if type(adapter['visual.visibility']) ~= 'function' then
    adapter['visual.visibility'] = function(opts, cb)
      fallback('visual.visibility', opts, cb)
    end
    adapter.visual_visibility = adapter['visual.visibility']
  end

  for _, method in ipairs(IO_METHODS) do
    if type(adapter[method]) ~= 'function' then
      adapter[method] = function(opts, cb)
        fallback(method, opts, cb)
      end
    end
  end

  return adapter
end

return M
