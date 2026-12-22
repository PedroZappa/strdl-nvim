--- Inert runtime provider used when the runtime is disabled or unavailable.
--
-- Implements the full provider surface with success-only no-ops so every
-- editor-side layer keeps working without a helper process. `hello` still
-- advertises the `strdl/1` envelope version, while export and PNG snapshot
-- methods report `method_not_found` because there is nothing to capture.
---@module 'strdl.runtime.noop'

local M = {}

--- Provider name reported in status payloads and used as the registry key.
M.NAME = 'noop'

--- Complete a callback with a successful `(nil, result)` pair.
---@param callback callback|nil Completion callback.
---@param result any|nil Result value; defaults to an empty table.
---@return nil Nothing.
---@private
local function ok(callback, result)
  if callback then
    callback(nil, result or {})
  end
end

--- Report an unsupported provider method as a non-retryable error.
---@param method string Name of the unsupported method.
---@param callback callback|nil Callback receiving `(err, nil)`.
---@return nil Nothing.
---@private
local function unavailable(method, callback)
  if callback then
    callback({
      code = 'method_not_found',
      message = 'noop provider does not implement ' .. method,
      retryable = false,
    }, nil)
  end
end

--- Create an inert provider with no process, transport or state to clean up.
--
-- The returned table tracks only a trivial `ready`/`disconnected`/`absent`
-- state and returns empty collections where the contract expects data.
---@return table Provider implementing the runtime contract.
function M.new()
  local state = 'ready'

  return {
    name = M.NAME,

    --- Report noop capabilities using the `strdl/1` envelope version.
    ---@param callback callback|nil Called with `(nil, info)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    hello = function(callback)
      ok(callback, {
        helper_version = 'noop',
        protocol_version = 'strdl/1',
        strudel_packages = {},
        chromium_version = 'not used',
        capabilities = { visual_sources = {}, layouts = {}, osc = false, midi = false, export = {} },
      })
    end,

    --- Decline audio consent without changing any state.
    ---@param _ any Unused consent options.
    ---@param callback callback|nil Called with `(nil, { granted = false, ... })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    consent = function(_, callback)
      ok(callback, { granted = false, scope = 'none', reason = 'noop provider' })
    end,

    --- Move the inert provider to `ready` and report an engine of `none`.
    ---@param _ any Unused connect options.
    ---@param callback callback|nil Called with `(nil, state)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    connect = function(_, callback)
      state = 'ready'
      ok(callback, { state = state, provider = M.NAME, engine = 'none' })
    end,

    --- Move the inert provider to `disconnected`.
    ---@param callback callback|nil Called with `(nil, state)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    disconnect = function(callback)
      state = 'disconnected'
      ok(callback, { state = state })
    end,

    --- Acknowledge evaluation as skipped without running any code.
    ---@param _source any Unused source code.
    ---@param _meta any Unused evaluation metadata.
    ---@param callback callback|nil Called with `(nil, { ok = true, skipped = true })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    evaluate = function(_source, _meta, callback)
      ok(callback, { ok = true, skipped = true, reason = 'noop provider', latency_ms = 0 })
    end,

    --- Acknowledge a stop request without doing anything.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    stop = function(callback) ok(callback) end,
    --- Acknowledge a pause request without doing anything.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    pause = function(callback) ok(callback) end,
    --- Acknowledge a hush request without doing anything.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    hush = function(callback) ok(callback) end,
    --- Accept a tempo value without changing state.
    ---@param _ any Unused tempo value.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    tempo = function(_, callback) ok(callback) end,
    --- Accept a mute value without changing state.
    ---@param _ any Unused mute state.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    mute = function(_, callback) ok(callback) end,
    --- Return an empty helper log list.
    ---@param callback callback|nil Called with `(nil, { entries = {} })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    logs = function(callback) ok(callback, { entries = {} }) end,

    --- Accept visual configuration without applying it.
    ---@param _ any Unused visual options.
    ---@param callback callback|nil Called with `(nil, { applied = {} })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    configure_visual = function(_, callback) ok(callback, { applied = {} }) end,
    --- Return an inert visual stream descriptor.
    ---@param opts table|nil Visual options; `source` and `window` are echoed.
    ---@param callback callback|nil Called with `(nil, descriptor)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    start_visual = function(opts, callback)
      ok(callback, { stream_id = (opts and opts.source or 'visual') .. '-noop', window = opts and opts.window })
    end,
    --- Acknowledge a visual stop without managing any streams.
    ---@param _ any Unused visual options.
    ---@param callback callback|nil Called with `(nil, { stopped = true })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    stop_visual = function(_, callback) ok(callback, { stopped = true }) end,
    --- Report an inert visibility state derived from `opts.visible`.
    ---@param opts table|nil Visibility options.
    ---@param callback callback|nil Called with `(nil, { visible = ... })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['visual.visibility'] = function(opts, callback)
      ok(callback, { visible = opts and opts.visible == true })
    end,
    --- Alias for `visual.visibility` using an identifier-friendly key.
    ---@param opts table|nil Visibility options.
    ---@param callback callback|nil Completion callback.
    ---@return nil Nothing; completion is delivered through `callback`.
    visual_visibility = function(opts, callback)
      ok(callback, { visible = opts and opts.visible == true })
    end,
    --- Report that no visual streams exist.
    ---@param _ any Unused visual options.
    ---@param callback callback|nil Called with `(nil, { streams = {} })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    visual_status = function(_, callback) ok(callback, { streams = {} }) end,
    --- Report that PNG snapshots are unavailable without a helper.
    ---@param _ any Unused snapshot options.
    ---@param callback callback|nil Called with a `method_not_found` error.
    ---@return nil Nothing; the error is delivered through `callback`.
    ['visual.snapshot'] = function(_, callback)
      if callback then
        callback({ code = 'method_not_found', message = 'noop provider has no PNG snapshot', retryable = false }, nil)
      end
    end,

    --- Report that WAV export is unavailable without a helper.
    ---@param _ any Unused export options.
    ---@param callback callback|nil Called with a `method_not_found` error.
    ---@return nil Nothing; the error is delivered through `callback`.
    ['export.wav'] = function(_, callback)
      unavailable('export.wav', callback)
    end,
    --- Report that PNG export is unavailable without a helper.
    ---@param _ any Unused export options.
    ---@param callback callback|nil Called with a `method_not_found` error.
    ---@return nil Nothing; the error is delivered through `callback`.
    ['export.png'] = function(_, callback)
      unavailable('export.png', callback)
    end,
    --- Report that JSONL event export is unavailable without a helper.
    ---@param _ any Unused export options.
    ---@param callback callback|nil Called with a `method_not_found` error.
    ---@return nil Nothing; the error is delivered through `callback`.
    ['export.events'] = function(_, callback)
      unavailable('export.events', callback)
    end,
    ['audio.preview'] = function(_, callback)
      unavailable('audio.preview', callback)
    end,
    --- Accept OSC configuration without opening an output port.
    ---@param _ any Unused configuration options.
    ---@param callback callback|nil Called with `(nil, { applied = { enable = false } })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['osc.configure'] = function(_, callback)
      ok(callback, { applied = { enable = false } })
    end,
    --- Accept MIDI configuration without opening an output port.
    ---@param _ any Unused configuration options.
    ---@param callback callback|nil Called with `(nil, { applied = { enable = false } })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['midi.configure'] = function(_, callback)
      ok(callback, { applied = { enable = false } })
    end,

    --- Report inert provider status without touching any process.
    ---@return table Snapshot with `provider`, `state` and `engine = 'none'`.
    status = function()
      return { provider = M.NAME, state = state, engine = 'none' }
    end,

    --- Return an unsubscribe closure for an event stream that never emits.
    ---@return callback No-op unsubscribe closure.
    subscribe_events = function()
      return function() end
    end,

    --- Move the inert provider to `absent`; no process needs terminating.
    ---@param callback callback|nil Called with `(nil, { state = 'absent' })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    quit = function(callback)
      state = 'absent'
      ok(callback, { state = state })
    end,
  }
end

return M
