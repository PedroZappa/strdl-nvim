--- Fake WebMIDI peer for MIDI output configuration tests.
--
-- Mirrors the opt-in MIDI output surface of the runtime protocol from
-- `docs/PLUGIN_SKELETON.md`: access requests, message sends and close calls are
-- recorded in memory so tests can assert that MIDI peers behave correctly
-- without real device I/O. `reset` clears all recorded state for reuse.
---@module 'tests.harness.midi_peer'

local M = {}

--- Create a fresh recording MIDI peer.
---@return table Peer with `access_requests`, `messages`, `closed` and the
--   `request_access`, `send`, `close` and `reset` methods.
function M.new()
  local peer = { access_requests = {}, messages = {}, closed = 0 }

  --- Record a WebMIDI access request and grant it.
  ---@param options table|nil Access options; nil is stored as an empty table.
  ---@return boolean Always `true` to simulate a granted request.
  function peer:request_access(options)
    self.access_requests[#self.access_requests + 1] = options or {}
    return true
  end

  --- Record an outgoing MIDI message verbatim.
  ---@param message any Opaque message payload appended to `messages`.
  function peer:send(message)
    self.messages[#self.messages + 1] = message
  end

  --- Increment the recorded close count.
  ---@note No real device handle is released.
  function peer:close()
    self.closed = self.closed + 1
  end

  --- Clear recorded access requests, messages and close count.
  function peer:reset()
    self.access_requests = {}
    self.messages = {}
    self.closed = 0
  end

  return peer
end

return M
