local M = {}

local runtime = require('strdl.runtime')
local eval_module = require('strdl.eval')

local WINDOW = 'strdl://editor/panel'
local AUGROUP = 'strdl_editor_panel'
local enabled = false

local state = { winid = nil, bufnr = nil, augroup = nil }

function M.setup(opts)
  enabled = type(opts) == 'table' and opts.enable == true
  return enabled
end

function M.is_enabled()
  return enabled
end

local function ensure_enabled()
  if not enabled then
    error('strdl.editor: enable panels before using them', 2)
  end
end

function M.close()
  local augroup, winid, bufnr = state.augroup, state.winid, state.bufnr
  state.augroup, state.winid, state.bufnr = nil, nil, nil
  if augroup then
    pcall(vim.api.nvim_del_augroup_by_id, augroup)
  end
  if winid and vim.api.nvim_win_is_valid(winid) then
    pcall(vim.api.nvim_win_close, winid, true)
  end
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

function M.open(opts)
  ensure_enabled()
  opts = type(opts) == 'table' and opts or {}
  local lines = type(opts.lines) == 'table' and opts.lines or {}
  if #lines == 0 then
    return false
  end
  M.close()
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, WINDOW)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].filetype = 'strdl-editor-panel'
  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, #line)
  end
  local winid = vim.api.nvim_open_win(bufnr, false, {
    relative = 'editor',
    row = 1,
    col = 1,
    width = math.max(16, math.min(width + 2, 100)),
    height = math.max(2, math.min(#lines + 2, 20)),
    border = 'rounded',
    focusable = true,
    style = 'minimal',
  })
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].signcolumn = 'no'

  state.winid, state.bufnr = winid, bufnr
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  for _, key in ipairs({ 'q', '<Esc>' }) do
    vim.keymap.set('n', key, function()
      M.close()
    end, { buffer = bufnr, silent = true, nowait = true, desc = 'Close strdl panel' })
  end
  vim.api.nvim_create_autocmd('WinClosed', {
    group = state.augroup,
    pattern = tostring(winid),
    callback = function()
      M.close()
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      M.close()
    end,
  })
  return winid
end

-- One bounded panel for a live set: state, recent evals, and diagnostics.
function M.live()
  ensure_enabled()
  local session = runtime.instance()
  local status = session and session:status() or { state = 'absent', provider = 'unknown' }
  local lines = {
    'strdl.nvim live set',
    'state: ' .. tostring(status.state),
    'provider: ' .. tostring(status.provider),
    'consent: ' .. tostring(status.consent or 'not granted'),
    '',
    'recent evaluations:',
  }
  local history = eval_module.history({ limit = 5 }) or {}
  if #history == 0 then
    lines[#lines + 1] = '  none'
  end
  for _, entry in ipairs(history) do
    lines[#lines + 1] = '  ' .. tostring(entry.scope or 'buffer')
      .. ' buf=' .. tostring(entry.bufnr or '?')
  end
  return M.open({ lines = lines })
end

function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

function M.window()
  return state.winid
end

function M.buffer()
  return state.bufnr
end

function M.shutdown()
  M.close()
  enabled = false
end

return M
