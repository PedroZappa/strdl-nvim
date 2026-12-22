--- Adapter-based runtime provider for strdl.nvim.
--
-- Wraps a user-supplied adapter table so it satisfies the runtime provider
-- contract, filling optional visual and I/O methods with benign fallbacks and
-- validating the core control methods up front. Methods that cannot be faked
-- (PNG snapshots and exports) report `method_not_found` to their callbacks
-- instead of being silently stubbed.
---@module 'strdl.runtime.custom'

local M = {}

--- Provider name reported in status payloads and used as the registry key.
M.NAME = 'custom'

--- Visual methods installed as fallbacks when the adapter omits them.
local VISUAL_METHODS = {
  'configure_visual',
  'start_visual',
  'stop_visual',
  'visual_status',
  'visual.snapshot',
}

--- I/O methods installed as fallbacks when the adapter omits them.
local IO_METHODS = {
  'export.wav',
  'export.png',
  'export.events',
  'audio.preview',
  'osc.configure',
  'midi.configure',
}

--- Subset of `IO_METHODS` that cannot be faked and must report an error.
local EXPORT_METHODS = {
  ['export.wav'] = true,
  ['export.png'] = true,
  ['export.events'] = true,
  ['audio.preview'] = true,
}

--- Core control methods every custom adapter must implement.
---@note `M.new` rejects the adapter when any of these methods is absent.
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

--- Wrap a user adapter table as a conforming runtime provider.
--
-- Validates the adapter's core control methods, defaults its `name`, aliases
-- `quit` to `disconnect` when absent, and installs fallback implementations for
-- optional visual and I/O methods. The adapter is mutated in place and returned;
-- callers should pass a table dedicated to this provider.
---@param adapter table Adapter implementing the required control methods.
---@return table The same adapter, extended with any missing provider methods.
---@throws Error when `adapter` is not a table or a required method is absent.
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

  --- Supply an inert result or `method_not_found` for an unimplemented method.
  --
  -- Accepts either `(opts, callback)` or `(callback)`, normalises the optional
  -- options table and dispatches exactly one result to the callback. Visual
  -- configuration, visibility and OSC/MIDI configuration return benign success
  -- payloads; PNG snapshots and exports report a non-retryable
  -- `method_not_found` error.
  ---@param method string Name of the missing provider method.
  ---@param opts_or_callback table|callback Options table or the callback.
  ---@param callback callback|nil Completion callback receiving `(err, result)`.
  ---@return nil Nothing; results are delivered through the callback.
  ---@private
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
