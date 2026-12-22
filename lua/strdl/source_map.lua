--- Shared mapping of evaluated source anchors to runtime event ranges.
--
-- Records the buffer and range of each evaluation, keyed by session, and
-- converts Strudel source offsets into buffer positions for visual consumers.
-- Owned by no single visual module. Anchors are cleared on `VimLeavePre` and
-- can be dropped per session or globally.
---@module 'strdl.source_map'

local M = {}

-- Shared Strudel intelligence: bridges eval source anchors to runtime events.
-- This is deliberately not owned by any single visual consumer.
local AUGROUP = 'strdl_source_map'
local NS = vim.api.nvim_create_namespace('strdl_source_map')
local MAX_CODE_LINES = 256
local anchors = {}
local latest = nil

--- Place a row-following anchor extmark in a buffer.
--
-- Neovim moves extmarks when lines are inserted or deleted above them, so an
-- anchor backed by an extmark keeps pointing at the evaluated code after edits.
-- The row is clamped to the current buffer; placement failures return nil so
-- callers fall back to the stored numeric row.
---@param bufnr bufnr Buffer holding the evaluated code.
---@param row number Zero-based row to mark.
---@return number|nil Extmark id, or nil when placement fails.
---@private
local function place_anchor(bufnr, row)
  local count = vim.api.nvim_buf_line_count(bufnr)
  local target = math.max(0, math.min(math.floor(row), count - 1))
  local ok, id = pcall(vim.api.nvim_buf_set_extmark, bufnr, NS, target, 0, {})
  if ok and type(id) == 'number' then
    return id
  end
  return nil
end

--- Remove an anchor's extmarks.
---@param anchor table|nil Anchor whose code, range and per-line marks are removed.
---@return boolean Always true.
---@note Side effect: deletes extmarks from the anchor's buffer.
---@private
local function drop_marks(anchor)
  if type(anchor) ~= 'table' then
    return true
  end
  if vim.api.nvim_buf_is_valid(anchor.bufnr) then
    for _, key in ipairs({ 'code_mark', 'range_mark' }) do
      if type(anchor[key]) == 'number' then
        pcall(vim.api.nvim_buf_del_extmark, anchor.bufnr, NS, anchor[key])
      end
    end
    if type(anchor.line_marks) == 'table' then
      for _, id in ipairs(anchor.line_marks) do
        if type(id) == 'number' then
          pcall(vim.api.nvim_buf_del_extmark, anchor.bufnr, NS, id)
        end
      end
    end
  end
  anchor.code_mark = nil
  anchor.range_mark = nil
  anchor.line_marks = nil
  return true
end

--- Read an extmark's current row.
---@param bufnr bufnr Buffer holding the mark.
---@param id number|nil Extmark id.
---@param fallback number Row to use when the mark is gone.
---@return number Current zero-based row, or `fallback`.
---@private
local function mark_row(bufnr, id, fallback)
  if type(id) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return fallback
  end
  local ok, position = pcall(vim.api.nvim_buf_get_extmark_by_id, bufnr, NS, id, {})
  if ok and type(position) == 'table' and type(position[1]) == 'number' then
    return position[1]
  end
  return fallback
end

--- Synchronise an anchor's stored rows with its live extmarks.
--
-- Edits above the evaluated code move the extmarks but leave numeric rows
-- behind. Both the code start and the evaluated range are refreshed in place
-- so every consumer of `resolve` sees the current buffer positions.
---@param anchor table|nil Anchor to refresh.
---@return table|nil The same anchor, or nil when none was supplied.
---@note Side effect: mutates `code_start_row`, `range.start_row` and `range.end_row`.
---@private
local function refresh_anchor(anchor)
  if type(anchor) ~= 'table' or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    return anchor
  end
  if anchor.code_mark then
    anchor.code_start_row = mark_row(anchor.bufnr, anchor.code_mark, anchor.code_start_row)
  end
  if anchor.range_mark and type(anchor.range) == 'table' then
    local row = mark_row(anchor.bufnr, anchor.range_mark, anchor.range_row or anchor.range.start_row)
    local delta = row - (anchor.range_row or anchor.range.start_row or row)
    anchor.range.start_row = row
    if type(anchor.range.end_row) == 'number' then
      anchor.range.end_row = math.max(row, anchor.range.end_row + delta)
    end
    anchor.range_row = row
  end
  return anchor
end

--- Locate the buffer row of the first composed code line.
--
-- Definitions may be prepended from anywhere in the buffer, so searches first
-- upward from `start_row` and then downward. Returns nil when the line is
-- absent.
---@param lines string[] Full buffer lines.
---@param start_row number Zero-based row to start searching from.
---@param first string First line of composed code.
---@return number|nil Zero-based buffer row of `first`.
---@private
local function first_code_row(lines, start_row, first)
  for row = math.max(0, start_row), 0, -1 do
    if lines[row + 1] == first then
      return row
    end
  end
  for row = start_row + 1, #lines - 1 do
    if lines[row + 1] == first then
      return row
    end
  end
  return nil
end

--- Resolve the buffer row of one composed code line, preferring the nearest row.
---
--- Definitions may be prepended from non-adjacent buffer lines, so each code
--- line gets its own row-following extmark rather than assuming consecutive rows.
---@param by_text table Buffer rows indexed by line text.
---@param start_row number Zero-based row of the first composed line.
---@param text string Composed code line text.
---@param used table<number,boolean> Rows already assigned to another code line.
---@return number Zero-based buffer row for `text`.
---@private
local function code_line_row(by_text, start_row, text, used)
  local candidates = by_text[text]
  if not candidates then
    return start_row
  end
  local best, best_distance = nil, math.huge
  for _, row in ipairs(candidates) do
    if not used[row] then
      local distance = math.abs(row - start_row)
      if distance < best_distance then
        best, best_distance = row, distance
      end
    end
  end
  if best then
    used[best] = true
    return best
  end
  return start_row
end

--- Record an evaluation's source anchor.
--
-- Accepts data with a valid `bufnr`, a `range` table and an optional session
-- name, code string and range. Fragment evaluations can prepend definition
-- lines to the composed code, so the first composed line is located in the
-- buffer and stored as the offset base. A bounded set of per-code-line marks
-- keeps offsets attached to their original line when lines are inserted inside
-- the evaluated range. The anchor is stored under its session and as the global
-- latest; invalid input changes nothing.
---@param data table Eval payload with `bufnr`, `range`, optional `session` and `code`.
---@return boolean True when the anchor was recorded.
---@note Side effect: replaces the session's row-following anchor extmarks.
function M.note_eval(data)
  if type(data) ~= 'table' or type(data.bufnr) ~= 'number'
    or type(data.range) ~= 'table' or not vim.api.nvim_buf_is_valid(data.bufnr) then
    return false
  end
  local code_start_row = type(data.range.start_row) == 'number' and data.range.start_row or 0
  if type(data.code) == 'string' then
    local first = data.code:match('^([^\r\n]*)')
    if type(first) == 'string' and first ~= '' then
      local lines = vim.api.nvim_buf_get_lines(data.bufnr, 0, -1, false)
      code_start_row = first_code_row(lines, code_start_row, first) or code_start_row
    end
  end
  local session = type(data.session) == 'string' and data.session or 'default'
  if anchors[session] then
    drop_marks(anchors[session])
  end
  local anchor = {
    bufnr = data.bufnr,
    range = vim.deepcopy(data.range),
    range_row = type(data.range.start_row) == 'number' and data.range.start_row or 0,
    code_start_row = code_start_row,
    session = session,
    code = type(data.code) == 'string' and data.code or nil,
  }
  anchor.code_mark = place_anchor(data.bufnr, code_start_row)
  anchor.range_mark = place_anchor(data.bufnr, anchor.range_row)
  -- Each evaluated code line gets its own row-following mark. The helper's
  -- offsets are relative to this code text, so a line inserted *inside* the
  -- evaluated range must not shift later tokens onto an earlier line.
  if type(anchor.code) == 'string' then
    local code_lines = vim.split(anchor.code, '\n', { plain = true })
    if #code_lines <= MAX_CODE_LINES then
      local buffer_lines = vim.api.nvim_buf_get_lines(data.bufnr, 0, -1, false)
      -- Index buffer rows once; repeated full scans per code line are O(L*N).
      local by_text = {}
      for row, line in ipairs(buffer_lines) do
        local rows = by_text[line]
        if rows then
          rows[#rows + 1] = row - 1
        else
          by_text[line] = { row - 1 }
        end
      end
      local used = { [code_start_row] = true }
      anchor.code_lines = code_lines
      anchor.line_marks = {}
      for index, code_line in ipairs(code_lines) do
        local row = index == 1 and code_start_row
          or code_line_row(by_text, code_start_row, code_line, used)
        anchor.line_marks[index] = place_anchor(data.bufnr, row)
      end
    end
  end
  anchors[anchor.session] = anchor
  latest = anchor
  return true
end

--- Resolve the current source anchor.
--
-- Selects the anchor for `opts.session` when given, otherwise the latest one.
-- An anchor whose buffer is no longer valid, or one that does not match an
-- explicit `opts.bufnr`, is treated as unavailable.
-- Rows are synchronised with the anchor's extmarks before returning, so edits
-- above the evaluated code keep every consumer on the current buffer rows.
---@param opts table|nil Options: `session` string and `bufnr` buffer filter.
---@return table|nil The resolved anchor, or nil when none is valid.
function M.resolve(opts)
  opts = type(opts) == 'table' and opts or {}
  local anchor = opts.session and anchors[opts.session] or latest
  if not anchor or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    return nil
  end
  if opts.bufnr and anchor.bufnr ~= opts.bufnr then
    return nil
  end
  return refresh_anchor(anchor)
end

-- Converts a Strudel source offset (relative to the evaluated code) into a
-- buffer range. Helper offsets count UTF-16 code units while extmark columns
-- are byte indices, so non-ASCII text is converted rather than charged as one
-- byte per unit. Offsets that do not resolve are rejected.
--- Count a line's UTF-16 code units, matching the helper's source offsets.
---@param line string Buffer line text.
---@return number UTF-16 length, or the byte length when no Neovim helper exists.
---@private
local function utf16_length(line)
  if type(vim.str_utfindex) == 'function' then
    local ok, length = pcall(vim.str_utfindex, line, #line, true)
    if ok and type(length) == 'number' then
      return length
    end
  end
  return #line
end

--- Convert a UTF-16 column within a line into a byte column for extmarks.
---@param line string Buffer line text.
---@param column number UTF-16 offset from the line start.
---@return number Byte column clamped to the line length.
---@private
local function byte_column(line, column)
  if type(vim.str_byteindex) == 'function' then
    local ok, byte = pcall(vim.str_byteindex, line, math.max(0, math.floor(column)), true)
    if ok and type(byte) == 'number' then
      return math.min(math.max(0, byte), #line)
    end
  end
  return math.min(math.max(0, math.floor(column)), #line)
end

--- Map a source offset to a line of the original evaluated code.
--
-- Uses the code text recorded at evaluation time, not the current buffer, so
-- offsets stay attached to the right code line when lines are inserted inside
-- the evaluated range. A trailing offset resolves to the end of its line.
---@param code_lines string[] Original evaluated code lines.
---@param offset number Source offset in UTF-16 units.
---@return number|nil One-based code line index, or nil when unresolved.
---@return number|nil UTF-16 column within that line, or nil when unresolved.
---@private
local function code_line_position(code_lines, offset)
  local consumed = 0
  for index, line in ipairs(code_lines) do
    local units = utf16_length(line)
    if offset <= consumed + units or index == #code_lines then
      return index, math.max(0, offset - consumed)
    end
    consumed = consumed + units + 1
  end
  return nil, nil
end

--- Convert a source offset into a buffer row and column.
--
-- Walks lines from `base_row`, charging one UTF-16 unit per line break. Offsets
-- that fall outside the supplied lines are rejected instead of guessed.
---@param lines string[] Buffer lines starting at `base_row`.
---@param base_row number Zero-based row of the first line.
---@param offset number Source offset in UTF-16 units relative to the code.
---@return number|nil Zero-based buffer row, or nil when unresolved.
---@return number|nil Byte column in that row, or nil when unresolved.
---@private
local function offset_to_position(lines, base_row, offset)
  local consumed = 0
  for index, line in ipairs(lines) do
    local units = utf16_length(line)
    if offset <= consumed + units then
      return base_row + index - 1, byte_column(line, offset - consumed)
    end
    consumed = consumed + units + 1
  end
  return nil
end

--- Map a source offset range onto a buffer range.
--
-- Validates the anchor's buffer, non-negative ordered offsets and bounds
-- against the buffer's line content in UTF-16 units. Returned columns are byte
-- offsets clamped to line length; unresolved or invalid input yields nil.
-- The anchor's rows are synchronised with its extmarks first. When the anchor
-- has per-code-line marks, offsets are resolved against the recorded code and
-- each line is placed at its current row, so insertions above or inside the
-- evaluated code keep tokens on their own lines.
---@param anchor table Source anchor from `resolve` or `note_eval`.
---@param start_offset number Inclusive source start offset.
---@param stop_offset number Source stop offset; must be >= start.
---@return table|nil Range with `start_row`, `start_col`, `end_row`, `end_col`.
---@see strdl.source_map.offset_to_position
function M.locate(anchor, start_offset, stop_offset)
  if type(anchor) ~= 'table' or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    return nil
  end
  refresh_anchor(anchor)
  if type(start_offset) ~= 'number' or type(stop_offset) ~= 'number'
    or start_offset < 0 or stop_offset < start_offset then
    return nil
  end
  -- Offsets are relative to the composed code, which can start above the
  -- evaluated fragment when definitions were prepended.
  local base_row = type(anchor.code_start_row) == 'number' and anchor.code_start_row
    or (type(anchor.range) == 'table' and type(anchor.range.start_row) == 'number'
      and anchor.range.start_row or 0)
  if type(anchor.code_lines) == 'table' and #anchor.code_lines > 0
    and type(anchor.line_marks) == 'table' then
    -- The offsets were produced from the recorded code, so resolve them against
    -- that text and use each line's extmark for its current buffer row.
    local total = 0
    for _, line in ipairs(anchor.code_lines) do
      total = total + utf16_length(line) + 1
    end
    if start_offset > total or stop_offset > total then
      return nil
    end
    local start_index, start_units = code_line_position(anchor.code_lines, start_offset)
    local end_index, end_units = code_line_position(anchor.code_lines, stop_offset)
    if not start_index or not end_index then
      return nil
    end
    local start_row = mark_row(anchor.bufnr, anchor.line_marks[start_index],
      base_row + start_index - 1)
    local end_row = mark_row(anchor.bufnr, anchor.line_marks[end_index],
      base_row + end_index - 1)
    local line_count = vim.api.nvim_buf_line_count(anchor.bufnr)
    if start_row < 0 or start_row >= line_count or end_row < 0 or end_row >= line_count then
      return nil
    end
    -- Only the two resolved rows are needed; avoid a full-buffer read on every
    -- 30 fps source-highlight tick.
    local start_line = vim.api.nvim_buf_get_lines(anchor.bufnr,
      start_row, start_row + 1, false)[1] or ''
    local end_line = start_row == end_row and start_line
      or vim.api.nvim_buf_get_lines(anchor.bufnr, end_row, end_row + 1, false)[1] or ''
    return {
      start_row = start_row,
      start_col = byte_column(start_line, start_units),
      end_row = end_row,
      end_col = byte_column(end_line, end_units),
    }
  end
  local lines = vim.api.nvim_buf_get_lines(anchor.bufnr, base_row, -1, false)
  local total = 0
  for _, line in ipairs(lines) do
    total = total + utf16_length(line) + 1
  end
  if start_offset > total or stop_offset > total then
    return nil
  end
  local start_row, start_col = offset_to_position(lines, base_row, start_offset)
  local end_row, end_col = offset_to_position(lines, base_row, stop_offset)
  if not start_row or not end_row then
    return nil
  end
  local start_line = lines[start_row - base_row + 1] or ''
  local end_line = lines[end_row - base_row + 1] or ''
  return {
    start_row = start_row,
    start_col = math.min(start_col, #start_line),
    end_row = end_row,
    end_col = math.min(end_col, #end_line),
  }
end

--- Map a runtime event's source range onto the buffer.
--
-- Convenience wrapper over `locate` that reads `start` and `end` from a
-- Strudel source range table.
---@param anchor table Source anchor to locate against.
---@param source_range table|nil Event range with `start` and `end` offsets.
---@return table|nil Buffer range, or nil for invalid input.
function M.event_range(anchor, source_range)
  if type(source_range) ~= 'table' then
    return nil
  end
  return M.locate(anchor, source_range.start, source_range['end'])
end

--- Drop stored source anchors.
--
-- With no argument clears all anchors and the latest pointer. With a session
-- name removes only that session's anchor, clearing `latest` when it pointed
-- at the removed one.
---@param session string|nil Session whose anchor should be removed.
---@return boolean Always true.
---@note Side effect: deletes the removed anchors' extmarks.
function M.clear(session)
  if session == nil then
    for _, anchor in pairs(anchors) do
      drop_marks(anchor)
    end
    anchors = {}
    latest = nil
    return true
  end
  if anchors[session] then
    drop_marks(anchors[session])
  end
  anchors[session] = nil
  if latest and latest.session == session then
    latest = nil
  end
  return true
end

--- Register autocmds that maintain source anchors.
--
-- Creates a dedicated augroup, records anchors from `StrdlEvalPre` user events
-- and clears all anchors on `VimLeavePre`. Re-running replaces the augroup.
---@return table The module table `M`.
function M.setup()
  vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = AUGROUP,
    pattern = 'StrdlEvalPre',
    callback = function(args)
      M.note_eval(args.data or {})
    end,
    desc = 'strdl.nvim runtime source anchor',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = AUGROUP,
    callback = function()
      M.clear()
    end,
    desc = 'strdl.nvim source map cleanup',
  })
  return M
end

--- Remove autocmds and clear all source anchors.
--
-- Deletes the module augroup with `pcall` and clears stored state. Safe to
-- call even when `setup` never ran.
---@note Takes no parameters and returns nothing.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
  M.clear()
end

--- Report the number of stored anchors and the latest one.
--
-- Read-only snapshot: no buffers or autocmds are touched.
---@return table Fields `anchors` (count) and `latest` (buffer and session, or nil).
function M.status()
  local count = 0
  for _ in pairs(anchors) do
    count = count + 1
  end
  return {
    anchors = count,
    latest = latest and { bufnr = latest.bufnr, session = latest.session } or nil,
  }
end

return M
