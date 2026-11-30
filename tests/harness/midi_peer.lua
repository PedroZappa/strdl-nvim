local M = {}

function M.new()
  local peer = { access_requests = {}, messages = {}, closed = 0 }

  function peer:request_access(options)
    self.access_requests[#self.access_requests + 1] = options or {}
    return true
  end

  function peer:send(message)
    self.messages[#self.messages + 1] = message
  end

  function peer:close()
    self.closed = self.closed + 1
  end

  function peer:reset()
    self.access_requests = {}
    self.messages = {}
    self.closed = 0
  end

  return peer
end

return M
