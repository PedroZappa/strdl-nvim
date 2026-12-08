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
