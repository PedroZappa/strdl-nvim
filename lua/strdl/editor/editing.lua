local M = {}

local eval = require('strdl.eval')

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
    error('strdl.editor: enable the editor engine before using editing helpers', 2)
  end
end

local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
end

-- Returns quoted spans on one line. End columns are exclusive and zero-based.
-- Escaped quotes are skipped and an unclosed quote ends the scan for that line.
local function quoted_spans(line)
  local spans = {}
  local index = 1
  while index <= #line do
    local char = line:sub(index, index)
    if char == "'" or char == '"' then
      local quote = char
      local cursor = index + 1
      local closed = false
      while cursor <= #line do
        local current = line:sub(cursor, cursor)
        if current == '\\' then
          cursor = cursor + 2
        elseif current == quote then
          closed = true
          break
        else
          cursor = cursor + 1
        end
      end
      if not closed then
        break
      end
      spans[#spans + 1] = {
        start_col = index - 1,
        end_col = cursor,
        text = line:sub(index + 1, cursor - 1),
      }
      index = cursor + 1
    else
      index = index + 1
    end
  end
  return spans
end

function M.mini_spans(bufnr)
  ensure_enabled()
  check_buffer(bufnr)
  local spans = {}
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  for row, line in ipairs(lines) do
    for _, span in ipairs(quoted_spans(line)) do
      spans[#spans + 1] = {
        start_row = row - 1,
        start_col = span.start_col,
        end_row = row - 1,
        end_col = span.end_col,
        text = span.text,
      }
    end
  end
  return spans
end

function M.mini_at_cursor(bufnr, row, col)
  ensure_enabled()
  check_buffer(bufnr)
  local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
  local target_row = row or cursor[1] - 1
  local target_col = col or cursor[2]
  for _, span in ipairs(M.mini_spans(bufnr)) do
    if span.start_row == target_row and target_col >= span.start_col
      and target_col < span.end_col then
      return span
    end
  end
  return nil
end

-- Mini-notation steps are whitespace-separated at bracket depth zero.
local function steps(text)
  local result = {}
  local depth = 0
  local start = 1
  for index = 1, #text do
    local char = text:sub(index, index)
    if char == '[' then
      depth = depth + 1
    elseif char == ']' then
      depth = math.max(0, depth - 1)
    elseif char == ' ' and depth == 0 then
      result[#result + 1] = { start = start, stop = index - 1 }
      start = index + 1
    end
  end
  result[#result + 1] = { start = start, stop = #text }
  return result
end

-- Moves the cursor to a step inside the mini string under it. Index is
-- one-based and wraps; returns the resolved index, or nil when not in a mini.
function M.goto_mini_step(bufnr, index)
  ensure_enabled()
  check_buffer(bufnr)
  local span = M.mini_at_cursor(bufnr)
  if not span then
    return nil
  end
  local parts = steps(span.text)
  local resolved = ((index - 1) % #parts) + 1
  local part = parts[resolved]
  if type(vim.api.nvim_win_set_cursor) == 'function' then
    vim.api.nvim_win_set_cursor(vim.api.nvim_get_current_win(), {
      span.start_row + 1,
      span.start_col + part.start,
    })
  end
  return resolved
end

local function line_range(bufnr)
  local row = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())[1] - 1
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  return { start_row = row, start_col = 0, end_row = row, end_col = #line }
end

function M.select_scope(bufnr, scope)
  ensure_enabled()
  check_buffer(bufnr)
  local range
  if scope == 'mini' then
    range = M.mini_at_cursor(bufnr)
  elseif scope == 'node' then
    range = eval.node_range(bufnr)
  elseif scope == 'line' then
    range = line_range(bufnr)
  else
    range = M.mini_at_cursor(bufnr) or eval.node_range(bufnr) or line_range(bufnr)
  end
  if not range then
    return nil
  end
  vim.api.nvim_buf_set_mark(bufnr, '<', range.start_row, range.start_col, {})
  vim.api.nvim_buf_set_mark(bufnr, '>', range.end_row, range.end_col, {})
  return range
end

-- Expands the current selection only when the buffer opted into incremental
-- structural selection. Never rewrites buffer lines.
function M.expand(bufnr)
  ensure_enabled()
  check_buffer(bufnr)
  if vim.b[bufnr].strdl_incremental_selection ~= true then
    return nil
  end
  return M.select_scope(bufnr, 'auto')
end

local function reversed(list)
  local out = {}
  for index = #list, 1, -1 do
    out[#out + 1] = list[index]
  end
  return out
end

local function matching(char)
  if char == '(' then return ')' end
  if char == '[' then return ']' end
  if char == '{' then return '}' end
  return nil
end

local function closing(char)
  if char == ')' then return '(' end
  if char == ']' then return '[' end
  if char == '}' then return '{' end
  return nil
end

-- Finds the bracket matching the one at (row, col), skipping quoted text.
function M.match_bracket(bufnr, row, col)
  ensure_enabled()
  check_buffer(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  if not lines[row + 1] then
    return nil
  end
  local char = lines[row + 1]:sub(col + 1, col + 1)
  local open = matching(char)
  local close = closing(char)
  if not open and not close then
    return nil
  end
  local forward = open ~= nil
  local wanted = forward and open or close
  local depth = 0
  local step = forward and 1 or -1
  local current_row = row + 1
  while current_row >= 1 and current_row <= #lines do
    local line = lines[current_row]
    local quoted = quoted_spans(line)
    local positions = {}
    for index = 1, #line do
      local in_quote = false
      for _, span in ipairs(quoted) do
        if index - 1 >= span.start_col and index - 1 < span.end_col then
          in_quote = true
          break
        end
      end
      if not in_quote then
        positions[#positions + 1] = index
      end
    end
    local order = forward and positions or reversed(positions)
    for _, index in ipairs(order) do
      if (current_row - 1 ~= row or index - 1 ~= col) then
        local candidate = line:sub(index, index)
        if candidate == char then
          depth = depth + 1
        elseif candidate == wanted then
          if depth == 0 then
            return { row = current_row - 1, col = index - 1 }
          end
          depth = depth - 1
        end
      end
    end
    current_row = current_row + step
  end
  return nil
end

function M.goto_matching_bracket(bufnr)
  ensure_enabled()
  local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
  local match = M.match_bracket(bufnr, cursor[1] - 1, cursor[2])
  if not match then
    return false
  end
  vim.api.nvim_win_set_cursor(vim.api.nvim_get_current_win(), { match.row + 1, match.col })
  return true
end

-- Computes a line's indent from the previous non-empty line and bracket
-- balance. Only the target line changes, so the edit stays small and undoable.
function M.indent(bufnr, row)
  ensure_enabled()
  check_buffer(bufnr)
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  local line = lines[row + 1]
  if not line then
    return false
  end
  local shift = vim.bo[bufnr].shiftwidth
  if type(shift) ~= 'number' or shift <= 0 then
    shift = 2
  end
  local base = 0
  for index = row - 1, 0, -1 do
    local previous = lines[index + 1]
    if previous and previous:match('%S') then
      base = #previous:match('^%s*')
      local last = previous:sub(-1)
      if matching(last) then
        base = base + shift
      end
      break
    end
  end
  local stripped = line:match('^%s*(.-)$')
  if closing(stripped:sub(1, 1)) then
    base = math.max(0, base - shift)
  end
  local updated = string.rep(' ', base) .. stripped
  if updated == line then
    return false
  end
  vim.api.nvim_buf_set_lines(bufnr, row, row + 1, false, { updated })
  return true
end

return M
