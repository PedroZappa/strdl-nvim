local M = {}

local config = require('strdl.config')
local keymaps = require('strdl.keymaps')

M.NAME = 'strudel_lsp'
M.PIN = '1.4.0'

M.METHODS = {
  'textDocument/completion',
  'textDocument/hover',
  'textDocument/signatureHelp',
  'textDocument/definition',
  'textDocument/references',
  'textDocument/documentHighlight',
  'textDocument/documentSymbol',
  'workspace/symbol',
  'textDocument/codeAction',
  'textDocument/formatting',
  'textDocument/rangeFormatting',
  'textDocument/foldingRange',
  'textDocument/selectionRange',
  'textDocument/rename',
  'textDocument/inlayHint',
  'textDocument/semanticTokens/full',
  'callHierarchy/incomingCalls',
  'callHierarchy/outgoingCalls',
}

M.V1_TOKEN_TYPES = { 'function', 'method', 'variable', 'parameter', 'number', 'operator' }
M.V1_TOKEN_MODIFIERS = { 'declaration', 'defaultLibrary' }

local WORKSPACE_CAPABILITIES = {
  applyEdit = true,
  workspaceEdit = true,
  didChangeWatchedFiles = true,
  symbol = true,
  inlayHint = true,
  configuration = true,
  workspaceFolders = true,
  didChangeConfiguration = true,
}

local TEXT_DOCUMENT_CAPABILITIES = {
  synchronization = true,
  completion = true,
  hover = true,
  signatureHelp = true,
  definition = true,
  references = true,
  documentHighlight = true,
  documentSymbol = true,
  codeAction = true,
  formatting = true,
  rangeFormatting = true,
  foldingRange = true,
  selectionRange = true,
  rename = true,
  inlayHint = true,
  publishDiagnostics = true,
  semanticTokens = true,
  callHierarchy = true,
}

local DISABLED_WORKSPACE_CAPABILITIES = {
  'diagnostics', 'semanticTokens', 'fileOperations',
}

local DISABLED_TEXT_DOCUMENT_CAPABILITIES = {
  'diagnostic', 'declaration', 'implementation', 'typeDefinition',
  'inlineCompletion', 'codeLens', 'documentLink', 'onTypeFormatting',
}

local SEMANTIC_HIGHLIGHTS = {
  { '@lsp.type.function.strudel', { link = '@function' } },
  { '@lsp.type.method.strudel', { link = '@function.method' } },
  { '@lsp.type.variable.strudel', { link = '@variable' } },
  { '@lsp.type.parameter.strudel', { link = '@variable.parameter' } },
  { '@lsp.type.number.strudel', { link = '@number' } },
  { '@lsp.type.operator.strudel', { link = '@operator' } },
  { '@lsp.mod.declaration.strudel', { bold = true } },
  { '@lsp.mod.defaultLibrary.strudel', { italic = true } },
}

local muted = false
local state = 'disabled'
local diagnostic_namespaces = {}

local function current_config()
  return config.get() or config.defaults()
end

local function supports(client, method)
  return type(client) == 'table'
    and type(client.supports_method) == 'function'
    and client:supports_method(method) == true
end

local function callable(value)
  if type(value) == 'function' then
    return true
  end
  local mt = getmetatable(value)
  return type(mt) == 'table' and type(mt.__call) == 'function'
end

local function emit_status(next_state)
  local previous = state
  state = next_state
  local ok, err = pcall(vim.api.nvim_exec_autocmds, 'User', {
    pattern = 'StrdlStatusChanged',
    data = {
      version = config.PROTOCOL_VERSION,
      component = 'lsp',
      state = next_state,
      previous = previous,
      session = 'default',
    },
  })
  if not ok then
    vim.notify('strdl.nvim LSP status event failed: ' .. tostring(err), vim.log.levels.WARN, { title = 'strdl.nvim' })
  end
end

function M.define_semantic_highlights()
  for _, entry in ipairs(SEMANTIC_HIGHLIGHTS) do
    local hl = vim.tbl_extend('force', entry[2], { default = true })
    vim.api.nvim_set_hl(0, entry[1], hl)
  end
end

function M.client_capabilities()
  local capabilities = vim.lsp.protocol.make_client_capabilities()

  -- Neovim force-merges default capabilities into a client config; nil cannot
  -- remove a default, so unsupported groups are explicitly disabled. Older
  -- baselines omit some keys entirely, so the v1 exclusions are asserted too.
  for key in pairs(capabilities.workspace) do
    if not WORKSPACE_CAPABILITIES[key] then
      capabilities.workspace[key] = false
    end
  end
  for key in pairs(capabilities.textDocument) do
    if not TEXT_DOCUMENT_CAPABILITIES[key] then
      capabilities.textDocument[key] = false
    end
  end
  for _, key in ipairs(DISABLED_WORKSPACE_CAPABILITIES) do
    capabilities.workspace[key] = false
  end
  for _, key in ipairs(DISABLED_TEXT_DOCUMENT_CAPABILITIES) do
    capabilities.textDocument[key] = false
  end

  capabilities.workspace.configuration = true
  capabilities.workspace.workspaceFolders = true
  capabilities.workspace.didChangeConfiguration = { dynamicRegistration = false }
  capabilities.workspace.symbol.dynamicRegistration = false
  capabilities.workspace.symbol.resolveSupport = { properties = { 'location.range' } }
  capabilities.workspace.inlayHint = { refreshSupport = true }

  capabilities.textDocument.completion.completionItem.preselectSupport = false
  capabilities.textDocument.completion.completionItem.snippetSupport = true
  capabilities.textDocument.completion.completionItem.documentationFormat = { 'markdown', 'plaintext' }
  capabilities.textDocument.codeAction.resolveSupport = { properties = {} }
  capabilities.textDocument.codeAction.codeActionLiteralSupport.codeActionKind.valueSet = {
    '', 'quickfix', 'refactor', 'refactor.inline', 'refactor.extract',
  }
  capabilities.textDocument.definition.linkSupport = false
  capabilities.textDocument.hover.contentFormat = { 'markdown', 'plaintext' }
  capabilities.textDocument.publishDiagnostics = {
    relatedInformation = true,
    tagSupport = { valueSet = { 1, 2 } },
    dataSupport = false,
  }
  capabilities.textDocument.semanticTokens = {
    dynamicRegistration = false,
    augmentsSyntaxTokens = true,
    formats = { 'relative' },
    multilineTokenSupport = false,
    overlappingTokenSupport = false,
    requests = { range = false, full = { delta = false } },
    serverCancelSupport = false,
    tokenTypes = vim.deepcopy(M.V1_TOKEN_TYPES),
    tokenModifiers = vim.deepcopy(M.V1_TOKEN_MODIFIERS),
  }

  return capabilities
end

function M.config()
  local cfg = current_config()
  local cmd = vim.deepcopy(cfg.lsp.cmd)
  if cmd[1] == 'strudel-lsp-server' then
    local bootstrapped = require('strdl.bootstrap').lsp_bin()
    if bootstrapped then
      cmd[1] = bootstrapped
    end
  end
  return {
    name = M.NAME,
    cmd = cmd,
    filetypes = { 'strudel' },
    root_markers = vim.deepcopy(cfg.lsp.root_markers),
    settings = config.lsp_settings(),
    capabilities = M.client_capabilities(),
    on_attach = function(client, bufnr)
      M.on_attach(client, bufnr)
    end,
  }
end

function M.namespace_for(client)
  if type(client) ~= 'table' or client.id == nil then
    return nil
  end
  if diagnostic_namespaces[client.id] then
    return diagnostic_namespaces[client.id]
  end

  -- The deferred vim.lsp.diagnostic module may fail to load (Neovim 0.13
  -- iterates clients while loading it). Never let that break LSP attach.
  local ok, ns = pcall(function()
    if type(vim.lsp.diagnostic) ~= 'table' or type(vim.lsp.diagnostic.get_namespace) ~= 'function' then
      return nil
    end
    return vim.lsp.diagnostic.get_namespace(client.id)
  end)
  if ok and type(ns) == 'number' then
    diagnostic_namespaces[client.id] = ns
    return ns
  end

  -- Fallback: Neovim registers LSP diagnostic namespaces under these names
  -- (nvim.lsp.* from 0.12, vim.lsp.* in 0.11). nvim_get_namespaces returns the
  -- existing id without creating a new namespace.
  local client_name = type(client.name) == 'string' and client.name or 'unknown'
  local registered = vim.api.nvim_get_namespaces()
  for _, prefix in ipairs({ 'nvim.lsp.', 'vim.lsp.' }) do
    local name = ('%s%s.%d'):format(prefix, client_name, client.id)
    if type(registered[name]) == 'number' then
      diagnostic_namespaces[client.id] = registered[name]
      return registered[name]
    end
  end
  return nil
end

local function configure_diagnostics(client)
  local cfg = current_config().diagnostics
  local virtual_text = cfg.virtual_text
  if virtual_text == 'current_line' then
    virtual_text = { current_line = true }
  end

  local ns = M.namespace_for(client)
  if not ns then
    return nil
  end
  vim.diagnostic.config({
    update_in_insert = cfg.update_in_insert,
    virtual_text = virtual_text,
    signs = cfg.signs,
    underline = true,
    severity_sort = true,
  }, ns)
  return ns
end

local function ensure_no_preselect(bufnr)
  local ok, current = pcall(vim.api.nvim_get_option_value, 'completeopt', { buf = bufnr })
  if not ok or tostring(current):find('noselect', 1, true) then
    return
  end
  local value = current == '' and 'menuone,noselect,popup' or current .. ',noselect'
  pcall(vim.api.nvim_set_option_value, 'completeopt', value, { buf = bufnr })
end

local function configure_completion(client, bufnr)
  local cfg = current_config().lsp
  if not cfg.completion.autotrigger or not supports(client, 'textDocument/completion') then
    return
  end
  if type(vim.lsp.completion) ~= 'table' or type(vim.lsp.completion.enable) ~= 'function' then
    return
  end
  ensure_no_preselect(bufnr)
  vim.bo[bufnr].omnifunc = 'v:lua.vim.lsp.omnifunc'
  vim.lsp.completion.enable(true, client.id, bufnr, { autotrigger = true })
end

local function configure_folding(client, bufnr)
  local cfg = current_config().lsp
  if cfg.folding ~= 'lsp' or not supports(client, 'textDocument/foldingRange') then
    return
  end
  if type(vim.lsp.foldexpr) ~= 'function' then
    return
  end
  for _, winid in ipairs(vim.fn.win_findbuf(bufnr)) do
    vim.api.nvim_set_option_value('foldexpr', 'v:lua.vim.lsp.foldexpr()', { scope = 'local', win = winid })
  end
end

local function configure_semantic_tokens(client, bufnr)
  if current_config().lsp.semantic_tokens then
    return
  end
  if not supports(client, 'textDocument/semanticTokens/full') then
    return
  end
  if type(vim.lsp.semantic_tokens) == 'table' and type(vim.lsp.semantic_tokens.stop) == 'function' then
    vim.lsp.semantic_tokens.stop(client.id, bufnr)
  end
end

function M.on_attach(client, bufnr)
  configure_diagnostics(client)
  configure_completion(client, bufnr)
  configure_folding(client, bufnr)
  configure_semantic_tokens(client, bufnr)
  keymaps.setup(bufnr, client)
  M.apply_diagnostic_visibility()
  emit_status('ready')
end

function M.clients()
  if type(vim.lsp.get_clients) ~= 'function' then
    return {}
  end
  return vim.lsp.get_clients({ name = M.NAME }) or {}
end

function M.sync_settings()
  local settings = config.lsp_settings()
  local sent = 0
  for _, client in ipairs(M.clients()) do
    if type(client.notify) == 'function'
      and (type(client.is_stopped) ~= 'function' or not client:is_stopped()) then
      client:notify('workspace/didChangeConfiguration', { settings = settings })
      sent = sent + 1
    end
  end
  return sent
end

function M.apply_diagnostic_visibility()
  local seen = {}
  local namespaces = {}
  for _, ns in pairs(diagnostic_namespaces) do
    if not seen[ns] then
      seen[ns] = true
      namespaces[#namespaces + 1] = ns
    end
  end
  for _, client in ipairs(M.clients()) do
    local ns = M.namespace_for(client)
    if ns and not seen[ns] then
      seen[ns] = true
      namespaces[#namespaces + 1] = ns
    end
  end
  for _, ns in ipairs(namespaces) do
    vim.diagnostic.enable(not muted, { ns_id = ns })
  end
  return #namespaces
end

function M.diagnostics_state()
  return muted and 'muted' or 'shown'
end

function M.diagnostics(action)
  action = action or 'toggle'
  if action == 'mute' then
    muted = true
  elseif action == 'unmute' then
    muted = false
  elseif action == 'toggle' then
    muted = not muted
  else
    vim.notify('StrdlDiagnostics expects mute, unmute, or toggle', vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end

  M.apply_diagnostic_visibility()
  emit_status(muted and 'diagnostics_muted' or 'ready')
  return M.diagnostics_state()
end

function M.status()
  local cfg = current_config()
  return {
    name = M.NAME,
    enable = cfg.lsp.enable,
    pin = cfg.lsp.pin,
    client_count = #M.clients(),
    diagnostics = M.diagnostics_state(),
    settings = config.lsp_settings(),
  }
end

function M.setup()
  local cfg = current_config()

  M.define_semantic_highlights()
  if not callable(vim.lsp.config) or type(vim.lsp.enable) ~= 'function' then
    error('strdl.nvim requires Neovim 0.11+ built-in vim.lsp config support')
  end

  vim.lsp.config(M.NAME, M.config())
  if cfg.lsp.enable then
    vim.lsp.enable(M.NAME)
    emit_status('enabled')
  else
    vim.lsp.enable(M.NAME, false)
    emit_status('disabled')
  end
  return true
end

function M.restart()
  if not current_config().lsp.enable then
    vim.notify('strdl.nvim LSP is disabled; enable lsp to restart it', vim.log.levels.WARN, { title = 'strdl.nvim' })
    return false
  end
  emit_status('restarting')
  vim.lsp.enable(M.NAME, false)
  vim.lsp.enable(M.NAME)
  emit_status('enabled')
  return true
end

return M
