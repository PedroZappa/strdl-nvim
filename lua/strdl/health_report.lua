local M = {}

local config = require('strdl.config')
local health = require('strdl.health')
local runtime = require('strdl.runtime')
local eval_module = require('strdl.eval')
local logs_module = require('strdl.logs')
local events = require('strdl.events')
local perf = require('strdl.perf')
local status = require('strdl.status')

function M.build()
  local session = runtime.instance()
  return {
    schema = 'strdl/health_report/1',
    generated_at = os.time(),
    telemetry = false,
    config_version = config.CONFIG_VERSION,
    protocol_version = config.PROTOCOL_VERSION,
    health = health.report(),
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

function M.json()
  local ok, encoded = pcall(vim.json.encode, M.build())
  if not ok then
    return nil, encoded
  end
  return encoded
end

return M
