--- Built-in editor provider specs for strdl.nvim.
--
-- Covers `strdl.editor.builtin_providers` opt-in `config.editor.*` registration,
-- independent enable/disable, context aggregation, the capability-gated
-- formatter adapter, semantic decorations and shutdown cleanup. Deterministic
-- and local: LSP clients and formatting are injected and no real LSP, browser,
-- network, or visible window is involved.
---@module 'tests.unit.editor_providers_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local providers = editor.builtin_providers
local interactions = editor.interactions
local decorations = editor.decorations
local eval = require('strdl.eval')
local cst = require('tests.harness.cst_fake')

local buffers = {}
local original_node_range = eval.node_range
local original_get_clients = vim.lsp.get_clients
local original_format = vim.lsp.buf.format
local original_notify = vim.notify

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

--- Build a sorted, comma-joined list of section titles.
--
---@param sections table[] Context sections carrying a `title` field.
---@return string Sorted titles joined by commas.
---@private
local function titles(sections)
  local out = {}
  for _, section in ipairs(sections) do
    out[#out + 1] = section.title
  end
  table.sort(out)
  return table.concat(out, ',')
end

test.run('provider config is validated and opt-in per provider', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().editor.providers.lsp, true, 'LSP provider on by default')
  test.eq(config.get().editor.providers.inspector, false, 'inspector off by default')
  test.eq(config.setup({ config_version = 1, editor = { providers = { lsp = 'yes' } } }), false,
    'non-boolean provider flag rejected')
  config.setup({ config_version = 1 })
end)

test.run('only opted-in built-in providers register', function()
  editor.shutdown()
  editor.setup({ enable = true, providers = { lsp = true, treesitter = true } })
  test.eq(table.concat(providers.names(), ','), 'lsp,treesitter', 'two providers registered')
  test.eq(providers.get('inspector'), nil, 'inspector not registered')
  test.eq(providers.enable('formatter'), true, 'formatter can be enabled later')
  test.eq(table.concat(providers.names(), ','), 'formatter,lsp,treesitter', 'registry updated')
  test.eq(providers.enable('formatter'), false, 'duplicate enable is a no-op')
  providers.disable('formatter')
end)

test.run('context from multiple providers is presented consistently', function()
  local bufnr = scratch({ 'note("c4 e4")' })
  eval.node_range = function()
    return { start_row = 0, start_col = 0, end_row = 0, end_col = 16, text = 'note("c4 e4")' }
  end
  rawset(vim.lsp, 'get_clients', function() return {} end)
  local sections = collect(bufnr)
  test.eq(titles(sections), 'lsp,treesitter', 'both providers contributed sections')
  for _, section in ipairs(sections) do
    test.ok(#section.lines > 0, section.title .. ' has display lines')
  end
end)

test.run('providers can be disabled and re-enabled independently', function()
  test.eq(providers.disable('lsp'), true, 'lsp disabled')
  local bufnr = scratch({ 'note("c4 e4")' })
  test.eq(titles(collect(bufnr)), 'treesitter', 'lsp context removed')
  test.eq(providers.disable('lsp'), false, 'second disable is a no-op')
  test.eq(providers.enable('lsp'), true, 'lsp re-enabled')
  test.eq(titles(collect(bufnr)), 'lsp,treesitter', 'lsp context restored')
end)

test.run('inspector reads mini notation without a semantic engine', function()
  test.eq(providers.enable('inspector'), true, 'inspector enabled')
  local bufnr = scratch({ 'note("c4 e4 sd")' })
  vim.api.nvim_win_set_cursor(0, { 1, 8 })
  cst.with_root({ cst.mini('string', 0, 6, 0, 14) }, function()
    local sections = collect(bufnr, 0, 7)
    local found = false
    for _, section in ipairs(sections) do
      if section.title == 'inspector' then
        found = true
        test.eq(section.lines[2], 'steps: 3', 'mini steps reported')
      end
    end
    test.eq(found, true, 'inspector section present')
  end)
  providers.disable('inspector')
end)

test.run('inspector resolves a mini span on a continuation row', function()
  test.eq(providers.enable('inspector'), true, 'inspector enabled')
  local bufnr = scratch({ 's(`', 'bd hh', 'sd`)' })
  cst.with_root({ cst.mini('template_string', 0, 3, 2, 2) }, function()
    local sections = collect(bufnr, 1, 2)
    local found = false
    for _, section in ipairs(sections) do
      if section.title == 'inspector' then
        found = true
        test.eq(section.lines[2], 'steps: 3', 'multi-row steps counted')
      end
    end
    test.eq(found, true, 'inspector section present on continuation row')
  end)
  providers.disable('inspector')
end)

test.run('formatter is a capability-gated LSP adapter', function()
  providers.enable('formatter')
  local calls = 0
  rawset(vim.lsp, 'get_clients', function()
    return { { supports_method = function(_, method) return method == 'textDocument/formatting' end } }
  end)
  rawset(vim.lsp.buf, 'format', function()
    calls = calls + 1
    return true
  end)
  local bufnr = scratch({ 'x' })
  test.eq(providers.format(bufnr), true, 'formatting succeeded')
  test.eq(calls, 1, 'LSP formatting invoked once')

  rawset(vim.lsp, 'get_clients', function()
    return { { supports_method = function() return false end } }
  end)
  test.eq(providers.format(bufnr), false, 'no formatting without capability')
  test.eq(calls, 1, 'no LSP call without capability')

  rawset(vim.lsp, 'get_clients', function()
    return { { supports_method = function() return true end } }
  end)
  rawset(vim.lsp.buf, 'format', function()
    error('format boom')
  end)
  local notices = {}
  rawset(vim, 'notify', function(message) notices[#notices + 1] = tostring(message) end)
  test.eq(providers.format(bufnr), false, 'provider failure reported as failure')
  test.ok(notices[1]:find('failed', 1, true) ~= nil, 'failure is explicit')
  vim.notify = original_notify
end)

test.run('semantic decorations use the engine namespace', function()
  local bufnr = scratch({ 'note("c4")' })
  eval.node_range = function()
    return { start_row = 0, start_col = 0, end_row = 0, end_col = 10, text = 'note("c4")' }
  end
  test.eq(providers.decorate_node(bufnr), true, 'node decoration applied')
  local ns = decorations.namespace('treesitter')
  test.ok(#vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {}) > 0, 'extmark in provider namespace')
  providers.disable('treesitter')
  test.eq(providers.decorate_node(bufnr), false, 'disabled provider cannot decorate')
end)

test.run('shutdown unregisters every built-in provider', function()
  providers.shutdown()
  test.eq(#providers.names(), 0, 'provider registry cleared')
  test.eq(#editor.providers(), 0, 'engine registry cleared')
end)

eval.node_range = original_node_range
vim.lsp.get_clients = original_get_clients
vim.lsp.buf.format = original_format
vim.notify = original_notify
editor.shutdown()
config.setup({ config_version = 1 })
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
