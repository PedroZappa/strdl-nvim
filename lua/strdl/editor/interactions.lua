local M = {}

local WINDOW = 'strdl://editor/hover'
local AUGROUP = 'strdl_editor_interactions'

local handlers = {}
local state = {
  winid = nil,
  bufnr = nil,
  origin_bufnr = nil,
  augroup = nil,
}

local function check_id(id)
  if type(id) ~= 'string' or id == '' then
    error('strdl.editor: context provider id must be a non-empty string', 2)
  end
end

-- Handlers receive (bufnr, row, col) and return lines, a string, or nil.
function M.register(id, handler)
  check_id(id)
  if type(handler) ~= 'function' then
    error('strdl.editor: context handler must be a function', 2)
  end
  handlers[id] = handler
  return true
end

function M.unregister(id)
  check_id(id)
  if not handlers[id] then
    return false
  end
  handlers[id] = nil
  return true
end

function M.providers()
  local ids = vim.tbl_keys(handlers)
  table.sort(ids)
  return ids
end

local function provider_lines(id, bufnr, row, col)
  local ok, result = pcall(handlers[id], bufnr, row, col)
  if not ok then
    vim.notify('strdl.editor: context provider ' .. id .. ' failed: ' .. tostring(result),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    return nil
  end
  if type(result) == 'string' then
    return vim.split(result, '\n')
  end
  if type(result) == 'table' then
    return result
  end
  return nil
end

local function trim_empty_lines(lines)
  local first, last = 1, #lines
  while first <= last and lines[first] == '' do
    first = first + 1
  end
  while last >= first and lines[last] == '' do
    last = last - 1
  end
  local out = {}
  for index = first, last do
    out[#out + 1] = lines[index]
  end
  return out
end

local function hover_client(bufnr)
  if type(vim.lsp.get_clients) ~= 'function' then
    return nil
  end
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = bufnr })) do
    if client:supports_method('textDocument/hover') then
      return client
    end
  end
  return nil
end

-- LSP hover is requested through the protocol; the plugin does not parse
-- source or build a second hover engine.
local function lsp_lines(bufnr, row, col, done)
  if not hover_client(bufnr) or type(vim.lsp.buf_request) ~= 'function' then
    done({})
    return
  end
  local params = {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
    position = { line = row, character = col },
  }
  local ok, err = pcall(vim.lsp.buf_request, bufnr, 'textDocument/hover', params, function(lsp_err, result)
    local lines = {}
    if not lsp_err and type(result) == 'table' and result.contents ~= nil then
      local converted_ok, converted = pcall(vim.lsp.util.convert_input_to_markdown_lines, result.contents)
      if converted_ok and type(converted) == 'table' then
        lines = trim_empty_lines(converted)
      end
    end
    done(lines)
  end)
  if not ok then
    vim.notify('strdl.editor: LSP hover request failed: ' .. tostring(err),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
    done({})
  end
end

-- Invokes the callback with { { title = string, lines = string[] }, ... }.
function M.collect(bufnr, row, col, callback)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 2)
  end
  if type(row) ~= 'number' or row < 0 or type(col) ~= 'number' or col < 0 then
    error('strdl.editor: row and col must be non-negative numbers', 2)
  end
  if type(callback) ~= 'function' then
    error('strdl.editor: callback must be a function', 2)
  end
  local sections = {}
  for _, id in ipairs(M.providers()) do
    local lines = provider_lines(id, bufnr, row, col)
    if lines and #lines > 0 then
      sections[#sections + 1] = { title = id, lines = lines }
    end
  end
  lsp_lines(bufnr, row, col, function(lines)
    if #lines > 0 then
      sections[#sections + 1] = { title = 'LSP', lines = lines }
    end
    callback(sections)
  end)
end

local function flatten(sections)
  local lines = {}
  for index, section in ipairs(sections) do
    if index > 1 then
      lines[#lines + 1] = ''
    end
    lines[#lines + 1] = section.title
    lines[#lines + 1] = string.rep('-', #section.title)
    for _, line in ipairs(section.lines) do
      lines[#lines + 1] = line
    end
  end
  return lines
end

function M.close()
  -- Clear state first: WinClosed/BufDelete autocmds can re-enter during close.
  local augroup, winid, bufnr = state.augroup, state.winid, state.bufnr
  state.augroup, state.winid, state.bufnr, state.origin_bufnr = nil, nil, nil, nil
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

local function watch(origin_bufnr)
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ 'CursorMoved', 'BufLeave', 'BufDelete', 'BufUnload' }, {
    group = state.augroup,
    buffer = origin_bufnr,
    callback = function()
      M.close()
    end,
  })
  if state.winid then
    vim.api.nvim_create_autocmd('WinClosed', {
      group = state.augroup,
      pattern = tostring(state.winid),
      callback = function()
        M.close()
      end,
    })
  end
end

-- Opens one managed float for a set of collected sections. Returns the
-- window id, or false when there is nothing to display.
function M.render(origin_bufnr, sections)
  if type(origin_bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(origin_bufnr) then
    error('strdl.editor: origin bufnr must be a valid buffer', 2)
  end
  if type(sections) ~= 'table' or #sections == 0 then
    return false
  end
  M.close()
  local lines = flatten(sections)
  local bufnr = vim.api.nvim_create_buf(false, true)
  pcall(vim.api.nvim_buf_set_name, bufnr, WINDOW)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.bo[bufnr].modifiable = false
  vim.bo[bufnr].bufhidden = 'wipe'
  vim.bo[bufnr].buftype = 'nofile'
  vim.bo[bufnr].filetype = 'strdl-editor-hover'

  local width = 0
  for _, line in ipairs(lines) do
    width = math.max(width, #line)
  end
  local winid = vim.api.nvim_open_win(bufnr, false, {
    relative = 'cursor',
    row = 1,
    col = 0,
    width = math.max(8, math.min(width, 80)),
    height = math.max(1, math.min(#lines, 16)),
    border = 'rounded',
    focusable = false,
    style = 'minimal',
  })
  vim.wo[winid].number = false
  vim.wo[winid].relativenumber = false
  vim.wo[winid].signcolumn = 'no'

  state.winid = winid
  state.bufnr = bufnr
  state.origin_bufnr = origin_bufnr
  watch(origin_bufnr)
  return winid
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

-- Cursor-aware entry point. Aggregation may be asynchronous (LSP), so window
-- work is deferred out of fast events.
function M.show(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  M.collect(bufnr, cursor[1] - 1, cursor[2], function(sections)
    local render = function()
      M.render(bufnr, sections)
    end
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(render)
    else
      render()
    end
  end)
end

function M.shutdown()
  M.close()
  handlers = {}
end

return M
