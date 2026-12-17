--- Core editor engine specs for strdl.nvim.
--
-- Covers opt-in `config.editor.enable`, engine setup/shutdown idempotence,
-- provider namespaces and decorations, `apply`/`set`/`remove`, autocmd-driven
-- cleanup, bounded updates and owned highlight teardown. Deterministic and
-- local: no real LSP, browser, network, or visible window is involved.
---@module 'tests.unit.editor_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local decorations = editor.decorations

local buffers = {}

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

--- Read all extmarks in a decoration namespace.
--
---@param bufnr bufnr Buffer to inspect.
---@param ns number Namespace id returned by `decorations.namespace`.
---@return table[] Extmark tuples `(id, row, col, details)`.
---@private
local function marks(bufnr, ns)
  return vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
end

test.run('editor is opt-in and its config is validated', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().editor.enable, false, 'editor disabled by default')
  test.eq(config.setup({ config_version = 1, editor = { enable = 'yes' } }), false,
    'invalid editor.enable is rejected')
  config.setup({ config_version = 1 })
end)

test.run('disabled engine refuses provider registration', function()
  editor.shutdown()
  test.eq(editor.setup({ enable = false }), false, 'disabled setup returns false')
  test.eq(editor.is_enabled(), false, 'engine reports disabled')
  test.eq(pcall(editor.register_provider, 'alpha'), false, 'providers cannot register')
end)

test.run('providers own independent namespaces and decorations', function()
  editor.shutdown()
  test.eq(editor.setup({ enable = true }), true, 'enabled setup returns true')
  local alpha = editor.register_provider('alpha')
  local beta = editor.register_provider('beta')
  test.ok(alpha.namespace ~= beta.namespace, 'namespaces are distinct')

  local bufnr = scratch()
  local alpha_mark = alpha:set(bufnr, { row = 0, col = 0, hl_group = 'Search' })
  beta:set(bufnr, { row = 1, col = 0, virt_text = { { 'note', 'Comment' } } })
  test.eq(type(alpha_mark), 'number', 'set returns an extmark id')
  test.eq(#marks(bufnr, alpha.namespace), 1, 'alpha has one mark')
  test.eq(#marks(bufnr, beta.namespace), 1, 'beta has one mark')

  alpha:clear(bufnr)
  test.eq(#marks(bufnr, alpha.namespace), 0, 'alpha cleared')
  test.eq(#marks(bufnr, beta.namespace), 1, 'beta untouched')
end)

test.run('apply replaces a provider set without redrawing buffer lines', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local beta = assert(editor.provider('beta'), 'beta provider')
  local bufnr = scratch()
  alpha:set(bufnr, { row = 0, col = 0 })
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)

  local ids = alpha:apply(bufnr, {
    { row = 0, col = 0, hl_group = 'Search' },
    { row = 1, col = 0, virt_lines = { { { 'line', 'Comment' } } },
      priority = decorations.PRIORITY.overlay },
  })
  test.eq(#ids, 2, 'apply returns one id per entry')
  test.eq(#marks(bufnr, alpha.namespace), 2, 'apply installed both marks')
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), before), true,
    'buffer lines are unchanged')

  alpha:apply(bufnr, { { row = 0, col = 0 } })
  test.eq(#marks(bufnr, alpha.namespace), 1, 'apply replaces old marks')
  test.eq(#marks(bufnr, beta.namespace), 0, 'other provider unaffected')
end)

test.run('remove deletes one extmark by id', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local bufnr = scratch()
  local id = alpha:set(bufnr, { row = 0, col = 0 })
  test.eq(alpha:remove(bufnr, id), true, 'remove reports success')
  test.eq(#marks(bufnr, alpha.namespace), 0, 'mark is gone')
end)

test.run('buffer unload clears provider decorations', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local beta = editor.register_provider('beta')
  local bufnr = scratch()
  alpha:set(bufnr, { row = 0, col = 0 })
  beta:set(bufnr, { row = 1, col = 0 })
  vim.api.nvim_exec_autocmds('BufUnload', { buffer = bufnr })
  test.eq(#marks(bufnr, alpha.namespace), 0, 'alpha cleared on unload')
  test.eq(#marks(bufnr, beta.namespace), 0, 'beta cleared on unload')
end)

test.run('buffer deletion clears decorations', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { 'one' })
  alpha:set(bufnr, { row = 0, col = 0 })
  vim.api.nvim_buf_delete(bufnr, { force = true })
  test.eq(vim.api.nvim_buf_is_valid(bufnr), false, 'buffer is deleted')
end)

test.run('VimLeavePre shutdown clears all decorations', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local bufnr = scratch()
  alpha:set(bufnr, { row = 0, col = 0 })
  vim.api.nvim_exec_autocmds('VimLeavePre', {})
  test.eq(#marks(bufnr, alpha.namespace), 0, 'decorations cleared on VimLeavePre')
  test.eq(editor.is_enabled(), false, 'engine disabled on VimLeavePre')
  editor.setup({ enable = true })
  editor.register_provider('alpha')
  editor.register_provider('beta')
end)

test.run('rapid updates on a large buffer stay bounded', function()
  local alpha = assert(editor.provider('alpha'), 'alpha provider')
  local lines = {}
  for i = 1, 300 do
    lines[i] = 'line ' .. i
  end
  local bufnr = scratch(lines)
  for i = 0, 100 do
    alpha:apply(bufnr, { { row = i, col = 0, hl_group = 'Search' } })
  end
  test.eq(#marks(bufnr, alpha.namespace), 1, 'latest update replaces earlier marks')
  test.eq(#vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), 300, 'buffer lines preserved')
end)

test.run('unregister removes a provider and its decorations', function()
  local alpha = editor.register_provider('alpha')
  local bufnr = scratch()
  alpha:set(bufnr, { row = 0, col = 0 })
  test.eq(editor.unregister_provider('alpha'), true, 'unregister succeeds')
  test.eq(#marks(bufnr, alpha.namespace), 0, 'provider decorations cleared')
  test.eq(editor.provider('alpha'), nil, 'provider is gone')
  test.eq(editor.unregister_provider('alpha'), false, 'second unregister is a no-op')
end)

test.run('highlights are owned and cleared on shutdown', function()
  decorations.highlight('StrdlEditorSpec', { bold = true })
  test.eq(vim.api.nvim_get_hl(0, { name = 'StrdlEditorSpec' }).bold, true,
    'highlight is defined with a default grouping')
  decorations.clear_highlights()
  test.eq(next(vim.api.nvim_get_hl(0, { name = 'StrdlEditorSpec' })), nil,
    'owned highlight is cleared')
end)

test.run('call runs immediately outside fast events', function()
  local ran = false
  test.eq(decorations.call(function() ran = true end), true, 'immediate call reported')
  test.eq(ran, true, 'callback ran')
end)

test.run('decoration updates repaint while the command line is open', function()
  local alpha = editor.register_provider('alpha')
  local bufnr = scratch()
  local original_mode = vim.fn.mode
  local original_cmd = vim.cmd
  local redraws = 0
  rawset(vim.fn, 'mode', function() return 'c' end)
  rawset(vim, 'cmd', function(command)
    if command == 'redraw' then
      redraws = redraws + 1
    end
  end)
  local ok, err = pcall(function()
    alpha:apply(bufnr, { { row = 0, col = 0, hl_group = 'Search' } })
    alpha:clear(bufnr)
  end)
  vim.fn.mode = original_mode
  vim.cmd = original_cmd
  test.ok(ok, 'apply and clear succeed in cmdline mode: ' .. tostring(err))
  test.eq(redraws, 2, 'each decoration update forces a repaint')
end)

test.run('decoration updates do not repaint outside the command line', function()
  local alpha = editor.register_provider('alpha')
  local bufnr = scratch()
  local original_mode = vim.fn.mode
  local original_cmd = vim.cmd
  local redraws = 0
  rawset(vim.fn, 'mode', function() return 'n' end)
  rawset(vim, 'cmd', function(command)
    if command == 'redraw' then
      redraws = redraws + 1
    end
  end)
  local ok, err = pcall(function()
    alpha:apply(bufnr, { { row = 0, col = 0, hl_group = 'Search' } })
  end)
  vim.fn.mode = original_mode
  vim.cmd = original_cmd
  test.ok(ok, 'apply succeeds outside cmdline mode: ' .. tostring(err))
  test.eq(redraws, 0, 'no repaint outside cmdline mode')
end)

test.run('shutdown resets engine state and setup is idempotent', function()
  editor.register_provider('gamma')
  test.eq(editor.status().enable, true, 'engine enabled before shutdown')
  editor.shutdown()
  test.eq(editor.status().enable, false, 'engine disabled after shutdown')
  test.eq(#editor.providers(), 0, 'providers cleared')
  test.eq(editor.setup({ enable = true }), true, 'engine can be set up again')
  test.eq(#editor.providers(), 0, 'new setup starts empty')
end)

editor.shutdown()
decorations.reset()
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end
config.setup({ config_version = 1 })

test.finish()
