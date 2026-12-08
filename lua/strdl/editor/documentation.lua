local M = {}

local interactions = require('strdl.editor.interactions')

local enabled = false

local SHORTCUTS = {
  'eval buffer   <leader>sE',
  'eval fragment <leader>se',
  'stop          <leader>sS',
  'panic         <leader>sH',
  'mute          <leader>sm',
  'auto-eval     <leader>sa',
  'visuals       <leader>sv',
  'snippets      <leader>sn',
}

function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

function M.is_enabled()
  return enabled
end

local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable documentation before using it', 2)
  end
end

function M.sections()
  return { { title = 'Live-set shortcuts', lines = vim.deepcopy(SHORTCUTS) } }
end

-- One float combines provider/LSP context with the shortcuts most useful
-- while a set is playing. No new window implementation is introduced.
function M.show(bufnr)
  ensure_enabled()
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  interactions.collect(bufnr, cursor[1] - 1, cursor[2], function(sections)
    for _, section in ipairs(M.sections()) do
      sections[#sections + 1] = section
    end
    local render = function()
      interactions.render(bufnr, sections)
    end
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(render)
    else
      render()
    end
  end)
end

function M.shutdown()
  enabled = false
end

return M
