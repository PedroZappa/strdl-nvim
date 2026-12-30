--- Wire protocol for the strdl.nvim <-> hidden-helper channel.
--
-- Envelopes carry `version = 'strdl/1'` and are newline-delimited JSON. The
-- module builds request, response and event envelopes, validates and decodes
-- helper lines, and provides a `Client` that correlates replies by id, enforces
-- optional timeouts and publishes unsolicited helper events.
---@module 'strdl.runtime.protocol'

local M = {}

--- Envelope version every message must carry; unknown versions are rejected.
M.VERSION = 'strdl/1'

--- Metatable that makes empty tables encode as JSON objects rather than arrays.
local empty_dict_meta = getmetatable(vim.empty_dict())

--- Coerce a value into a table that encodes as a JSON object.
-- Non-tables become an empty object; tables reuse `vim.empty_dict`'s metatable.
---@param value any Candidate payload for a `params` or `result` field.
---@return table Value suitable for JSON envelope fields.
---@private
local function as_object(value)
  if type(value) ~= 'table' then
    return {}
  end
  return setmetatable(value, empty_dict_meta)
end

--- Userdata timer handle with optional cleanup methods.
---@class strdl.TimerHandle
---@field stop? fun(handle: strdl.TimerHandle)
---@field close? fun(handle: strdl.TimerHandle)

--- Stop and optionally close a timer without raising on stale handles.
-- Accepts numeric `vim.fn.timer_*` ids and userdata timers with `stop`/`close`.
---@param timer number|userdata|nil Timer handle, or nil for a no-op.
---@return nil Nothing.
---@private
local function stop_timer(timer)
  if timer == nil then
    return
  end
  if type(timer) == 'number' then
    pcall(vim.fn.timer_stop, timer)
    return
  end
  if type(timer) == 'userdata' then
    local handle = timer ---@type strdl.TimerHandle
    if type(handle.stop) == 'function' then
      pcall(handle.stop, handle)
    end
    if type(handle.close) == 'function' then
      pcall(handle.close, handle)
    end
  end
end

--- Build the standard protocol error table.
---@param code string Machine-readable error code.
---@param message string Human-readable description.
---@param retryable boolean|nil Whether the caller may retry; defaults to false.
---@return table Error with `code`, `message` and `retryable` fields.
---@private
local function protocol_error(code, message, retryable)
  return {
    code = code,
    message = message,
    retryable = retryable == true,
  }
end

--- Build a request envelope for the helper.
---@param id number Request identifier; must be a number.
---@param method string Non-empty protocol method name.
---@param params table|nil JSON-serialisable parameters.
---@return table Envelope with `version`, `id`, `method` and `params`.
---@throws Error when `id` is not a number or `method` is empty.
function M.request(id, method, params)
  if type(id) ~= 'number' then
    error('protocol request id must be a number', 2)
  end
  if type(method) ~= 'string' or method == '' then
    error('protocol request method must be a non-empty string', 2)
  end
  return {
    version = M.VERSION,
    id = id,
    method = method,
    params = as_object(params),
  }
end

--- Build a successful response envelope.
---@param id number Identifier of the request being answered.
---@param result any|nil Result payload; tables encode as JSON objects.
---@return table Envelope with `version`, `id`, `ok = true` and `result`.
function M.success(id, result)
  return {
    version = M.VERSION,
    id = id,
    ok = true,
    result = as_object(result),
  }
end

--- Build a failed response envelope.
---@param id number Identifier of the request being answered.
---@param code string Machine-readable error code.
---@param message string Human-readable error description.
---@param retryable boolean|nil Whether the caller may retry; defaults to false.
---@return table Envelope with `ok = false` and a normalised `error` field.
function M.failure(id, code, message, retryable)
  return {
    version = M.VERSION,
    id = id,
    ok = false,
    error = protocol_error(code, message, retryable),
  }
end

--- Build an event envelope from the helper or the editor side.
---@param name string Non-empty event name.
---@param params table|nil Event parameters.
---@return table Envelope with `version`, `event` and `params`.
---@throws Error when `name` is not a non-empty string.
function M.event(name, params)
  if type(name) ~= 'string' or name == '' then
    error('protocol event name must be a non-empty string', 2)
  end
  return {
    version = M.VERSION,
    event = name,
    params = as_object(params),
  }
end

--- Encode an envelope as a single newline-free JSON line.
---@param message table Envelope to encode.
---@return string|nil Encoded line, or nil on failure.
---@return table|nil `encode_failed` error when the first return is nil.
---@note A newline in the encoding is rejected so stdio framing stays unambiguous.
function M.encode(message)
  local ok, encoded = pcall(vim.json.encode, message)
  if not ok then
    return nil, protocol_error('encode_failed', tostring(encoded), false)
  end
  if encoded:find('\n', 1, true) then
    return nil, protocol_error('encode_failed', 'encoded message contains a newline', false)
  end
  return encoded
end

--- Decode and validate one JSON line received from the helper.
---@param line string Non-empty JSON line.
---@return table|nil Decoded envelope, or nil on failure.
---@return table|nil `malformed_message` or `protocol_version_mismatch` error
--   when the first return is nil.
function M.decode(line)
  if type(line) ~= 'string' or line == '' then
    return nil, protocol_error('malformed_message', 'expected a non-empty JSON line', false)
  end
  local ok, value = pcall(vim.json.decode, line)
  if not ok or type(value) ~= 'table' then
    return nil, protocol_error('malformed_message', 'expected a JSON object', false)
  end
  if value.version ~= M.VERSION then
    return nil, protocol_error('protocol_version_mismatch', 'Expected ' .. M.VERSION .. '.', false)
  end
  return value
end

--- Coerce a decoded error field into the standard error shape.
-- Accepts a raw string or a table with `code`, `message` and `retryable` fields.
---@param value string|table|nil Decoded error payload.
---@return table Normalised error with a default `protocol_error` code.
---@private
local function normalize_error(value)
  if type(value) == 'string' then
    return protocol_error('protocol_error', value, false)
  end
  if type(value) ~= 'table' then
    return protocol_error('protocol_error', 'unknown protocol error', false)
  end
  return protocol_error(
    value.code or 'protocol_error',
    value.message or 'unknown protocol error',
    value.retryable == true
  )
end

--- Public alias for `normalize_error`, used by callers decoding helper errors.
M.normalize_error = normalize_error

--- Client metatable; instances are created by `M.new_client`.
local Client = {}
Client.__index = Client

--- Create a protocol client over a line-oriented transport.
--
-- Registers `transport.on_line` when available so incoming lines are routed to
-- `Client:receive`. The transport must provide `write(line)`; `close()` and
-- `on_line(fn)` are optional.
---@param transport table Transport with `write(line)` plus optional `on_line` and `close`.
---@param opts table|nil Options: `timeout_ms` number and `on_malformed` callback.
---@return table A new `Client` instance.
---@throws Error when `transport.write` is missing.
function M.new_client(transport, opts)
  if type(transport) ~= 'table' or type(transport.write) ~= 'function' then
    error('protocol client requires a transport with write(line)', 2)
  end
  opts = opts or {}

  local client = setmetatable({
    transport = transport,
    next_id = 1,
    pending = {},
    subscribers = {},
    timeout_ms = opts.timeout_ms or 0,
    closed = false,
    on_malformed = opts.on_malformed,
  }, Client)

  if type(transport.on_line) == 'function' then
    transport.on_line(function(line)
      client:receive(line)
    end)
  end

  return client
end

--- Register a protocol-event subscriber and return an idempotent unsubscribe.
---@param self table The client instance.
---@param handler callback Callback receiving a normalised event table.
---@return callback Unsubscribe closure; repeated calls are no-ops.
---@throws Error when `handler` is not a function.
function Client:subscribe(handler)
  if type(handler) ~= 'function' then
    error('event handler must be a function', 2)
  end
  self.subscribers[#self.subscribers + 1] = handler
  local active = true
  return function()
    if not active then
      return
    end
    active = false
    for i, candidate in ipairs(self.subscribers) do
      if candidate == handler then
        table.remove(self.subscribers, i)
        break
      end
    end
  end
end

--- Report a failing protocol callback without aborting transport processing.
---
--- Uses `on_malformed` when configured (so headless sessions log a `StrdlLog`
--- entry) and falls back to a non-modal warning for bare `Client` instances.
---@param client table The protocol client.
---@param err any Error raised by a request callback.
---@return nil Nothing; the failure is reported as a side effect.
---@private
local function report_callback_error(client, err)
  local message = 'protocol callback failed: ' .. tostring(err)
  if type(client.on_malformed) == 'function' then
    client.on_malformed(message)
  else
    require('strdl.notify').warn(message)
  end
end

--- Deliver an event to all subscribers, reporting handler failures.
---@param self table The client instance.
---@param event table Event delivered to each subscriber.
---@return nil Nothing; handler errors are forwarded to `on_malformed` if set.
---@private
function Client:publish(event)
  for _, handler in ipairs(vim.deepcopy(self.subscribers)) do
    local ok, err = pcall(handler, event)
    if not ok and self.on_malformed then
      self.on_malformed('event handler failed: ' .. tostring(err))
    end
  end
end

--- Process one raw line: publish an event or settle a pending request.
-- Malformed lines and replies with unknown ids become `protocol_error` events.
-- A request's timeout timer is stopped before its callback is invoked.
---@param self table The client instance.
---@param line string Raw JSON line from the helper.
---@return nil Nothing; side effects are callbacks and published events.
function Client:receive(line)
  if self.closed then
    return
  end

  local message, err = M.decode(line)
  if not message then
    local reason = err or {}
    self:publish(M.event('protocol_error', { message = reason.message, code = reason.code }))
    return
  end

  if message.event then
    self:publish({
      type = message.event,
      version = message.version,
      params = message.params or {},
    })
    return
  end

  local callback = self.pending[message.id]
  if not callback then
    self:publish(M.event('protocol_error', {
      message = 'response for unknown request id ' .. tostring(message.id),
      code = 'unknown_request_id',
    }))
    return
  end
  self.pending[message.id] = nil
  if callback.timer then
    stop_timer(callback.timer)
    callback.timer = nil
  end

  local ok, cb_err
  if message.ok == true then
    ok, cb_err = pcall(callback.fn, nil, message.result or {})
  else
    ok, cb_err = pcall(callback.fn, normalize_error(message.error), nil)
  end
  if not ok then
    report_callback_error(self, cb_err)
  end
end

--- Encode and send a request, tracking it for a reply or timeout.
-- Ids are allocated monotonically. When `timeout_ms > 0`, a retryable `timeout`
-- error is delivered if no reply arrives in time. Write failures drop the
-- pending entry and report `transport_write_failed`.
---@param self table The client instance.
---@param method string Protocol method name.
---@param params table|nil Request parameters.
---@param callback callback|nil Called as `(err, result)` on reply, timeout or error.
---@return number|nil Request id when sent, or nil when closed, on encode failure
--   or on a transport write failure.
function Client:request(method, params, callback)
  if self.closed then
    if callback then
      callback(protocol_error('transport_closed', 'protocol client is closed', false), nil)
    end
    return nil
  end

  local id = self.next_id
  self.next_id = id + 1
  local message, err = M.encode(M.request(id, method, params))
  if not message then
    if callback then
      callback(err, nil)
    end
    return nil
  end

  local entry = { fn = callback or function() end }
  self.pending[id] = entry

  if self.timeout_ms > 0 then
    entry.timer = vim.defer_fn(function()
      if self.pending[id] ~= entry then
        return
      end
      self.pending[id] = nil
      entry.timer = nil
      local ok, cb_err = pcall(entry.fn, protocol_error('timeout', 'request timed out: ' .. method, true), nil)
      if not ok then
        report_callback_error(self, cb_err)
      end
    end, self.timeout_ms)
  end

  local ok, write_err = pcall(self.transport.write, message)
  if not ok then
    self.pending[id] = nil
    if entry.timer then
      stop_timer(entry.timer)
      entry.timer = nil
    end
    local ok, cb_err = pcall(entry.fn,
      protocol_error('transport_write_failed', tostring(write_err), false), nil)
    if not ok then
      report_callback_error(self, cb_err)
    end
    return nil
  end

  return id
end

--- Close the client, fail every pending request and close the transport.
-- A reason of `'connection_lost'` yields retryable `connection_lost` errors;
-- any other reason yields non-retryable `transport_closed` errors. Closing is
-- idempotent and always invokes pending callbacks.
---@param self table The client instance.
---@param reason string|nil Optional reason; `'connection_lost'` is special.
---@return nil Nothing.
function Client:close(reason)
  if self.closed then
    return
  end
  self.closed = true

  local lost = reason == 'connection_lost'
  local code = lost and 'connection_lost' or 'transport_closed'
  local message = lost and 'helper transport closed unexpectedly' or 'protocol client is closed'

  local pending = self.pending
  self.pending = {}
  for _, entry in pairs(pending) do
    if entry.timer then
      stop_timer(entry.timer)
      entry.timer = nil
    end
    local ok, cb_err = pcall(entry.fn, protocol_error(code, message, lost), nil)
    if not ok then
      report_callback_error(self, cb_err)
    end
  end

  if type(self.transport.close) == 'function' then
    pcall(self.transport.close)
  end
end

return M
