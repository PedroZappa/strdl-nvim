local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local ui = require('strdl.ui')

local LOG_NAME = 'strdl://logs'

local function format_entry(entry)
  local data = ''
  if type(entry.data) == 'table' and next(entry.data) ~= nil then
    local ok, encoded = pcall(vim.json.encode, entry.data)
    data = ok and (' ' .. encoded) or ''
  end
  return string.format('[%s] %s%s', tostring(entry.level or 'info'), tostring(entry.message or ''), data)
end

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

function M.show(opts)
  opts = type(opts) == 'table' and opts or {}
  local lines = {}
  for _, entry in ipairs(M.entries(opts)) do
    lines[#lines + 1] = format_entry(entry)
  end

  local result = ui.show_lines(LOG_NAME, lines, 'strdl-logs')
  local current_cfg = config.get() or config.defaults()
  if current_cfg.ui.logs == 'quickfix' and opts.open ~= false then
    vim.cmd('copen')
  end
  return result
end

return M
