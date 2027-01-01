--- Presentation of runtime log entries inside Neovim.
--
-- Reads the active session's bounded local log ring buffer and renders the
-- newest entries as formatted lines in a scratch buffer or the quickfix list.
-- No network access or telemetry is involved; a missing session yields an
-- empty view.
---@module 'strdl.logs'

local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local ui = require('strdl.ui')

local LOG_NAME = 'strdl://logs'

--- Format one log entry as a single display line.
--
-- Renders `[level] message` and appends a JSON-encoded `data` table when it is
-- non-empty. Encoding failures silently drop the data suffix.
---@param entry table A log entry with `level`, `message` and optional `data`.
---@return string One line suitable for a log window or the console float.
---@see strdl.logs.show
function M.format_entry(entry)
  local data = ''
  if type(entry.data) == 'table' and next(entry.data) ~= nil then
    local ok, encoded = pcall(vim.json.encode, entry.data)
    data = ok and (' ' .. encoded) or ''
  end
  return string.format('[%s] %s%s', tostring(entry.level or 'info'), tostring(entry.message or ''), data)
end

--- Return the newest runtime log entries.
--
-- Reads the active session's local ring buffer through `session:local_logs()`
-- when available; an empty list is returned when no session is active. The
-- optional `limit` keeps only the most recent entries. This is a local read:
-- no evaluation, network access or telemetry occurs.
---@param opts table|nil Options: `limit` number caps the entries returned.
---@return table[] Log entries, oldest first, up to `limit`.
---@see strdl.logs.show
function M.entries(opts)
  opts = type(opts) == 'table' and opts or {}
  local session = runtime.instance()
  local entries = {}
  if session and type(session.local_logs) == 'function' then
    entries = session:local_logs()
  end

  if opts.limit and #entries > opts.limit then
    entries = vim.list_slice(entries, #entries - opts.limit + 1)
  end
  return entries
end

--- Display runtime logs in a strdl UI window.
--
-- Formats the entries from `entries()` and opens them under the `strdl://logs`
-- name with filetype `strdl-logs`. When `ui.logs` is `quickfix` and `opts.open`
-- is not false, the quickfix list is opened as well so the logs stay visible.
---@param opts table|nil Options: `limit` number and `open` boolean (false suppresses `copen`).
---@return any The `ui.show_lines` result.
---@see strdl.logs.entries
function M.show(opts)
  opts = type(opts) == 'table' and opts or {}
  local lines = {}
  for _, entry in ipairs(M.entries(opts)) do
    lines[#lines + 1] = M.format_entry(entry)
  end

  local result = ui.show_lines(LOG_NAME, lines, 'strdl-logs')
  local current_cfg = config.get() or config.defaults()
  if current_cfg.ui.logs == 'quickfix' and opts.open ~= false then
    vim.cmd('copen')
  end
  return result
end

return M
