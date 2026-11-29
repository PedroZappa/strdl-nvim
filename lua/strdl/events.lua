local M = {}

local config = require('strdl.config')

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

function M.schemas()
  local result = {}
  for name in pairs(M.SCHEMAS) do
    result[name] = M.schema(name)
  end
  return result
end

function M.normalize(name, payload)
  local data = vim.deepcopy(type(payload) == 'table' and payload or {})
  data.version = config.PROTOCOL_VERSION
  data.event = name
  return data
end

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

function M.emit(name, payload)
  local data = M.normalize(name, payload)
  vim.api.nvim_exec_autocmds('User', { pattern = name, data = data })
  return data
end

return M
