--- Opt-in, bounded live editor context writer for `strudel-mcp`.
--
-- Publishes an allow-listed snapshot of the active Strudel buffer to one
-- configured private path so `strudel-mcp` session resources
-- (`strudel://session/{buffer,selection,diagnostics}`) can read it. Default
-- off; never executes code, reads other files, contacts the network, or
-- mutates buffers. Atomic `0600` replace and a 15-second heartbeat keep the
-- file private and within the server's 30-second freshness limit.
---@module 'strdl.context_writer'

local M = {}

local DEFAULT_THROTTLE_MS = 250
local HEARTBEAT_MS = 15000
local MAX_EXCERPT_BYTES = 16384
local MAX_DIAGNOSTICS = 50
local MAX_MESSAGE_BYTES = 500
local VISUAL_MODES = '\22vV'
local STRUDEL_FILETYPES = { strudel = true, strdl = true }

--- Module-local writer state and injectable I/O primitives for specs.
---@type table
local state = {
  enabled = false,
  path = nil,
  throttle_ms = DEFAULT_THROTTLE_MS,
  max_excerpt_bytes = MAX_EXCERPT_BYTES,
  pending = false,
  timer = nil,
  heartbeat = nil,
  last_write_ok = nil,
  last_error = nil,
}
local io_impl = io
local uv_impl = vim.uv
local defer_impl = vim.defer_fn
local notify_impl = vim.notify

--- Current Unix epoch time in milliseconds with sub-second precision.
---
--- Uses `vim.uv.gettimeofday()` so consecutive snapshots taken within one
--- second still show an advancing `captured_at_ms`.
---@return number Unix epoch milliseconds.
---@private
local function epoch_ms()
  local seconds, microseconds = vim.uv.gettimeofday()
  return seconds * 1000 + math.floor(microseconds / 1000)
end

local clock_ms = epoch_ms

--- Compute the UTF-16 code-unit length of UTF-8 text.
--
-- Uses `vim.str_utf_pos` so LuaJIT needs no `utf8` library. Four-byte UTF-8
-- sequences count as two UTF-16 surrogate units; all others count as one.
---@param text string UTF-8 text to measure.
---@return number Number of UTF-16 code units.
---@private
local function utf16_length(text)
  local positions = vim.str_utf_pos(text)
  local units = 0
  for index = 1, #positions do
    local start_byte = positions[index]
    local end_byte = positions[index + 1] or (#text + 1)
    local first = text:byte(start_byte)
    units = units + (first >= 0xF0 and 2 or 1)
  end
  return units
end

--- Convert a zero-based byte column into a zero-based UTF-16 column.
---@param line string The line containing the column.
---@param byte_col number Zero-based byte offset in `line`.
---@return number Zero-based UTF-16 column clamped to the line length.
---@private
local function utf16_column(line, byte_col)
  local bounded = math.max(0, math.min(byte_col or 0, #line))
  return utf16_length(line:sub(1, bounded))
end

--- Truncate UTF-8 text to at most `limit` bytes without splitting a codepoint.
---@param text string Text to bound.
---@param limit number Maximum byte length.
---@return string Bounded UTF-8 prefix.
---@private
local function truncate_utf8(text, limit)
  if #text <= limit then
    return text
  end
  local positions = vim.str_utf_pos(text)
  for index = #positions, 1, -1 do
    if positions[index] <= limit + 1 then
      return text:sub(1, positions[index] - 1)
    end
  end
  return ''
end

--- Map a Neovim diagnostic severity to the MCP context vocabulary.
---@param severity number Diagnostic severity enum value.
---@return string Lowercase severity name.
---@private
local function diagnostic_severity(severity)
  local levels = vim.diagnostic.severity
  if severity == levels.ERROR then
    return 'error'
  elseif severity == levels.WARN then
    return 'warning'
  elseif severity == levels.INFO then
    return 'information'
  end
  return 'hint'
end

--- Build an allow-listed snapshot for one named Strudel buffer.
---@param bufnr number Buffer number to inspect.
---@return table|nil Snapshot table on success.
---@return string|nil Reason when the buffer cannot be published.
---@private
local function current_snapshot(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) then
    return nil, 'invalid buffer'
  end
  local name = vim.api.nvim_buf_get_name(bufnr)
  if name == '' then
    return nil, 'unnamed buffer skipped'
  end
  local filetype = vim.bo[bufnr].filetype
  if not STRUDEL_FILETYPES[filetype] then
    return nil, 'not a Strudel buffer'
  end
  -- `vim.uri.from_buf` was renamed from `vim.uri_from_bufnr` after Neovim 0.11.
  local uri = type(vim.uri) == 'table' and type(vim.uri.from_buf) == 'function'
    and vim.uri.from_buf(bufnr)
    or vim.uri_from_bufnr(bufnr)
  if type(uri) ~= 'string' or not uri:match('^%a[%a%d+.%-]+://') then
    return nil, 'buffer URI is not absolute'
  end
  local win = vim.fn.bufwinid(bufnr)
  if win == -1 then
    win = vim.api.nvim_get_current_win()
  end
  local cursor = vim.api.nvim_win_get_cursor(win)
  local line_index = math.max(1, cursor[1])
  local line = vim.api.nvim_buf_get_lines(bufnr, line_index - 1, line_index, false)[1] or ''
  local cursor_pos = {
    line = line_index - 1,
    utf16_column = utf16_column(line, cursor[2]),
  }

  local selection = nil
  local excerpt = line
  local mode = vim.fn.mode()
  if VISUAL_MODES:find(mode, 1, true) then
    local from = vim.fn.getpos('v')
    local to = vim.fn.getpos('.')
    local first_line, first_col = from[2], from[3] - 1
    local last_line, last_col = to[2], to[3] - 1
    if first_line > last_line or (first_line == last_line and first_col > last_col) then
      first_line, last_line = last_line, first_line
      first_col, last_col = last_col, first_col
    end
    local first_text = vim.api.nvim_buf_get_lines(bufnr, first_line - 1, first_line, false)[1] or ''
    local last_text = vim.api.nvim_buf_get_lines(bufnr, last_line - 1, last_line, false)[1] or ''
    selection = {
      start = { line = first_line - 1, utf16_column = utf16_column(first_text, first_col) },
      ['end'] = { line = last_line - 1, utf16_column = utf16_column(last_text, last_col) },
    }
    local lines = vim.api.nvim_buf_get_lines(bufnr, first_line - 1, last_line, false)
    excerpt = table.concat(lines, '\n')
  end

  local diagnostics = {}
  for _, item in ipairs(vim.diagnostic.get(bufnr)) do
    if #diagnostics >= MAX_DIAGNOSTICS then
      break
    end
    diagnostics[#diagnostics + 1] = {
      severity = diagnostic_severity(item.severity),
      code = item.code ~= nil and tostring(item.code) or 'diagnostic',
      message = truncate_utf8(tostring(item.message or ''), MAX_MESSAGE_BYTES),
    }
  end

  return {
    uri = uri,
    version = vim.api.nvim_buf_get_changedtick(bufnr),
    language_id = 'strudel',
    cursor = cursor_pos,
    selection = selection,
    pattern_excerpt = truncate_utf8(excerpt, state.max_excerpt_bytes),
    diagnostics = diagnostics,
    captured_at_ms = clock_ms(),
  }, nil
end

--- Atomically replace the snapshot file with restricted permissions.
---
--- Writes to a sibling temp file opened exclusively with mode `0600`, then
--- renames over the target. `wx` (O_CREAT|O_EXCL) with a random suffix avoids
--- following a pre-planted symlink or truncating an unrelated file in a
--- directory writable by another user. Failed writes/renames remove the temp
--- file and return a clear error.
---@param path string Destination snapshot path.
---@param payload string Encoded JSON payload.
---@return boolean True when the snapshot was replaced.
---@return string|nil Error description on failure.
---@private
local function atomic_write(path, payload)
  local suffix = tostring(vim.uv.random(6):gsub('.', function(char)
    return string.format('%02x', char:byte())
  end))
  local tmp = path .. '.tmp.' .. tostring(vim.fn.getpid()) .. '.' .. suffix
  -- 384 decimal == 0600 octal; LuaJIT has no 0o literal syntax.
  local fd, open_err = uv_impl.fs_open(tmp, 'wx', 384)
  if not fd then
    return false, 'cannot open temp snapshot: ' .. tostring(open_err)
  end
  local written, write_err = uv_impl.fs_write(fd, payload)
  local closed = uv_impl.fs_close(fd)
  if not written or written ~= #payload or not closed then
    pcall(uv_impl.fs_unlink, tmp)
    return false, 'cannot write temp snapshot: ' .. tostring(write_err)
  end
  local renamed, rename_err = uv_impl.fs_rename(tmp, path)
  if not renamed then
    pcall(uv_impl.fs_unlink, tmp)
    return false, 'cannot replace snapshot: ' .. tostring(rename_err)
  end
  return true, nil
end

--- Configure the writer without starting autocmds or writing a file.
---
--- Replaces any active writer configuration and stops the previous instance.
--- Optional `overrides` supply `io`, `uv`, `defer_fn`, `clock_ms` and
--- `notify` seams for deterministic specs.
---@param cfg table|nil The `editor.mcp.context` config subtree.
---@param overrides table|nil Replacement primitives for tests.
---@note Mutates module-local state; stops the previous writer on re-setup.
---@return nil Nothing; the function acts through side effects.
function M.setup(cfg, overrides)
  if state.enabled then
    M.stop()
  end
  cfg = type(cfg) == 'table' and cfg or {}
  state.enabled = cfg.enable == true
  state.path = type(cfg.path) == 'string' and cfg.path ~= '' and cfg.path
    or vim.fn.stdpath('run') .. '/strdl-mcp-context.json'
  state.throttle_ms = type(cfg.throttle_ms) == 'number' and cfg.throttle_ms > 0
    and cfg.throttle_ms or DEFAULT_THROTTLE_MS
  state.max_excerpt_bytes = math.min(
    type(cfg.max_excerpt_bytes) == 'number' and cfg.max_excerpt_bytes > 0
      and cfg.max_excerpt_bytes or MAX_EXCERPT_BYTES,
    MAX_EXCERPT_BYTES
  )
  state.pending = false
  state.last_write_ok = nil
  state.last_error = nil
  io_impl = io
  uv_impl = vim.uv
  defer_impl = vim.defer_fn
  notify_impl = vim.notify
  clock_ms = epoch_ms
  if type(overrides) == 'table' then
    if type(overrides.io) == 'table' then
      io_impl = overrides.io
    end
    if type(overrides.uv) == 'table' then
      uv_impl = overrides.uv
    end
    if type(overrides.defer_fn) == 'function' then
      defer_impl = overrides.defer_fn
    end
    if type(overrides.clock_ms) == 'function' then
      clock_ms = overrides.clock_ms
    end
    if type(overrides.notify) == 'function' then
      notify_impl = overrides.notify
    end
  end
end

--- Write the current buffer's allow-listed snapshot immediately.
---
--- Failures are reported through the return value, `M.status()` and a
--- non-modal warning; they are never swallowed.
---@param bufnr number Buffer number to snapshot.
---@return boolean True when the snapshot was written.
---@return string|nil Path on success, or an error description on failure.
function M.write_now(bufnr)
  if not state.enabled then
    state.last_write_ok = false
    state.last_error = 'editor.mcp.context.enable is false'
    return false, state.last_error
  end
  local snapshot, reason = current_snapshot(bufnr)
  if not snapshot then
    state.last_write_ok = false
    state.last_error = reason
    notify_impl('strdl.nvim context writer: ' .. tostring(reason), vim.log.levels.WARN,
      { title = 'strdl.nvim' })
    return false, reason
  end
  local ok, encoded = pcall(vim.json.encode, snapshot)
  if not ok then
    state.last_write_ok = false
    state.last_error = 'cannot encode context snapshot: ' .. tostring(encoded)
    notify_impl('strdl.nvim context writer: ' .. state.last_error, vim.log.levels.WARN,
      { title = 'strdl.nvim' })
    return false, state.last_error
  end
  local written, write_err = atomic_write(state.path, encoded)
  state.last_write_ok = written
  state.last_error = write_err
  if not written then
    notify_impl('strdl.nvim context writer: ' .. tostring(write_err), vim.log.levels.WARN,
      { title = 'strdl.nvim' })
    return false, write_err
  end
  return true, state.path
end

--- Schedule a throttled snapshot refresh for editor events.
---
--- Coalesces bursts of cursor and text changes; a disabled writer ignores
--- events so pending callbacks from a stopped session never write.
---@return nil Nothing; the function acts through side effects.
function M.on_event()
  if not state.enabled or state.pending then
    return
  end
  state.pending = true
  defer_impl(function()
    state.pending = false
    if state.enabled then
      M.write_now(vim.api.nvim_get_current_buf())
    end
  end, state.throttle_ms)
end

--- Enable autocmds, heartbeat and an initial snapshot.
---
--- Requires `M.setup` with `enable = true`. Does nothing when disabled.
---@return boolean True when the writer started.
---@return string|nil Reason when the writer is disabled.
function M.start()
  if not state.enabled then
    return false, 'editor.mcp.context.enable is false'
  end
  local group = vim.api.nvim_create_augroup('strdl_mcp_context', { clear = true })
  for _, event in ipairs({ 'TextChanged', 'TextChangedI', 'CursorMoved', 'CursorMovedI',
    'DiagnosticChanged' }) do
    vim.api.nvim_create_autocmd(event, {
      group = group,
      callback = function()
        M.on_event()
      end,
    })
  end
  state.heartbeat = vim.uv.new_timer()
  if state.heartbeat then
    state.heartbeat:start(HEARTBEAT_MS, HEARTBEAT_MS, function()
      vim.schedule(function()
        if state.enabled then
          M.write_now(vim.api.nvim_get_current_buf())
        end
      end)
    end)
  end
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.api.nvim_buf_get_name(bufnr) ~= ''
    and STRUDEL_FILETYPES[vim.bo[bufnr].filetype] then
    M.write_now(bufnr)
  end
  return true, nil
end

--- Stop autocmds, heartbeat and remove the snapshot file.
---
--- Safe to call repeatedly; removes only the exact configured snapshot path.
---@return nil Nothing; the function acts through side effects.
function M.stop()
  if state.heartbeat then
    state.heartbeat:stop()
    if not state.heartbeat:is_closing() then
      state.heartbeat:close()
    end
    state.heartbeat = nil
  end
  pcall(vim.api.nvim_del_augroup_by_name, 'strdl_mcp_context')
  if state.path then
    pcall(uv_impl.fs_unlink, state.path)
  end
  state.enabled = false
  state.pending = false
end

--- Report the writer's observable state for health and deterministic specs.
---@return table Snapshot with `enabled`, `path`, `last_write_ok` and `last_error`.
function M.status()
  return {
    enabled = state.enabled,
    path = state.path,
    last_write_ok = state.last_write_ok,
    last_error = state.last_error,
  }
end

return M
