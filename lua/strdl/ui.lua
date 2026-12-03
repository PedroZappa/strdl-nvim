local M = {}

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local perf = require('strdl.perf')

local EVAL_NS = vim.api.nvim_create_namespace('strdl_eval')
local mark_timers = {}

local function cfg()
  return config.get() or config.defaults()
end

-- Helper stdout callbacks run in a fast event context where buffer/window API
-- calls are forbidden (E5560). Defer the whole UI operation in that case.
-- Returns true when the operation ran immediately, false when it was queued.
local function ui_call(fn)
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
    return false
  end
  fn()
  return true
end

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
    snapshot = ok and value or nil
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
  if opts.visual and current_cfg.visual.enable then
    parts[#parts + 1] = 'visual:' .. current_cfg.visual.default_source
  end
  return table.concat(parts, ' ')
end

function M.clear_eval(bufnr)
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
    pcall(vim.api.nvim_buf_set_option, bufnr, 'filetype', filetype)
  end
  return bufnr
end

local function do_open_buffer(name, lines, filetype)
  local bufnr = scratch_buffer(name, lines, filetype)
  local win = vim.fn.win_findbuf(bufnr)[1]
  if not win and vim.api.nvim_get_current_win() then
    vim.api.nvim_win_set_buf(vim.api.nvim_get_current_win(), bufnr)
  end
  return bufnr
end

function M.open_buffer(name, lines, filetype)
  local result
  local immediate = ui_call(function()
    result = do_open_buffer(name, lines, filetype)
  end)
  return immediate and result or nil
end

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

function M.show_lines(name, lines, filetype)
  local result
  local immediate = ui_call(function()
    result = do_show_lines(name, lines, filetype)
  end)
  return immediate and result or nil
end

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
