--- Opt-in JSON persistence for named runtime session state.
--
-- Stores saved state under the Neovim data prefix in `strdl/sessions`. Writing
-- is gated by `session.persist`; every saved file is stamped with the active
-- `config_version` and its session name. Reads tolerate missing or malformed
-- files by returning nil, and no configuration file is written here.
---@module 'strdl.persistence'

local M = {}

local config = require('strdl.config')

--- Resolve the effective configuration table.
--
-- Returns the live config, or the canonical defaults before setup has run.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Return the directory that holds persisted session files.
--
-- Resolves to `stdpath('data') .. '/strdl/sessions'`; the directory is created
-- only by `save`, never by this accessor.
---@return string Absolute data directory path.
---@private
local function data_dir()
  return vim.fn.stdpath('data') .. '/strdl/sessions'
end

--- Validate a session name used as a persistence storage key.
--
-- Accepts one safe filename segment made of letters, digits, `_`, `-` and `.`,
-- excluding the `.` and `..` directory entries. Path separators, absolute
-- paths and traversal attempts are rejected so a name cannot escape the
-- sessions directory. Nil is valid and selects the default name.
---@param name string|nil Candidate session name; nil selects `'default'`.
---@return boolean True when the name is a safe storage key.
---@private
local function valid_name(name)
  if name == nil then
    return true
  end
  return type(name) == 'string'
    and name ~= ''
    and name ~= '.'
    and name ~= '..'
    and name:match('^[%w_%-%.]+$') ~= nil
end

--- Resolve the JSON file path for a named session.
--
-- Defaults to `'default'` when `name` is nil. The path is derived from the
-- data directory; no file is created or checked. Unsafe names yield nil.
---@param name string|nil Session name; defaults to `'default'`.
---@return string|nil Absolute path of the session JSON file, or nil when the
--   name is not a safe storage key.
function M.path(name)
  if not valid_name(name) then
    return nil
  end
  name = name or 'default'
  return data_dir() .. '/' .. name .. '.json'
end

--- Report whether session persistence is enabled.
--
-- Reflects `session.persist == true` in the effective configuration. No file
-- access occurs.
---@return boolean True only when persistence was explicitly opted into.
function M.enabled()
  local current_cfg = cfg()
  return (current_cfg.session or {}).persist == true
end

--- Persist a session state table as JSON.
--
-- Creates the sessions directory if needed and writes the state as JSON to the
-- named session file. The state is annotated in place with `config_version`
-- and `session` before encoding. Disabled persistence, an unsafe name, a failed
-- mkdir or an unwritable file is reported to the caller rather than raised.
---@param name string|nil Session name; defaults to `'default'`.
---@param state table|nil State to encode; nil becomes an empty table.
---@return boolean True when the file was written.
---@return string|nil Error reason when the write was skipped or failed.
---@see strdl.persistence.enabled
function M.save(name, state)
  if not M.enabled() then
    return false, 'persistence disabled'
  end
  if not valid_name(name) then
    return false, 'invalid_session_name'
  end
  name = name or 'default'
  state = type(state) == 'table' and state or {}
  state.config_version = (cfg()).config_version or 1
  state.session = name
  vim.fn.mkdir(data_dir(), 'p')
  local ok = pcall(function()
    local file = io.open(M.path(name), 'w')
    if not file then
      error('unable to open session file')
    end
    file:write(vim.json.encode(state))
    file:close()
  end)
  if not ok then
    return false, 'write failed'
  end
  return true
end

--- Load a persisted session state from JSON.
--
-- Reads and decodes the named session file. Missing, unopenable, unsafe-name or
-- non-table content yields nil so callers can fall back to fresh state without
-- error.
---@param name string|nil Session name; defaults to `'default'`.
---@return table|nil Decoded state, or nil when unavailable or malformed.
function M.load(name)
  if not valid_name(name) then
    return nil
  end
  name = name or 'default'
  local path = M.path(name)
  if vim.fn.filereadable(path) ~= 1 then
    return nil
  end
  local ok, decoded = pcall(function()
    local file = io.open(path, 'r')
    if not file then
      return nil
    end
    local content = file:read('*a')
    file:close()
    return vim.json.decode(content)
  end)
  if not ok or type(decoded) ~= 'table' then
    return nil
  end
  return decoded
end

--- Delete a persisted session file.
--
-- Removes the named file when it exists and is readable. Absent files are not
-- an error; unsafe names are refused. No other files or directories are touched.
---@param name string|nil Session name; defaults to `'default'`.
---@return boolean True when nothing was deleted or when the file was removed;
--   false when the name is not a safe storage key.
---@return string|nil Error reason when the name was refused.
function M.delete(name)
  if not valid_name(name) then
    return false, 'invalid_session_name'
  end
  name = name or 'default'
  local path = M.path(name)
  if vim.fn.filereadable(path) == 1 then
    os.remove(path)
  end
  return true
end

return M