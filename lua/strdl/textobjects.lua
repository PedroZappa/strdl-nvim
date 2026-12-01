local M = {}

local config = require('strdl.config')

local function cfg()
  return config.get() or config.defaults()
end

local function fragment_bounds(bufnr, around)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row = cursor[1] - 1
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  local n = #lines
  if n == 0 then
    return { start_row = 0, end_row = 0 }
  end
  if row < 0 or row >= n then
    row = math.max(0, math.min(n - 1, row))
  end
  if lines[row + 1] == nil then
    lines[row + 1] = ''
  end

  local start_row = row
  while start_row > 0 and lines[start_row] ~= '' do
    start_row = start_row - 1
  end
  if lines[start_row] == '' and start_row < row then
    start_row = start_row + 1
  end

  local end_row = row
  while end_row < n - 1 and lines[end_row + 2] ~= '' do
    end_row = end_row + 1
  end

  if around then
    if start_row > 0 then
      start_row = start_row - 1
    end
    if end_row < n - 1 then
      end_row = end_row + 1
    end
  end

  if start_row > end_row then
    start_row = end_row
  end

  return { start_row = start_row, end_row = end_row }
end

function M.inner(bufnr)
  return fragment_bounds(bufnr, false)
end

function M.around(bufnr)
  return fragment_bounds(bufnr, true)
end

function M.select(kind, bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local bounds = kind == 'around' and M.around(bufnr) or M.inner(bufnr)
  if not bounds then
    return false
  end
  vim.api.nvim_win_set_cursor(0, { bounds.start_row + 1, 0 })
  vim.cmd('normal! V')
  vim.api.nvim_win_set_cursor(0, { bounds.end_row + 1, 0 })
  return true
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  local enabled = opts.enable
  if enabled == nil then
    enabled = (cfg().keymaps or {}).textobjects == true
  end
  if not enabled then
    return {}
  end
  local created = {}
  local function map(lhs, kind)
    if vim.fn.maparg(lhs, 'x') ~= '' or vim.fn.maparg(lhs, 'o') ~= '' then
      return
    end
    vim.keymap.set({ 'x', 'o' }, lhs, function()
      M.select(kind, vim.api.nvim_get_current_buf())
    end, { silent = true, desc = 'Strudel ' .. kind .. ' composition fragment' })
    created[#created + 1] = lhs
  end
  map('ic', 'inner')
  map('ac', 'around')
  return created
end

return M