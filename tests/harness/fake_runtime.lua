--- Fake hidden helper and stdio transport for runtime protocol tests.
--
-- Implements the client/helper side of the `strdl/1` envelope contract from
-- `docs/PLUGIN_SKELETON.md` and `lua/strdl/runtime/protocol.lua`: a transport
-- that captures decoded requests and delivers encoded success, failure and
-- event envelopes back to the client. A configurable `auto_responder` can
-- answer requests automatically so tests simulate hello/connect/consent/
-- evaluate replies without a real Node helper or Chromium.
---@module 'tests.harness.fake_runtime'

local M = {}

local protocol = require('strdl.runtime.protocol')

--- Create a fake helper together with its in-memory transport.
---@param options table|nil Options; `auto_responder` is an optional
--   `function(envelope, helper)` returning a result table or an error table.
---@return table Helper exposing `transport`, `requests`, `close_count`,
--   `auto_responder` and the helper methods documented below.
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

  --- Register the callback that receives encoded response lines.
  ---@param handler callback Invoked with each line delivered by the helper.
  ---@note Replaces any previously registered handler.
  function transport.on_line(handler)
    deliver = handler
  end

  --- Capture one client request line and optionally auto-respond to it.
  --
  -- Decodes the `strdl/1` envelope, appends a request record with `id`,
  -- `method`, `params` and the raw `line`, then consults `auto_responder`. An
  -- error result is delivered as a failure envelope, a non-nil result as a
  -- success envelope and a nil result sends no response.
  ---@param line string Encoded request envelope.
  ---@throws Error when the line is not a valid protocol envelope.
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

  --- Record a transport close and increment the helper's close counter.
  ---@note Marks the fake transport closed; no real process is killed.
  function transport.close()
    closed = true
    helper.close_count = helper.close_count + 1
  end

  --- Report whether the transport has been closed.
  ---@return boolean True after `transport.close()` ran at least once.
  function helper:is_closed()
    return closed
  end

  --- Encode and deliver an envelope to the registered client line handler.
  ---@param envelope table `strdl/1` response or event envelope.
  ---@throws Error when no client handler is registered or encoding fails.
  function helper:deliver(envelope)
    if not deliver then
      error('fake helper has no connected client', 2)
    end
    local line, err = protocol.encode(envelope)
    if not line then
      err = assert(err, 'err is available')
      error(err.message, 2)
    end
    deliver(line)
  end

  --- Deliver a success response for a captured request id.
  ---@param id number Request identifier echoed from the client request.
  ---@param result table JSON-serialisable success payload.
  function helper:respond(id, result)
    self:deliver(protocol.success(id, result))
  end

  --- Deliver a failure response for a captured request id.
  ---@param id number Request identifier echoed from the client request.
  ---@param code string Machine-readable error code.
  ---@param message string Human-readable error text.
  ---@param retryable boolean|nil Whether the caller may retry the request.
  function helper:fail(id, code, message, retryable)
    self:deliver(protocol.failure(id, code, message, retryable))
  end

  --- Deliver a server-pushed event envelope.
  ---@param name string Event name, for example `visual_image` or a status event.
  ---@param params table Event payload.
  function helper:event(name, params)
    self:deliver(protocol.event(name, params))
  end

  --- Find the first captured request with a given method.
  ---@param method string Method name to search for.
  ---@return table|nil First matching request record, or nil.
  function helper:find(method)
    for _, request in ipairs(self.requests) do
      if request.method == method then
        return request
      end
    end
    return nil
  end

  --- Find the most recent captured request, optionally filtered by method.
  ---@param method string|nil Method name; nil returns the newest request of
  --   any method.
  ---@return table|nil Newest matching request record, or nil.
  function helper:last(method)
    for i = #self.requests, 1, -1 do
      if method == nil or self.requests[i].method == method then
        return self.requests[i]
      end
    end
    return nil
  end

  --- Count captured requests, optionally filtered by method.
  ---@param method string|nil Method name; nil counts all requests.
  ---@return number Number of matching requests.
  function helper:count(method)
    local count = 0
    for _, request in ipairs(self.requests) do
      if method == nil or request.method == method then
        count = count + 1
      end
    end
    return count
  end

  --- List the methods of all captured requests in arrival order.
  ---@return string[] Method names, including duplicates.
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
