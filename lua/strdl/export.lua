--- Guarded pattern and visual export requests for strdl.nvim.
--
-- Validates destinations against the configured export directory and checks
-- the `runtime.io.export` gates before forwarding control requests to the
-- active session. Failures are reported through `(err, result)` callbacks;
-- nothing is written by this module directly and no telemetry is emitted.
---@module 'strdl.export'

local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')

--- Build a non-retryable export error table.
---@param code string Machine-readable error code.
---@param message string Human-readable error message.
---@return table An error with `retryable = false`.
---@private
local function failure(code, message)
  return { code = code, message = message, retryable = false }
end

--- Resolve the active runtime session or report an error.
--
-- Calls back with a `runtime_unavailable` error and returns nil when no
-- session is active.
---@param callback callback Called as `(err, nil)` on failure.
---@return table|nil The active session, or nil.
---@private
local function session_for(callback)
  local session = runtime.instance()
  if not session then
    callback(failure('runtime_unavailable', 'No strdl runtime session is active.'), nil)
    return nil
  end
  return session
end

--- Read the export configuration from a session.
---@param session table Active runtime session.
---@return table The `runtime.io.export` table, or an empty table.
---@private
local function export_config(session)
  return (session.config.runtime and session.config.runtime.io and session.config.runtime.io.export) or {}
end

--- Resolve the absolute, normalised export directory.
--
-- Defaults to `.strdl/export` in the working directory when unset.
---@param session table Active runtime session.
---@return string Absolute export root used for containment checks.
---@private
local function export_root(session)
  local configured = export_config(session).dir or '.strdl/export'
  return vim.fs.normalize(vim.fs.abspath(configured))
end

--- Check that a path is the export root or lies beneath it.
--
-- Both inputs come from `vim.fs.normalize`, which uses `/` on every platform.
-- Matching requires a separator after the root so a sibling directory sharing
-- the prefix is rejected. Backslash-separated input is deliberately not
-- reinterpreted: on POSIX a backslash is a literal filename character.
---@param root string Absolute export root.
---@param candidate string Absolute path to test.
---@return boolean True when `candidate` is contained by `root`.
---@private
local function is_inside(root, candidate)
  if candidate == root then
    return true
  end
  return candidate:find(root .. '/', 1, true) == 1
end

--- Resolve symlinks in the deepest existing ancestor of an absolute path.
--
-- Missing trailing components are reattached to the real path of the nearest
-- existing ancestor, so containment can be checked before the file exists.
-- A path with no existing ancestor is returned unchanged.
---@param path string Absolute path to resolve.
---@return string Absolute path with existing symlinks resolved.
---@private
local function realpath_with_missing(path)
  local normalized = vim.fs.normalize(path)
  local missing = {}
  local current = normalized
  local links = 0
  while true do
    local real = vim.uv.fs_realpath(current)
    if real then
      for index = #missing, 1, -1 do
        real = vim.fs.joinpath(real, missing[index])
      end
      return vim.fs.normalize(real)
    end
    -- Follow dangling symlinks explicitly so they cannot bypass containment.
    local target = vim.uv.fs_readlink(current)
    if target then
      links = links + 1
      if links > 40 then
        return normalized
      end
      current = target:match('^/') and vim.fs.normalize(target)
        or vim.fs.normalize(vim.fs.joinpath(vim.fs.dirname(current), target))
    else
      local parent = vim.fs.dirname(current)
      if not parent or parent == current or parent == '' then
        return normalized
      end
      missing[#missing + 1] = vim.fs.basename(current)
      current = parent
    end
  end
end

--- Resolve and validate an export destination.
--
-- Defaults to `default_name` inside the export root when `path` is nil.
-- Empty or non-string paths yield `invalid_params`; paths outside the root,
-- including paths that leave it through a symlink, yield
-- `path_outside_export_dir`, returned as the second value.
---@param session table Active runtime session.
---@param path string|nil Caller-supplied destination path.
---@param default_name string Filename used when `path` is nil.
---@return string|nil The absolute path, or nil on validation failure.
---@return table|nil An error table when the first value is nil.
---@private
local function resolve_path(session, path, default_name)
  if path == nil then
    path = vim.fs.joinpath(export_root(session), default_name)
  end
  if type(path) ~= 'string' or path == '' then
    return nil, failure('invalid_params', 'Export path must be a non-empty string.')
  end
  local normalized = vim.fs.normalize(vim.fs.abspath(path))
  local root = export_root(session)
  if not is_inside(root, normalized) then
    return nil, failure('path_outside_export_dir', 'Export path escaped runtime.io.export.dir.')
  end
  if not is_inside(realpath_with_missing(root), realpath_with_missing(normalized)) then
    return nil, failure('path_outside_export_dir', 'Export path escaped runtime.io.export.dir through a symlink.')
  end
  return normalized
end

--- Check that an export kind is enabled in the session configuration.
--
-- Calls back with an `io_disabled` error and returns false when
-- `runtime.io.export.<kind>` is not exactly true.
---@param session table Active runtime session.
---@param kind string Export kind: `wav`, `png` or `events`.
---@param callback callback Called as `(err, nil)` when disabled.
---@return boolean True when the export is permitted.
---@private
local function gate(session, kind, callback)
  if export_config(session)[kind] ~= true then
    callback(failure('io_disabled', kind .. ' export is disabled by runtime.io.export.' .. kind .. '.'), nil)
    return false
  end
  return true
end

--- Validate bounded WAV render options.
--
-- Accepts finite `cps` > 0, `begin` >= 0, `end` > begin with a span of at most
-- 64 cycles, and an integer `sample_rate` in 8000..192000. Missing keys are
-- omitted so the helper keeps its defaults. Every failure is non-retryable.
---@param opts table Export options to inspect.
---@return table|nil Bounded render options, or nil.
---@return table|nil An `invalid_params` error when a value is out of range.
---@private
local function render_options(opts)
  local render = {}
  for _, key in ipairs({ 'cps', 'begin', 'end', 'sample_rate' }) do
    local value = opts[key]
    if value ~= nil then
      if type(value) ~= 'number' or value ~= value
        or value == math.huge or value == -math.huge then
        return nil, failure('invalid_params', key .. ' must be a finite number.')
      end
      render[key] = value
    end
  end
  if render.cps and render.cps <= 0 then
    return nil, failure('invalid_params', 'cps must be greater than zero.')
  end
  if render.begin and render.begin < 0 then
    return nil, failure('invalid_params', 'begin must not be negative.')
  end
  if render['end'] and render['end'] <= (render.begin or 0) then
    return nil, failure('invalid_params', 'end must be greater than begin.')
  end
  if render['end'] and render['end'] - (render.begin or 0) > 64 then
    return nil, failure('invalid_params', 'the render span must not exceed 64 cycles.')
  end
  if render.sample_rate and (render.sample_rate ~= math.floor(render.sample_rate)
      or render.sample_rate < 8000 or render.sample_rate > 192000) then
    return nil, failure('invalid_params', 'sample_rate must be an integer in 8000..192000.')
  end
  return render, nil
end

--- Dispatch a guarded export control request.
--
-- Validates the session, the configured gate and the destination path before
-- forwarding `path`, `source`, `window`, `session` and any validated `extra`
-- render knobs as control params. Every validation failure calls back with an
-- error and returns false.
---@param method string Control method, e.g. `export.wav`.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param kind string Export kind used for the configuration gate.
---@param default_name string Default filename when no path is supplied.
---@param extra table|nil Validated method-specific parameters.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or false on validation failure.
---@private
local function request_export(method, opts, kind, default_name, extra, callback)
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
  for key, value in pairs(extra or {}) do
    params[key] = value
  end

  return session:control(method, { params }, callback)
end

--- Export the current pattern as a WAV file.
--
-- The default destination is `pattern.wav` inside the configured export
-- directory. Writing is performed by the runtime helper, not here. Validated
-- `cps`, `begin`, `end` and `sample_rate` are forwarded to the helper; invalid
-- values are reported through the callback with no control request.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`,
--   `cps`, `begin`, `end` and `sample_rate`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or false on validation failure.
---@see strdl.export.render_options
function M.wav(opts, callback)
  local options = type(opts) == 'table' and opts or {}
  local render, render_err = render_options(options)
  if render_err then
    if type(callback) == 'function' then callback(render_err, nil) end
    return false
  end
  return request_export('export.wav', options, 'wav', 'pattern.wav', render, callback)
end

--- Export a visual capture as a PNG file.
--
-- The default destination is `visual.png` inside the configured export
-- directory. Writing is performed by the runtime helper, not here.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or false on validation failure.
---@see strdl.export.request_export
function M.png(opts, callback)
  return request_export('export.png', opts, 'png', 'visual.png', nil, callback)
end

--- Export pattern events as JSON Lines.
--
-- The default destination is `events.jsonl` inside the configured export
-- directory. Writing is performed by the runtime helper, not here.
---@param opts table|nil Export options: `path`, `source`, `window`, `session`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The session control result, or false on validation failure.
---@see strdl.export.request_export
function M.events(opts, callback)
  return request_export('export.events', opts, 'events', 'events.jsonl', nil, callback)
end

--- Validate a local preview target inside the configured export directory.
--
-- Requires an explicit `.png` or `.wav` path; no implicit latest-file guess is
-- made. Resolution applies the same symlink-aware confinement as exports.
---@param path string|nil Candidate preview path.
---@param callback callback|nil Called as `(err, nil)` on failure.
---@return table|nil `{ path, kind }` on success, or nil on failure.
function M.resolve_preview_path(path, callback)
  local fail = function(err)
    if type(callback) == 'function' then callback(err, nil) end
    return nil
  end
  local session = session_for(callback)
  if not session then
    return nil
  end
  if type(path) == 'string' and not path:match('^/') and not path:match('^%a:') then
    path = vim.fs.joinpath(export_root(session), path)
  end
  local abs, path_err = resolve_path(session, path, '')
  if path_err then
    return fail(path_err)
  end
  local kind = abs:lower():match('%.([%w]+)$')
  if kind ~= 'png' and kind ~= 'wav' then
    return fail(failure('invalid_params', 'Preview requires a .png or .wav path.'))
  end
  if vim.fn.filereadable(abs) ~= 1 then
    return fail(failure('file_not_found', 'Preview file is not readable: ' .. abs))
  end
  return { path = abs, kind = kind }
end

--- Validate OSC or MIDI configuration parameters.
--
-- Requires a table, a boolean `enable` and, for OSC, a non-empty string `host`
-- and an integer `port` within 1-65535. Reports `invalid_params` through the
-- callback and returns nil on failure.
---@param opts any Configuration value to validate.
---@param kind string `osc` or `midi`.
---@param callback callback Called as `(err, nil)` on failure.
---@return table|nil The validated options, or nil.
---@private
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
    if opts.host ~= nil and not config.valid_osc_host(opts.host) then
      callback(failure('invalid_params', 'osc.host must be a bare hostname or IP address.'), nil)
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

--- Apply a validated OSC or MIDI configuration.
--
-- An empty options table reports success with `applied.enable = false`
-- without contacting the session. Otherwise `<kind>.configure` is forwarded
-- to the active session, passing through its `(err, result)` callback.
---@param kind string `osc` or `midi`.
---@param opts table|nil Configuration options.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The control result, or false on validation failure.
---@private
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

--- Configure OSC output on the active session.
--
-- Validates that `enable` is boolean, `host` a non-empty string and `port` an
-- integer between 1 and 65535 before forwarding the request.
---@param opts table|nil Configuration: `enable`, `host`, `port`.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The control result, or false on invalid input or no session.
---@see strdl.export.configure
function M.configure_osc(opts, callback)
  return configure('osc', opts, callback)
end

--- Configure MIDI output on the active session.
--
-- Validates that `enable` is boolean before forwarding the request.
---@param opts table|nil Configuration with `enable` boolean.
---@param callback callback|nil Called as `(err, result)` on completion.
---@return any The control result, or false on invalid input or no session.
---@see strdl.export.configure
function M.configure_midi(opts, callback)
  return configure('midi', opts, callback)
end

return M
