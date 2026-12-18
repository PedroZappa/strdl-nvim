--- Editor-side song-structure scaffold insertion.
--
-- Owns the fixed template behind `:StrdlScaffold` and `<leader>sC`. The edit
-- inserts valid Strudel source at the pinned `arrange` contract: four named
-- top-level sections followed by one `arrange` timeline. It is explicit,
-- bounded and undoable in one step, and never evaluates, grants consent or
-- starts a runtime. The template is plain text the user edits by hand.
---@module 'strdl.scaffold'

local M = {}

local notify = require('strdl.notify')

--- Section names in declaration and timeline order.
---@type string[]
local SECTIONS = { 'intro', 'verse', 'chorus', 'outro' }

--- Cycle counts paired with `SECTIONS` in the fixed template.
---@type integer[]
local CYCLES = { 4, 8, 8, 4 }

--- Maximum accepted template size in bytes.
---@type integer
local MAX_BYTES = 1024

--- Maximum accepted template line count.
---@type integer
local MAX_LINES = 32

--- Maximum cycle count for one arrange section.
---@type integer
local MAX_CYCLES = 64

--- Build an `{ code, message }` error for a refused scaffold edit.
---@param code string Stable error code.
---@param message string Human-readable reason.
---@return table Error carrying `code` and `message`.
---@private
local function fail(code, message)
  return { code = code, message = message }
end

--- Report a refusal or outcome non-modally without ever raising.
---@param message string Text to show.
---@param level string|nil Optional log level name: `'warn'` or `'info'`.
---@return nil Nothing; the function notifies.
---@private
local function report(message, level)
  local level_id = level == 'warn' and vim.log.levels.WARN or vim.log.levels.INFO
  notify.safe('strdl.nvim scaffold: ' .. message, level_id, { title = 'strdl.nvim' })
end

--- Build the fixed scaffold as buffer lines.
---
--- Declarations use plain `const` bindings and mini-notation note patterns so
--- each section can be evaluated on its own. The `arrange` call is the single
--- whole-buffer timeline; no prompt, evaluation or consent is involved.
---@return string[] Template lines in insertion order.
function M.lines()
  return {
    'const intro = note("<c4 e4 g4 b4>").sound("sine")',
    'const verse = note("<c4 d4 e4 g4>*2").sound("triangle")',
    'const chorus = note("<g4 b4 d5 e5>").sound("sawtooth").gain(0.6)',
    'const outro = note("<c4 g3 e4 c4>").sound("sine").gain(0.7)',
    '',
    'arrange(',
    '  [4, intro],',
    '  [8, verse],',
    '  [8, chorus],',
    '  [4, outro]',
    ')',
  }
end

--- Check a candidate scaffold structurally without running Strudel.
---
--- Validates line and byte bounds, single-line text, four allowlisted `const`
--- declarations, a blank separator, an `arrange(` call, four bounded
--- `[cycles, name]` pairs in declaration order, and the closing parenthesis.
--- No network, parser binary or runtime is consulted.
---@param lines string[] Candidate template lines.
---@return boolean True when the candidate matches the bounded scaffold shape.
---@return table|nil `invalid_template` error with a reason.
function M.validate(lines)
  if type(lines) ~= 'table' or #lines ~= 11 or #lines > MAX_LINES then
    return false, fail('invalid_template', 'scaffold has an invalid line count')
  end
  local bytes = 0
  for _, line in ipairs(lines) do
    if type(line) ~= 'string' or line:find('%c') then
      return false, fail('invalid_template', 'scaffold lines must be single-line strings')
    end
    bytes = bytes + #line + 1
  end
  if bytes > MAX_BYTES then
    return false, fail('invalid_template', 'scaffold exceeds ' .. MAX_BYTES .. ' bytes')
  end
  for index, name in ipairs(SECTIONS) do
    local line = lines[index]
    if type(line) ~= 'string'
        or not line:match('^const ' .. name .. ' = note%(".+"%)%..+$') then
      return false, fail('invalid_template', 'scaffold section ' .. name .. ' is malformed')
    end
  end
  if lines[5] ~= '' or lines[6] ~= 'arrange(' or lines[11] ~= ')' then
    return false, fail('invalid_template', 'scaffold arrange block is malformed')
  end
  for offset, name in ipairs(SECTIONS) do
    local line = lines[6 + offset]
    local cycles, section = line:match('^  %[(%d+), (%w+)%],?$')
    local count = tonumber(cycles) or 0
    if not section or section ~= name or count < 1 or count > MAX_CYCLES then
      return false, fail('invalid_template', 'scaffold arrange pair ' .. name .. ' is malformed')
    end
  end
  return true, nil
end

--- Insert the validated scaffold into one Strudel buffer in one undo step.
---
--- Requires a valid Strudel buffer. `opts.row` selects a zero-based insertion
--- row; without it the current window cursor row is used, or row 0 when the
--- buffer is not visible. The cursor moves to the first inserted line when a
--- window is available. Refusals emit a non-modal warning. Nothing is
--- evaluated and no session is touched.
---@param bufnr bufnr Target buffer.
---@param opts table|nil Options: `row` overrides the insertion row.
---@return table|nil Result with `bufnr`, `changed`, `inserted_lines` and `row`.
---@return table|nil `invalid_bufnr`, `not_strudel` or `invalid_template` error.
function M.apply(bufnr, opts)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    local err = fail('invalid_bufnr', 'scaffold requires a valid buffer')
    report(err.message, 'warn')
    return nil, err
  end
  if vim.bo[bufnr].filetype ~= 'strudel' then
    local err = fail('not_strudel', 'scaffold is only available in Strudel buffers')
    report(err.message, 'warn')
    return nil, err
  end
  local options = type(opts) == 'table' and opts or {}
  local lines = M.lines()
  local valid, validate_err = M.validate(lines)
  if not valid then
    report(validate_err.message, 'warn')
    return nil, validate_err
  end

  local row = options.row
  if type(row) ~= 'number' or row < 0 then
    local win = vim.fn.win_findbuf(bufnr)[1]
    row = win and vim.api.nvim_win_get_cursor(win)[1] - 1 or 0
  end
  row = math.floor(row)

  local win = vim.fn.win_findbuf(bufnr)[1]
  local cursor = win and vim.api.nvim_win_get_cursor(win) or nil
  vim.api.nvim_buf_set_lines(bufnr, row, row, false, lines)
  if win and cursor then
    pcall(vim.api.nvim_win_set_cursor, win, { row + 1, cursor[2] or 0 })
  end

  report('song scaffold inserted', 'info')
  return { bufnr = bufnr, changed = true, inserted_lines = #lines, row = row }, nil
end

return M
