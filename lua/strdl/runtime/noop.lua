local M = {}

M.NAME = 'noop'

local function ok(callback, result)
  if callback then
    callback(nil, result or {})
  end
end

local function unavailable(method, callback)
  if callback then
    callback({
      code = 'method_not_found',
      message = 'noop provider does not implement ' .. method,
      retryable = false,
    }, nil)
  end
end

function M.new()
  local state = 'ready'

  return {
    name = M.NAME,

    hello = function(callback)
      ok(callback, {
        helper_version = 'noop',
        protocol_version = 'strdl/1',
        strudel_packages = {},
        chromium_version = 'not used',
        capabilities = { visual_sources = {}, layouts = {}, osc = false, midi = false, export = {} },
      })
    end,

    consent = function(_, callback)
      ok(callback, { granted = false, scope = 'none', reason = 'noop provider' })
    end,

    connect = function(_, callback)
      state = 'ready'
      ok(callback, { state = state, provider = M.NAME, engine = 'none' })
    end,

    disconnect = function(callback)
      state = 'disconnected'
      ok(callback, { state = state })
    end,

    evaluate = function(_, _, callback)
      ok(callback, { ok = true, skipped = true, reason = 'noop provider', latency_ms = 0 })
    end,

    stop = function(callback) ok(callback) end,
    pause = function(callback) ok(callback) end,
    hush = function(callback) ok(callback) end,
    tempo = function(_, callback) ok(callback) end,
    mute = function(_, callback) ok(callback) end,
    logs = function(callback) ok(callback, { entries = {} }) end,

    configure_visual = function(_, callback) ok(callback, { applied = {} }) end,
    start_visual = function(opts, callback)
      ok(callback, { stream_id = (opts and opts.source or 'visual') .. '-noop', window = opts and opts.window })
    end,
    stop_visual = function(_, callback) ok(callback, { stopped = true }) end,
    ['visual.visibility'] = function(opts, callback)
      ok(callback, { visible = opts and opts.visible == true })
    end,
    visual_visibility = function(opts, callback)
      ok(callback, { visible = opts and opts.visible == true })
    end,
    visual_status = function(_, callback) ok(callback, { streams = {} }) end,
    ['visual.snapshot'] = function(_, callback)
      if callback then
        callback({ code = 'method_not_found', message = 'noop provider has no PNG snapshot', retryable = false }, nil)
      end
    end,

    ['export.wav'] = function(_, callback)
      unavailable('export.wav', callback)
    end,
    ['export.png'] = function(_, callback)
      unavailable('export.png', callback)
    end,
    ['export.events'] = function(_, callback)
      unavailable('export.events', callback)
    end,
    ['osc.configure'] = function(_, callback)
      ok(callback, { applied = { enable = false } })
    end,
    ['midi.configure'] = function(_, callback)
      ok(callback, { applied = { enable = false } })
    end,

    status = function()
      return { provider = M.NAME, state = state, engine = 'none' }
    end,

    subscribe_events = function()
      return function() end
    end,

    quit = function(callback)
      state = 'absent'
      ok(callback, { state = state })
    end,
  }
end

return M
