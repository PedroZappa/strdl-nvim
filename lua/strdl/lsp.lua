--- Built-in `vim.lsp` client integration for the Strudel language server.
--
-- Owns the client name and version pin, the v1 capability set, diagnostic
-- namespaces and the module-local diagnostic mute flag. Registers the client
-- with `vim.lsp.config`/`vim.lsp.enable`, applies per-buffer settings on attach
-- and emits `StrdlStatusChanged` User autocmds on state transitions. Only
-- features available in strudel-lsp-server@1.8.0 are exposed: post-v1 additions
-- such as pull diagnostics and semantic-token deltas are explicitly disabled.
---@module 'strdl.lsp'

local M = {}

local config = require('strdl.config')
local keymaps = require('strdl.keymaps')

M.NAME = 'strudel_lsp'
M.PIN = '1.8.0'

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

--- Return the active configuration or canonical defaults.
---@return table The live config from `strdl.config.get()`, or its defaults.
---@private
local function current_config()
  return config.get() or config.defaults()
end

--- Report whether a client advertises a given LSP method.
--
-- Guards against non-client values and a missing `supports_method`, returning
-- false instead of raising. The check is strict: only an explicit `true` counts
-- as support, so mappings can be gated safely via `client:supports_method()`.
---@param client client|any The LSP client to query.
---@param method string LSP method name, e.g. `'textDocument/completion'`.
---@return boolean True only when the client confirms support.
---@private
local function supports(client, method)
  return type(client) == 'table'
    and type(client.supports_method) == 'function'
    and client:supports_method(method) == true
end

--- Report whether a value can be invoked as a function.
--
-- Accepts real functions and values with a `__call` metamethod. Used to detect
-- the optional `vim.lsp.config` API before registering the client.
---@param value any Candidate value.
---@return boolean True when `value` is callable.
---@private
local function callable(value)
  if type(value) == 'function' then
    return true
  end
  local mt = getmetatable(value)
  return type(mt) == 'table' and type(mt.__call) == 'function'
end

--- Publish an LSP status transition.
--
-- Records `next_state` in module-local `state` and fires a
-- `StrdlStatusChanged` User autocmd whose `data` carries the protocol version,
-- component `'lsp'`, the new and previous states and session `'default'`.
-- Autocmd errors are caught and reported as a non-modal warning so a failing
-- listener never breaks LSP setup or attach.
---@param next_state string The new LSP state, e.g. `'enabled'` or `'ready'`.
---@note Mutates module-local `state`; returns nothing.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Install default Strudel LSP semantic highlight groups.
--
-- Defines each `@lsp.*.strudel` highlight group with `default = true`, so
-- user-defined highlights take precedence. Operates on the global highlight
-- namespace and returns nothing.
---@note Source data is the module-local `SEMANTIC_HIGHLIGHTS` table.
---@return nil Nothing; the function acts through side effects.
function M.define_semantic_highlights()
  for _, entry in ipairs(SEMANTIC_HIGHLIGHTS) do
    local hl = vim.tbl_extend('force', entry[2], { default = true })
    vim.api.nvim_set_hl(0, entry[1], hl)
  end
end

--- Build the v1 LSP client capabilities object.
--
-- Starts from Neovim's defaults, clears every capability group outside the v1
-- allowlist (Neovim force-merges defaults, so `nil` cannot remove them) and
-- explicitly disables the known post-v1 keys. Configures completion,
-- diagnostics, folding, hover, code actions and semantic tokens with the exact
-- static shapes the pinned server supports, including the v1 token types and
-- modifiers and a full, non-delta semantic-token request.
---@return table A fresh capabilities table for the client config.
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

--- Build the `vim.lsp` client configuration table.
--
-- Deep-copies the configured command and root markers, substitutes the
-- bootstrapped server binary when `cmd[1]` is the bare `strudel-lsp-server`,
-- and attaches current `lsp_settings`, `client_capabilities` and an
-- `on_attach` that delegates to `M.on_attach`.
---@return table Client config with `name`, `cmd`, `filetypes`, `root_markers`,
--   `settings`, `capabilities` and `on_attach`.
---@see strdl.lsp.client_capabilities
---@see strdl.lsp.on_attach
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
    handlers = {
      ['textDocument/publishDiagnostics'] = function(err, result, ctx, handler_config)
        if type(result) == 'table' and type(result.diagnostics) == 'table' then
          result.diagnostics = M.filter_diagnostics(result.diagnostics)
        end
        if type(DEFAULT_PUBLISH_DIAGNOSTICS) == 'function' then
          DEFAULT_PUBLISH_DIAGNOSTICS(err, result, ctx, handler_config)
        end
      end,
    },
    on_attach = function(client, bufnr)
      M.on_attach(client, bufnr)
    end,
  }
end

local DEFAULT_PUBLISH_DIAGNOSTICS = vim.lsp.handlers['textDocument/publishDiagnostics']
local SYNTAX_ERROR_SNIPPET = '^Unexpected syntax near `([^`]+)`$'
local GAP_OPERATORS = { '%', '??', '&&', '||', '?.' }

--- Report whether a syntax-error snippet is a known upstream grammar gap.
---
--- Matches only single-operator snippets (`%`, `??`, `&&`, `||`, `?.` with an
--- optional following space) or short single non-ASCII identifier tokens so
--- genuine multi-token syntax errors are never suppressed.
---@param snippet string Text captured from a `syntax-error` diagnostic message.
---@return boolean True when the snippet matches a documented grammar gap.
---@private
local function is_grammar_gap_snippet(snippet)
  local text = vim.trim(snippet)
  for _, operator in ipairs(GAP_OPERATORS) do
    if text == operator or text:sub(1, #operator + 1) == operator .. ' ' then
      return true
    end
  end
  return #text <= 24 and text:find('[\x80-\xFF]') ~= nil
    and text:find('[%s%p]') == nil
end

--- Remove known parser-gap false positives from published LSP diagnostics.
---
--- `strudel-lsp-server@1.8.0` emits `syntax-error` directly from Tree-sitter
--- ERROR nodes, so documented `tree-sitter-strdl@2.2.1` gaps appear as warnings
--- on valid Strudel/Acorn syntax. This filter drops only those exact snippets;
--- mini-notation codes, other syntax errors and all other diagnostics pass
--- through unchanged.
---@param diagnostics table[]|nil Diagnostics from `textDocument/publishDiagnostics`.
---@return table[] Filtered diagnostics in their original order.
function M.filter_diagnostics(diagnostics)
  local out = {}
  for _, diagnostic in ipairs(diagnostics or {}) do
    local snippet = nil
    if diagnostic.code == 'syntax-error'
      and (diagnostic.source == nil or diagnostic.source == 'strudel')
      and type(diagnostic.message) == 'string' then
      snippet = diagnostic.message:match(SYNTAX_ERROR_SNIPPET)
    end
    if not (snippet and is_grammar_gap_snippet(snippet)) then
      out[#out + 1] = diagnostic
    end
  end
  return out
end

--- Resolve the diagnostic namespace for a client.
--
-- Caches results by client id. Tries `vim.lsp.diagnostic.get_namespace` first
-- behind `pcall` because the deferred module may fail to load, then falls back
-- to the `nvim.lsp.<name>.<id>` and `vim.lsp.<name>.<id>` namespaces Neovim
-- registers, looked up without creating a new namespace. Invalid clients
-- return nil rather than raising.
---@param client client|any Client whose namespace is needed.
---@return number|nil The diagnostic namespace id, or nil when not found.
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

--- Apply the configured diagnostic display options for a client.
--
-- Maps `virtual_text = 'current_line'` to Neovim's table form, then calls
-- `vim.diagnostic.config` scoped to the client's namespace. Returns nil without
-- touching global config when no namespace can be resolved.
---@param client client The LSP client.
---@return number|nil The namespace id when configuration was applied.
---@private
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

--- State for built-in identifier completion autotriggers.
---
--- Tracks one `TextChangedI` autocmd id and last trigger time per buffer so
--- typing an identifier prefix can invoke Neovim's built-in omnifunc without a
--- third-party completion plugin. `paren_timers` holds bounded deferred cleanup
--- timers that suppress a late completion doc after `method(`.
---@type {autocmds: table<bufnr, integer>, last_at: table<bufnr, number>, paren_timers: table<bufnr, (number|userdata)[]>}
local identifier_state = { autocmds = {}, last_at = {}, paren_timers = {} }

local IDENTIFIER_MIN_PREFIX = 2
local IDENTIFIER_THROTTLE_MS = 120
local IDENTIFIER_DEFER_MS = 60
local PAREN_DOC_DEFER_MS = { 40, 180 }

--- Extract the bare identifier prefix ending at the cursor column.
---
--- Returns an empty string for member chains (after `.` or `:`), punctuation,
--- or a prefix shorter than `IDENTIFIER_MIN_PREFIX`, leaving dot-triggered
--- server completion to Neovim's built-in autotrigger.
---@param line string Current line text.
---@param col number Zero-based cursor column.
---@return string Bare identifier prefix, or '' when no trigger is warranted.
---@private
local function identifier_prefix(line, col)
  local before = line:sub(1, col)
  local prefix = before:match('[%w_]+$') or ''
  if #prefix < IDENTIFIER_MIN_PREFIX then
    return ''
  end
  local boundary = before:sub(1, #before - #prefix)
  if boundary:sub(-1) == '.' or boundary:sub(-1) == ':' then
    return ''
  end
  return prefix
end

--- Report whether the cursor sits inside a string or comment node.
---
--- Uses the active Tree-sitter parser when available; returns false when no
--- parser can be found so the LSP's own empty response stays authoritative.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based cursor row.
---@param col number Zero-based cursor column.
---@return boolean True when the position is inside a string or comment.
---@private
local function in_string_or_comment(bufnr, row, col)
  if type(vim.treesitter.get_node) ~= 'function' then
    return false
  end
  local ok, node = pcall(vim.treesitter.get_node, {
    bufnr = bufnr, pos = { row, col },
  })
  if not ok or not node then
    -- Without the pinned parser, use a conservative line-level heuristic so
    -- typing inside strings or comments does not flash an empty menu.
    local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
    local before = line:sub(1, col)
    local _, quotes = before:gsub('([^\\])"', '%1')
    return quotes % 2 == 1 or before:find('--', 1, true) ~= nil
      or before:find('//', 1, true) ~= nil
  end
  while node do
    local kind = node:type() or ''
    if kind:find('string', 1, true) or kind:find('comment', 1, true) then
      return true
    end
    node = node:parent()
  end
  return false
end

--- Invoke the buffer's built-in LSP omnifunc once the Insert cursor stabilises.
---
--- Throttles triggers, defers the feedkeys call outside fast events, and
--- cancels stale triggers when the buffer or cursor changed in the meantime.
---@param bufnr bufnr Target buffer.
---@param row number Captured zero-based cursor row.
---@param col number Captured zero-based cursor column.
---@param tick number Captured `changedtick`.
---@private
---@return nil Nothing; the function acts through side effects.
local function trigger_identifier_completion(bufnr, row, col, tick)
  local now = (vim.uv and vim.uv.hrtime and vim.uv.hrtime()
    or os.clock() * 1000000000) / 1000000
  local previous = identifier_state.last_at[bufnr]
  if previous and now - previous < IDENTIFIER_THROTTLE_MS then
    return
  end
  identifier_state.last_at[bufnr] = now
  vim.defer_fn(function()
    if not vim.api.nvim_buf_is_valid(bufnr) then
      return
    end
    if vim.api.nvim_get_mode().mode ~= 'i' or vim.fn.pumvisible() == 1 then
      return
    end
    if vim.api.nvim_buf_get_changedtick(bufnr) ~= tick then
      return
    end
    local cursor = vim.api.nvim_win_get_cursor(0)
    if cursor[1] - 1 ~= row or cursor[2] ~= col then
      return
    end
    local keys = vim.api.nvim_replace_termcodes('<C-x><C-o>', true, false, true)
    vim.api.nvim_feedkeys(keys, 'n', false)
  end, IDENTIFIER_DEFER_MS)
end

--- Ensure `noselect` is present in a buffer's `completeopt`.
--
-- Appends `noselect`, or installs `menuone,noselect,popup` when the option is
-- empty, unless it is already present. Failures to read or set the buffer-local
-- option are ignored so completion setup cannot break client attach.
---@param bufnr bufnr Target buffer.
---@note Mutates the buffer-local `completeopt` option.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_no_preselect(bufnr)
  local ok, current = pcall(vim.api.nvim_get_option_value, 'completeopt', { buf = bufnr })
  if not ok or tostring(current):find('noselect', 1, true) then
    return
  end
  local value = current == '' and 'menuone,noselect,popup' or current .. ',noselect'
  pcall(vim.api.nvim_set_option_value, 'completeopt', value, { buf = bufnr })
end

--- Cancel pending deferred completion-doc cleanup timers for a buffer.
---
--- Called whenever the cursor moves to another character or insert mode ends,
--- so a stale timer never closes an unrelated completion popup.
---@param bufnr bufnr Target buffer.
---@private
---@return nil Nothing; timers are stopped as a side effect.
local function cancel_paren_doc_cleanup(bufnr)
  for _, timer in ipairs(identifier_state.paren_timers[bufnr] or {}) do
    if type(timer) == 'number' then
      pcall(vim.fn.timer_stop, timer)
    elseif type(timer) == 'userdata' and type(timer.stop) == 'function' then
      pcall(timer.stop, timer)
    end
  end
  identifier_state.paren_timers[bufnr] = {}
end

--- Close the completion popup and its doc when `(` is typed.
---
--- The pinned LSP returns identical documentation for a method's completion
--- item and its signature help. Neovim can apply an in-flight completion
--- response or `completionItem/resolve` after the `TextChangedI` event that
--- typed `(`, reopening the popup info window beside signature help. Close
--- immediately and re-check on bounded deferred timers while the cursor stays
--- on that `(`, so only one documentation window remains.
---@param bufnr bufnr Target buffer.
---@param row number Zero-based cursor row.
---@param col number Zero-based cursor column.
---@private
---@return nil Nothing; closes the popup when the last typed char is `(`.
local function close_completion_doc_on_paren(bufnr, row, col)
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  if line:sub(col, col) ~= '(' then return end
  local function close_popup()
    pcall(vim.fn.complete, 1, {})
    pcall(vim.cmd, 'pclose')
  end
  close_popup()
  local tick = vim.api.nvim_buf_get_changedtick(bufnr)
  local timers = identifier_state.paren_timers[bufnr] or {}
  identifier_state.paren_timers[bufnr] = timers
  for _, delay in ipairs(PAREN_DOC_DEFER_MS) do
    timers[#timers + 1] = vim.defer_fn(function()
        if not vim.api.nvim_buf_is_valid(bufnr) then return end
        if vim.api.nvim_buf_get_changedtick(bufnr) ~= tick then return end
        local cursor = vim.api.nvim_win_get_cursor(0)
        if cursor[1] - 1 ~= row or cursor[2] ~= col then return end
        close_popup()
      end, delay)
  end
end

--- Enable LSP-triggered completion for a buffer when configured.
--
-- No-op unless `lsp.completion.autotrigger` is set, the client supports
-- `textDocument/completion` and `vim.lsp.completion.enable` is available.
-- Ensures `noselect`, sets the buffer's `omnifunc` and enables autotrigger
-- completion through Neovim's built-in completion engine.
---@param client client The LSP client.
---@param bufnr bufnr Target buffer.
---@note Mutates buffer-local `completeopt` and `omnifunc`.
---@private
---@return nil Nothing; the function acts through side effects.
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

  local previous = identifier_state.autocmds[bufnr]
  if previous then
    pcall(vim.api.nvim_del_autocmd, previous)
    identifier_state.autocmds[bufnr] = nil
  end
  identifier_state.last_at[bufnr] = nil
  cancel_paren_doc_cleanup(bufnr)
  local group = vim.api.nvim_create_augroup('strdl_identifier_completion_' .. bufnr, { clear = true })
  local id = vim.api.nvim_create_autocmd('TextChangedI', {
    group = group,
    buffer = bufnr,
    desc = 'Strudel: completion for options blocks, identifier prefixes and single call docs',
    callback = function()
      cancel_paren_doc_cleanup(bufnr)
      local effective = current_config().lsp.completion
      if not effective.autotrigger then return end
      local cursor = vim.api.nvim_win_get_cursor(0)
      local row, col = cursor[1] - 1, cursor[2]
      close_completion_doc_on_paren(bufnr, row, col)
      local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
      -- A comma after an option value reopens the menu with remaining keys,
      -- even when a prior completion popup is still open.
      if line:sub(1, col):match(',%s*$') ~= nil
        and effective.widget_options
        and require('strdl.completion').complete(bufnr) then
        return
      end
      if vim.fn.pumvisible() == 1 then return end
      if effective.widget_options and require('strdl.completion').complete(bufnr) then
        return
      end
      if not effective.identifier_trigger then return end
      if identifier_prefix(line, col) == '' or in_string_or_comment(bufnr, row, col) then
        return
      end
      trigger_identifier_completion(bufnr, row, col, vim.api.nvim_buf_get_changedtick(bufnr))
    end,
  })
  identifier_state.autocmds[bufnr] = id
  vim.api.nvim_create_autocmd({ 'InsertLeave', 'LspDetach' }, {
    group = group,
    buffer = bufnr,
    desc = 'Strudel: clean up built-in completion and paren doc timers',
    callback = function(ev)
      cancel_paren_doc_cleanup(bufnr)
      if ev.event == 'LspDetach' then
        pcall(vim.api.nvim_del_autocmd, id)
        identifier_state.autocmds[bufnr] = nil
        identifier_state.last_at[bufnr] = nil
      end
    end,
  })
end

--- Switch windows of a buffer to LSP-provided folds.
--
-- No-op unless `lsp.folding == 'lsp'`, the client supports folding ranges and
-- `vim.lsp.foldexpr` exists. Sets a window-local `foldexpr` on every window
-- displaying the buffer.
---@param client client The LSP client.
---@param bufnr bufnr Target buffer.
---@note Mutates window-local `foldexpr` for each window showing the buffer.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Stop semantic tokens on a buffer when the config opts out of them.
--
-- No-op when `lsp.semantic_tokens` is enabled, the client does not support
-- `textDocument/semanticTokens/full`, or `vim.lsp.semantic_tokens.enable` is
-- unavailable. Disables tokens for this client and buffer without the
-- deprecated `stop` entry point.
---@param client client The LSP client.
---@param bufnr bufnr Target buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function configure_semantic_tokens(client, bufnr)
  if current_config().lsp.semantic_tokens then
    return
  end
  if not supports(client, 'textDocument/semanticTokens/full') then
    return
  end
  if type(vim.lsp.semantic_tokens) == 'table' and type(vim.lsp.semantic_tokens.enable) == 'function' then
    vim.lsp.semantic_tokens.enable(false, { bufnr = bufnr, client_id = client.id })
  end
end

--- Handle a client attaching to a Strudel buffer.
--
-- Configures diagnostics, completion, folding and semantic-token behaviour,
-- installs keymaps gated on the client's supported methods, applies the current
-- diagnostic visibility and emits the `'ready'` status event. Intended as the
-- `on_attach` callback in the client config.
---@param client client The attaching LSP client.
---@param bufnr bufnr The buffer the client attached to.
---@see strdl.lsp.config
---@return nil Nothing; the function acts through side effects.
function M.on_attach(client, bufnr)
  configure_diagnostics(client)
  configure_completion(client, bufnr)
  configure_folding(client, bufnr)
  configure_semantic_tokens(client, bufnr)
  keymaps.setup(bufnr, client)
  M.apply_diagnostic_visibility()
  emit_status('ready')
end

--- Return the active Strudel LSP clients.
--
-- Returns an empty list when `vim.lsp.get_clients` is unavailable; otherwise
-- lists clients filtered by `M.NAME`. Read-only.
---@return client[] Active `strudel_lsp` clients, possibly empty.
function M.clients()
  if type(vim.lsp.get_clients) ~= 'function' then
    return {}
  end
  return vim.lsp.get_clients({ name = M.NAME }) or {}
end

--- Push current LSP settings to every running Strudel client.
--
-- Sends a `workspace/didChangeConfiguration` notification carrying
-- `config.lsp_settings()` to each attached, non-stopped client that exposes
-- `notify`. Skips clients that are stopped or cannot be notified.
---@return number Count of clients actually notified.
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

--- Apply the diagnostic mute state to every known namespace.
--
-- Collects cached namespaces plus those of live clients, deduplicates them and
-- enables or disables diagnostics globally per namespace according to the
-- module-local mute flag. Called after attach and on visibility changes.
---@return number Count of distinct namespaces updated.
---@see strdl.lsp.diagnostics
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

--- Report the current diagnostic visibility.
---@return string `'muted'` when diagnostics are muted, otherwise `'shown'`.
function M.diagnostics_state()
  return muted and 'muted' or 'shown'
end

--- Change diagnostic visibility.
--
-- Accepts `'mute'`, `'unmute'` or `'toggle'` (the default when omitted).
-- Unknown actions emit a warning notification and return `false` without
-- changing state. Valid actions reapply visibility and emit an LSP status
-- event reflecting the new mute state.
---@param action string|nil One of `'mute'`, `'unmute'`, `'toggle'`.
---@return string|false `'muted'` or `'shown'` on success, `false` on bad input.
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

--- Build an LSP state snapshot for statusline and dashboard consumers.
--
-- Read-only; reports the client name, enable flag, pinned version, live client
-- count, current diagnostic visibility and the settings sent to the server.
---@return table<string,any> Structured LSP status fields.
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

--- Register and enable the Strudel LSP client.
--
-- Installs default semantic highlights, verifies the Neovim 0.11+ `vim.lsp`
-- config API, registers the client config and enables or disables it according
-- to `lsp.enable`, emitting the corresponding status event.
---@return boolean Always `true` on success.
---@throws Error when built-in `vim.lsp` config support is unavailable.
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

--- Restart the Strudel LSP client.
--
-- Emits a warning and returns `false` when LSP is disabled. Otherwise disables
-- and re-enables the client through `vim.lsp`, emitting `'restarting'` and
-- `'enabled'` status events around the operation.
---@return boolean True when the restart was dispatched.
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
