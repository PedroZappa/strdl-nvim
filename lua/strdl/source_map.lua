local M = {}

-- Shared Strudel intelligence: bridges eval source anchors to runtime events.
-- This is deliberately not owned by any single visual consumer.
local AUGROUP = 'strdl_source_map'
local anchors = {}
local latest = nil

function M.note_eval(data)
  if type(data) ~= 'table' or type(data.bufnr) ~= 'number'
    or type(data.range) ~= 'table' or not vim.api.nvim_buf_is_valid(data.bufnr) then
    return false
  end
  local anchor = {
    bufnr = data.bufnr,
    range = vim.deepcopy(data.range),
    session = type(data.session) == 'string' and data.session or 'default',
    code = type(data.code) == 'string' and data.code or nil,
  }
  anchors[anchor.session] = anchor
  latest = anchor
  return true
end

function M.resolve(opts)
  opts = type(opts) == 'table' and opts or {}
  local anchor = opts.session and anchors[opts.session] or latest
  if not anchor or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    return nil
  end
  if opts.bufnr and anchor.bufnr ~= opts.bufnr then
    return nil
  end
  return anchor
end

-- Converts a Strudel source offset (relative to the evaluated code) into a
-- buffer range. Offsets that do not resolve are rejected rather than guessed.
local function offset_to_position(lines, base_row, offset)
  local consumed = 0
  for index, line in ipairs(lines) do
    if offset <= consumed + #line then
      return base_row + index - 1, offset - consumed
    end
    consumed = consumed + #line + 1
  end
  return nil
end

function M.locate(anchor, start_offset, stop_offset)
  if type(anchor) ~= 'table' or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    return nil
  end
  if type(start_offset) ~= 'number' or type(stop_offset) ~= 'number'
    or start_offset < 0 or stop_offset < start_offset then
    return nil
  end
  local base_row = type(anchor.range) == 'table' and type(anchor.range.start_row) == 'number'
    and anchor.range.start_row or 0
  local lines = vim.api.nvim_buf_get_lines(anchor.bufnr, base_row, -1, false)
  local total = 0
  for _, line in ipairs(lines) do
    total = total + #line + 1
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

function M.event_range(anchor, source_range)
  if type(source_range) ~= 'table' then
    return nil
  end
  return M.locate(anchor, source_range.start, source_range['end'])
end

function M.clear(session)
  if session == nil then
    anchors = {}
    latest = nil
    return true
  end
  anchors[session] = nil
  if latest and latest.session == session then
    latest = nil
  end
  return true
end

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

function M.shutdown()
  pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
  M.clear()
end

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
