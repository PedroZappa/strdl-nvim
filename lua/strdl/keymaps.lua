local M = {}

local config = require('strdl.config')

local function supports(client, method)
  return type(client) == 'table'
    and type(client.supports_method) == 'function'
    and client:supports_method(method) == true
end

local function has_buffer_map(bufnr, mode, lhs)
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
    if mapping.lhs:lower() == lhs:lower() then
      return true
    end
  end
  return false
end

local function map(bufnr, created, mode, lhs, rhs, desc)
  if has_buffer_map(bufnr, mode, lhs) then
    return false
  end
  vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, silent = true, desc = desc })
  created[#created + 1] = { mode = mode, lhs = lhs, desc = desc }
  return true
end

function M.setup(bufnr, client)
  local cfg = config.get() or config.defaults()
  local created = {}
  if not cfg.keymaps.enable then
    return created
  end

  map(bufnr, created, 'n', '<leader>sd', function()
    require('strdl.lsp').diagnostics('toggle')
  end, 'Strudel: toggle diagnostics')

  if supports(client, 'textDocument/hover') then
    map(bufnr, created, 'n', '<leader>sh', vim.lsp.buf.hover, 'Strudel: hover')
  end
  if supports(client, 'textDocument/signatureHelp') then
    map(bufnr, created, 'n', '<leader>si', vim.lsp.buf.signature_help, 'Strudel: signature help')
  end
  if supports(client, 'textDocument/rename') then
    map(bufnr, created, 'n', '<leader>sr', vim.lsp.buf.rename, 'Strudel: rename')
  end
  if supports(client, 'textDocument/codeAction') then
    map(bufnr, created, 'n', '<leader>sc', vim.lsp.buf.code_action, 'Strudel: code action')
  end
  if supports(client, 'textDocument/documentSymbol') then
    map(bufnr, created, 'n', '<leader>sy', vim.lsp.buf.document_symbol, 'Strudel: document symbols')
  end
  if supports(client, 'workspace/symbol') then
    map(bufnr, created, 'n', '<leader>sY', vim.lsp.buf.workspace_symbol, 'Strudel: workspace symbols')
  end
  if supports(client, 'textDocument/documentHighlight') then
    map(bufnr, created, 'n', '<leader>sx', vim.lsp.buf.document_highlight, 'Strudel: document highlight')
  end
  if supports(client, 'textDocument/formatting') then
    map(bufnr, created, 'n', '<leader>sF', function()
      vim.lsp.buf.format({ bufnr = bufnr, id = client.id, async = true })
    end, 'Strudel: format buffer')
  end
  if supports(client, 'callHierarchy/incomingCalls') then
    map(bufnr, created, 'n', '<leader>sci', vim.lsp.buf.incoming_calls, 'Strudel: incoming calls')
  end
  if supports(client, 'callHierarchy/outgoingCalls') then
    map(bufnr, created, 'n', '<leader>sco', vim.lsp.buf.outgoing_calls, 'Strudel: outgoing calls')
  end

  return created
end

return M
