--- Render a compact statusline fragment for strdl.nvim.
--
-- Delegates formatting to `strdl.ui.statusline` and returns an empty string
-- when statusline integration is disabled in the configuration. The module
-- holds no state and performs no editor mutation.
---@module 'strdl.statusline'

local M = {}

local config = require('strdl.config')
local ui = require('strdl.ui')

--- Render the strdl statusline text for the current editor state.
--
-- Normalises `opts` to a table and delegates to `strdl.ui.statusline`. An
-- empty renderer result is returned as `''`. A string `opts.state` is
-- accepted for caller compatibility but currently leaves the rendered token
-- unchanged; the renderer's output is returned as-is.
---@param opts table|nil Options forwarded to `strdl.ui.statusline`, including
--   `state`, `perf_snapshot` and `visual`.
---@return string Rendered statusline fragment, or `''` when disabled/empty.
---@see strdl.ui.statusline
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

-- Alias retained for statusline integrations that call `statusline` directly.
M.statusline = M.render

return M