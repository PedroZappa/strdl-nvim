local M = {}

local config = require('strdl.config')
local ui = require('strdl.ui')

function M.render(opts)
  opts = type(opts) == 'table' and opts or {}
  local text = ui.statusline(opts)
  if text == '' then
    return ''
  end
  local state = opts.state
  if type(state) == 'string' and state ~= '' then
    -- allow callers to override the rendered state token
  end
  return text
end

M.statusline = M.render

return M