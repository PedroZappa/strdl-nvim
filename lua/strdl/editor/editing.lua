--- Buffer-local editing helpers for Strudel live sets.
--
-- Finds mini-notation spans, resolves evaluation scopes, moves between matching
-- brackets and computes indentation. Opt-in via `config.editor.enable`; every
-- helper first requires the engine to be enabled and a valid buffer. Mini spans
-- come from the pinned Tree-sitter grammar's `mini_pattern` nodes, while the
-- bracket scan masks quoted text with its own line pass; none of these helpers
-- rewrite buffer lines except `indent`, which changes a single line. These
-- helpers stay separate from the `strudel-lsp-server` contract.
---@module 'strdl.editor.editing'

local M = {}

local eval = require('strdl.eval')
local ts = require('strdl.ts')

local MAX_TREE_DEPTH = 64
local MAX_NODE_CHILDREN = 1024
local MINI_STRING_TYPES = { string = true, template_string = true }

local enabled = false

--- Enable or disable the editing helpers.
---@param opts table|nil Options; `enable == true` activates the helpers.
---@return boolean The resulting enabled state.
function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

--- Report whether the editing helpers are enabled.
---@return boolean True while editing helpers are enabled.
function M.is_enabled()
  return enabled
end

--- Guard that the editor engine has been enabled before editing.
---@throws Error when called before setup enabled the engine.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable the editor engine before using editing helpers', 2)
  end
end

--- Validate a buffer handle before a buffer API call.
---@param bufnr bufnr Valid, open buffer number.
---@throws Error when `bufnr` is not a valid buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
end

--- Scan one line into comment/quote-masked code and quoted spans.
--
-- Tracks quotes before comments so `//` inside a URL string is not mistaken
-- for a comment. Returns a same-length string with non-code characters blanked
-- plus half-open, zero-based `[start_col, end_col)` spans for closed quotes.
---@param line string The line to scan.
---@param in_block boolean Whether a block comment is open from an earlier line.
---@return string Same-length line with comments and quoted contents blanked.
---@return table[] Spans with `start_col`, `end_col` and inner `text`.
---@return boolean Whether a block comment remains open after `line`.
---@private
local function scan_line(line, in_block)
  local chars = vim.split(line, '', { plain = true })
  local spans = {}
  local index = 1
  while index <= #chars do
    local char = chars[index]
    local next_char = chars[index + 1]
    if in_block then
      if char == '*' and next_char == '/' then
        chars[index] = ' '
        chars[index + 1] = ' '
        index = index + 2
        in_block = false
      else
        chars[index] = ' '
        index = index + 1
      end
    elseif (char == '/' and next_char == '/') or (char == '-' and next_char == '-') then
      for pos = index, #chars do
        chars[pos] = ' '
      end
      break
    elseif char == '/' and next_char == '*' then
      chars[index] = ' '
      chars[index + 1] = ' '
      index = index + 2
      in_block = true
    elseif char == "'" or char == '"' then
      local quote = char
      local start = index
      chars[index] = ' '
      index = index + 1
      local closed = false
      while index <= #chars do
        local current = chars[index]
        if current == '\\' then
          chars[index] = ' '
          if index + 1 <= #chars then
            chars[index + 1] = ' '
          end
          index = index + 2
        elseif current == quote then
          chars[index] = ' '
          index = index + 1
          closed = true
          break
        else
          chars[index] = ' '
          index = index + 1
        end
      end
      if not closed then
        break
      end
      spans[#spans + 1] = {
        start_col = start - 1,
        end_col = index - 1,
        text = line:sub(start + 1, index - 2),
      }
    else
      index = index + 1
    end
  end
  return table.concat(chars), spans, in_block
end

--- Read a Tree-sitter node's type without letting a malformed node abort.
---@param node table|userdata Tree-sitter node.
---@return string|nil Node type, or nil when unavailable.
---@private
local function node_type(node)
  if type(node) ~= 'table' and type(node) ~= 'userdata' then
    return nil
  end
  local ok, value = pcall(function() return node:type() end)
  return ok and type(value) == 'string' and value or nil
end

--- Read a Tree-sitter node's zero-based byte range safely.
---@param node table|userdata Tree-sitter node.
---@return number|nil Start row.
---@return number|nil Start byte column.
---@return number|nil End row.
---@return number|nil End byte column.
---@private
local function node_range(node)
  local ok, sr, sc, er, ec = pcall(function() return node:range() end)
  if not ok or type(sr) ~= 'number' or type(sc) ~= 'number'
    or type(er) ~= 'number' or type(ec) ~= 'number' then
    return nil, nil, nil, nil
  end
  return sr, sc, er, ec
end

--- Read the `pattern` field child of a recognized string node.
---
--- The pinned grammar attaches `mini_pattern` only to double-quoted strings
--- and untagged template literals, leaving single-quoted and protected strings
--- as ordinary JavaScript strings.
---@param node table|userdata `string` or `template_string` Tree-sitter node.
---@return table|userdata|nil The `mini_pattern` child, or nil.
---@private
local function pattern_child(node)
  local ok, child = pcall(function() return node:child_by_field_name('pattern') end)
  if ok and child and node_type(child) == 'mini_pattern' then
    return child
  end
  local count_ok, count = pcall(function() return node:named_child_count() end)
  if not count_ok or type(count) ~= 'number' then
    return nil
  end
  for index = 0, math.min(count - 1, MAX_NODE_CHILDREN) do
    local child_ok, candidate = pcall(function() return node:named_child(index) end)
    if child_ok and candidate and node_type(candidate) == 'mini_pattern' then
      return candidate
    end
  end
  return nil
end

--- Extract buffer text covered by a zero-based, byte-column range.
---@param bufnr bufnr Buffer to read.
---@param sr number Start row.
---@param sc number Start byte column.
---@param er number End row.
---@param ec number End byte column.
---@return string|nil Covered text, or nil when a row is unavailable.
---@private
local function range_text(bufnr, sr, sc, er, ec)
  local lines = vim.api.nvim_buf_get_lines(bufnr, sr, er + 1, false)
  local needed = er - sr + 1
  if #lines < needed then
    return nil
  end
  if needed == 1 then
    return lines[1]:sub(sc + 1, ec)
  end
  local parts = { lines[1]:sub(sc + 1) }
  for index = 2, needed - 1 do
    parts[#parts + 1] = lines[index]
  end
  parts[#parts + 1] = lines[needed]:sub(1, ec)
  return table.concat(parts, '\n')
end

--- Find every mini-notation string in a buffer.
--
-- Walks the pinned Tree-sitter CST for `string` and `template_string` nodes
-- carrying a `mini_pattern` field, so only the grammar's recognized mini
-- strings are reported. Returns an empty list when no compatible parser is
-- available; it never falls back to a second lexical scanner.
---@param bufnr bufnr Buffer to scan.
---@return table[] Spans with zero-based `start_row`, `start_col`, `end_row`,
--   `end_col` and the `text` inside the mini pattern.
function M.mini_spans(bufnr)
  ensure_enabled()
  check_buffer(bufnr)
  local root_ok, root = pcall(ts.root, bufnr)
  if not root_ok or not root then
    return {}
  end
  local spans = {}
  ---@param node table|userdata Current Tree-sitter node.
  ---@param depth number Current traversal depth.
  local function visit(node, depth)
    if depth > MAX_TREE_DEPTH or (type(node) ~= 'table' and type(node) ~= 'userdata') then
      return
    end
    local kind = node_type(node)
    if kind and MINI_STRING_TYPES[kind] then
      local pattern = pattern_child(node)
      if pattern then
        local sr, sc, er, ec = node_range(pattern)
        if sr then
          local text = range_text(bufnr, sr, sc, er, ec)
          if text then
            spans[#spans + 1] = {
              start_row = sr, start_col = sc, end_row = er, end_col = ec,
              text = text,
            }
          end
        end
      end
    end
    local count_ok, count = pcall(function() return node:named_child_count() end)
    if not count_ok or type(count) ~= 'number' then
      return
    end
    for index = 0, math.min(count - 1, MAX_NODE_CHILDREN) do
      local child_ok, child = pcall(function() return node:named_child(index) end)
      if child_ok and child then
        visit(child, depth + 1)
      end
    end
  end
  visit(root, 0)
  return spans
end

--- Test whether a zero-based position lies inside a half-open mini span.
--
-- Handles single-row and multi-row `mini_pattern` ranges: interior rows match
-- at any column, while start and end rows enforce their byte-column bounds.
---@param span table Span with `start_row`, `start_col`, `end_row`, `end_col`.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@return boolean True when the position lies inside the span.
function M.mini_contains(span, row, col)
  if row < span.start_row or row > span.end_row then
    return false
  end
  if row == span.start_row and col < span.start_col then
    return false
  end
  if row == span.end_row and col >= span.end_col then
    return false
  end
  return true
end

--- Find the mini-notation span containing a position.
--
-- Falls back to the current window cursor when `row` or `col` is omitted.
---@param bufnr bufnr Buffer to scan.
---@param row number|nil Zero-based row; defaults to the cursor row.
---@param col number|nil Zero-based column; defaults to the cursor column.
---@return table|nil The containing span, or nil when the position is outside
--   every mini string.
function M.mini_at_cursor(bufnr, row, col)
  ensure_enabled()
  check_buffer(bufnr)
  local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
  local target_row = row or cursor[1] - 1
  local target_col = col or cursor[2]
  for _, span in ipairs(M.mini_spans(bufnr)) do
    if M.mini_contains(span, target_row, target_col) then
      return span
    end
  end
  return nil
end

--- Split mini-notation text into whitespace-separated steps.
--
-- Whitespace inside square brackets does not split a step.
---@param text string Mini-notation text.
---@return table[] Ranges with one-based `start` and `stop` byte offsets.
---@private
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
    elseif char:match('%s') and depth == 0 then
      result[#result + 1] = { start = start, stop = index - 1 }
      start = index + 1
    end
  end
  result[#result + 1] = { start = start, stop = #text }
  return result
end

--- Move the cursor to a step of the mini string under it.
--
-- The index is one-based and wraps around.
---@param bufnr bufnr Buffer containing the mini string.
---@param index number One-based step index.
---@return number|nil The resolved step index, or nil when not inside a mini.
---@note Side effect: moves the cursor when a mini span is found.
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

--- Build a range covering the cursor's current line.
---@param bufnr bufnr Buffer to read.
---@return table A zero-based range spanning the whole line.
---@private
local function line_range(bufnr)
  local row = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())[1] - 1
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  return { start_row = row, start_col = 0, end_row = row, end_col = #line }
end

--- Resolve an evaluation scope and set the buffer's visual marks.
--
-- `scope` selects `mini`, `node`, `line`, or `auto` (the default), which prefers
-- a mini span, then a node range from `eval.node_range`, then the current line.
---@param bufnr bufnr Target buffer.
---@param scope string|nil One of `mini`, `node`, `line` or `auto`.
---@return table|nil The resolved range, or nil when no scope was found.
---@note Side effect: sets the `'<` and `'>` marks; buffer lines are unchanged.
---@see strdl.eval.node_range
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
  vim.api.nvim_buf_set_mark(bufnr, '<', range.start_row + 1, range.start_col, {})
  vim.api.nvim_buf_set_mark(bufnr, '>', range.end_row + 1, range.end_col, {})
  return range
end

--- Expand the current selection when incremental selection is opted in.
--
-- Acts only when the buffer variable `strdl_incremental_selection` is `true`.
-- Never rewrites buffer lines.
---@param bufnr bufnr Target buffer.
---@return table|nil The resolved `auto` scope, or nil when not opted in.
function M.expand(bufnr)
  ensure_enabled()
  check_buffer(bufnr)
  if vim.b[bufnr].strdl_incremental_selection ~= true then
    return nil
  end
  return M.select_scope(bufnr, 'auto')
end

--- Copy a list into reverse order.
---@param list table[] Source list.
---@return table[] A new list with the elements reversed.
---@private
local function reversed(list)
  local out = {}
  for index = #list, 1, -1 do
    out[#out + 1] = list[index]
  end
  return out
end

--- Map an opening bracket to its closing counterpart.
---@param char string One character.
---@return string|nil The matching closer, or nil for a non-bracket.
---@private
local function matching(char)
  if char == '(' then return ')' end
  if char == '[' then return ']' end
  if char == '{' then return '}' end
  return nil
end

--- Map a closing bracket to its opening counterpart.
---@param char string One character.
---@return string|nil The matching opener, or nil for a non-bracket.
---@private
local function closing(char)
  if char == ')' then return '(' end
  if char == ']' then return '[' end
  if char == '}' then return '{' end
  return nil
end

--- Find the bracket matching the one at a position.
--
-- Scans forward from an opener or backward from a closer, skipping quoted text.
---@param bufnr bufnr Buffer to scan.
---@param row number Zero-based row of the bracket.
---@param col number Zero-based column of the bracket.
---@return table|nil `{ row = ..., col = ... }` of the match, or nil.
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
  local in_block = false
  while current_row >= 1 and current_row <= #lines do
    local line = lines[current_row]
    local code, _, after_block = scan_line(line, in_block)
    in_block = after_block
    local positions = {}
    for index = 1, #code do
      if code:sub(index, index) ~= ' ' then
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

--- Move the cursor to the bracket matching the one under it.
---@param bufnr bufnr Buffer to scan.
---@return boolean `true` when a match was found and the cursor was moved.
---@note Side effect: moves the cursor on a successful match.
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

--- Reindent one line from the previous non-empty line and bracket balance.
--
-- Uses `shiftwidth` (falling back to 2). Only the target line changes, so the
-- edit stays small and undoable.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based row to reindent.
---@return boolean `true` when the line changed, `false` when it did not or the
--   row does not exist.
---@note Side effect: rewrites the target buffer line.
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
