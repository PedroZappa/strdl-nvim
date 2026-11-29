local M = {}

M.LAYOUT = 'focus'
M.ORIGIN_KEY = 'strdl_focus_origin_win'

function M.project(win, source, origin_win)
  if type(win) ~= 'number' or not vim.api.nvim_win_is_valid(win) then
    return nil
  end
  vim.w[win].strdl_layout = M.LAYOUT
  vim.w[win].strdl_source = source
  if type(origin_win) == 'number' and vim.api.nvim_win_is_valid(origin_win)
    and origin_win ~= win and vim.w[win][M.ORIGIN_KEY] == nil then
    vim.w[win][M.ORIGIN_KEY] = origin_win
  end
  return vim.w[win][M.ORIGIN_KEY]
end

function M.remember(win, source, origin_win)
  if type(win) ~= 'number' or not vim.api.nvim_win_is_valid(win) then
    return nil
  end
  if vim.w[win][M.ORIGIN_KEY] ~= nil then
    return vim.w[win][M.ORIGIN_KEY]
  end
  return M.project(win, source, origin_win)
end

function M.origin(record)
  if type(record) ~= 'table' then
    return nil
  end
  local origin = record.focus_origin_win
  if type(record.win) == 'number' and vim.api.nvim_win_is_valid(record.win) then
    origin = vim.w[record.win][M.ORIGIN_KEY] or origin
  end
  if type(origin) == 'number' and vim.api.nvim_win_is_valid(origin) then
    return origin
  end
  return nil
end

function M.restore(record)
  local origin = M.origin(record)
  if origin and type(record.win) == 'number' and vim.api.nvim_win_is_valid(record.win)
    and vim.api.nvim_get_current_win() == record.win then
    pcall(vim.api.nvim_set_current_win, origin)
  end
  return origin
end

return M
