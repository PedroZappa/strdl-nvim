--- Fake `strudel-lsp-server@1.9.4` for deterministic LSP client tests.
--
-- Mirrors the stdio LSP contract from `docs/PLUGIN_SKELETON.md`: a fixed v1
-- capability set, request/notification recording, `initialize` and `shutdown`
-- responses, a `workspace/configuration` server request triggered by
-- `initialized`, exit dispatch and closing/termination state. No real server
-- or network is used; all traffic is captured in the caller-supplied `record`.
---@module 'tests.harness.fake_lsp'

local M = {}

--- Advertised v1 LSP capabilities returned by the fake `initialize` response.
--
-- Mirrors the conservative capability subset this plugin relies on from
-- `strudel-lsp-server@1.9.4`, including a semantic-token legend pinned
-- independently of `strdl.lsp`. Server `1.1.0`+ publishes pull diagnostics and
-- semantic-token range/delta additively, negotiated only on client request
-- (server ADR-138/198); this fake intentionally leaves them unadvertised so
-- negative capability assertions remain intact. Tests may mutate this table to
-- simulate a server with different capabilities.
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
      -- Pinned to the published v1 legend, not copied from lsp.lua: a coupled
      -- production change must not be able to move the fake with it.
      tokenTypes = { 'function', 'method', 'variable', 'parameter', 'number', 'operator' },
      tokenModifiers = { 'declaration', 'defaultLibrary' },
    },
    range = false,
    full = true,
  },
  renameProvider = { prepareProvider = true },
}

---@class strdl.harness.Recording
---@field requests table[] Captured `{ method, params }` requests.
---@field notifications table[] Captured `{ method, params }` notifications.
---@field configuration table|nil Result and error of the configuration request.

--- Create a server factory that records LSP traffic into `record`.
--
-- The returned function matches the in-process server shape used by the test
-- transport: it stores the client config, handles `request` and `notify`,
-- answers `initialize` with `M.capabilities`, answers `shutdown`, routes
-- `initialized` to a `workspace/configuration` server request and dispatches
-- `on_exit` for `exit`.
---@param record table|nil Recording table; a fresh one is made when omitted.
---@return callback Server factory accepting `(dispatchers, client_config)`.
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

    --- Record an inbound LSP request and answer handled methods.
    ---@param method string LSP method name.
    ---@param params table Request parameters.
    ---@param callback callback Called as `(err, result)` for `initialize` and
    --   `shutdown`; other methods are recorded without a callback.
    ---@return boolean Always `true` to signal acceptance.
    ---@return number Monotonic request identifier assigned to this request.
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

    --- Record an inbound LSP notification and drive lifecycle side effects.
    ---@param method string LSP method name.
    ---@param params table Notification parameters.
    ---@note `initialized` sends a `workspace/configuration` server request;
    --   `exit` calls `dispatchers.on_exit(0, 15)`.
    ---@return boolean Always `true`.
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

    --- Report whether the fake server has been told to close.
    ---@return boolean True after `terminate()` was called.
    function srv.is_closing()
      return closing
    end

    --- Mark the fake server as closing.
    ---@note Mutates the `closing` flag observed by `is_closing()`.
    function srv.terminate()
      closing = true
    end

    return srv
  end
end

return M
