--- User-autocmd event schemas and emission helpers for strdl.nvim.
--
-- Defines the payload contract for the `User` events emitted by the plugin,
-- all carrying `config.PROTOCOL_VERSION` and an `event` name. Emission is safe
-- from fast event contexts: helper callbacks are deferred to the main loop so
-- autocmds can run without raising E5560.
---@module 'strdl.events'

local M = {}

local config = require('strdl.config')

--- Payload contracts for the user events emitted by strdl.nvim.
-- Each entry lists required and optional field names; `version` and `event`
-- are always stamped by `normalize` before emission.
M.SCHEMAS = {
  StrdlEvalPre = {
    required = { 'version', 'event', 'bufnr', 'range', 'scope', 'code', 'session', 'should_hush' },
    optional = {},
  },
  StrdlEvalPost = {
    required = { 'version', 'event', 'bufnr', 'range', 'scope', 'ok', 'latency_ms', 'session' },
    optional = { 'error' },
  },
  StrdlRuntimeError = {
    required = { 'version', 'event', 'code', 'message', 'session', 'source' },
    optional = { 'retryable' },
  },
  StrdlLog = {
    required = { 'version', 'event', 'level', 'message', 'session', 'time' },
    optional = { 'data' },
  },
  StrdlStatusChanged = {
    required = { 'version', 'event', 'component', 'state', 'previous', 'session', 'provider' },
    optional = { 'reason', 'code', 'attempt', 'cause', 'delay_ms', 'signal' },
  },
}

--- Return a deep copy of one event schema with the current protocol version.
---@param name string Event name such as `StrdlEvalPost`.
---@return table|nil Schema with `name`, `version`, `required` and `optional`,
--   or nil when the event name is not defined.
---@see strdl.events.SCHEMAS
function M.schema(name)
  local entry = M.SCHEMAS[name]
  if not entry then
    return nil
  end
  return {
    name = name,
    version = config.PROTOCOL_VERSION,
    required = vim.deepcopy(entry.required),
    optional = vim.deepcopy(entry.optional),
  }
end

--- Return every event schema keyed by event name.
---@return table<string,table> Map of event names to independent schema tables.
---@see strdl.events.schema
function M.schemas()
  local result = {}
  for name in pairs(M.SCHEMAS) do
    result[name] = M.schema(name)
  end
  return result
end

--- Stamp a payload with its event name and protocol version.
--
-- Copies the input table so callers retain ownership of their data; a missing
-- or non-table payload becomes an empty table.
---@param name string Event name stored in the `event` field.
---@param payload table|nil Caller-supplied payload fields.
---@return table Normalised event data.
function M.normalize(name, payload)
  local data = vim.deepcopy(type(payload) == 'table' and payload or {})
  data.version = config.PROTOCOL_VERSION
  data.event = name
  return data
end

--- Check that a payload carries every required field for an event.
---@param name string Event name; unknown names fail with `unknown_event`.
---@param payload table|nil Payload to validate.
---@return boolean True when all required fields are present.
---@return string[] Missing field names, or `{ 'unknown_event' }` for an
--   unknown event name.
function M.validate(name, payload)
  local entry = M.SCHEMAS[name]
  if not entry then
    return false, { 'unknown_event' }
  end

  local missing = {}
  for _, key in ipairs(entry.required) do
    if type(payload) ~= 'table' or payload[key] == nil then
      missing[#missing + 1] = key
    end
  end
  return #missing == 0, missing
end

--- Emit a `User` autocmd carrying a normalised event payload.
--
-- The autocmd runs inside `pcall` so a user handler cannot abort a runtime
-- control callback. When called from a fast event context, emission is deferred
-- with `vim.schedule` to avoid E5560 while preserving emission order.
---@param name string Event name used as the autocmd pattern.
---@param payload table|nil Event payload fields.
---@return table The normalised data delivered to autocmd handlers.
function M.emit(name, payload)
  local data = M.normalize(name, payload)
  --- Fire the `User` autocmd in a protected call.
  --
  -- A failing user autocommand is suppressed so it never aborts the runtime
  -- control callback that triggered the event.
  ---@return nil Nothing.
  ---@private
  local function fire()
    -- A user autocommand must never abort a runtime control callback.
    pcall(vim.api.nvim_exec_autocmds, 'User', { pattern = name, data = data })
  end
  -- Helper stdout/stderr handlers run in a fast event context where
  -- nvim_exec_autocmds is forbidden (E5560). Defer those emissions until the
  -- main loop is safe again; vim.schedule preserves emission order.
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fire)
  else
    fire()
  end
  return data
end

return M
