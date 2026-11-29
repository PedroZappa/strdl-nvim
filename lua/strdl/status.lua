local M = {}

local config = require('strdl.config')

M.SCHEMA_VERSION = config.PROTOCOL_VERSION

M.FIELDS = {
  'version', 'schema', 'component', 'state', 'session', 'provider', 'consent',
  'attached', 'evaluating', 'pending_eval', 'reconnecting', 'reconnect_attempts',
  'log_count', 'event_queue_depth', 'control_queue_depth',
  'auto_eval', 'muted', 'history_count',
}

function M.schema()
  return {
    name = 'status',
    version = M.SCHEMA_VERSION,
    required = vim.deepcopy(M.FIELDS),
    optional = { 'handshake', 'provider_status', 'last_error' },
  }
end

function M.build(options)
  options = type(options) == 'table' and options or {}
  local cfg = options.config or config.get() or config.defaults()
  local session = options.session
  local base = {}
  if session and type(session.status) == 'function' then
    local ok, value = pcall(session.status, session)
    if ok and type(value) == 'table' then
      base = value
    end
  end

  return {
    version = config.PROTOCOL_VERSION,
    schema = 'status',
    component = 'runtime',
    state = base.state or 'absent',
    session = base.session or cfg.runtime.default_session,
    provider = base.provider or cfg.runtime.provider,
    consent = base.consent or 'not granted',
    attached = base.attached == true,
    evaluating = base.evaluating == true,
    pending_eval = base.pending_eval == true,
    reconnecting = base.reconnecting == true,
    reconnect_attempts = base.reconnect_attempts or 0,
    log_count = base.log_count or 0,
    event_queue_depth = base.event_queue_depth or 0,
    control_queue_depth = base.control_queue_depth or 0,
    last_error = base.last_error,
    handshake = base.handshake,
    provider_status = base.provider_status,
    auto_eval = options.auto_eval == true,
    muted = options.muted == true,
    history_count = options.history_count or 0,
  }
end

return M
