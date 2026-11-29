local M = {}

local protocol = require('strdl.runtime.protocol')

function M.new(options)
  options = options or {}

  local transport = {}
  local deliver = nil
  local closed = false

  local helper = {
    transport = transport,
    requests = {},
    close_count = 0,
    auto_responder = options.auto_responder,
  }

  function transport.on_line(handler)
    deliver = handler
  end

  function transport.write(line)
    local envelope = assert(protocol.decode(line))
    helper.requests[#helper.requests + 1] = {
      id = envelope.id,
      method = envelope.method,
      params = envelope.params or {},
      line = line,
    }

    if helper.auto_responder then
      local result, err = helper.auto_responder(envelope, helper)
      if err then
        helper:fail(envelope.id, err.code or 'fake_error', err.message or 'fake error', err.retryable)
      elseif result ~= nil then
        helper:respond(envelope.id, result)
      end
    end
  end

  function transport.close()
    closed = true
    helper.close_count = helper.close_count + 1
  end

  function helper:is_closed()
    return closed
  end

  function helper:deliver(envelope)
    if not deliver then
      error('fake helper has no connected client', 2)
    end
    local line, err = protocol.encode(envelope)
    if not line then
      error(err.message, 2)
    end
    deliver(line)
  end

  function helper:respond(id, result)
    self:deliver(protocol.success(id, result))
  end

  function helper:fail(id, code, message, retryable)
    self:deliver(protocol.failure(id, code, message, retryable))
  end

  function helper:event(name, params)
    self:deliver(protocol.event(name, params))
  end

  function helper:find(method)
    for _, request in ipairs(self.requests) do
      if request.method == method then
        return request
      end
    end
    return nil
  end

  function helper:last(method)
    for i = #self.requests, 1, -1 do
      if method == nil or self.requests[i].method == method then
        return self.requests[i]
      end
    end
    return nil
  end

  function helper:count(method)
    local count = 0
    for _, request in ipairs(self.requests) do
      if method == nil or request.method == method then
        count = count + 1
      end
    end
    return count
  end

  function helper:methods()
    local methods = {}
    for _, request in ipairs(self.requests) do
      methods[#methods + 1] = request.method
    end
    return methods
  end

  return helper
end

return M
