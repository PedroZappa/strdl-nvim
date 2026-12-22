--- Structural navigation units for Strudel live sets.
--
-- Lists mini strings, logical blocks and top-level statements and moves the
-- cursor between them. Opt-in via `config.editor.advanced.navigation`; uses
-- simple line scanning rather than a second parser and never mutates buffer
-- lines. Editor navigation stays separate from the `strudel-lsp-server`
-- contract.
---@module 'strdl.editor.navigation'

local M = {}

local editing = require('strdl.editor.editing')

local enabled = false

--- Enable or disable structural navigation.
---@param opts table|nil Options; `enable == true` activates navigation.
---@return boolean The resulting enabled state.
function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

--- Report whether navigation is enabled.
---@return boolean True while navigation is enabled.
function M.is_enabled()
  return enabled
end

--- Guard that navigation has been enabled before use.
---@throws Error when called before `setup` enabled navigation.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable navigation before using it', 2)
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

--- Test whether a line looks like a top-level statement.
--
-- Recognises declarations, imports/exports, `$:` labels, `await`, `return`,
-- assignments and simple calls by prefix matching.
---@param line string The line to test.
---@return boolean True when the line looks like a statement.
---@private
local function is_statement(line)
  return line:match('^%s*const%s') ~= nil or line:match('^%s*let%s') ~= nil
    or line:match('^%s*var%s') ~= nil or line:match('^%s*await%s') ~= nil
    or line:match('^%s*return%s') ~= nil or line:match('^%s*[%w_$]+%s*=') ~= nil
    or line:match('^%s*[$%w_]+%s*%(') ~= nil
    or line:match('^%s*import%s') ~= nil or line:match('^%s*export%s') ~= nil
    or line:match('^%s*function%s') ~= nil or line:match('^%s*class%s') ~= nil
    or line:match('^%s*[$%w_]+%s*:%s*%S') ~= nil
end

--- List structural units of a buffer.
--
-- Fast units for live sets: `mini` yields mini-notation spans, `node` yields
-- top-level statement lines, and any other value yields logical blocks
-- separated by blank lines. No new parser is used and buffer lines are not
-- mutated.
---@param bufnr bufnr Buffer to scan.
---@param unit string `mini`, `node`, or a block selector.
---@return table[] Units with zero-based `row`, `col` and `label`.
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

--- Move the cursor to the next or previous structural unit.
--
-- Wraps around at the ends. A positive `direction` moves forward, otherwise
-- backward.
---@param bufnr bufnr Buffer to scan.
---@param unit string Unit selector forwarded to `units`.
---@param direction number Positive for next, non-positive for previous.
---@return table|nil The resolved position, or nil when there are no units.
---@note Side effect: moves the cursor.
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

--- Move to the next structural unit.
---@param bufnr bufnr Buffer to scan.
---@param unit string Unit selector.
---@return table|nil The resolved position.
---@see strdl.editor.navigation.jump
function M.next(bufnr, unit)
  return M.jump(bufnr, unit, 1)
end

--- Move to the previous structural unit.
---@param bufnr bufnr Buffer to scan.
---@param unit string Unit selector.
---@return table|nil The resolved position.
---@see strdl.editor.navigation.jump
function M.prev(bufnr, unit)
  return M.jump(bufnr, unit, -1)
end

--- Disable navigation.
---@note Side effect: clears the local enabled flag.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  enabled = false
end

return M
