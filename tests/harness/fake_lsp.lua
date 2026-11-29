local M = {}

local lsp = require('strdl.lsp')

M.capabilities = {
  textDocumentSync = 1,
  completionProvider = { triggerCharacters = { '.' }, resolveProvider = true },
  codeActionProvider = {
    codeActionKinds = { 'quickfix', 'refactor.inline', 'refactor.extract' },
    resolveProvider = false,
  },
  hoverProvider = true,
  signatureHelpProvider = { triggerCharacters = { '(', ',' } },
  definitionProvider = true,
  referencesProvider = true,
  documentHighlightProvider = true,
  callHierarchyProvider = true,
  documentSymbolProvider = true,
  workspaceSymbolProvider = { resolveProvider = true },
  documentFormattingProvider = true,
  documentRangeFormattingProvider = true,
  foldingRangeProvider = true,
  selectionRangeProvider = true,
  inlayHintProvider = true,
  semanticTokensProvider = {
    legend = {
      tokenTypes = vim.deepcopy(lsp.V1_TOKEN_TYPES),
      tokenModifiers = vim.deepcopy(lsp.V1_TOKEN_MODIFIERS),
    },
    range = false,
    full = true,
  },
  renameProvider = { prepareProvider = true },
}

function M.server(record)
  record = record or {}
  record.requests = {}
  record.notifications = {}
  record.server_requests = {}
  record.configuration = nil

  local closing = false
  local next_id = 0

  return function(dispatchers, client_config)
    record.client_config = client_config

    local srv = {}

    function srv.request(method, params, callback)
      record.requests[#record.requests + 1] = { method = method, params = params }
      if method == 'initialize' then
        callback(nil, {
          capabilities = vim.deepcopy(M.capabilities),
          serverInfo = { name = 'strdl-fake-lsp', version = '1.0.0' },
        })
      elseif method == 'shutdown' then
        callback(nil, nil)
      end
      next_id = next_id + 1
      return true, next_id
    end

    function srv.notify(method, params)
      record.notifications[#record.notifications + 1] = { method = method, params = params }
      if method == 'initialized' then
        local result, err = dispatchers.server_request('workspace/configuration', {
          items = { { section = 'strudelLsp' } },
        })
        record.configuration = { result = result, err = err }
      elseif method == 'exit' then
        dispatchers.on_exit(0, 15)
      end
      return true
    end

    function srv.is_closing()
      return closing
    end

    function srv.terminate()
      closing = true
    end

    return srv
  end
end

return M
