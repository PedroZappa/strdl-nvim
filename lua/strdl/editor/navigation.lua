local M = {}

local editing = require('strdl.editor.editing')

local enabled = false

function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

function M.is_enabled()
  return enabled
end

local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable navigation before using it', 2)
  end
end

local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
end

local function is_statement(line)
  return line:match('^%s*const%s') ~= nil or line:match('^%s*let%s') ~= nil
    or line:match('^%s*var%s') ~= nil or line:match('^%s*await%s') ~= nil
    or line:match('^%s*return%s') ~= nil or line:match('^%s*[%w_$]+%s*=') ~= nil
    or line:match('^%s*[$%w_]+%s*%(') ~= nil
end

-- Fast structural units for live sets: mini strings, logical blocks, and
-- top-level statements. No new parser and no buffer mutation.
function M.units(bufnr, unit)
  ensure_enabled()
  check_buffer(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  local result = {}
  if unit == 'mini' then
    for _, span in ipairs(editing.mini_spans(bufnr)) do
      result[#result + 1] = { row = span.start_row, col = span.start_col, label = span.text }
    end
  elseif unit == 'node' then
    for row, line in ipairs(lines) do
      if is_statement(line) then
        result[#result + 1] = { row = row - 1, col = #line - #line:match('^%s*'), label = line }
      end
    end
  else
    local in_block = false
    for row, line in ipairs(lines) do
      local blank = line:match('^%s*$') ~= nil
      if not blank and not in_block then
        result[#result + 1] = { row = row - 1, col = 0, label = line }
      end
      in_block = not blank
    end
  end
  return result
end

function M.jump(bufnr, unit, direction)
  ensure_enabled()
  check_buffer(bufnr)
  local positions = M.units(bufnr, unit)
  if #positions == 0 then
    return nil
  end
  local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
  local row, col = cursor[1] - 1, cursor[2]
  local target
  if direction > 0 then
    for index, position in ipairs(positions) do
      if position.row > row or (position.row == row and position.col > col) then
        target = index
        break
      end
    end
    target = target or 1
  else
    for index = #positions, 1, -1 do
      local position = positions[index]
      if position.row < row or (position.row == row and position.col < col) then
        target = index
        break
      end
    end
    target = target or #positions
  end
  local position = positions[target]
  vim.api.nvim_win_set_cursor(vim.api.nvim_get_current_win(), { position.row + 1, position.col })
  return position
end

function M.next(bufnr, unit)
  return M.jump(bufnr, unit, 1)
end

function M.prev(bufnr, unit)
  return M.jump(bufnr, unit, -1)
end

function M.shutdown()
  enabled = false
end

return M
