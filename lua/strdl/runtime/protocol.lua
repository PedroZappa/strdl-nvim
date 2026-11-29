local M = {}

M.VERSION = 'strdl/1'

local empty_dict_meta = getmetatable(vim.empty_dict())

local function as_object(value)
  if type(value) ~= 'table' then
    return {}
  end
  return setmetatable(value, empty_dict_meta)
end

local function stop_timer(timer)
  if timer == nil then
    return
  end
  if type(timer) == 'number' then
    pcall(vim.fn.timer_stop, timer)
    return
  end
  if type(timer) == 'userdata' then
    if type(timer.stop) == 'function' then
      pcall(timer.stop, timer)
    end
    if type(timer.close) == 'function' then
      pcall(timer.close, timer)
    end
  end
end

local function protocol_error(code, message, retryable)
  return {
    code = code,
    message = message,
    retryable = retryable == true,
  }
end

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

function M.success(id, result)
  return {
    version = M.VERSION,
    id = id,
    ok = true,
    result = as_object(result),
  }
end

function M.failure(id, code, message, retryable)
  return {
    version = M.VERSION,
    id = id,
    ok = false,
    error = protocol_error(code, message, retryable),
  }
end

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

M.normalize_error = normalize_error

local Client = {}
Client.__index = Client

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

function Client:publish(event)
  for _, handler in ipairs(vim.deepcopy(self.subscribers)) do
    local ok, err = pcall(handler, event)
    if not ok and self.on_malformed then
      self.on_malformed('event handler failed: ' .. tostring(err))
    end
  end
end

function Client:receive(line)
  if self.closed then
    return
  end

  local message, err = M.decode(line)
  if not message then
    self:publish(M.event('protocol_error', { message = err.message, code = err.code }))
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

  if message.ok == true then
    callback.fn(nil, message.result or {})
  else
    callback.fn(normalize_error(message.error), nil)
  end
end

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
      entry.fn(protocol_error('timeout', 'request timed out: ' .. method, true), nil)
    end, self.timeout_ms)
  end

  local ok, write_err = pcall(self.transport.write, message)
  if not ok then
    self.pending[id] = nil
    if entry.timer then
      stop_timer(entry.timer)
      entry.timer = nil
    end
    entry.fn(protocol_error('transport_write_failed', tostring(write_err), false), nil)
    return nil
  end

  return id
end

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
    entry.fn(protocol_error(code, message, lost), nil)
  end

  if type(self.transport.close) == 'function' then
    pcall(self.transport.close)
  end
end

return M
