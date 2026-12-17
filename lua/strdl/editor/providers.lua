--- Built-in editor providers and their context/decoration adapters.
--
-- Registers opt-in providers (`lsp`, `treesitter`, `inspector`, `formatter` and
-- `reference`) against the editor facade. Each supplies context lines for the
-- hover float; treesitter can decorate the current node and formatter can call
-- capability-gated LSP formatting. Providers stay separate from the
-- `strudel-lsp-server` contract and never mutate buffer contents for editing
-- setup.
---@module 'strdl.editor.providers'

local M = {}

local eval = require('strdl.eval')
local editing = require('strdl.editor.editing')
local decorations = require('strdl.editor.decorations')
local reference = require('strdl.reference')

--- Highlight group used for the treesitter node decoration.
local HIGHLIGHT = 'StrdlEditorNode'
--- Registration order for the built-in providers.
local ORDER = { 'lsp', 'treesitter', 'inspector', 'formatter', 'reference' }

--- Decoration provider returned by the editor facade.
---@class strdl.editor.Provider
---@field on_context fun(self: strdl.editor.Provider, handler: function)
--- Facade methods used by the built-in provider registry.
---@class strdl.editor.ApiFacade
---@field register_provider fun(name: string): strdl.editor.Provider
---@field unregister_provider fun(name: string): boolean
---@type strdl.editor.ApiFacade|nil
local api = nil
local registered = {}

--- List LSP clients attached to a buffer.
---@param bufnr bufnr Buffer to query.
---@return client[] Attached clients, or an empty list.
---@private
local function clients(bufnr)
  if type(vim.lsp.get_clients) ~= 'function' then
    return {}
  end
  return vim.lsp.get_clients({ bufnr = bufnr }) or {}
end

--- Build context lines for LSP clients and line-local diagnostics.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row whose diagnostics are counted.
---@return string[] Context lines.
---@private
local function lsp_context(bufnr, row)
  local names = {}
  for _, client in ipairs(clients(bufnr)) do
    names[#names + 1] = client.name or 'lsp'
  end
  local diagnostics = type(vim.diagnostic.get) == 'function'
    and vim.diagnostic.get(bufnr, { lnum = row }) or {}
  return {
    'LSP: ' .. (#names > 0 and table.concat(names, ', ') or 'off'),
    'diagnostics on line: ' .. #diagnostics,
  }
end

--- Build context lines for the syntax node under the cursor.
--
-- Delegates to `eval.node_range` for the node text and zero-based range.
---@param bufnr bufnr Source buffer.
---@return string[] Context lines, including `syntax: unavailable` when no node
--   range is found.
---@private
local function treesitter_context(bufnr)
  local range = eval.node_range(bufnr)
  if not range then
    return { 'syntax: unavailable' }
  end
  return {
    'syntax: ' .. tostring(range.text or ''),
    string.format('range: %d:%d-%d:%d', range.start_row, range.start_col, range.end_row, range.end_col),
  }
end

--- Highlight the syntax node under the cursor with a treesitter extmark.
--
-- Defines `StrdlEditorNode` and applies a content-priority extmark for the
-- current node in the `treesitter` namespace.
---@param bufnr bufnr Source buffer.
---@return boolean `true` when a decoration was applied.
---@note Side effect: creates extmarks; buffer lines are unchanged.
---@private
local function treesitter_decorate(bufnr)
  local range = eval.node_range(bufnr)
  if not range then
    return false
  end
  decorations.highlight(HIGHLIGHT, { link = 'Search', default = true })
  return #decorations.apply(bufnr, 'treesitter', {
    {
      row = range.start_row,
      col = range.start_col,
      end_row = range.end_row,
      end_col = range.end_col,
      hl_group = HIGHLIGHT,
      priority = decorations.PRIORITY.content,
    },
  }) > 0
end

--- Find the mini-notation span containing a position.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@return table|nil The span, or nil.
---@private
local function mini_span_at(bufnr, row, col)
  for _, span in ipairs(editing.mini_spans(bufnr)) do
    if span.start_row == row and col >= span.start_col and col < span.end_col then
      return span
    end
  end
  return nil
end

--- Build Strudel-specific context from mini notation.
--
-- Derived from syntax and mini notation, not from a second semantic engine.
---@param bufnr bufnr Source buffer.
---@param row number Zero-based row.
---@param col number Zero-based column.
---@return string[]|nil Context lines, or nil when outside a mini string.
---@private
local function inspector_context(bufnr, row, col)
  local span = mini_span_at(bufnr, row, col)
  if not span then
    return nil
  end
  local steps = {}
  for part in span.text:gmatch('%S+') do
    steps[#steps + 1] = part
  end
  return {
    'mini: ' .. span.text,
    'steps: ' .. #steps,
  }
end

--- Build context describing LSP formatting availability.
---@param bufnr bufnr Source buffer.
---@return string[] A single context line.
---@private
local function formatter_context(bufnr)
  for _, client in ipairs(clients(bufnr)) do
    if client:supports_method('textDocument/formatting') then
      return { 'formatter: LSP' }
    end
  end
  return { 'formatter: unavailable' }
end

--- Format a buffer through capability-gated LSP formatting.
--
-- A thin adapter over `vim.lsp.buf.format` with `async = false`; a failure
-- emits a non-modal warning. No local formatting logic is applied.
---@param bufnr bufnr|nil Buffer to format; defaults to the current buffer.
---@return boolean Whether the format call succeeded.
---@private
local function format(bufnr)
  bufnr = bufnr or vim.api.nvim_get_current_buf()
  local supported = false
  for _, client in ipairs(clients(bufnr)) do
    if client:supports_method('textDocument/formatting') then
      supported = true
      break
    end
  end
  if not supported or type(vim.lsp.buf.format) ~= 'function' then
    return false
  end
  local ok, err = pcall(vim.lsp.buf.format, { bufnr = bufnr, async = false })
  if not ok then
    vim.notify('strdl.editor: formatter provider failed: ' .. tostring(err),
      vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
  return ok
end

--- Context handler for each built-in provider.
---@class strdl.editor.ProviderHandlers
---@field lsp callback LSP client and diagnostics context.
---@field treesitter callback Syntax-node context.
---@field inspector callback Mini-notation context.
---@field formatter callback Formatting-availability context.
---@field reference callback Reference context from `strdl.reference`.
local HANDLERS = {
  lsp = function(bufnr, row) return lsp_context(bufnr, row) end,
  treesitter = function(bufnr) return treesitter_context(bufnr) end,
  inspector = function(bufnr, row, col) return inspector_context(bufnr, row, col) end,
  formatter = function(bufnr) return formatter_context(bufnr) end,
  reference = function(bufnr, row, col) return reference.context(bufnr, row, col) end,
}

--- Register the enabled built-in providers against the editor facade.
--
-- Tears down previous registrations first, then registers each provider whose
-- name is exactly `true` in `opts` and binds its context handler.
---@param editor_api table The `strdl.editor` facade with provider methods.
---@param opts table|nil Map of provider names to enable flags.
---@return string[] Sorted names of registered providers.
function M.setup(editor_api, opts)
  M.shutdown()
  api = editor_api
  opts = type(opts) == 'table' and opts or {}
  for _, name in ipairs(ORDER) do
    if opts[name] == true then
      local provider = api.register_provider(name)
      provider:on_context(HANDLERS[name])
      registered[name] = provider
    end
  end
  return M.names()
end

--- List registered built-in provider names.
---@return string[] Sorted provider names.
function M.names()
  local names = {}
  for name in pairs(registered) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

--- Return a registered provider object by name.
---@param name string Provider name.
---@return table|nil The provider, or nil when not registered.
function M.get(name)
  return registered[name]
end

--- Unregister a built-in provider.
---@param name string Provider name.
---@return boolean `false` when the provider was not registered.
function M.disable(name)
  if not registered[name] or not api then
    return false
  end
  api.unregister_provider(name)
  registered[name] = nil
  return true
end

--- Register a built-in provider at runtime.
--
-- Does nothing when already registered, the editor facade is unavailable, or
-- the name is unknown.
---@param name string Provider name from `HANDLERS`.
---@return boolean Whether the provider was newly registered.
function M.enable(name)
  if registered[name] or not api then
    return false
  end
  local handler = HANDLERS[name]
  if not handler then
    return false
  end
  local provider = api.register_provider(name)
  provider:on_context(handler)
  registered[name] = provider
  return true
end

--- Format a buffer when the formatter provider is enabled.
---@param bufnr bufnr|nil Buffer to format.
---@return boolean `false` when the formatter provider is not registered.
function M.format(bufnr)
  if not registered.formatter then
    return false
  end
  return format(bufnr)
end

--- Decorate the current syntax node when the treesitter provider is enabled.
---@param bufnr bufnr Source buffer.
---@return boolean `false` when the treesitter provider is not registered.
function M.decorate_node(bufnr)
  if not registered.treesitter then
    return false
  end
  return treesitter_decorate(bufnr)
end

--- Unregister all built-in providers and release the editor facade.
---@note Side effect: clears the registry and the cached facade reference.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  if api then
    for name in pairs(registered) do
      api.unregister_provider(name)
    end
  end
  registered = {}
  api = nil
end

return M
