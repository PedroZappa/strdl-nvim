--- Machine-readable health report assembly for strdl.nvim.
--
-- Combines configuration, diagnostics, performance, status and event-schema
-- information into one versioned payload that can be encoded as JSON. The
-- report is strictly local: `telemetry` is always false and no data leaves the
-- editor.
---@module 'strdl.health_report'

local M = {}

local config = require('strdl.config')
local health = require('strdl.health')
local runtime = require('strdl.runtime')
local eval_module = require('strdl.eval')
local logs_module = require('strdl.logs')
local events = require('strdl.events')
local perf = require('strdl.perf')
local status = require('strdl.status')

--- Return a redacted copy of a runtime error for exported health JSON.
--
-- Keeps only machine-readable classification fields; replaces free-form
-- `message` text (which may contain user code, evaluated error strings or
-- tokens) with a fixed marker.
---@param err table|string|nil Runtime error to redact.
---@return table|nil Redacted error table, or nil when there was no error.
---@private
local function redact_error(err)
  if not err then
    return nil
  end
  if type(err) ~= 'table' then
    return { message = '[redacted]' }
  end
  local safe = {}
  for _, key in ipairs({ 'code', 'retryable', 'kind' }) do
    if err[key] ~= nil then
      safe[key] = err[key]
    end
  end
  if err.message ~= nil then
    safe.message = '[redacted]'
  end
  return safe
end

--- Assemble the structured health-report payload.
--
-- Collects the active runtime session, the full `strdl.health.report()`, a
-- local performance snapshot, the status schema and the registered event
-- schemas into one table. `runtime.last_error.message` is redacted before
-- encoding so exported JSON never contains evaluated error strings.
-- `generated_at` is a local wall-clock timestamp and
-- `telemetry` is always false; nothing is transmitted.
---@return table A `strdl/health_report/1` payload ready for JSON encoding.
---@see strdl.health.report
---@see strdl.perf.snapshot
function M.build()
  local session = runtime.instance()
  local report = health.report()
  if report.runtime and report.runtime.last_error then
    report.runtime.last_error = redact_error(report.runtime.last_error)
  end
  return {
    schema = 'strdl/health_report/1',
    generated_at = os.time(),
    telemetry = false,
    config_version = config.CONFIG_VERSION,
    protocol_version = config.PROTOCOL_VERSION,
    health = report,
    perf = perf.snapshot({
      session = session,
      history = eval_module.history({}),
      logs = logs_module.entries({}),
      auto_eval = eval_module.auto_eval_enabled(),
    }),
    status_schema = status.schema(),
    event_schemas = events.schemas(),
  }
end

--- Encode the health report as JSON.
--
-- Runs `vim.json.encode` on `build()` under `pcall` so an encoding failure is
-- returned to the caller instead of raised.
---@return string|nil Encoded report, or nil when encoding failed.
---@return any The encoding error when the first value is nil.
---@see strdl.health_report.build
function M.json()
  local ok, encoded = pcall(vim.json.encode, M.build())
  if not ok then
    return nil, encoded
  end
  return encoded
end

return M
