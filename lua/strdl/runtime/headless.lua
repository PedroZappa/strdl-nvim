local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')
local protocol = require('strdl.runtime.protocol')
local notify = require('strdl.notify')

M.NAME = 'headless'

local function publish(handlers, event)
  for _, handler in ipairs(vim.deepcopy(handlers)) do
    local ok, err = pcall(handler, event)
    if not ok then
      notify.safe('strdl runtime event handler failed: ' .. tostring(err), vim.log.levels.WARN, {
        title = 'strdl.nvim',
      })
    end
  end
end

function M.new(options)
  options = options or {}

  local cfg = config.get() or config.defaults()
  local handlers = {}
  local client = nil
  local process = nil
  local output_buffer = ''
  local closed = false
  local closing = false

  local function event(kind, params)
    return { type = kind, params = params or {} }
  end

  local function on_stdout(_, data)
    if not data then
      return
    end
    output_buffer = output_buffer .. tostring(data)
    while true do
      local newline = output_buffer:find('\n', 1, true)
      if not newline then
        break
      end
      local line = output_buffer:sub(1, newline - 1)
      output_buffer = output_buffer:sub(newline + 1)
      if line:sub(-1) == '\r' then
        line = line:sub(1, -2)
      end
      if line ~= '' and client then
        client:receive(line)
      end
    end
  end

  local function on_stderr(_, data)
    if data and data ~= '' then
      publish(handlers, event('log', {
        level = 'warn',
        message = 'runtime helper stderr: ' .. tostring(data),
        data = nil,
        session = cfg.runtime.default_session,
      }))
    end
  end

  local function on_exit(obj)
    if closing then
      return
    end

    local owned = process ~= nil
    if client then
      client:close('connection_lost')
      client = nil
    end
    process = nil
    output_buffer = ''
    if owned then
      publish(handlers, event('exit', {
        code = obj and obj.code or nil,
        signal = obj and obj.signal or nil,
        expected = false,
      }))
    end
  end

  local function create_transport()
    if options.transport_factory then
      return options.transport_factory({
        timeout_ms = cfg.runtime.timeout_ms,
      })
    end

    local helper = options.helper_path
      or vim.fs.joinpath(ts.plugin_root(), 'runtime-helper', 'index.mjs')
    if vim.fn.filereadable(helper) ~= 1 then
      error('runtime helper is missing: ' .. helper, 0)
    end

    local ok, handle = pcall(vim.system, { 'node', helper }, {
      stdin = true,
      stdout = on_stdout,
      stderr = on_stderr,
      on_exit = on_exit,
    })
    if not ok then
      error('could not start runtime helper: ' .. tostring(handle), 0)
    end
    process = handle

    return {
      write = function(line)
        process:write(line .. '\n')
      end,
      close = function()
        pcall(process.kill, process, 15)
      end,
    }
  end

  local function ensure_client()
    if client then
      return client
    end
    if closed then
      error('headless runtime provider is closed', 0)
    end

    local transport = create_transport()
    client = protocol.new_client(transport, {
      timeout_ms = cfg.runtime.timeout_ms,
      on_malformed = function(message)
        publish(handlers, event('log', {
          level = 'warn',
          message = message,
          data = nil,
          session = cfg.runtime.default_session,
        }))
      end,
    })
    client:subscribe(function(protocol_event)
      local params = protocol_event.params or {}
      if protocol_event.type == 'log' then
        publish(handlers, event('log', params))
      elseif protocol_event.type == 'eval_error' then
        publish(handlers, event('eval_error', params))
      else
        publish(handlers, event(protocol_event.type, params))
      end
    end)
    return client
  end

  local function request(method, params, callback)
    local ok, active = pcall(ensure_client)
    if not ok then
      if callback then
        callback({ code = 'provider_unavailable', message = tostring(active), retryable = false }, nil)
      end
      return
    end
    active:request(method, params, callback)
  end

  local function shutdown(callback)
    closing = true
    if client then
      client:close()
      client = nil
    end
    if process then
      pcall(process.kill, process, 15)
      process = nil
    end
    closed = true
    output_buffer = ''
    if callback then
      callback(nil, { state = 'absent' })
    end
  end

  local function engine_config()
    return {
      mode = 'hidden',
      url = cfg.runtime.engine.url or false,
      chromium = cfg.runtime.engine.chromium or false,
      launch_args = vim.deepcopy(cfg.runtime.engine.launch_args or {}),
      cdp_port = cfg.runtime.engine.cdp_port,
      max_polyphony = cfg.runtime.audio.max_polyphony,
      multi_channel_orbits = cfg.runtime.audio.multi_channel_orbits,
      audio_device_name = cfg.runtime.audio.audio_device_name or false,
      disable_worklets = cfg.runtime.audio.disable_worklets,
    }
  end

  local function io_config()
    return {
      export = vim.deepcopy(cfg.runtime.io.export or {}),
      osc = vim.deepcopy(cfg.runtime.io.osc or {}),
      midi = vim.deepcopy(cfg.runtime.io.midi or {}),
    }
  end

  local provider = {
    name = M.NAME,

    hello = function(callback)
      request('hello', { engine = engine_config(), io = io_config() }, callback)
    end,

    consent = function(opts, callback)
      request('consent', { autoplay = opts.autoplay == true }, callback)
    end,

    connect = function(opts, callback)
      opts = opts or {}
      request('connect', {
        provider = M.NAME,
        engine = engine_config(),
        io = io_config(),
      }, callback)
    end,

    disconnect = function(callback)
      if not client then
        if callback then
          callback(nil, { state = 'disconnected' })
        end
        return
      end
      request('disconnect', {}, callback)
    end,

    evaluate = function(code, meta, callback)
      request('evaluate', { code = code, meta = meta }, callback)
    end,

    stop = function(callback)
      request('stop', {}, callback)
    end,

    pause = function(callback)
      request('pause', {}, callback)
    end,

    hush = function(callback)
      request('hush', {}, callback)
    end,

    tempo = function(bpm, callback)
      request('tempo', { bpm = bpm }, callback)
    end,

    mute = function(state, callback)
      request('mute', { state = state }, callback)
    end,

    logs = function(callback)
      request('logs', {}, callback)
    end,

    configure_visual = function(opts, callback)
      request('configure_visual', opts, callback)
    end,

    start_visual = function(opts, callback)
      request('start_visual', opts, callback)
    end,

    stop_visual = function(opts, callback)
      request('stop_visual', opts, callback)
    end,

    ['visual.visibility'] = function(opts, callback)
      request('visual.visibility', opts, callback)
    end,

    visual_visibility = function(opts, callback)
      request('visual.visibility', opts, callback)
    end,

    visual_status = function(_, callback)
      request('visual_status', {}, callback)
    end,

    ['visual.snapshot'] = function(opts, callback)
      request('visual.snapshot', opts, callback)
    end,

    ['export.wav'] = function(opts, callback)
      request('export.wav', opts, callback)
    end,

    ['export.png'] = function(opts, callback)
      request('export.png', opts, callback)
    end,

    ['export.events'] = function(opts, callback)
      request('export.events', opts, callback)
    end,

    ['osc.configure'] = function(opts, callback)
      request('osc.configure', opts, callback)
    end,

    ['midi.configure'] = function(opts, callback)
      request('midi.configure', opts, callback)
    end,

    status = function()
      return {
        provider = M.NAME,
        client = client ~= nil,
        process = process ~= nil,
        closed = closed,
        helper = options.helper_path or vim.fs.joinpath(ts.plugin_root(), 'runtime-helper', 'index.mjs'),
      }
    end,

    subscribe_events = function(handler)
      handlers[#handlers + 1] = handler
      local active = true
      return function()
        if not active then
          return
        end
        active = false
        for i, candidate in ipairs(handlers) do
          if candidate == handler then
            table.remove(handlers, i)
            break
          end
        end
      end
    end,

    quit = function(callback)
      if not client then
        shutdown(callback)
        return
      end
      request('quit', {}, function()
        shutdown(callback)
      end)
    end,

    close = shutdown,
  }

  return provider
end

return M
