--- Editor context interaction specs for strdl.nvim.
--
-- Covers `strdl.editor.interactions` provider registration, context
-- collection, non-fatal provider failures, reuse of `textDocument/hover`,
-- managed float rendering, close triggers and the engine gate on
-- `editor.hover`. Deterministic and local: LSP clients and requests are
-- injected and no real LSP, browser, network, or visible window is involved.
---@module 'tests.unit.editor_interactions_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local interactions = editor.interactions

local buffers = {}
local original_get_clients = vim.lsp.get_clients
local original_buf_request = vim.lsp.buf_request
local original_notify = vim.notify

--- Create a scratch buffer filled with the given lines.
--
-- Creates an unlisted, unsaved buffer, sets its contents and tracks it for
-- cleanup. Defaults to three simple lines when `lines` is nil.
---@param lines string[]|nil Lines to place in the buffer.
---@return bufnr The new buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'one', 'two', 'three' })
  return bufnr
end

--- Collect provider context sections at a position through a callback.
--
-- Calls `interactions.collect` and returns the sections delivered to its
-- callback. Row and column default to zero.
---@param bufnr bufnr Buffer to query.
---@param row number|nil Zero-based row; defaults to 0.
---@param col number|nil Zero-based column; defaults to 0.
---@return table[]|nil Collected sections, or nil when none were delivered.
---@private
local function collect(bufnr, row, col)
  local result
  interactions.collect(bufnr, row or 0, col or 0, function(sections)
    result = sections
  end)
  return result
end

config.setup({ config_version = 1 })
editor.shutdown()

test.run('context handlers register and unregister per provider', function()
  test.eq(editor.setup({ enable = true }), true, 'editor enabled')
  local alpha = editor.register_provider('alpha')
  local beta = editor.register_provider('beta')
  test.eq(alpha:on_context(function() return 'alpha info' end), true, 'handler registered')
  beta:on_context(function() return { 'beta info' } end)
  test.eq(table.concat(interactions.providers(), ','), 'alpha,beta', 'providers listed')
  test.eq(beta:off_context(), true, 'handler unregistered')
  test.eq(beta:off_context(), false, 'second unregister is a no-op')
  test.eq(table.concat(interactions.providers(), ','), 'alpha', 'only alpha remains')
end)

test.run('collect aggregates provider context', function()
  local bufnr = scratch()
  local sections = collect(bufnr, 1, 2)
  test.eq(#sections, 1, 'one provider section')
  sections = assert(sections, 'sections is available')
  test.eq(sections[1].title, 'alpha', 'section named after provider')
  sections = assert(sections, 'sections is available')
  test.eq(sections[1].lines[1], 'alpha info', 'provider text collected')
end)

test.run('provider failure is explicit and non-fatal', function()
  local notices = {}
  rawset(vim, 'notify', function(message, level)
    notices[#notices + 1] = tostring(message)
  end)
  local alpha = editor.register_provider('alpha')
  alpha:on_context(function()
    error('provider boom')
  end)
  local beta = editor.register_provider('beta')
  beta:on_context(function() return { 'beta still works' } end)
  local sections = collect(scratch())
  test.eq(#sections, 1, 'failed provider omitted')
  sections = assert(sections, 'sections is available')
  test.eq(sections[1].title, 'beta', 'healthy provider retained')
  test.ok(notices[1]:find('failed', 1, true) ~= nil, 'failure is reported')
  vim.notify = original_notify
  beta:off_context()
  alpha:on_context(function() return 'alpha info' end)
end)

test.run('LSP hover is reused rather than reimplemented', function()
  local requested
  rawset(vim.lsp, 'get_clients', function()
    return { { supports_method = function() return true end } }
  end)
  rawset(vim.lsp, 'buf_request', function(_, method, params, callback)
    requested = { method = method, params = params }
    callback(nil, { contents = { 'hover text' } })
    return 1, 1
  end)
  local bufnr = scratch({ '', '', '', 's("♪").gain(0.5)' })
  local sections = collect(bufnr, 3, 10)
  test.eq(requested.method, 'textDocument/hover', 'standard LSP method used')
  test.eq(requested.params.position.line, 3, 'line reaches LSP params')
  test.eq(requested.params.position.character, 8,
    'byte column is converted to a UTF-16 LSP character offset')
  local found = false
  for _, section in ipairs(sections) do
    if section.title == 'LSP' then
      found = true
      test.ok(table.concat(section.lines, '\n'):find('hover text', 1, true) ~= nil, 'LSP lines included')
    end
  end
  test.eq(found, true, 'LSP section present')
  vim.lsp.get_clients = original_get_clients
  vim.lsp.buf_request = original_buf_request
end)

test.run('render opens one managed float without mutating the source', function()
  local origin = scratch({ 'one', 'two', 'three' })
  local before = vim.api.nvim_buf_get_lines(origin, 0, -1, true)
  local winid = interactions.render(origin, {
    { title = 'alpha', lines = { 'alpha info' } },
    { title = 'LSP', lines = { 'hover text' } },
  })
  test.eq(interactions.is_open(), true, 'float is open')
  test.eq(vim.fn.win_gettype(winid), 'popup', 'float is a popup window')
  test.eq(vim.bo[interactions.buffer()].modifiable, false, 'hover buffer is read-only')
  local text = table.concat(vim.api.nvim_buf_get_lines(interactions.buffer(), 0, -1, true), '\n')
  test.ok(text:find('alpha info', 1, true) ~= nil, 'provider content rendered')
  test.ok(text:find('hover text', 1, true) ~= nil, 'LSP content rendered')
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(origin, 0, -1, true), before), true,
    'source buffer unchanged')
  interactions.close()
end)

test.run('float closes on cursor movement, buffer leave, and shutdown', function()
  local origin = scratch()
  local sections = { { title = 'alpha', lines = { 'info' } } }
  interactions.render(origin, sections)
  vim.api.nvim_exec_autocmds('CursorMoved', { buffer = origin })
  test.eq(interactions.is_open(), false, 'cursor movement closes the float')

  interactions.render(origin, sections)
  vim.api.nvim_exec_autocmds('BufLeave', { buffer = origin })
  test.eq(interactions.is_open(), false, 'leaving the buffer closes the float')

  interactions.render(origin, sections)
  interactions.shutdown()
  test.eq(interactions.is_open(), false, 'shutdown closes the float')
  test.eq(#interactions.providers(), 0, 'shutdown clears handlers')
end)

test.run('show uses the current cursor and engine gate', function()
  editor.shutdown()
  editor.setup({ enable = false })
  test.eq(pcall(editor.hover), false, 'hover requires the enabled engine')

  editor.shutdown()
  editor.setup({ enable = true })
  local bufnr = scratch()
  vim.api.nvim_win_set_buf(0, bufnr)
  vim.api.nvim_win_set_cursor(0, { 2, 1 })
  editor.register_provider('alpha'):on_context(function(_, row, col)
    return { 'row ' .. row .. ' col ' .. col }
  end)
  editor.hover(bufnr)
  test.eq(interactions.is_open(), true, 'cursor-aware hover opens a float')
  local text = table.concat(vim.api.nvim_buf_get_lines(interactions.buffer(), 0, -1, true), '\n')
  test.ok(text:find('row 1 col 1', 1, true) ~= nil, 'cursor position reaches providers')
end)

editor.shutdown()
config.setup({ config_version = 1 })
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end
vim.notify = original_notify
vim.lsp.get_clients = original_get_clients
vim.lsp.buf_request = original_buf_request

test.finish()
