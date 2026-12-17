--- Define `:StrdlExtmarkProbe` for every controlled session.
--
-- Prints each current source-highlight extmark as a 1-based row, 0-based
-- column span, the exact covered token text and its highlight group. The
-- command is idempotent so a wizard can inject its own probe too. Editor-only:
-- no buffer text is changed and no runtime, browser or image backend is needed.
---@module 'strdl.visual.extmark_probe'

local decorations = require('strdl.editor.decorations')
local source_highlight = require('strdl.visual.source_highlight')

local M = {}

--- Print the live source-highlight extmarks of the current buffer.
--
---@param opts table|nil Vim user-command arguments (ignored).
---@returns void
---@return nil Nothing; the function acts through side effects.
function M.probe(opts)
  local bufnr = vim.api.nvim_get_current_buf()
  local namespace = decorations.namespace(source_highlight.PROVIDER)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, namespace, 0, -1, { details = true })
  if #marks == 0 then
    print('[extmark probe] no source-highlight extmarks in this buffer')
    return
  end
  local parts = {}
  for _, mark in ipairs(marks) do
    local row, col = mark[2], mark[3]
    local info = mark[4] or {}
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
    local token = line:sub(col + 1, info.end_col or col)
    parts[#parts + 1] = string.format('L%d c%d..%d %q %s', row + 1, col,
      info.end_col or col, token, info.hl_group or '')
  end
  print('[extmark probe] ' .. #marks .. ' marks: ' .. table.concat(parts, ', '))
end

pcall(vim.api.nvim_del_user_command, 'StrdlExtmarkProbe')
vim.api.nvim_create_user_command('StrdlExtmarkProbe', M.probe, {})

return M
