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

local function looks_like_base64(value)
  if type(value) ~= 'string' or #value < 64 then
    return false
  end
  if value:find('^data:', 1, false) then
    return true
  end
  return value:match('^[A-Za-z0-9+/_=-]+$') ~= nil
end

local function redact(reason, context)
  context.redactions = context.redactions + 1
  return '<redacted:' .. reason .. '>'
end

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

function M.stats()
  return vim.deepcopy(stats)
end

function M.reset()
  stats.emitted = 0
  stats.redacted = 0
  stats.warnings = 0
  stats.suppressed = 0
  warned_include_code = false
end

return M
