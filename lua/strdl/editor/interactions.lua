--- Context aggregation and the shared hover float for editor providers.
--
-- Collects sections from registered context handlers (LSP, treesitter,
-- inspector, formatter, reference) plus an LSP hover request, then renders them
-- in one managed `strdl://editor/hover` scratch window. The LSP path uses the
-- protocol only; the plugin never parses source to build a second hover engine.
-- This is an opt-in editor client, separate from the `strudel-lsp-server`
-- contract, and never mutates buffer contents.
---@module 'strdl.editor.interactions'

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

--- Validate a context provider id.
---@param id string Non-empty provider id.
---@throws Error when `id` is not a non-empty string.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_id(id)
  if type(id) ~= 'string' or id == '' then
    error('strdl.editor: context provider id must be a non-empty string', 2)
  end
end

--- Register or replace a context handler for an id.
--
-- Handlers receive `(bufnr, row, col)` and return lines, a string, or nil.
-- Handler errors are caught when the handler is later invoked.
---@param id string Non-empty provider id.
---@param handler callback Context handler.
---@return boolean Always `true`.
---@throws Error when `id` or `handler` is invalid.
function M.register(id, handler)
  check_id(id)
  if type(handler) ~= 'function' then
    error('strdl.editor: context handler must be a function', 2)
  end
  handlers[id] = handler
  return true
end

--- Remove a context handler.
---@param id string Non-empty provider id.
---@return boolean `false` when no handler was registered.
function M.unregister(id)
  check_id(id)
  if not handlers[id] then
    return false
  end
  handlers[id] = nil
  return true
end

--- List ids with a registered context handler.
---@return string[] Sorted provider ids.
function M.providers()
  local ids = vim.tbl_keys(handlers)
  table.sort(ids)
  return ids
end

--- Invoke a context handler and normalise its result to lines.
--
-- Catches handler errors, emits a non-modal warning and returns nil. A string
-- result is split on newlines; a table passes through as a line list.
---@param id string Provider id.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@return string[]|nil Lines or nil on failure or no content.
---@private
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

--- Strip leading and trailing empty lines from a line list.
---@param lines string[] Lines to trim.
---@return string[] The trimmed slice as a new list.
---@private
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

--- Find an LSP client supporting `textDocument/hover` for a buffer.
---@param bufnr bufnr Buffer to query.
---@return client|nil The first supporting client, or nil.
---@private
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

--- Convert a zero-based byte column into an LSP UTF-16 character offset.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based line index.
---@param col number Zero-based byte column.
---@return number UTF-16 code-unit offset clamped to the line.
---@private
local function utf16_column(bufnr, row, col)
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  local byte = math.max(0, math.min(math.floor(col or 0), #line))
  if type(vim.str_utfindex) == 'function' then
    local ok, units = pcall(vim.str_utfindex, line, byte, true)
    if ok and type(units) == 'number' then
      return units
    end
  end
  return byte
end

--- Request LSP hover lines for a position.
--
-- LSP hover is requested through the protocol; the plugin does not parse
-- source or build a second hover engine. Calls `done` with markdown-converted,
-- trimmed lines. Missing support, a failed request or an error result yields an
-- empty list, and failures emit non-modal warnings.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@param done callback Callback receiving `string[]`.
---@private
---@return nil Nothing; the function acts through side effects.
local function lsp_lines(bufnr, row, col, done)
  if not hover_client(bufnr) or type(vim.lsp.buf_request) ~= 'function' then
    done({})
    return
  end
  local params = {
    textDocument = vim.lsp.util.make_text_document_params(bufnr),
    position = { line = row, character = utf16_column(bufnr, row, col) },
  }
  local ok, err = pcall(vim.lsp.buf_request, bufnr, 'textDocument/hover', params, function(lsp_err, result)
    local lines = {}
    if not lsp_err and type(result) == 'table' and result.contents ~= nil then
      local converted_ok, converted = pcall(vim.lsp.util.convert_input_to_markdown_lines, result.contents)
      if converted_ok and type(converted) == 'table' then
        lines = trim_empty_lines(converted)
      else
        local detail = converted_ok and 'unsupported hover contents' or tostring(converted)
        vim.notify('strdl.nvim: LSP hover conversion failed: ' .. detail,
          vim.log.levels.WARN, { title = 'strdl.nvim' })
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

--- Gather context sections from all providers and LSP hover.
--
-- Invokes the callback with `{ { title = string, lines = string[] }, ... }`.
-- Provider sections are collected synchronously; the LSP section is appended
-- when its asynchronous request completes, so aggregation may be delayed.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@param callback callback Receives the section list.
---@throws Error when any argument is invalid.
---@return nil Nothing; the function acts through side effects.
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

--- Flatten titled sections into display lines.
--
-- Each section becomes a title, an underline of dashes and its lines, with a
-- blank line separating sections.
---@param sections table[] Sections with `title` and `lines`.
---@return string[] Display lines.
---@private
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

--- Close the managed hover float and clear its state.
--
-- State is cleared before closing because WinClosed/BufDelete autocmds can
-- re-enter during cleanup. Safe to call when nothing is open.
---@note Side effect: deletes the augroup, closes the window and wipes the
--   scratch buffer.
---@return nil Nothing; the function acts through side effects.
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

--- Install autocmds that close the float when its context changes.
--
-- Closes on CursorMoved, BufLeave, BufDelete and BufUnload of the origin
-- buffer, and on WinClosed of the float itself.
---@param origin_bufnr bufnr Buffer the hover belongs to.
---@note Side effect: creates the `strdl_editor_interactions` augroup.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Render collected sections in the managed hover float.
--
-- Opens one managed float: a scratch `strdl://editor/hover` buffer and a
-- cursor-relative, non-focusable rounded window that watches the origin buffer.
-- Returns the window id, or false when there is nothing to display.
---@param origin_bufnr bufnr Buffer the hover belongs to.
---@param sections table[] Non-empty section list.
---@return number|boolean The window id, or `false` when `sections` is empty.
---@throws Error when `origin_bufnr` is invalid.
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

--- Report whether the hover float is open and its window is valid.
---@return boolean True while the tracked window is valid.
function M.is_open()
  return state.winid ~= nil and vim.api.nvim_win_is_valid(state.winid)
end

--- Return the tracked hover window id.
---@return number|nil The window id.
function M.window()
  return state.winid
end

--- Return the tracked hover scratch buffer number.
---@return bufnr|nil The buffer number.
function M.buffer()
  return state.bufnr
end

--- Collect context at the cursor and render the hover float.
--
-- Cursor-aware entry point. Aggregation may be asynchronous (LSP), so window
-- work is deferred out of fast events.
---@param bufnr bufnr|nil Source buffer; defaults to the current buffer.
---@see strdl.editor.interactions.collect
---@see strdl.editor.interactions.render
---@return nil Nothing; the function acts through side effects.
function M.show(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  local cursor = vim.api.nvim_win_get_cursor(win)
  M.collect(bufnr, cursor[1] - 1, cursor[2], function(sections)
    --- Render the collected sections, deferring out of fast events.
    --
    -- Anonymous callback invoked by `collect`; it has no parameters or return
    -- values of its own.
    ---@private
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

--- Close the hover float and forget all registered context handlers.
---@note Side effect: closes the window and clears the handler registry.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  M.close()
  handlers = {}
end

return M
