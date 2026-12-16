--- Session-facing façade over the runtime registry and persistence layer.
--
-- Provides name-based helpers for listing, inspecting, starting and stopping
-- sessions plus save/load wrappers. Starting delegates to the public API so the
-- full handshake and consent flow is preserved, while quitting goes straight
-- to the session object.
---@module 'strdl.session'

local M = {}

local runtime = require('strdl.runtime')
local persistence = require('strdl.persistence')

--- Re-export of `strdl.persistence` for direct save/load access.
M.persistence = persistence

--- List all known session names.
---@return string[] Sorted session names from `strdl.runtime.sessions`.
---@see strdl.runtime.sessions
function M.list()
  return runtime.sessions()
end

--- Look up a named session without creating one.
---@param name string|nil Session name; nil returns the current session.
---@return table|nil The session, or nil when the name is unknown.
---@see strdl.runtime.instance
function M.get(name)
  return runtime.instance(name)
end

--- Start a named session through the public API.
--
-- Sets `opts.session` to `name` when supplied so the API resolves the intended
-- session, then delegates the complete start flow to `strdl.api.start`.
---@param name string|nil Session name.
---@param opts table|nil Start options forwarded to the API.
---@return any The API start result, or nil when no `start` API is available.
---@see strdl.api.start
function M.start(name, opts)
  opts = type(opts) == 'table' and opts or {}
  opts.session = name or opts.session
  local api = require('strdl.api')
  return api.start and api.start(opts) or nil
end

--- Quit a named session and tear down its provider.
---@param name string|nil Session name; nil selects the current session.
---@param opts table|nil Accepted for interface symmetry but not forwarded.
---@return any The session's quit result, or false when no session is available.
function M.quit(name, opts)
  opts = type(opts) == 'table' and opts or {}
  local session = runtime.instance(name)
  if session and type(session.quit) == 'function' then
    return session:quit()
  end
  return false
end

--- Persist a named session state through `strdl.persistence`.
---@param name string Session name used as the storage key.
---@param state table State to persist.
---@return any The persistence layer's result.
---@see strdl.persistence.save
function M.save(name, state)
  return persistence.save(name, state)
end

--- Load a persisted session state by name.
---@param name string Session name used as the storage key.
---@return any The stored state, or nil when no state was persisted.
---@see strdl.persistence.load
function M.load(name)
  return persistence.load(name)
end

return M