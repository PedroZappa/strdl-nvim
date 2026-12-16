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

--- Resolve the JSON file path for a named session.
--
-- Defaults to `'default'` when `name` is nil. The path is derived from the
-- data directory; no file is created or checked.
---@param name string|nil Session name; defaults to `'default'`.
---@return string Absolute path of the session JSON file.
function M.path(name)
  name = name or 'default'
  return data_dir() .. '/' .. tostring(name) .. '.json'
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
-- and `session` before encoding. Disabled persistence, a failed mkdir or an
-- unwritable file is reported to the caller rather than raised.
---@param name string|nil Session name; defaults to `'default'`.
---@param state table|nil State to encode; nil becomes an empty table.
---@return boolean True when the file was written.
---@return string|nil Error reason when the write was skipped or failed.
---@see strdl.persistence.enabled
function M.save(name, state)
  if not M.enabled() then
    return false, 'persistence disabled'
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
-- Reads and decodes the named session file. Missing, unopenable or non-table
-- content yields nil so callers can fall back to fresh state without error.
---@param name string|nil Session name; defaults to `'default'`.
---@return table|nil Decoded state, or nil when unavailable or malformed.
function M.load(name)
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
-- an error; no other files or directories are touched.
---@param name string|nil Session name; defaults to `'default'`.
---@return boolean Always true, even when nothing was deleted.
function M.delete(name)
  name = name or 'default'
  local path = M.path(name)
  if vim.fn.filereadable(path) == 1 then
    os.remove(path)
  end
  return true
end

return M