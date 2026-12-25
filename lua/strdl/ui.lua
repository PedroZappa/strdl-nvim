--- Neovim UI helpers for strdl.nvim.
--
-- Provides statusline text, transient evaluation extmarks and scratch
-- buffers/windows for informational views. Buffer and window operations are
-- deferred with `vim.schedule` when called from a fast event context, where
-- those APIs are forbidden (E5560). This module never evaluates Strudel code.
---@module 'strdl.ui'

local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local perf = require('strdl.perf')

--- Namespace used for transient evaluation-range extmarks.
local EVAL_NS = vim.api.nvim_create_namespace('strdl_eval')

--- Active evaluation-mark timers keyed by buffer number.
local mark_timers = {}
local perf_snapshot_warned = false

--- Resolve the effective configuration table.
---@return table The active configuration or plugin defaults.
---@private
local function cfg()
  return config.get() or config.defaults()
end

--- Run a UI function immediately or defer it from a fast event context.
-- Helper stdout callbacks run in a fast event context where buffer/window API
-- calls are forbidden (E5560). Defer the whole UI operation in that case.
-- Returns true when the operation ran immediately, false when it was queued.
---@param fn callback UI operation to run.
---@return boolean True when `fn` ran immediately, false when scheduled.
---@private
local function ui_call(fn)
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
    return false
  end
  fn()
  return true
end

--- Validate a 0-based line range against a buffer.
---@param bufnr bufnr Buffer whose line count is checked.
---@param range table Range with numeric `start_row` and `end_row`.
---@return boolean True when the range is a valid, ordered, in-bounds table.
---@private
local function valid_range(bufnr, range)
  if type(range) ~= 'table' then
    return false
  end
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local start_row = range.start_row
  local end_row = range.end_row
  return type(start_row) == 'number' and type(end_row) == 'number'
    and start_row >= 0 and end_row >= start_row and end_row <= line_count
end

--- Build the strdl statusline text.
--
-- Returns `''` when `ui.statusline` is disabled. `opts.state` may be a status
-- string or a table; otherwise the active session's status (or an absent
-- placeholder) is used. The output includes runtime state, provider, LSP
-- client presence, flags such as evaluating/pending/reconnecting/error,
-- optional performance counters, audio consent, mute and visual state.
---@param opts table|nil Options: `state`, `perf_snapshot` and `visual`.
---@return string Space-separated statusline fragment.
function M.statusline(opts)
  opts = type(opts) == 'table' and opts or {}
  local current_cfg = cfg()
  if current_cfg.ui.statusline == false then
    return ''
  end

  local session = runtime.instance()
  local state = opts.state
  if type(state) == 'string' then
    state = { state = state }
  end
  state = state or (session and session:status() or {
    state = 'absent',
    provider = current_cfg.runtime.provider,
    consent = 'not granted',
  })
  local provider = state.provider or current_cfg.runtime.provider
  local consent = state.consent or 'not granted'

  local parts = {
    'strdl: ' .. tostring(state.state),
    tostring(provider),
  }
  local clients = vim.lsp.get_clients and vim.lsp.get_clients({ name = 'strudel_lsp' }) or {}
  parts[#parts + 1] = 'lsp:' .. (#clients > 0 and 'on' or 'off')
  if state.evaluating then
    parts[#parts + 1] = 'eval'
  end
  if state.pending_eval then
    parts[#parts + 1] = 'pending'
  end
  if state.reconnecting then
    parts[#parts + 1] = 'reconnect:' .. tostring(state.reconnect_attempts or 0)
  end
  if state.last_error then
    parts[#parts + 1] = 'error'
  end

  local snapshot = opts.perf_snapshot
  if snapshot == nil then
    local ok, value = pcall(perf.snapshot, {})
    if ok then
      snapshot = value
    elseif not perf_snapshot_warned then
      perf_snapshot_warned = true
      vim.notify('strdl.nvim: perf snapshot failed: ' .. tostring(value),
        vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
  end
  if type(snapshot) == 'table' then
    local counters = snapshot.counters or {}
    local eval = counters.eval or {}
    local frame = counters.frame or {}
    if eval.avg_ms and eval.avg_ms > 0 then
      parts[#parts + 1] = string.format('eval:%.1fms', eval.avg_ms)
    end
    if frame.count and frame.count > 0 then
      parts[#parts + 1] = 'frames:' .. tostring(frame.count)
    end
  end

  if consent == 'granted' then
    parts[#parts + 1] = 'audio'
  elseif consent == 'prompt configured' then
    parts[#parts + 1] = 'audio:prompt'
  end
  if state.muted then
    parts[#parts + 1] = 'muted'
  end
  if opts.visual then
    parts[#parts + 1] = 'visual:image'
  end
  return table.concat(parts, ' ')
end

--- Clear evaluation marks and any pending clear timer for a buffer.
--
-- Defers the operation through `ui_call` when needed. Stops a tracked timer
-- and clears the `strdl_eval` namespace when the buffer is still valid.
---@param bufnr bufnr|nil Buffer to clear; invalid buffers are ignored.
---@return nil No value is returned, including for deferred calls.
---@note Mutates extmarks and timer state.
function M.clear_eval(bufnr)
  if bufnr == nil then
    return
  end
  ui_call(function()
    if mark_timers[bufnr] then
      pcall(vim.fn.timer_stop, mark_timers[bufnr])
      mark_timers[bufnr] = nil
    end
    if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
      vim.api.nvim_buf_clear_namespace(bufnr, EVAL_NS, 0, -1)
    end
  end)
end

--- Apply a transient evaluation highlight to a buffer range.
--
-- Clears previous marks, sets a `Search` extmark over the validated range,
-- preserves the current view and schedules a timer that clears the mark after
-- `ui.eval_mark_ttl_ms`. Returns false for invalid buffers or ranges.
---@param bufnr bufnr|nil Target buffer.
---@param range table Range with `start_row`, `end_row` and optional columns.
---@return boolean True when the extmark and clear timer were installed.
---@note Mutates extmarks, the window view and `mark_timers`.
---@private
local function do_mark_eval(bufnr, range)
  if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) or not valid_range(bufnr, range) then
    return false
  end

  M.clear_eval(bufnr)
  local line_count = vim.api.nvim_buf_line_count(bufnr)
  local end_row = math.min(range.end_row, line_count - 1)
  local end_col = end_row < range.end_row and 0 or (range.end_col or 0)

  local view = vim.fn.winsaveview()
  local ok = pcall(vim.api.nvim_buf_set_extmark, bufnr, EVAL_NS, range.start_row, range.start_col or 0, {
    end_row = end_row,
    end_col = end_col,
    hl_group = 'Search',
    strict = false,
  })
  pcall(vim.fn.winrestview, view)

  if ok then
    mark_timers[bufnr] = vim.fn.timer_start(cfg().ui.eval_mark_ttl_ms, function()
      mark_timers[bufnr] = nil
      M.clear_eval(bufnr)
    end)
  end
  return ok
end

--- Highlight the range of a just-evaluated fragment.
--
-- Does nothing when `ui.eval_marks` is disabled. Delegates to
-- `do_mark_eval` and returns true only when the call ran immediately and the
-- mark succeeded; deferred calls return false.
---@param bufnr bufnr|nil Target buffer.
---@param range table Range with `start_row`, `end_row` and optional columns.
---@return boolean True only for an immediate, successful mark.
---@see strdl.ui.clear_eval
function M.mark_eval(bufnr, range)
  if cfg().ui.eval_marks == false then
    return false
  end
  local result
  local immediate = ui_call(function()
    result = do_mark_eval(bufnr, range)
  end)
  return immediate and result == true
end

--- Clear all evaluation marks and timers across buffers.
--
-- Clears tracked timers and the `strdl_eval` namespace in every listed
-- buffer, deferring the operation through `ui_call` when needed.
---@note Mutates extmarks and timer state globally.
---@return nil Nothing; the function acts through side effects.
function M.clear_all()
  ui_call(function()
    for bufnr in pairs(mark_timers) do
      M.clear_eval(bufnr)
    end
    for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
      M.clear_eval(bufnr)
    end
  end)
end

--- Get or create a named scratch buffer populated with lines.
--
-- Reuses an existing buffer with the same name, otherwise creates an unlisted
-- scratch buffer. Sets `nofile`/`hide`, replaces the content, leaves the
-- buffer non-modifiable and applies the requested filetype when given.
---@param name string Buffer name used for lookup and creation.
---@param lines string[] Content written to the buffer.
---@param filetype string|nil Filetype to apply, or nil to leave unchanged.
---@return bufnr The scratch buffer number.
---@note Mutates buffer options and content.
---@private
local function scratch_buffer(name, lines, filetype)
  local bufnr
  for _, candidate in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(candidate) == name then
      bufnr = candidate
      break
    end
  end
  if not bufnr then
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(bufnr, name)
  end

  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].bufhidden = 'hide'
  vim.bo[bufnr].modifiable = true
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.bo[bufnr].modifiable = false
  if filetype then
    pcall(function()
      vim.bo[bufnr].filetype = filetype
    end)
  end
  return bufnr
end

--- Ensure a scratch buffer is displayed in a window.
--
-- Creates or reuses the named scratch buffer and, when it has no window,
-- shows it in the current window.
---@param name string Scratch buffer name.
---@param lines string[] Content to display.
---@param filetype string|nil Filetype for the scratch buffer.
---@return bufnr The displayed buffer number.
---@note Mutates windows and buffers.
---@private
local function do_open_buffer(name, lines, filetype)
  local bufnr = scratch_buffer(name, lines, filetype)
  local win = vim.fn.win_findbuf(bufnr)[1]
  if not win and vim.api.nvim_get_current_win() then
    vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), bufnr)
  end
  return bufnr
end

--- Open a named scratch buffer in the current window.
--
-- Wraps `do_open_buffer` with fast-event deferral.
---@param name string Scratch buffer name, for example `strdl://tutorial`.
---@param lines string[] Content to display.
---@param filetype string|nil Filetype for the scratch buffer.
---@return bufnr|nil Buffer number when immediate, nil when the call was deferred.
function M.open_buffer(name, lines, filetype)
  local result
  local immediate = ui_call(function()
    result = do_open_buffer(name, lines, filetype)
  end)
  return immediate and result or nil
end

--- Render lines through the quickfix list or a named scratch buffer.
--
-- When `ui.logs == 'quickfix'`, replaces the quickfix list with one item per
-- line and returns the items. Otherwise opens a scratch buffer; an empty
-- input renders the placeholder `'no entries'`.
---@param name string Buffer name and quickfix filename.
---@param lines string[] Lines to display.
---@param filetype string|nil Filetype for the scratch buffer.
---@return any Quickfix items array or the `M.open_buffer` result.
---@note Mutates the quickfix list or creates a buffer.
---@private
local function do_show_lines(name, lines, filetype)
  local entries = #lines > 0 and lines or { 'no entries' }
  local current_cfg = cfg()
  if current_cfg.ui.logs == 'quickfix' then
    local items = {}
    for _, line in ipairs(entries) do
      items[#items + 1] = { filename = name, lnum = 1, text = line }
    end
    vim.fn.setqflist(items, ' ')
    return items
  end

  return M.open_buffer(name, entries, filetype)
end

--- Show lines in the quickfix list or a named scratch buffer.
--
-- Wraps `do_show_lines` with fast-event deferral.
---@param name string Buffer name and quickfix filename.
---@param lines string[] Lines to display.
---@param filetype string|nil Filetype for the scratch buffer.
---@return any Render result when immediate, nil when the call was deferred.
function M.show_lines(name, lines, filetype)
  local result
  local immediate = ui_call(function()
    result = do_show_lines(name, lines, filetype)
  end)
  return immediate and result or nil
end

--- Format evaluation history entries for display.
--
-- Renders each entry's `scope`, `resolved_scope`, `success`, `bufnr` and
-- `latency_ms` fields and shows them in the `strdl://history` buffer with
-- filetype `strdl-history`.
---@param entries table[] Evaluation history entries; nil is treated as empty.
---@return any The `M.show_lines` result.
function M.show_history(entries)
  local lines = {}
  for _, entry in ipairs(entries or {}) do
    lines[#lines + 1] = string.format(
      '%s scope=%s ok=%s bufnr=%s latency=%sms',
      tostring(entry.scope),
      tostring(entry.resolved_scope or entry.scope),
      tostring(entry.success),
      tostring(entry.bufnr),
      tostring(entry.latency_ms)
    )
  end
  return M.show_lines('strdl://history', lines, 'strdl-history')
end

return M
