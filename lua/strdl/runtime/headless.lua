--- Hidden/headless runtime provider backed by the Node helper over stdio.
--
-- Launches `runtime-helper/index.mjs` as a Node process with no visible browser
-- window, speaks the `strdl/1` newline-delimited JSON protocol over stdin and
-- stdout, and relays helper events to session subscribers. The helper starts
-- lazily on the first request, can be detached with `disconnect` without being
-- killed, and is terminated only by `quit`/`close`.
---@module 'strdl.runtime.headless'

local M = {}

local config = require('strdl.config')
local ts = require('strdl.ts')
local protocol = require('strdl.runtime.protocol')
local notify = require('strdl.notify')

--- Provider name reported in status payloads and used as the registry key.
M.NAME = 'headless'

--- Deliver an event to subscribers without letting one handler abort the rest.
-- Each handler runs inside `pcall` over a deep copy of the handler list;
-- failures are reported as warnings through `strdl.notify`.
---@param handlers callback[] Event handlers invoked in registration order.
---@param event table Event envelope with `type` and `params` fields.
---@return nil Nothing; handlers receive the event.
---@private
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

--- Create a headless provider that has not yet started a helper process.
--
-- Returns a provider table whose methods queue protocol requests against a
-- lazily created client. `options.transport_factory` overrides helper startup
-- and `options.helper_path` overrides the bundled helper script; both are used
-- by deterministic tests. Engine configuration always sets `mode = 'hidden'`.
---@param options table|nil Provider options: `helper_path` string and
--   `transport_factory` function returning a transport.
---@return table Provider implementing the runtime contract.
---@throws Error when the helper script is missing or cannot be started.
function M.new(options)
  options = options or {}

  local cfg = config.get() or config.defaults()
  local handlers = {}
  local client = nil
  local process = nil
  local output_buffer = ''
  local closed = false
  local closing = false

  --- Build an internal event envelope from a kind and optional parameters.
  ---@param kind string Event type name such as `log` or `exit`.
  ---@param params table|nil Event parameters; defaults to an empty table.
  ---@return table Envelope with `type` and `params` fields.
  ---@private
  local function event(kind, params)
    return { type = kind, params = params or {} }
  end

  --- Maximum retained helper stdout bytes before an incomplete line is dropped.
  local MAX_OUTPUT_BUFFER = 8 * 1024 * 1024

  --- Buffer helper stdout and feed each complete line to the protocol client.
  -- Handles partial lines across callbacks and strips CRLF endings; incomplete
  -- trailing data is retained for the next call. Lines are ignored when no
  -- client exists; an oversized partial buffer is dropped with a warning.
  ---@param _ any Unused job id supplied by `vim.system`.
  ---@param data string|nil Stdout chunk, possibly containing several lines.
  ---@return nil Nothing; side effect is `client:receive(line)`.
  ---@private
  local function on_stdout(_, data)
    if not data then
      return
    end
    local chunk = tostring(data)
    if #output_buffer + #chunk > MAX_OUTPUT_BUFFER then
      output_buffer = ''
      publish(handlers, event('log', {
        level = 'warn',
        message = 'dropped oversized helper stdout chunk',
        data = { code = 'stdio_overflow', bytes = #chunk },
        session = cfg.runtime.default_session,
      }))
      return
    end
    output_buffer = output_buffer .. chunk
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
        local received, receive_err = pcall(client.receive, client, line)
        if not received then
          publish(handlers, event('log', {
            level = 'error',
            message = 'helper response handler failed: ' .. tostring(receive_err),
            data = { code = 'helper_response_failed' },
            session = cfg.runtime.default_session,
          }))
        end
      end
    end
  end

  --- Report helper stderr output as a warning `log` event.
  -- Empty chunks are ignored; non-empty chunks are published with the default
  -- session name so they reach the session's log history.
  ---@param _ any Unused job id supplied by `vim.system`.
  ---@param data string|nil Stderr chunk.
  ---@return nil Nothing; publishes a `log` event to subscribers.
  ---@private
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

  --- Handle helper exit by closing the client and announcing unexpected exits.
  -- Exits caused by an intentional shutdown are ignored. Otherwise the client
  -- is closed with `connection_lost`, process state is cleared and an `exit`
  -- event with the code and signal is published so the session can reconnect.
  ---@param obj table|nil `vim.system` result carrying `code` and `signal`.
  ---@return nil Nothing.
  ---@private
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

  --- Create the stdio transport used by the protocol client.
  -- Prefers `options.transport_factory`; otherwise verifies that the bundled
  -- helper exists and starts it with `vim.system`, wiring stdout, stderr and
  -- exit callbacks back into this provider.
  ---@return table Transport with `write(line)` and `close()` functions.
  ---@throws Error when the helper is missing or `vim.system` fails to start it.
  ---@private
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
      --- Write one newline-terminated protocol line to helper stdin.
      ---@param line string Encoded message without a trailing newline.
      ---@return nil Nothing.
      write = function(line)
        process:write(line .. '\n')
      end,
      --- Terminate the helper process, suppressing errors if it already exited.
      ---@return nil Nothing.
      close = function()
        pcall(process.kill, process, 15)
      end,
    }
  end

  --- Lazily create the protocol client and subscribe it to helper events.
  -- Reuses the existing client and refuses to recreate one after `shutdown`.
  -- On creation it starts the transport, wraps malformed-line reports as `log`
  -- events and forwards all protocol events to the provider's subscribers.
  ---@return table The active protocol client.
  ---@throws Error when called after the provider has been closed.
  ---@private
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
      --- Surface a malformed helper line as a warning `log` event.
      ---@param message string Description of the bad input from the protocol layer.
      ---@return nil Nothing; publishes a `log` event.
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

  --- Dispatch a protocol request, reporting lazy-start failures to the callback.
  -- Client creation happens inside `pcall`; failures become a non-retryable
  -- `provider_unavailable` error instead of propagating to callers. Successful
  -- calls rely on the client's own reply and timeout handling.
  ---@param method string Protocol method name.
  ---@param params table Parameters sent with the request.
  ---@param callback callback|nil Called as `(err, result)` when the helper replies.
  ---@return nil Nothing; the result is delivered through `callback`.
  ---@private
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

  --- Close the client and kill the helper, marking the provider closed.
  -- Suppresses exit events from the intentional kill, stops timers held by the
  -- client, resets the stdout buffer and reports an `absent` state.
  ---@param callback callback|nil Called as `(nil, { state = 'absent' })`.
  ---@return nil Nothing.
  ---@private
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

  --- Build the hidden-engine configuration sent in `hello` and `connect`.
  -- Forces `mode = 'hidden'` so Chromium never opens a visible window, and deep
  -- copies launch arguments so config changes cannot affect an in-flight request.
  ---@return table Engine plus audio and CDP settings for the helper.
  ---@private
  local function engine_config()
    return {
      mode = 'hidden',
      url = cfg.runtime.engine.url or false,
      chromium = cfg.runtime.engine.chromium or false,
      launch_args = vim.deepcopy(cfg.runtime.engine.launch_args or {}),
      cdp_port = cfg.runtime.engine.cdp_port,
      feed_strudel = cfg.runtime.engine.feed_strudel,
      soundfonts = {
        enable = cfg.runtime.engine.soundfonts.enable,
        dir = cfg.runtime.engine.soundfonts.dir or false,
      },
      max_polyphony = cfg.runtime.audio.max_polyphony,
      multi_channel_orbits = cfg.runtime.audio.multi_channel_orbits,
      audio_device_name = cfg.runtime.audio.audio_device_name or false,
      disable_worklets = cfg.runtime.audio.disable_worklets,
      sample_maps = cfg.runtime.network.sample_maps,
      websocket = cfg.runtime.network.websocket,
    }
  end

  --- Build the export, OSC and MIDI configuration sent to the helper.
  -- Deep copies each subsection so later config changes cannot affect a request.
  ---@return table Table with `export`, `osc` and `midi` subsections.
  ---@private
  local function io_config()
    return {
      export = vim.deepcopy(cfg.runtime.io.export or {}),
      osc = vim.deepcopy(cfg.runtime.io.osc or {}),
      midi = vim.deepcopy(cfg.runtime.io.midi or {}),
    }
  end

  local provider = {
    name = M.NAME,

    --- Query helper capabilities and versions with the `hello` handshake.
    ---@param callback callback|nil Called as `(err, info)` with handshake details.
    ---@return nil Nothing; completion is delivered through `callback`.
    hello = function(callback)
      request('hello', { engine = engine_config(), io = io_config() }, callback)
    end,

    --- Grant per-session audio consent on the helper when `autoplay` is true.
    ---@param opts table Consent options; `autoplay` must be boolean true to grant.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    consent = function(opts, callback)
      request('consent', { autoplay = opts.autoplay == true }, callback)
    end,

    --- Attach the transport to the helper after a successful handshake.
    -- Sends the provider name plus hidden-engine and I/O configuration; `opts`
    -- is accepted only for interface symmetry.
    ---@param opts table|nil Unused connect options.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    connect = function(opts, callback)
      opts = opts or {}
      request('connect', {
        provider = M.NAME,
        engine = engine_config(),
        io = io_config(),
      }, callback)
    end,

    --- Detach the transport without killing the helper process.
    -- With no client it reports `disconnected` immediately; otherwise it sends
    -- `disconnect` and leaves the process available for a later `connect`.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    disconnect = function(callback)
      if not client then
        if callback then
          callback(nil, { state = 'disconnected' })
        end
        return
      end
      request('disconnect', {}, callback)
    end,

    --- Send Strudel source and its metadata to the hidden engine.
    ---@param code string Source code to evaluate.
    ---@param meta table Buffer and range metadata attached to the request.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    evaluate = function(code, meta, callback)
      request('evaluate', { code = code, meta = meta }, callback)
    end,

    --- Ask the helper to stop the currently playing pattern.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    stop = function(callback)
      request('stop', {}, callback)
    end,

    --- Ask the helper to pause pattern playback.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    pause = function(callback)
      request('pause', {}, callback)
    end,

    --- Ask the helper to silence all sounds without changing transport state.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    hush = function(callback)
      request('hush', {}, callback)
    end,

    --- Set the helper's tempo in beats per minute.
    ---@param bpm number Beats per minute.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    tempo = function(bpm, callback)
      request('tempo', { bpm = bpm }, callback)
    end,

    --- Set the helper's mute state.
    ---@param state boolean True to mute, false to unmute.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    mute = function(state, callback)
      request('mute', { state = state }, callback)
    end,

    --- Explicit per-session permission for hidden-page getUserMedia capture.
    ---@param opts table Capture options; `grant` must be boolean true to grant.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    capture_consent = function(opts, callback)
      request('audio.capture_consent', { grant = opts.grant == true }, callback)
    end,

    --- Enumerate hidden Chromium audio output devices after capture consent.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    audio_devices = function(callback)
      request('audio.devices', {}, callback)
    end,

    --- Update one live slider value in the hidden page.
    ---@param id string Stable buffer-derived slider id.
    ---@param value number Finite slider value.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    set_slider = function(id, value, callback)
      request('slider.set', { id = id, value = value }, callback)
    end,

    --- Fetch recent helper log entries.
    ---@param callback callback|nil Called as `(err, result)` with an `entries` list.
    ---@return nil Nothing; completion is delivered through `callback`.
    logs = function(callback)
      request('logs', {}, callback)
    end,

    --- Forward visual configuration to the helper.
    ---@param opts table Visual source configuration.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    configure_visual = function(opts, callback)
      request('configure_visual', opts, callback)
    end,

    --- Start a visual source stream in the helper.
    ---@param opts table Source selection and layout options.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    start_visual = function(opts, callback)
      request('start_visual', opts, callback)
    end,

    --- Stop a visual source stream in the helper.
    ---@param opts table Source selection options.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    stop_visual = function(opts, callback)
      request('stop_visual', opts, callback)
    end,

    --- Show or hide a visual source stream in the helper.
    ---@param opts table Visibility options: `source`, `visible` and `window`.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['visual.visibility'] = function(opts, callback)
      request('visual.visibility', opts, callback)
    end,

    --- Alias for `visual.visibility` using an identifier-friendly key.
    ---@param opts table Visibility options.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    visual_visibility = function(opts, callback)
      request('visual.visibility', opts, callback)
    end,

    --- Query active visual streams from the helper.
    ---@param _ any Unused argument kept for interface symmetry.
    ---@param callback callback|nil Called as `(err, result)` with a `streams` list.
    ---@return nil Nothing; completion is delivered through `callback`.
    visual_status = function(_, callback)
      request('visual_status', {}, callback)
    end,

    --- Capture a PNG snapshot of a visual window through the helper.
    ---@param opts table Capture options including the target window.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['visual.snapshot'] = function(opts, callback)
      request('visual.snapshot', opts, callback)
    end,

    --- Export the current pattern to a WAV file via the helper.
    ---@param opts table Export options including the destination path.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['export.wav'] = function(opts, callback)
      request('export.wav', opts, callback)
    end,

    --- Export the current visuals to a PNG file via the helper.
    ---@param opts table Export options including the destination path.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['export.png'] = function(opts, callback)
      request('export.png', opts, callback)
    end,

    --- Export pattern events as JSON Lines via the helper.
    ---@param opts table Export options including the destination path.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['export.events'] = function(opts, callback)
      request('export.events', opts, callback)
    end,

    --- Play a local WAV preview through the helper after consent is granted.
    ---@param opts table Preview options including the confined WAV path.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['audio.preview'] = function(opts, callback)
      request('audio.preview', opts, callback)
    end,

    --- Configure OSC output on the helper.
    ---@param opts table OSC `enable`, `host` and `port` options.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['osc.configure'] = function(opts, callback)
      request('osc.configure', opts, callback)
    end,

    --- Configure MIDI output on the helper.
    ---@param opts table MIDI `enable` option.
    ---@param callback callback|nil Called as `(err, result)`.
    ---@return nil Nothing; completion is delivered through `callback`.
    ['midi.configure'] = function(opts, callback)
      request('midi.configure', opts, callback)
    end,

    --- Report local provider state without contacting the helper.
    ---@return table Snapshot with `provider`, `client`, `process`, `closed` and
    --   `helper` fields.
    status = function()
      return {
        provider = M.NAME,
        client = client ~= nil,
        process = process ~= nil,
        closed = closed,
        helper = options.helper_path or vim.fs.joinpath(ts.plugin_root(), 'runtime-helper', 'index.mjs'),
      }
    end,

    --- Register a helper-event subscriber and return an idempotent unsubscribe.
    ---@param handler callback Callback receiving an event table.
    ---@return callback Unsubscribe closure; calling it twice is a no-op.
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

    --- Request helper shutdown, then close the provider regardless of errors.
    -- Sends `quit` when a client exists and always calls `shutdown`, which kills
    -- the process and marks the provider permanently closed.
    ---@param callback callback|nil Called as `(err, { state = 'absent' })`.
    ---@return nil Nothing; completion is delivered through `callback`.
    quit = function(callback)
      if not client then
        shutdown(callback)
        return
      end
      request('quit', {}, function()
        shutdown(callback)
      end)
    end,

    --- Alias for `shutdown`, used by session cleanup paths.
    close = shutdown,
  }

  return provider
end

return M
