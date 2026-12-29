--- Advanced editor candidate specs for strdl.nvim.
--
-- Covers opt-in `config.editor.*` advanced navigation, contextual
-- documentation, semantic highlights and interactive panels, including
-- validation, gating and shutdown reset. Deterministic and local: diagnostics
-- are injected and no real LSP, browser, network, or visible window is
-- involved.
---@module 'tests.unit.editor_advanced_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local advanced = editor.advanced
local navigation = advanced.navigation
local documentation = advanced.documentation
local semantic = advanced.semantic
local panels = advanced.panels
local interactions = editor.interactions
local decorations = editor.decorations
local cst = require('tests.harness.cst_fake')

local buffers = {}
local original_diagnostics = vim.diagnostic.get

--- Create a scratch buffer filled with the given lines.
--
-- Creates an unlisted, unsaved buffer, sets its contents and makes it the
-- current buffer. The buffer is tracked for cleanup at the end of the spec.
---@param lines string[] Lines to place in the buffer.
---@return bufnr The new buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.api.nvim_win_set_buf(0, bufnr)
  return bufnr
end

--- Read all extmarks in a provider's decoration namespace.
--
---@param bufnr bufnr Buffer to inspect.
---@param provider string Provider name whose namespace is looked up.
---@return table[] Extmark tuples `(id, row, col, details)`.
---@private
local function marks(bufnr, provider)
  return vim.api.nvim_buf_get_extmarks(bufnr, decorations.namespace(provider), 0, -1, {})
end

config.setup({ config_version = 1 })
editor.shutdown()

test.run('advanced config is validated and all candidates are opt-in', function()
  test.eq(config.setup({ config_version = 1, editor = { navigation = 'yes' } }), false,
    'non-boolean navigation rejected')
  config.setup({ config_version = 1 })
  editor.setup({ enable = true, providers = {} })
  advanced.setup({})
  test.eq(advanced.status().navigation, false, 'navigation off')
  test.eq(advanced.status().panels, false, 'panels off')
  advanced.setup({
    navigation = true, documentation = true, semantic_highlights = true, panels = true,
  })
  test.eq(advanced.status().semantic_highlights, true, 'semantic layer on')
  test.eq(advanced.status().documentation, true, 'documentation on')
end)

test.run('structural navigation jumps mini, block, and node units', function()
  local bufnr = scratch({
    'note("c4 e4")',
    'const x = 1',
    '',
    's("bd sd")',
  })
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  cst.with_root({
    cst.mini('string', 0, 6, 0, 12),
    cst.mini('string', 3, 3, 3, 8),
  }, function()
    test.eq(#navigation.units(bufnr, 'mini'), 2, 'two mini strings found')
    test.eq(#navigation.units(bufnr, 'node'), 3, 'top-level statements found')
    test.eq(#navigation.units(bufnr, 'block'), 2, 'blocks found')
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    local target = navigation.next(bufnr, 'mini')
    target = assert(target, 'target is available')
    test.eq(target.row, 0, 'next mini stays on first line')
    target = assert(target, 'target is available')
    test.eq(target.col, 6, 'next mini lands on the first mini character')
    target = navigation.next(bufnr, 'mini')
    target = assert(target, 'target is available')
    test.eq(target.row, 3, 'next mini wraps to later line')
    target = navigation.prev(bufnr, 'mini')
    target = assert(target, 'target is available')
    test.eq(target.row, 0, 'previous mini wraps back')
  end)
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), before), true,
    'navigation never mutates lines')
end)

test.run('contextual documentation adds live-set shortcuts to one float', function()
  local bufnr = scratch({ 'note("c4")' })
  documentation.show(bufnr)
  test.eq(interactions.is_open(), true, 'documentation float opened')
  local text = table.concat(vim.api.nvim_buf_get_lines(interactions.buffer(), 0, -1, true), '\n')
  test.ok(text:find('Live-set shortcuts', 1, true) ~= nil, 'shortcuts section present')
  test.ok(text:find('<leader>sE', 1, true) ~= nil, 'eval shortcut present')
  interactions.close()
end)

test.run('semantic highlights are advisory, bounded, and clearable', function()
  local bufnr = scratch({ 'const x = 1', 'note("c4 e4")' })
  rawset(vim.diagnostic, 'get', function()
    local out = {}
    for index = 1, 100 do
      out[index] = { lnum = 0, col = 0 }
    end
    return out
  end)
  test.eq(semantic.refresh(bufnr), true, 'refresh succeeded')
  test.ok(#marks(bufnr, 'semantic') <= 64, 'entries are bounded')
  semantic.clear(bufnr)
  test.eq(#marks(bufnr, 'semantic'), 0, 'buffer decorations cleared')
  vim.diagnostic.get = original_diagnostics
end)

test.run('semantic diagnostics convert LSP UTF-16 columns to byte columns', function()
  local bufnr = scratch({ 's("♪").gain(0.5)' })
  rawset(vim.diagnostic, 'get', function()
    return { { lnum = 0, col = 8 } }
  end)
  test.eq(semantic.refresh(bufnr), true, 'refresh succeeded')
  local found = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(
      bufnr, decorations.namespace('semantic'), 0, -1, { details = true })) do
    if mark[4].hl_group == 'StrdlEditorDiagnostic' then
      found[#found + 1] = mark
    end
  end
  test.eq(#found, 1, 'one diagnostic decoration')
  test.eq(found[1][3], 10, 'UTF-16 offset 8 maps to byte column 10 after a 3-byte note')
  semantic.clear(bufnr)
  vim.diagnostic.get = original_diagnostics
end)

test.run('interactive panel opens, renders state, and closes', function()
  test.eq(panels.open({ lines = { 'line one', 'line two' } }) ~= false, true, 'panel opened')
  test.eq(panels.is_open(), true, 'panel is visible')
  local bufnr = panels.buffer()
  test.eq(table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), '\n'), 'line one\nline two',
    'panel lines rendered')
  local keymap = vim.api.nvim_buf_get_keymap(bufnr, 'n')
  local has_close = false
  for _, mapping in ipairs(keymap) do
    if mapping.lhs == 'q' then has_close = true end
  end
  test.eq(has_close, true, 'q closes the panel')
  panels.close()
  test.eq(panels.is_open(), false, 'panel closed')
  panels.live()
  test.eq(panels.is_open(), true, 'live-set panel opened')
  test.ok(table.concat(vim.api.nvim_buf_get_lines(panels.buffer(), 0, -1, true), '\n')
    :find('strdl.nvim live set', 1, true) ~= nil, 'live panel has state')
  panels.close()
end)

test.run('disabled candidates refuse to run', function()
  advanced.setup({})
  local bufnr = scratch({ 'note("c4")' })
  test.eq(pcall(navigation.units, bufnr, 'mini'), false, 'navigation gated')
  test.eq(pcall(documentation.show, bufnr), false, 'documentation gated')
  test.eq(pcall(semantic.refresh, bufnr), false, 'semantic layer gated')
  test.eq(pcall(panels.open, { lines = { 'x' } }), false, 'panels gated')
end)

test.run('shutdown resets every candidate flag', function()
  advanced.setup({ navigation = true, documentation = true, semantic_highlights = true, panels = true })
  advanced.shutdown()
  test.eq(advanced.status().navigation, false, 'navigation reset')
  test.eq(advanced.status().documentation, false, 'documentation reset')
  test.eq(advanced.status().semantic_highlights, false, 'semantic reset')
  test.eq(advanced.status().panels, false, 'panels reset')
end)

advanced.shutdown()
editor.shutdown()
config.setup({ config_version = 1 })
vim.diagnostic.get = original_diagnostics
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
