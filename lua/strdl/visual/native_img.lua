--- Native inline image backend built on `vim.ui.img` (Neovim 0.13+).
--
-- Renders PNG frames from visual events as terminal images anchored to buffer
-- rows via virtual-line extmarks. Several calls on one source row are reflowed
-- into virtual code lines: a display-only line break precedes each later call,
-- its frame renders below that virtual line, and the buffer text is untouched.
-- Uses Kitty image placements; under tmux it
-- wraps `nvim_ui_send` so APC sequences pass through and compensates for pane
-- offsets. Nothing is drawn unless the backend is 'vim.ui.img', the API is
-- available and the terminal state permits it.
---@module 'strdl.visual.native_img'

local M = {}

local widgets = require('strdl.visual.widgets')
local scrim = require('strdl.visual.scrim')

local MAX_WIDTH = 100
local MAX_HEIGHT = 24
local PIXELS_PER_COLUMN = 10
local PIXELS_PER_ROW = 20
local AUGROUP = 'strdl_native_img'
local NS = vim.api.nvim_create_namespace('strdl_native_img')
-- Kitty draws negative z-index placements under terminal text. Neovim does not
-- document this yet, so the opt-in background mode is the only caller.
local BACKGROUND_ZINDEX = -10
local SCRIM_KEY = 'strdl:scrim'
local SCRIM_ZINDEX = -1
local scrim_reposition_warned = false

local state = {
  enabled = false,
  api = nil,
  images = {},
  reflows = {},
  chunk_cache = {},
  outcomes = {},
  refresh_pending = false,
  augroup = nil,
  send_wrapped = false,
  suspended = false,
}
-- Frames are stacked in arrival order on a shared source row.
local next_sequence = 0

--- Resolve a bounded cell width and height for an image frame.
--
-- Prefers pixel dimensions, scaled down to fit at most 100 columns and 24
-- rows; otherwise uses `opts.width`/`opts.height` (defaults 50x6). Results are
-- always clamped to at least 1x1.
---@param opts table Frame options with `pixel_width`/`pixel_height` or
--   `width`/`height`.
---@return number Cell width (1-100).
---@return number Cell height (1-24).
---@private
local function image_size(opts)
  local pixel_width = tonumber(opts.pixel_width)
  local pixel_height = tonumber(opts.pixel_height)
  if pixel_width and pixel_height and pixel_width > 0 and pixel_height > 0 then
    local scale = math.max(
      pixel_width / (PIXELS_PER_COLUMN * MAX_WIDTH),
      pixel_height / (PIXELS_PER_ROW * MAX_HEIGHT),
      1
    )
    local width = math.floor(pixel_width / (PIXELS_PER_COLUMN * scale) + 0.5)
    local height = math.floor(pixel_height / (PIXELS_PER_ROW * scale) + 0.5)
    return math.max(1, math.min(MAX_WIDTH, width)), math.max(1, math.min(MAX_HEIGHT, height))
  end
  local width = tonumber(opts.width) or 50
  local height = tonumber(opts.height) or 6
  return math.max(1, math.min(MAX_WIDTH, math.floor(width))),
    math.max(1, math.min(MAX_HEIGHT, math.floor(height)))
end

--- Build the cache key for one image placement.
---@param bufnr bufnr Target buffer.
---@param widget_key string|nil Widget key; defaults to 'default'.
---@return string `bufnr:widget_key` cache key.
---@private
local function image_key(bufnr, widget_key)
  return tostring(bufnr) .. ':' .. tostring(widget_key or 'default')
end

--- Remember why a frame was or was not placed on screen.
--
-- Keeps a diagnostic reason per buffer and widget key so `:checkhealth strdl`
-- can explain a frame whose space is reserved but whose PNG never appeared.
-- Recording is purely observational: it never changes rendering or retry
-- behavior. Reasons are `placed`, `offscreen`, `no_buffer`, `set_failed` and
-- `suspended`.
---@param record table Image record being placed.
---@param reason string Short outcome reason.
---@private
---@return nil Nothing; the function acts through side effects.
local function record_outcome(record, reason)
  state.outcomes[image_key(record.bufnr, record.widget_key)] = reason
end

--- Report whether Neovim is running inside a tmux pane.
---@return boolean True when `$TMUX` is a non-empty string.
---@private
local function in_tmux()
  return type(vim.env.TMUX) == 'string' and vim.env.TMUX ~= ''
end

-- Kitty placements are cursor-anchored. tmux passthrough forwards the cursor
-- move to the outer terminal, so pane-local screen coordinates must be shifted
-- by the pane's absolute offset in the tmux window.
local pane_offset = { left = 0, top = 0, at = 0 }
-- systemlist raises E475 when the tmux binary is missing or unexecutable.
-- Treat that like any other failed pane query so placement can keep the last
-- known offset instead of propagating an error into every render.
--- Run a tmux query without propagating shell errors.
--
-- Wraps `vim.fn.systemlist` in `pcall` and returns an empty table on failure,
-- so a missing or unexecutable tmux binary never breaks rendering.
---@param command string[] Command and arguments to execute.
---@return string[] Output lines, or an empty table on failure.
---@private
local function tmux_systemlist(command)
  local ok, lines = pcall(vim.fn.systemlist, command)
  return ok and type(lines) == 'table' and lines or {}
end
--- Compute the pane's absolute offset for Kitty cursor coordinates.
--
-- Queries tmux at most once every two seconds for the pane's left/top position,
-- adding a shift for a top pane-border-status, and caches the result. A failed
-- query keeps the last known offset so images do not jump to column one;
-- outside tmux the offset is 0,0.
---@return number Pane left offset in columns.
---@return number Pane top offset in rows.
---@note Side effect: refreshes the cached `pane_offset` table.
---@private
local function tmux_offset()
  if not in_tmux() then
    return 0, 0
  end
  local now = os.time()
  if now - pane_offset.at < 2 then
    return pane_offset.left, pane_offset.top
  end
  -- Without -t, tmux reports the currently selected pane, not the pane that
  -- owns Neovim; switching panes would otherwise snap the image to column one.
  local target = vim.env.TMUX_PANE
  local command = type(target) == 'string' and target ~= ''
    and { 'tmux', 'display-message', '-p', '-t', target, '#{pane_left} #{pane_top}' }
    or { 'tmux', 'display-message', '-p', '#{pane_left} #{pane_top}' }
  local lines = tmux_systemlist(command)
  local left, top = (lines[1] or ''):match('(%d+)%s+(%d+)')
  if left and top then
    -- A top pane-border-status adds a title row above the pane's content that
    -- pane_top does not include; without this, images cover their source line.
    local border = tmux_systemlist({ 'tmux', 'show-options', '-gv', 'pane-border-status' })
    local shift = (border[1] == 'top' or border[1] == 'top-floating') and 1 or 0
    pane_offset = { left = tonumber(left), top = tonumber(top) + shift, at = now }
  end
  -- A failed query must not turn a right-hand pane into column one.
  return pane_offset.left, pane_offset.top
end

--- Expire the cached tmux pane offset.
--
-- Forces the next `tmux_offset` call to re-query tmux; used at setup and after
-- a resize or scroll.
---@note Side effect: resets the cache timestamp to zero.
---@private
---@return nil Nothing; the function acts through side effects.
local function invalidate_pane_offset()
  pane_offset.at = 0
end

--- Read a PNG frame from disk as binary bytes.
--
-- Returns nil for an empty, missing or unreadable path; no error is raised.
---@param path string|nil Filesystem path to the PNG file.
---@return string|nil File contents, or nil when unreadable.
---@private
local function read_png(path)
  if type(path) ~= 'string' or path == '' then
    return nil
  end
  local file = io.open(path, 'rb')
  if not file then
    return nil
  end
  local content = file:read('*a')
  file:close()
  return content
end

--- Read a frame's current buffer row from its reserved-row extmark.
--
-- Falls back to the cached row when the extmark is gone, so placement never
-- fails during teardown or a buffer wipe.
---@param record table Cached image record.
---@return number Zero-based buffer row of the frame's source line.
---@private
local function current_row(record)
  if record.extmark and vim.api.nvim_buf_is_valid(record.bufnr) then
    local position = vim.api.nvim_buf_get_extmark_by_id(record.bufnr, NS, record.extmark, {})
    if position and type(position[1]) == 'number' then
      return position[1]
    end
  end
  return record.row
end

--- Compute the vertical offset for one of several frames on a source row.
--
-- Earlier frames occupy their own reserved rows below the source line, so a
-- later frame starts after their combined height instead of overlapping them.
-- Arrival order (`seq`) mirrors the order of the graphics calls in the buffer.
---@param record table Cached image record being placed.
---@return number Number of screen rows to move the frame down.
---@private
local function stack_offset(record)
  local row = current_row(record)
  local offset = 0
  if type(record.seq) ~= 'number' then
    return offset
  end
  for _, other in pairs(state.images) do
    if other ~= record and other.bufnr == record.bufnr
      and other.presentation ~= 'background'
      and type(other.seq) == 'number' and other.seq < record.seq
      and current_row(other) == row then
      offset = offset + (tonumber(other.height) or 0)
    end
  end
  return offset
end

--- Build the reflow group key for one buffer row.
---@param bufnr bufnr Buffer owning the frames.
---@param row number Zero-based source row.
---@return string Group key.
---@private
local function reflow_key(bufnr, row)
  return tostring(bufnr) .. ':' .. tostring(row)
end

--- Remove a reflow group's extmarks and restore window conceal settings.
---@param bufnr bufnr Buffer owning the group.
---@param row number Zero-based source row.
---@return boolean True when a group was removed.
---@note Side effect: deletes extmarks and restores `conceallevel`.
---@private
local function clear_reflow(bufnr, row)
  local key = reflow_key(bufnr, row)
  local reflow = state.reflows[key]
  if not reflow then
    return false
  end
  if vim.api.nvim_buf_is_valid(bufnr) then
    for _, id in ipairs({ reflow.virt_mark, reflow.conceal_mark }) do
      if id then
        pcall(vim.api.nvim_buf_del_extmark, bufnr, NS, id)
      end
    end
  end
  for winid, level in pairs(reflow.conceal or {}) do
    if vim.api.nvim_win_is_valid(winid) then
      pcall(function()
        vim.wo[winid].conceallevel = level
      end)
    end
  end
  for _, record in pairs(state.images) do
    if record.reflow_key == key then
      record.reflow_key = nil
    end
  end
  state.reflows[key] = nil
  return true
end

--- Locate graphics calls on one source row and parse their widget keys.
--
-- Uses the shared widget detector so occurrence indices match the helper's
-- per-method `widget_key` suffixes. Pure apart from reading the buffer.
---@param bufnr bufnr Buffer to scan.
---@param row number Zero-based source row.
---@return table[] Call descriptors with `method`, `index` and zero-based `dot`.
---@return string Source line text.
---@private
local function call_columns(bufnr, row)
  local counts = {}
  local found = {}
  for _, call in ipairs(widgets.buffer_calls(bufnr)) do
    counts[call.name] = (counts[call.name] or 0) + 1
    if call.row == row then
      found[#found + 1] = {
        method = call.name,
        index = counts[call.name] - 1,
        dot = math.max(0, call.col - 1),
      }
    end
  end
  table.sort(found, function(a, b) return a.dot < b.dot end)
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  return found, line
end

--- Split a widget key into method name and occurrence index.
---@param key string|nil Cached widget key.
---@return string|nil Method name, or nil for an unindexed key.
---@return number|nil Occurrence index, or nil for an unindexed key.
---@private
local function parse_widget_key(key)
  local method, index = tostring(key or ''):match('^(%_%w+):(%d+)$')
  if method then
    return method, tonumber(index)
  end
  return nil, nil
end

--- Find the start column of the argument containing a call inside `stack(...)`.
--
-- For a `stack(...)` call, the display break belongs just after the comma that
-- separates this argument from the previous one, so the whole argument moves
-- to the virtual line. Commas inside nested brackets and quoted strings are
-- ignored.
---@param line string Source line holding the call.
---@param open number One-based column of the enclosing opening parenthesis.
---@param dot number Zero-based column of the graphics call's dot.
---@return number|nil Zero-based column after the separating comma, or nil.
---@private
local function argument_dot(line, open, dot)
  local depth = 0
  local quote = nil
  local comma = nil
  for pos = open + 1, dot do
    local char = line:sub(pos, pos)
    if quote then
      if char == quote then
        quote = nil
      end
    elseif char == '"' or char == "'" then
      quote = char
    elseif char == '(' or char == '[' or char == '{' then
      depth = depth + 1
    elseif char == ')' or char == ']' or char == '}' then
      depth = depth - 1
    elseif char == ',' and depth == 0 then
      comma = pos
    end
  end
  -- `pos` is one-based, so the character after the comma has zero-based
  -- column equal to the comma's one-based index.
  return comma
end

--- Find the display column where a graphics call's virtual line starts.
--
-- A graphics call nested in another call's arguments must move the whole
-- enclosing segment to the new display line, not only the call itself. Scans
-- left from the call's dot for the innermost unmatched `(`: a chained method
-- such as `.add(...)` breaks at its dot, and a `stack(...)` call breaks after
-- the comma before this argument. Other enclosing calls keep the nested
-- call's own dot.
---@param line string Source line holding the call.
---@param dot number Zero-based column of the graphics call's dot.
---@return number Zero-based column where the virtual line starts.
---@private
local function display_dot(line, dot)
  local depth = 0
  for index = dot, 1, -1 do
    local char = line:sub(index, index)
    if char == ')' then
      depth = depth + 1
    elseif char == '(' then
      if depth > 0 then
        depth = depth - 1
      else
        local name_end = index - 1
        while name_end >= 1 and line:sub(name_end, name_end):match('[%w_]') do
          name_end = name_end - 1
        end
        if line:sub(name_end, name_end) == '.' then
          return name_end - 1
        end
        if line:sub(name_end + 1, index - 1) == 'stack' then
          return argument_dot(line, index, dot) or dot
        end
        return dot
      end
    end
  end
  return dot
end

--- Build highlight chunks with a lightweight Strudel token scan.
--
-- Used when a Tree-sitter parser is unavailable. Strings, numbers and dotted
-- method names get the same capture-based groups as the highlighting query;
-- everything else stays unhighlighted.
---@param text string Source text to chunk.
---@return table[] `virt_text` chunks of `{ text }` or `{ text, hl_group }`.
---@private
local function plain_chunks(text)
  local chunks = {}
  local pos = 1
  while pos <= #text do
    local quote = text:find('["\']', pos)
    local digit = text:find('%d', pos)
    local dotted = text:find('%.[%a_]', pos)
    local start = nil
    local kind = nil
    if quote and (not start or quote < start) then
      start, kind = quote, 'string'
    end
    if digit and (not start or digit < start) then
      start, kind = digit, 'number'
    end
    if dotted and (not start or dotted < start) then
      start, kind = dotted, 'method'
    end
    if not start then
      chunks[#chunks + 1] = { text:sub(pos) }
      break
    end
    if start > pos then
      chunks[#chunks + 1] = { text:sub(pos, start - 1) }
    end
    if kind == 'string' then
      local mark = text:sub(start, start)
      local stop = start + 1
      while stop <= #text do
        if text:sub(stop, stop) == '\\' then
          stop = stop + 2
        elseif text:sub(stop, stop) == mark then
          stop = stop + 1
          break
        else
          stop = stop + 1
        end
      end
      chunks[#chunks + 1] = { text:sub(start, stop - 1), '@string' }
      pos = stop
    elseif kind == 'number' then
      local stop = start
      while stop + 1 <= #text and text:sub(stop + 1, stop + 1):match('[%d%.]') do
        stop = stop + 1
      end
      chunks[#chunks + 1] = { text:sub(start, stop), '@number' }
      pos = stop + 1
    else
      local stop = start + 1
      while stop + 1 <= #text and text:sub(stop + 1, stop + 1):match('[%w_]') do
        stop = stop + 1
      end
      chunks[#chunks + 1] = { text:sub(start, start) }
      chunks[#chunks + 1] = { text:sub(start + 1, stop), '@function.method' }
      pos = stop + 1
    end
  end
  return chunks
end

--- Build highlight chunks from the Strudel Tree-sitter query.
---@param bufnr bufnr Buffer parsed by the query.
---@param row number Zero-based source row.
---@param from number First highlighted column, zero-based and inclusive.
---@param to number Last highlighted column, zero-based and exclusive.
---@param line string Source line text.
---@return table[]|nil Chunks or nil when the parser or query is unavailable.
---@private
local function ts_chunks(bufnr, row, from, to, line)
  local parser_ok, parser = pcall(vim.treesitter.get_parser, bufnr, 'strudel')
  if not parser_ok or not parser then
    return nil
  end
  local query_ok, query = pcall(vim.treesitter.query.get, 'strudel', 'highlights')
  if not query_ok or not query then
    return nil
  end
  local tree_ok, trees = pcall(function() return parser:parse() end)
  local tree = tree_ok and trees and trees[1] or nil
  if not tree then
    return nil
  end
  local iter_ok, iterator = pcall(query.iter_captures, query, tree:root(), bufnr, 0, -1)
  if not iter_ok then
    return nil
  end
  local width = to - from
  local groups = {}
  local priorities = {}
  for index = 1, width do
    groups[index] = nil
    priorities[index] = 0
  end
  for match_id, node, metadata in iterator do
    local capture = query.captures[match_id]
    local srow, scol, erow, ecol = node:range()
    if capture and srow == row and erow == row then
      local priority = tonumber(metadata and metadata.priority) or 0
      for col = math.max(scol, from), math.min(ecol, to) - 1 do
        local index = col - from + 1
        if index >= 1 and index <= width and priority >= priorities[index] then
          groups[index] = '@' .. capture
          priorities[index] = priority
        end
      end
    end
  end
  local chunks = {}
  local index = 1
  while index <= width do
    local group = groups[index]
    local stop = index
    while stop + 1 <= width and groups[stop + 1] == group do
      stop = stop + 1
    end
    local text = line:sub(from + index, from + stop)
    chunks[#chunks + 1] = group and { text, group } or { text }
    index = stop + 1
  end
  return chunks
end

--- Resolve highlighted virtual-text chunks for a source line segment.
---@param bufnr bufnr Buffer holding the source line.
---@param row number Zero-based source row.
---@param from number First column, zero-based and inclusive.
---@param to number Last column, zero-based and exclusive.
---@return table[] `virt_text` chunks covering the whole segment.
---@private
local function line_chunks(bufnr, row, from, to)
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  local key = table.concat({ tostring(bufnr), tostring(row), tostring(from), tostring(to), line }, ':')
  if state.chunk_cache[key] then
    return state.chunk_cache[key]
  end
  local chunks = ts_chunks(bufnr, row, from, to, line)
    or plain_chunks(line:sub(from + 1, to))
  state.chunk_cache[key] = chunks
  return chunks
end

--- Build the display reflow for all frames on one source row.
--
-- Hides the source tail after the first call, renders each later call on a
-- virtual code line, and reserves blank virtual rows for each frame between
-- those lines. Records keep their own row offsets for Kitty placement.
---@param bufnr bufnr Buffer owning the frames.
---@param row number Zero-based source row.
---@return table|nil Map of record tables to extra screen-row offsets, or nil.
---@note Side effect: creates extmarks and window-local `conceallevel` overrides.
---@private
local function build_reflow(bufnr, row)
  local group = {}
  for _, record in pairs(state.images) do
    if record.bufnr == bufnr and current_row(record) == row
      and record.presentation ~= 'background' and type(record.seq) == 'number' then
      group[#group + 1] = record
    end
  end
  if #group < 2 then
    clear_reflow(bufnr, row)
    return nil
  end
  table.sort(group, function(a, b) return a.seq < b.seq end)
  local calls, line = call_columns(bufnr, row)
  if #calls < #group then
    clear_reflow(bufnr, row)
    return nil
  end

  local matched = {}
  for _, record in ipairs(group) do
    local method, index = parse_widget_key(record.widget_key)
    local call = nil
    for _, candidate in ipairs(calls) do
      if candidate.method == method and candidate.index == index then
        call = candidate
        break
      end
    end
    if not call then
      clear_reflow(bufnr, row)
      return nil
    end
    matched[#matched + 1] = { record = record, call = call }
  end
  table.sort(matched, function(a, b) return a.call.dot < b.call.dot end)
  local dots = {}
  for _, item in ipairs(matched) do
    dots[item] = display_dot(line, item.call.dot)
  end

  local virt_lines = {}
  local offsets = {}
  for index, item in ipairs(matched) do
    offsets[item.record] = index == 1 and 0
      or (offsets[matched[index - 1].record] or 0) + (matched[index - 1].record.height or 0) + 1
    for _ = 1, item.record.height or 0 do
      virt_lines[#virt_lines + 1] = { { '', 'None' } }
    end
    if index < #matched then
      local next_item = matched[index + 1]
      local following = matched[index + 2]
      local stop = following and dots[following] or #line
      virt_lines[#virt_lines + 1] = line_chunks(bufnr, row, dots[next_item], stop)
    end
  end

  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil
  end
  local key = reflow_key(bufnr, row)
  local reflow = state.reflows[key] or { conceal = {} }
  reflow.virt_mark = vim.api.nvim_buf_set_extmark(bufnr, NS, row, 0, {
    id = reflow.virt_mark,
    virt_lines = virt_lines,
    virt_lines_above = false,
    priority = 200,
  })
  reflow.conceal_mark = vim.api.nvim_buf_set_extmark(bufnr, NS, row, dots[matched[2]], {
    id = reflow.conceal_mark,
    end_col = #line,
    conceal = ' ',
    hl_group = 'Conceal',
    priority = 200,
  })
  for _, winid in ipairs(vim.fn.win_findbuf(bufnr)) do
    if reflow.conceal[winid] == nil then
      local ok, level = pcall(function()
        return vim.wo[winid].conceallevel
      end)
      if ok then
        reflow.conceal[winid] = level
        pcall(function()
          vim.wo[winid].conceallevel = 2
        end)
      end
    end
  end
  state.reflows[key] = reflow
  for _, record in ipairs(group) do
    record.reflow_key = key
  end
  return offsets
end

--- Resolve the row offset for one frame, reflowing shared-row calls first.
---@param record table Cached image record being placed.
---@return number Extra screen rows for this frame.
---@private
local function reflow_offset(record)
  if record.reflow_key and record.reflow_key ~= reflow_key(record.bufnr, current_row(record)) then
    local old_row = record.reflow_key:match(':(%d+)$')
    if old_row then
      clear_reflow(record.bufnr, tonumber(old_row))
    end
  end
  local offsets = build_reflow(record.bufnr, current_row(record))
  if offsets and offsets[record] then
    return offsets[record]
  end
  return stack_offset(record)
end

--- Resolve the on-screen geometry for a buffer-anchored image.
--
-- Uses the first window displaying the buffer (or the current window), maps the
-- zero-based source row to a screen position and adds the tmux pane offset.
-- Returns nil when there is no valid window or the row is off screen; the
-- column includes the sign/number width.
---@param bufnr bufnr Buffer that owns the image.
---@param row number Zero-based source row.
---@param width number Image width in cells.
---@param height number Image height in cells.
---@param row_offset number|nil Extra rows for earlier frames on this source row.
---@return table|nil Placement with `row`, `col`, `width`, `height` and
--   `zindex`, or nil when it cannot be computed.
---@private
local function placement(bufnr, row, width, height, row_offset)
  local window = vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win()
  if not window or vim.api.nvim_win_is_valid(window) ~= true then
    return nil
  end
  local line = math.max(1, math.floor(tonumber(row) or 0) + 1)
  if line > vim.api.nvim_buf_line_count(bufnr) then
    line = vim.api.nvim_buf_line_count(bufnr)
  end
  local position = vim.fn.screenpos(window, line, 1)
  local screen_row = tonumber(position.row) or 0
  local screen_col = tonumber(position.col) or 1
  if screen_row <= 0 then
    return nil
  end
  local pane_left, pane_top = tmux_offset()
  return {
    row = screen_row + 1 + (tonumber(row_offset) or 0) + pane_top,
    -- screenpos includes the sign/number columns; column one would put the
    -- image several cells left of the pattern in a numbered buffer.
    col = screen_col + pane_left,
    width = width,
    height = height,
    zindex = 10,
  }
end

--- Compute window-relative geometry for an opt-in full-window background image.
---
--- Uses `win_screenpos()` for the window's upper-left screen cell (including
--- signcolumn/numbercolumn), not `screenpos(window, 1, 1)` which points at the
--- first text cell and would shift the image right into the neighbouring split.
--- No virtual rows or extmarks are reserved, so buffer text keeps its layout.
---@param bufnr bufnr Buffer whose window hosts the background image.
---@param zindex number|nil Negative stacking order; defaults to BACKGROUND_ZINDEX.
---@return table|nil Placement with `row`, `col`, `width`, `height` and a
---   negative `zindex`, or nil when it cannot be computed.
---@private
local function background_placement(bufnr, zindex)
  local window = vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win()
  if not window or vim.api.nvim_win_is_valid(window) ~= true then
    return nil
  end
  local origin = vim.fn.win_screenpos(window)
  local screen_row = tonumber(origin and origin[1]) or 0
  local screen_col = tonumber(origin and origin[2]) or 1
  if screen_row <= 0 or screen_col <= 0 then
    return nil
  end
  local pane_left, pane_top = tmux_offset()
  return {
    row = screen_row + pane_top,
    col = screen_col + pane_left,
    width = math.max(1, vim.api.nvim_win_get_width(window)),
    height = math.max(1, vim.api.nvim_win_get_height(window)),
    zindex = type(zindex) == 'number' and zindex or BACKGROUND_ZINDEX,
  }
end

-- Neovim's vim.ui.img sends bare Kitty APC sequences. tmux consumes bare APC
-- even with allow-passthrough. Keep one wrapper installed for the session so
-- every backend send is covered, including vim.ui.img's own VimLeavePre
-- delete-all; otherwise images leak into the outer terminal across sessions.
--- Install a one-time tmux passthrough wrapper around `nvim_ui_send`.
--
-- Rewrites bare Kitty APC sequences into tmux passthrough so they reach the
-- outer terminal, including `vim.ui.img`'s own delete-all on VimLeavePre.
-- Guarded so only one wrapper exists per session.
---@note Side effect: replaces `vim.api.nvim_ui_send` for the session.
---@private
---@return nil Nothing; the function acts through side effects.
local function wrap_tmux_send()
  if state.send_wrapped then
    return
  end
  local original_send = vim.api.nvim_ui_send
  -- The pinned API signature takes one argument, but the real sender accepts
  -- forwarded UI varargs; declare that contract at the call boundary.
  ---@type fun(data: string, ...: any): any
  local send = original_send
  rawset(vim.api, 'nvim_ui_send', function(data, ...)
    if in_tmux() and type(data) == 'string'
      and data:sub(1, 7) ~= '\27Ptmux;'
      and data:find('\27_G', 1, true) then
      data = '\27Ptmux;' .. data:gsub('\27', '\27\27') .. '\27\\'
    end
    return send(data, ...)
  end)
  state.send_wrapped = true
end

-- Virtual rows give each frame its own vertical space, so a later source line
-- is pushed below the image instead of being covered by it. This does not
-- change buffer text.
--- Reserve virtual rows so a frame does not cover following source lines.
--
-- Sets or updates an extmark in the module namespace with `record.height`
-- blank virtual lines below the source row, reusing the extmark's current
-- position so edits above the pattern move the reservation with it. When a
-- reflow group owns the row, its virtual lines already reserve frame space, so
-- this extmark only tracks the row. Buffer text is never changed.
---@param record table Mutable image record with `bufnr`, `row`, `height` and
--   an optional `extmark` id.
---@param add_lines boolean|nil Whether to reserve blank lines; defaults true.
---@return number|nil The zero-based source row used, or nil for an invalid
--   buffer.
---@note Side effect: creates/updates an extmark; mutates `record.row` and
--   `record.extmark`.
---@private
local function reserve_rows(record, add_lines)
  if not vim.api.nvim_buf_is_valid(record.bufnr) then
    return nil
  end
  -- Extmarks follow line insertions and deletions. Reuse the current position
  -- so editing lines above a pattern moves its reserved rows with it.
  local line = record.row
  if record.extmark then
    local position = vim.api.nvim_buf_get_extmark_by_id(record.bufnr, NS, record.extmark, {})
    if position then
      line = position[1]
    end
  end
  line = math.min(math.max(0, line), math.max(0, vim.api.nvim_buf_line_count(record.bufnr) - 1))
  local lines = {}
  if add_lines ~= false then
    for _ = 1, record.height do
      lines[#lines + 1] = { { '', 'None' } }
    end
  end
  record.extmark = vim.api.nvim_buf_set_extmark(record.bufnr, NS, line, 0, {
    id = record.extmark,
    virt_lines = lines,
    virt_lines_above = false,
  })
  record.row = line
  return line
end

--- Remove the virtual-row extmark for an image record.
---@param record table Image record whose `extmark` is cleared.
---@note Side effect: deletes the extmark when the buffer is still valid and
--   sets `record.extmark` to nil.
---@private
---@return nil Nothing; the function acts through side effects.
local function release_rows(record)
  if record.extmark and vim.api.nvim_buf_is_valid(record.bufnr) then
    pcall(vim.api.nvim_buf_del_extmark, record.bufnr, NS, record.extmark)
  end
  record.extmark = nil
end

--- Send one image placement, reusing an id only when bytes are unchanged.
---
--- `vim.ui.img.set(id, opts)` only repositions an existing image; it never
--- sends new pixels. New bytes create a fresh placement and delete the old one.
---@param record table Mutable image record.
---@param geometry table Screen geometry accepted by `vim.ui.img`.
---@return boolean True when the backend accepted the placement.
---@private
local function place_image(record, geometry)
  local background = record.presentation == 'background'
  if record.id and record.sent_bytes == record.bytes then
    if pcall(state.api.set, record.id, geometry) then
      record_outcome(record, 'placed')
      return true
    end
    record_outcome(record, 'set_failed')
    if not background then
      release_rows(record)
    end
    return false
  end
  local ok, id = pcall(state.api.set, record.bytes, geometry)
  if not ok or type(id) ~= 'number' then
    record_outcome(record, 'set_failed')
    if not background then
      release_rows(record)
    end
    return false
  end
  local previous = record.id
  record.id = id
  record.sent_bytes = record.bytes
  record_outcome(record, 'placed')
  if previous then
    pcall(state.api.del, previous)
  end
  return true
end

--- Place or refresh one image frame.
--
-- No-ops while suspended. Inline frames reserve virtual rows and anchor to the
-- source line; background frames use window geometry with no buffer changes.
-- When no geometry is available the placement is removed but the frame is kept
-- for a later refresh.
---@param record table Mutable image record.
---@return boolean True when the frame is current or intentionally withheld,
--   false when the backend rejected it.
---@note Side effects: extmarks, image placements and `record.id`/
--   `record.sent_bytes`.
---@private
local function apply(record)
  if state.suspended then
    record_outcome(record, 'suspended')
    return true
  end
  if record.presentation == 'background' then
    local geometry = background_placement(record.bufnr, record.zindex)
    if not geometry then
      record_outcome(record, 'offscreen')
      if record.id and M.available() then
        pcall(state.api.del, record.id)
      end
      record.id = nil
      record.sent_bytes = nil
      return true
    end
    return place_image(record, geometry)
  end
  local offset = reflow_offset(record)
  local source_row = reserve_rows(record, record.reflow_key == nil)
  if not source_row then
    record_outcome(record, 'no_buffer')
    return false
  end
  local geometry = placement(record.bufnr, source_row, record.width, record.height, offset)
  if not geometry then
    record_outcome(record, 'offscreen')
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
    record.id = nil
    record.sent_bytes = nil
    return true
  end
  return place_image(record, geometry)
end

--- Place or reposition the translucent readability scrim above background art.
---
--- Uses a static 1x1 RGBA PNG scaled to the window behind terminal text at
--- `SCRIM_ZINDEX` (-1), above the -10/-9 visual layers. Also applies the
--- high-contrast foreground profile to the code window.
---@param bufnr bufnr Buffer displaying the background visual.
---@return boolean True when the scrim was placed or repositioned.
---@note Side effect: image placement and window-local `winhighlight` override.
function M.apply_scrim(bufnr)
  if not M.available() or not scrim.enabled() then return false end
  local bytes = scrim.png()
  local geometry = bytes and background_placement(bufnr, SCRIM_ZINDEX) or nil
  if not bytes or not geometry then return false end
  local key = image_key(bufnr, SCRIM_KEY)
  local record = state.images[key]
  if record and record.id and record.sent_bytes == bytes then
    local ok, set_err = pcall(state.api.set, record.id, geometry)
    if not ok and not scrim_reposition_warned then
      scrim_reposition_warned = true
      vim.notify('strdl.nvim: background scrim reposition failed: ' .. tostring(set_err),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
    scrim.highlight(vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win())
    return true
  end
  record = {
    bufnr = bufnr, widget_key = SCRIM_KEY, bytes = bytes,
    presentation = 'background', zindex = SCRIM_ZINDEX,
  }
  if not place_image(record, geometry) then return false end
  state.images[key] = record
  scrim.highlight(vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win())
  return true
end

--- Remove the readability scrim and restore the code window's highlights.
---@param bufnr bufnr Buffer owning the scrim.
---@return boolean Always true.
---@note Side effect: deletes the terminal image and restores `winhighlight`.
function M.clear_scrim(bufnr)
  local key = image_key(bufnr, SCRIM_KEY)
  local record = state.images[key]
  if record and record.id and M.available() then
    pcall(state.api.del, record.id)
  end
  state.images[key] = nil
  scrim.clear_highlight(vim.fn.win_findbuf(bufnr)[1] or vim.api.nvim_get_current_win())
  return true
end

--- Configure the native image backend.
--
-- Enables the backend only when `opts.backend == 'vim.ui.img'`; when enabled it
-- wraps tmux sends inside tmux and resolves the `vim.ui.img` API unless one is
-- injected (useful for tests).
---@param opts table|nil Options; `backend` selects the implementation.
---@param api_module table|nil Optional `vim.ui.img`-shaped module exposing
--   `set` and `del`; overrides the required API.
---@return boolean True when enabled and the API is usable.
---@note Side effect: may install the tmux `nvim_ui_send` wrapper.
function M.setup(opts, api_module)
  opts = type(opts) == 'table' and opts or {}
  invalidate_pane_offset()
  scrim.setup(opts.background)
  state.suspended = false
  state.enabled = opts.backend == 'vim.ui.img'
  if state.enabled and in_tmux() then
    wrap_tmux_send()
  end
  if api_module ~= nil then
    state.api = api_module
  elseif state.enabled and not state.api then
    local ok, api = pcall(require, 'vim.ui.img')
    state.api = ok and type(api) == 'table' and api or nil
  end
  return state.enabled and M.available()
end

--- Report whether native image rendering is usable.
--
-- True only when the backend is enabled and the API exposes both `set` and
-- `del`. Read-only.
---@return boolean Whether frames can be rendered.
function M.available()
  return state.enabled and type(state.api) == 'table'
    and type(state.api.set) == 'function'
    and type(state.api.del) == 'function'
end

--- Render one PNG frame inline or as an opt-in full-window background.
--
-- Caches the record by buffer and widget key, reads the PNG, bounds its size
-- and applies it. A supplied `seq` older than the last rendered frame is
-- ignored. Invalid buffers, unreadable files and backend failures return false;
-- a failed render drops the cache entry so a later frame can retry.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based source row for inline frames.
---@param opts table Render options: `path`, `width`, `height`, `pixel_width`,
--   `pixel_height`, `widget_key`, `widget_type`, `seq`, `presentation` and
--   optional background `zindex`.
---@return boolean True when the frame was applied or intentionally ignored.
---@note Side effect: creates/updates extmarks and terminal image placements.
function M.render(bufnr, row, opts)
  if not M.available() or type(bufnr) ~= 'number'
    or vim.api.nvim_buf_is_valid(bufnr) ~= true then
    return false
  end
  opts = type(opts) == 'table' and opts or {}
  local widget_key = type(opts.widget_key) == 'string' and opts.widget_key
    or type(opts.widget_type) == 'string' and opts.widget_type or 'default'
  local key = image_key(bufnr, widget_key)
  local record = state.images[key]
  local requested_seq = tonumber(opts.seq)
  if record and type(record.seq) == 'number' and requested_seq
    and requested_seq < record.seq then
    return true
  end
  local bytes = read_png(opts.path)
  if not bytes then
    return false
  end
  local width, height = image_size(opts)
  if not record then
    record = { bufnr = bufnr, widget_key = widget_key, bytes = bytes }
    state.images[key] = record
  else
    record.bytes = bytes
  end
  if requested_seq then
    record.seq = requested_seq
  elseif type(record.seq) ~= 'number' then
    record.seq = next_sequence
    next_sequence = next_sequence + 1
  end
  record.presentation = opts.presentation == 'background' and 'background' or 'inline'
  record.zindex = type(opts.zindex) == 'number' and opts.zindex < 0
    and opts.zindex or nil
  record.row = math.max(0, math.floor(tonumber(row) or 0))
  record.width = width
  record.height = height
  if not apply(record) then
    state.images[key] = nil
    return false
  end
  if record.presentation == 'background' then
    M.apply_scrim(bufnr)
  end
  return true
end

--- Clear one cached image placement.
--
-- Releases its virtual rows, deletes the terminal image and drops the record.
-- Safe to call when nothing is cached.
---@param bufnr bufnr Buffer that owns the image.
---@param widget_key string|nil Widget key; defaults to 'default'.
---@return boolean True when a record existed and was removed.
---@note Side effect: extmark and image deletion.
function M.clear(bufnr, widget_key)
  if widget_key == SCRIM_KEY then
    return M.clear_scrim(bufnr)
  end
  local key = image_key(bufnr, widget_key)
  local record = state.images[key]
  local reflow_row = record and current_row(record) or nil
  local had_reflow = reflow_row ~= nil and state.reflows[reflow_key(record.bufnr, reflow_row)] ~= nil
  state.images[key] = nil
  state.outcomes[key] = nil
  if record then
    release_rows(record)
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
    if reflow_row then
      clear_reflow(record.bufnr, reflow_row)
    end
  end
  if had_reflow then
    M.refresh()
  end
  return record ~= nil
end

--- Clear every cached image placement.
--
-- Releases all virtual rows and deletes all terminal placements, then empties
-- the cache.
---@note Side effect: extmark and image deletion for every cached frame.
---@return nil Nothing; the function acts through side effects.
function M.clear_all()
  for _, record in pairs(state.images) do
    release_rows(record)
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
  end
  for entry in pairs(state.reflows) do
    local bufnr_text, row_text = entry:match('^(.-):(%d+)$')
    if bufnr_text and row_text then
      clear_reflow(tonumber(bufnr_text), tonumber(row_text))
    end
  end
  state.images = {}
  state.outcomes = {}
  state.chunk_cache = {}
  scrim.shutdown()
end

--- Re-apply every valid cached frame.
--
-- Invalidates the tmux pane offset first so placements follow a resize, then
-- reapplies each frame whose buffer is still valid. No-op when the backend is
-- unavailable.
---@note Side effect: repositions images and may update extmarks.
---@return nil Nothing; the function acts through side effects.
function M.refresh()
  if not M.available() then
    return
  end
  invalidate_pane_offset()
  for _, record in pairs(state.images) do
    if vim.api.nvim_buf_is_valid(record.bufnr) then
      apply(record)
    end
  end
end

--- Coalesce refresh requests onto the main loop.
--
-- Schedules at most one `refresh` per event burst while the backend is enabled.
---@note Side effect: a `vim.schedule` callback.
---@return nil Nothing; the function acts through side effects.
function M.schedule_refresh()
  if state.refresh_pending or not state.enabled then
    return
  end
  state.refresh_pending = true
  vim.schedule(function()
    state.refresh_pending = false
    M.refresh()
  end)
end

-- Kitty placements belong to the outer terminal, not tmux. Without this,
-- switching tmux windows leaves our images visible in the new window. Focus
-- events are delivered when tmux `focus-events` is on.
--- Hide native images while the tmux window loses focus.
--
-- Deletes every placement but keeps the cached frames so `resume` can restore
-- them. No-op outside tmux or when already suspended; needed because Kitty
-- placements belong to the outer terminal, not the tmux pane.
---@return boolean True when the backend was suspended.
---@note Side effect: deletes terminal placements; relies on tmux focus events.
function M.suspend()
  if not in_tmux() or state.suspended then
    return false
  end
  state.suspended = true
  for _, record in pairs(state.images) do
    if record.id and M.available() then
      pcall(state.api.del, record.id)
    end
    record.id = nil
    record.sent_bytes = nil
  end
  return true
end

--- Restore native images after the tmux window regains focus.
---@return boolean True when a suspended backend was resumed.
---@note Side effect: re-applies all cached frames.
function M.resume()
  if not state.suspended then
    return false
  end
  state.suspended = false
  for _, record in pairs(state.images) do
    if vim.api.nvim_buf_is_valid(record.bufnr) then
      apply(record)
    end
  end
  return true
end

--- Install placement-refresh and tmux focus autocmds.
--
-- Idempotent: does nothing when a group already exists. Watches scroll, resize,
-- window close, buffer enter, text change and cursor movement for coalesced
-- refreshes, plus FocusLost/FocusGained for suspend/resume.
---@note Side effect: creates the `strdl_native_img` augroup and its autocmds.
---@return nil Nothing; the function acts through side effects.
function M.install_autocmds()
  if state.augroup then
    return
  end
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({
    'WinScrolled', 'VimResized', 'WinClosed', 'BufWinEnter', 'TextChanged', 'CursorMoved',
  }, {
    group = state.augroup,
    callback = function() M.schedule_refresh() end,
    desc = 'strdl.nvim native inline image placement refresh',
  })
  vim.api.nvim_create_autocmd('FocusLost', {
    group = state.augroup,
    callback = function() M.suspend() end,
    desc = 'strdl.nvim clear native images when leaving the tmux window',
  })
  vim.api.nvim_create_autocmd('FocusGained', {
    group = state.augroup,
    callback = function() M.resume() end,
    desc = 'strdl.nvim restore native images when returning to the tmux window',
  })
end

--- Tear down the native image backend.
--
-- Clears all placements and extmarks, clears its autocmds, resets the API and
-- disables the backend. The one-time tmux send wrapper stays installed.
---@note Side effect: global autocmd and terminal state cleanup.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  state.suspended = false
  M.clear_all()
  if state.augroup then
    pcall(vim.api.nvim_clear_autocmds, { group = state.augroup })
    state.augroup = nil
  end
  state.enabled = false
  state.api = nil
end

--- Report native image backend state.
--
-- Includes `frames`, a map from `bufnr:widget_key` to the last placement
-- outcome (`placed`, `offscreen`, `no_buffer`, `set_failed` or `suspended`), so
-- a reserved frame with no visible PNG can be diagnosed. Read-only.
---@return table Status with `enable`, `available`, `images` (cached count) and
--   `frames` (last outcome per cached frame).
function M.status()
  local frames = {}
  for key, reason in pairs(state.outcomes) do
    frames[key] = reason
  end
  return {
    enable = state.enabled,
    available = M.available(),
    images = vim.tbl_count(state.images),
    frames = frames,
  }
end

return M
