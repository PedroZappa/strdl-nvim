--- Structured, privacy-preserving log entry construction for strdl.nvim.
--
-- Gates entries by level, redacts composition text and binary payloads before
-- they can be logged, maintains bounded local statistics, and emits `StrdlLog`
-- events. Nothing is sent off-machine: there is no telemetry.
---@module 'strdl.log'

local M = {}

local config = require('strdl.config')
local events = require('strdl.events')

local LEVELS = { debug = 10, info = 20, warn = 30, error = 40 }
local CONTENT_KEYS = { code = true, composition = true, source_code = true, text = true }
local BINARY_KEYS = {
  base64 = true,
  data_url = true,
  frame = true,
  frames = true,
  image = true,
  payload = true,
  png = true,
  wav = true,
}

local stats = { emitted = 0, redacted = 0, warnings = 0, suppressed = 0 }
local warned_include_code = false

--- Check whether a log level passes the configured threshold.
--
-- `debug` entries additionally require `debug.enable = true`; other levels
-- are compared against `debug.level`, defaulting to `info`. Unknown level
-- names are rejected.
---@param level string Level name: `debug`, `info`, `warn` or `error`.
---@param cfg table|nil Configuration; falls back to the active config or defaults.
---@return boolean True when an entry at `level` should be emitted.
---@see strdl.log.make
function M.allows(level, cfg)
  cfg = cfg or config.get() or config.defaults()
  local rank = LEVELS[level]
  if rank == nil then
    return false
  end
  local debug = cfg.debug or {}
  if level == 'debug' and debug.enable ~= true then
    return false
  end
  local threshold = LEVELS[debug.level] or LEVELS.info
  return rank >= threshold
end

--- Warn once that debug code inclusion is enabled.
--
-- Emits a single non-modal `vim.notify` warning when `debug.include_code` is
-- true, because composition text may then appear in logs. Later calls are
-- no-ops and the warning counter is incremented only once.
---@param cfg table Configuration with an optional `debug` table.
---@see strdl.log.make
---@private
---@return nil Nothing; the function acts through side effects.
local function warn_include_code(cfg)
  if not cfg.debug or cfg.debug.include_code ~= true or warned_include_code then
    return
  end
  warned_include_code = true
  stats.warnings = stats.warnings + 1
  vim.notify('strdl.nvim debug.include_code is enabled; composition text may appear in logs', vim.log.levels.WARN, {
    title = 'strdl.nvim',
  })
end

--- Detect Strudel composition text heuristically.
--
-- Recognises multiline and long strings and common pattern constructs such
-- as `note(`, `stack(`, `sample(`, `import` and `$:`.
---@param value any Value to inspect; only strings can match.
---@return boolean True when the value looks like composition source.
---@private
local function looks_like_content(value)
  if type(value) ~= 'string' then
    return false
  end
  if value:find('\n', 1, true) or #value > 64 then
    return true
  end
  return value:find('note%s*%(', 1, false) ~= nil
    or value:find('stack%s*%(', 1, false) ~= nil
    or value:find('sample%s*%(', 1, false) ~= nil
    or value:find('import%s+', 1, false) ~= nil
    or value:find('^%s*%$:', 1, false) ~= nil
end

--- Detect binary or data-URL payloads heuristically.
--
-- Matches long strings that start with `data:` or consist solely of base64
-- characters so binary blobs can be redacted before logging.
---@param value any Value to inspect; only strings can match.
---@return boolean True when the value looks like encoded binary data.
---@private
local function looks_like_base64(value)
  if type(value) ~= 'string' or #value < 64 then
    return false
  end
  if value:find('^data:', 1, false) then
    return true
  end
  return value:match('^[A-Za-z0-9+/_=-]+$') ~= nil
end

--- Produce a redaction placeholder and increment the redaction counter.
---@param reason string Short reason tag, e.g. `binary`, `content` or `depth`.
---@param context table Mutable per-entry context holding a `redactions` count.
---@return string A `<redacted:reason>` placeholder.
---@private
local function redact(reason, context)
  context.redactions = context.redactions + 1
  return '<redacted:' .. reason .. '>'
end

--- Recursively sanitise a log payload.
--
-- Replaces binary keys, base64-looking strings, composition text and values
-- nested deeper than four levels with redaction placeholders, and truncates
-- strings longer than 2048 characters. `cfg.debug.include_code = true`
-- disables content redaction. Only `context` is mutated, never the input.
---@param value any Payload value to sanitise.
---@param cfg table Configuration governing code inclusion.
---@param context table Mutable redaction counter for this entry.
---@param depth number Current recursion depth.
---@return any A sanitised copy safe for logging.
---@private
local function sanitize(value, cfg, context, depth)
  if type(value) ~= 'table' then
    if looks_like_base64(value) then
      return redact('binary', context)
    end
    if type(value) == 'string' and #value > 2048 then
      context.redactions = context.redactions + 1
      return value:sub(1, 2045) .. '...'
    end
    return value
  end

  if depth >= 4 then
    return redact('depth', context)
  end

  local out = {}
  for key, item in pairs(value) do
    if type(key) == 'string' and BINARY_KEYS[key] then
      out[key] = redact('binary', context)
    elseif type(key) == 'string' and CONTENT_KEYS[key]
      and looks_like_content(item) and not (cfg.debug and cfg.debug.include_code == true) then
      out[key] = redact('content', context)
    else
      out[key] = sanitize(item, cfg, context, depth + 1)
    end
  end
  return out
end

--- Build a sanitised log entry.
--
-- Applies level gating, warns once about `debug.include_code`, redacts or
-- truncates the message and data, and fills in the protocol version, session
-- and timestamp defaults. Suppressed entries return nil and increment the
-- suppressed counter; emitted and redaction counts are updated as a side
-- effect.
---@param options table|nil Fields: `level`, `message`, `data`, `session`, `time`.
---@param cfg table|nil Configuration; defaults to the active config or defaults.
---@return table|nil The entry, or nil when the level is suppressed.
---@see strdl.log.emit
function M.make(options, cfg)
  options = type(options) == 'table' and options or {}
  cfg = cfg or config.get() or config.defaults()
  warn_include_code(cfg)

  if not M.allows(options.level or 'info', cfg) then
    stats.suppressed = stats.suppressed + 1
    return nil
  end

  local context = { redactions = 0 }
  local level = LEVELS[options.level] and options.level or 'info'
  local message = tostring(options.message or '')
  if looks_like_content(message) and not (cfg.debug and cfg.debug.include_code == true) then
    message = redact('content', context)
  elseif #message > 2048 then
    message = message:sub(1, 2045) .. '...'
    context.redactions = context.redactions + 1
  end

  local entry = {
    version = config.PROTOCOL_VERSION,
    level = level,
    message = message,
    data = sanitize(options.data, cfg, context, 0),
    session = options.session or cfg.runtime.default_session,
    time = options.time or os.time(),
  }

  stats.emitted = stats.emitted + 1
  stats.redacted = stats.redacted + context.redactions
  return entry
end

--- Build and emit a log entry as a `StrdlLog` event.
--
-- Delegates to `make()` and emits the result through `strdl.events` when an
-- entry is produced. A suppressed level produces no event.
---@param level string Level name.
---@param message string Human-readable message.
---@param data table|nil Structured context to sanitise and attach.
---@param options table|nil Optional `session`, `time` and `config` overrides.
---@return table|nil The emitted entry, or nil when suppressed.
---@see strdl.log.make
function M.emit(level, message, data, options)
  local entry = M.make({
    level = level,
    message = message,
    data = data,
    session = options and options.session,
    time = options and options.time,
  }, options and options.config)
  if entry then
    events.emit('StrdlLog', entry)
  end
  return entry
end

--- Return a copy of the local log statistics.
--
-- The returned table holds cumulative counts of `emitted`, `redacted`,
-- `warnings` and `suppressed` entries and is safe for the caller to mutate.
---@return table A deep copy of the statistics.
---@see strdl.log.reset
function M.stats()
  return vim.deepcopy(stats)
end

--- Reset log statistics and the one-shot include-code warning flag.
--
-- Clears all counters so the next include-code log emits its warning again.
---@see strdl.log.stats
---@return nil Nothing; the function acts through side effects.
function M.reset()
  stats.emitted = 0
  stats.redacted = 0
  stats.warnings = 0
  stats.suppressed = 0
  warned_include_code = false
end

return M
