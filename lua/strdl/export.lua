local M = {}

local runtime = require('strdl.runtime')

local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

local function session_for(callback)
  local session = runtime.instance()
  if not session then
    callback(failure('runtime_unavailable', 'No strdl runtime session is active.'), nil)
    return nil
  end
  return session
end

local function export_config(session)
  return (session.config.runtime and session.config.runtime.io and session.config.runtime.io.export) or {}
end

local function export_root(session)
  local configured = export_config(session).dir or '.strdl/export'
  return vim.fs.normalize(vim.fs.abspath(configured))
end

local function is_inside(root, candidate)
  local separator = package.config:sub(1, 1) == '\\' and '\\' or '/'
  if candidate == root then
    return true
  end
  return candidate:find(root .. separator, 1, true) == 1
end

local function resolve_path(session, path, default_name)
  if path == nil then
    path = vim.fs.joinpath(export_root(session), default_name)
  end
  if type(path) ~= 'string' or path == '' then
    return nil, failure('invalid_params', 'Export path must be a non-empty string.')
  end
  local normalized = vim.fs.normalize(vim.fs.abspath(path))
  if not is_inside(export_root(session), normalized) then
    return nil, failure('path_outside_export_dir', 'Export path escaped runtime.io.export.dir.')
  end
  return normalized
end

local function gate(session, kind, callback)
  if export_config(session)[kind] ~= true then
    callback(failure('io_disabled', kind .. ' export is disabled by runtime.io.export.' .. kind .. '.'), nil)
    return false
  end
  return true
end

local function request_export(method, opts, kind, default_name, callback)
  callback = callback or function() end
  opts = type(opts) == 'table' and opts or {}
  local session = session_for(callback)
  if not session or not gate(session, kind, callback) then
    return false
  end

  local path, path_err = resolve_path(session, opts.path, default_name)
  if path_err then
    callback(path_err, nil)
    return false
  end

  local params = { path = path }
  if type(opts.source) == 'string' then
    params.source = opts.source
  end
  if opts.window ~= nil then
    params.window = opts.window
  end
  if opts.session ~= nil then
    params.session = opts.session
  end

  return session:control(method, { params }, callback)
end

function M.wav(opts, callback)
  return request_export('export.wav', opts, 'wav', 'pattern.wav', callback)
end

function M.png(opts, callback)
  return request_export('export.png', opts, 'png', 'visual.png', callback)
end

function M.events(opts, callback)
  return request_export('export.events', opts, 'events', 'events.jsonl', callback)
end

local function validate_configure(opts, kind, callback)
  opts = opts or {}
  if type(opts) ~= 'table' then
    callback(failure('invalid_params', kind .. '.configure expects a table.'), nil)
    return nil
  end
  if opts.enable ~= nil and type(opts.enable) ~= 'boolean' then
    callback(failure('invalid_params', kind .. '.enable must be a boolean.'), nil)
    return nil
  end
  if kind == 'osc' then
    if opts.host ~= nil and (type(opts.host) ~= 'string' or opts.host == '') then
      callback(failure('invalid_params', 'osc.host must be a non-empty string.'), nil)
      return nil
    end
    if opts.port ~= nil and (type(opts.port) ~= 'number' or opts.port < 1
        or opts.port > 65535 or opts.port % 1 ~= 0) then
      callback(failure('invalid_params', 'osc.port must be an integer between 1 and 65535.'), nil)
      return nil
    end
  end
  return opts
end

local function configure(kind, opts, callback)
  callback = callback or function() end
  local params = validate_configure(opts, kind, callback)
  if not params then
    return false
  end

  local session = session_for(callback)
  if not session then
    return false
  end

  if next(params) == nil then
    callback(nil, { applied = { enable = false } })
    return true
  end

  return session:control(kind .. '.configure', { params }, callback)
end

function M.configure_osc(opts, callback)
  return configure('osc', opts, callback)
end

function M.configure_midi(opts, callback)
  return configure('midi', opts, callback)
end

return M
