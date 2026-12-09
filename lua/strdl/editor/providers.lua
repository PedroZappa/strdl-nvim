local M = {}

local eval = require('strdl.eval')
local editing = require('strdl.editor.editing')
local decorations = require('strdl.editor.decorations')
local reference = require('strdl.reference')

local HIGHLIGHT = 'StrdlEditorNode'
local ORDER = { 'lsp', 'treesitter', 'inspector', 'formatter', 'reference' }

local api = nil
local registered = {}

local function clients(bufnr)
  if type(vim.lsp.get_clients) ~= 'function' then
    return {}
  end
  return vim.lsp.get_clients({ bufnr = bufnr }) or {}
end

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

local function mini_span_at(bufnr, row, col)
  for _, span in ipairs(editing.mini_spans(bufnr)) do
    if span.start_row == row and col >= span.start_col and col < span.end_col then
      return span
    end
  end
  return nil
end

-- Strudel-specific inspection is derived from syntax and mini notation, not
-- from a second semantic engine; R-32 keeps Atlas out.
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

local function formatter_context(bufnr)
  for _, client in ipairs(clients(bufnr)) do
    if client:supports_method('textDocument/formatting') then
      return { 'formatter: LSP' }
    end
  end
  return { 'formatter: unavailable' }
end

-- A thin adapter over capability-gated LSP formatting. R-31 rejects a Node
-- formatter shim; no formatting logic lives in this provider.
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

local HANDLERS = {
  lsp = function(bufnr, row) return lsp_context(bufnr, row) end,
  treesitter = function(bufnr) return treesitter_context(bufnr) end,
  inspector = function(bufnr, row, col) return inspector_context(bufnr, row, col) end,
  formatter = function(bufnr) return formatter_context(bufnr) end,
  reference = function(bufnr, row, col) return reference.context(bufnr, row, col) end,
}

-- Registers the enabled built-in providers against the editor facade.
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

function M.names()
  local names = {}
  for name in pairs(registered) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

function M.get(name)
  return registered[name]
end

function M.disable(name)
  if not registered[name] then
    return false
  end
  api.unregister_provider(name)
  registered[name] = nil
  return true
end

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

function M.format(bufnr)
  if not registered.formatter then
    return false
  end
  return format(bufnr)
end

function M.decorate_node(bufnr)
  if not registered.treesitter then
    return false
  end
  return treesitter_decorate(bufnr)
end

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
