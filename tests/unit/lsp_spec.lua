--- Deterministic unit spec for the built-in Strudel LSP client integration.
--
-- Covers the published v1 configuration and capability gates, whitelisted
-- settings sync, namespace and diagnostics handling, and buffer mappings that
-- are gated by `client:supports_method()` (references use `grr`, never bare
-- `gr`). A local fake v1 server replaces the real binary; the spec needs no
-- network access and emits no telemetry.
---@module 'tests.unit.lsp_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')

-- Deterministic gate: never depend on a bootstrapped binary on this machine.
rawset(require('strdl.bootstrap'), 'lsp_bin', function()
  return nil
end)
local config = require('strdl.config')
local lsp = require('strdl.lsp')
local fake_lsp = require('tests.harness.fake_lsp')

--- Execute a body with temporary stubbed table fields, restoring them after.
--
-- Passes a `stub(tbl, key, value)` helper to `fn`; every stub is recorded and
-- unwound in reverse order. Original fields are restored even when `fn` raises,
-- after which the error is rethrown to the caller.
---@param fn callback Body receiving the `stub` helper.
---@throws Re-raises any error from `fn` after all stubs are restored.
---@private
---@return nil Nothing; the function acts through side effects.
local function protect(fn)
  local restores = {}
  --- Replace one table field and remember how to restore it.
  ---@param tbl table Table whose field is replaced.
  ---@param key string Field name to stub.
  ---@param value any Replacement value.
  ---@private
  local function stub(tbl, key, value)
    local previous = tbl[key]
    restores[#restores + 1] = function()
      tbl[key] = previous
    end
    tbl[key] = value
  end
  local ok, err = pcall(fn, stub)
  for i = #restores, 1, -1 do
    restores[i]()
  end
  if not ok then
    error(err, 0)
  end
end

--- Report whether a non-nil table has a non-nil value at `key`.
---@param value any Candidate table.
---@param key string Key to probe.
---@return boolean True only when `value` is a table with a non-nil `key`.
---@private
local function has_key(value, key)
  return value ~= nil and value[key] ~= nil
end

--- Find the first recorded LSP notification with the given method.
---@param record table Fake-server record with a `notifications` array.
---@param method string LSP method name to match.
---@return table|nil The matching notification, or nil when absent.
---@private
local function find_notification(record, method)
  for _, entry in ipairs(record.notifications or {}) do
    if entry.method == method then
      return entry
    end
  end
  return nil
end

--- Find a normal-mode buffer mapping by its left-hand side, case-insensitive.
---@param bufnr bufnr Buffer to inspect.
---@param lhs string Mapping left-hand side to match.
---@return table|nil The mapping, or nil when none matches.
---@private
local function find_map(bufnr, lhs)
  local wanted = lhs:lower()
  for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(bufnr, 'n')) do
    if mapping.lhs:lower() == wanted then
      return mapping
    end
  end
  return nil
end

--- Resolve a `<leader>`-prefixed mapping left-hand side for a suffix.
--
-- Falls back to a backslash leader when `mapleader` is unset or empty.
---@param suffix string Mapping suffix, e.g. `sd`.
---@return string The resolved left-hand side.
---@private
local function leader_lhs(suffix)
  local leader = vim.g.mapleader ~= nil and vim.g.mapleader ~= '' and vim.g.mapleader or '\\'
  return leader .. suffix
end

--- Assert a mapping at `lhs` is not one owned by strdl.nvim.
--
-- When a mapping exists, its description must not mention "Strudel": foreign
-- and Neovim-default mappings are deliberately left alone.
---@param bufnr bufnr Buffer to inspect.
---@param lhs string Mapping left-hand side to check.
---@param message string Assertion message used on failure.
---@private
---@return nil Nothing; the function acts through side effects.
local function assert_not_strdl_map(bufnr, lhs, message)
  local mapping = find_map(bufnr, lhs)
  if mapping then
    test.eq(tostring(mapping.desc):find('Strudel', 1, true), nil, message)
  end
end

test.run('LSP config targets published v1 over stdio', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  local cfg = lsp.config()

  test.eq(cfg.name, 'strudel_lsp', 'config name')
  test.eq(#cfg.cmd, 1, 'stdio command has one element')
  test.eq(cfg.cmd[1], 'strudel-lsp-server', 'server executable')
  test.eq(cfg.filetypes[1], 'strudel', 'filetype')
  test.eq(#cfg.filetypes, 1, 'only strudel attaches')
  test.eq(cfg.root_markers[1], 'package.json', 'first root marker')
  test.eq(cfg.root_markers[2], '.git', 'second root marker')

  local settings = cfg.settings.strudelLsp
  test.eq(settings.diagnostics.enabled, true, 'diagnostics enabled default')
  test.eq(settings.diagnostics.severity[1], nil, 'empty severity whitelist')
  test.eq(settings.inlayHints.enabled, false, 'inlay hints default')
  test.eq(settings.diagnostics.bogus, nil, 'unknown diagnostics key dropped')
  test.eq(cfg.settings.strudelLsp.extra, nil, 'unknown settings namespace dropped')
end)

test.run('client capabilities stay inside the v1 contract', function()
  local caps = lsp.client_capabilities()

  test.eq(caps.workspace.configuration, true, 'workspace configuration is supported')
  test.eq(caps.workspace.diagnostics, false, 'workspace pull diagnostics disabled')
  test.eq(caps.workspace.semanticTokens, false, 'workspace semantic tokens disabled')
  test.eq(caps.workspace.fileOperations, false, 'file operations disabled')
  test.eq(caps.textDocument.diagnostic, false, 'pull diagnostics disabled')
  test.eq(caps.textDocument.declaration, false, 'declaration disabled')
  test.eq(caps.textDocument.implementation, false, 'implementation disabled')
  test.eq(caps.textDocument.typeDefinition, false, 'type definition disabled')
  test.eq(caps.textDocument.inlineCompletion, false, 'inline completion disabled')
  test.eq(caps.textDocument.codeLens, false, 'code lens disabled')
  test.eq(caps.textDocument.documentLink, false, 'document links disabled')
  test.eq(caps.textDocument.onTypeFormatting, false, 'on-type formatting disabled')
  test.eq(caps.textDocument.semanticTokens.requests.range, false, 'semantic token ranges disabled')
  test.eq(caps.textDocument.semanticTokens.requests.full.delta, false, 'semantic token delta disabled')
  test.eq(caps.textDocument.completion.completionItem.preselectSupport, false, 'completion preselect disabled')
  test.eq(#caps.textDocument.semanticTokens.tokenTypes, 6, 'v1 token type count')
  test.eq(#caps.textDocument.semanticTokens.tokenModifiers, 2, 'v1 token modifier count')
end)

test.run('absent v1 capability keys remain explicitly disabled', function()
  local workspace_keys = { 'diagnostics', 'semanticTokens', 'fileOperations' }
  local document_keys = {
    'diagnostic', 'declaration', 'implementation', 'typeDefinition',
    'inlineCompletion', 'codeLens', 'documentLink', 'onTypeFormatting',
  }

  protect(function(stub)
    local make_capabilities = vim.lsp.protocol.make_client_capabilities
    stub(vim.lsp.protocol, 'make_client_capabilities', function()
      local capabilities = make_capabilities()
      for _, key in ipairs(workspace_keys) do
        capabilities.workspace[key] = nil
      end
      for _, key in ipairs(document_keys) do
        capabilities.textDocument[key] = nil
      end
      return capabilities
    end)

    local caps = lsp.client_capabilities()
    for _, key in ipairs(workspace_keys) do
      test.eq(caps.workspace[key], false, 'absent workspace.' .. key .. ' stays disabled')
    end
    for _, key in ipairs(document_keys) do
      test.eq(caps.textDocument[key], false, 'absent textDocument.' .. key .. ' stays disabled')
    end
  end)
end)

test.run('semantic highlights cover only the v1 legend', function()
  lsp.define_semantic_highlights()
  local groups = {
    '@lsp.type.function.strudel',
    '@lsp.type.method.strudel',
    '@lsp.type.variable.strudel',
    '@lsp.type.parameter.strudel',
    '@lsp.type.number.strudel',
    '@lsp.type.operator.strudel',
    '@lsp.mod.declaration.strudel',
    '@lsp.mod.defaultLibrary.strudel',
  }
  for _, group in ipairs(groups) do
    local hl = vim.api.nvim_get_hl(0, { name = group, create = false })
    test.ok(not vim.tbl_isempty(hl), group .. ' is defined')
  end
  local unsupported = vim.api.nvim_get_hl(0, { name = '@lsp.type.class.strudel', create = false })
  test.ok(vim.tbl_isempty(unsupported), 'class token has no strudel highlight')
end)

test.run('setup registers the built-in config and enable state', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  protect(function(stub)
    local calls = { config = {}, enable = {} }
    local status_events = {}
    local event_id = vim.api.nvim_create_autocmd('User', {
      pattern = 'StrdlStatusChanged',
      callback = function(args)
        status_events[#status_events + 1] = vim.deepcopy(args.data)
      end,
    })
    stub(vim.lsp, 'config', function(name, cfg)
      calls.config = { name = name, cfg = cfg }
    end)
    stub(vim.lsp, 'enable', function(name, enable)
      calls.enable[#calls.enable + 1] = { name = name, enable = enable }
    end)

    test.ok(lsp.setup(), 'lsp setup succeeds')
    test.eq(calls.config.name, 'strudel_lsp', 'registered config name')
    test.eq(calls.config.cfg.filetypes[1], 'strudel', 'registered filetype')
    test.eq(#calls.enable, 1, 'enable called once')
    test.eq(calls.enable[1].name, 'strudel_lsp', 'enabled config name')
    test.ok(#status_events > 0, 'status event emitted during setup')
    test.eq(status_events[1].version, 'strdl/1', 'status event is versioned')
    pcall(vim.api.nvim_del_autocmd, event_id)
  end)
end)

test.run('settings sync sends exactly the whitelisted keys', function()
  test.ok(config.setup({
    config_version = 1,
    lsp = {
      settings = {
        strudelLsp = {
          diagnostics = {
            enabled = false,
            severity = { ['syntax-error'] = 'info' },
            bogus = 1,
          },
          extra = true,
        },
      },
    },
  }), 'config setup succeeds')

  protect(function(stub)
    local notifications = {}
    local client = {
      id = 7,
      name = 'strudel_lsp',
      notify = function(_, method, params)
        notifications[#notifications + 1] = { method = method, params = params }
        return true
      end,
      is_stopped = function()
        return false
      end,
    }
    stub(vim.lsp, 'get_clients', function()
      return { client }
    end)

    test.eq(lsp.sync_settings(), 1, 'one client notified')
    test.eq(notifications[1].method, 'workspace/didChangeConfiguration', 'configuration notification')
    local settings = notifications[1].params.settings
    test.eq(settings.strudelLsp.diagnostics.enabled, false, 'enabled setting forwarded')
    test.eq(settings.strudelLsp.diagnostics.severity['syntax-error'], 'info',
      'severity forwarded')
    test.eq(settings.strudelLsp.diagnostics.bogus, nil, 'unknown diagnostics key not forwarded')
    test.eq(settings.strudelLsp.extra, nil, 'unknown namespace not forwarded')
  end)
end)

test.run('restart stops then enables the built-in config', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  protect(function(stub)
    local calls = {}
    stub(vim.lsp, 'enable', function(name, enable)
      calls[#calls + 1] = { name = name, enable = enable }
    end)

    test.ok(lsp.restart(), 'restart succeeds')
    test.eq(#calls, 2, 'disable then enable')
    test.eq(calls[1].enable, false, 'first call disables')
    test.eq(calls[2].enable, nil, 'second call enables')
  end)
end)

test.run('diagnostics mute hides only strdl diagnostics', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  protect(function(stub)
    -- Neovim 0.13 loads vim.lsp.diagnostic by iterating clients; a fake
    -- client must expose the fields that load touches.
    local client = {
      id = 11,
      name = 'strudel_lsp',
      attached_buffers = {},
      _enabled_capabilities = {},
      notify = function()
        return true
      end,
      is_stopped = function()
        return false
      end,
    }
    local calls = {}
    stub(vim.lsp, 'get_clients', function()
      return { client }
    end)
    stub(vim.diagnostic, 'enable', function(enabled, filter)
      calls[#calls + 1] = { enabled = enabled, filter = filter }
      return true
    end)

    test.eq(lsp.diagnostics('mute'), 'muted', 'mute state')
    test.eq(calls[#calls].enabled, false, 'diagnostics hidden')
    test.eq(lsp.diagnostics('unmute'), 'shown', 'unmute state')
    test.eq(calls[#calls].enabled, true, 'diagnostics restored')
    for _, call in ipairs(calls) do
      test.eq(has_key(call.filter, 'ns_id'), true, 'scoped to a namespace')
    end
  end)
end)

test.run('diagnostic namespace survives an unavailable LSP diagnostic module', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  protect(function(stub)
    stub(vim.lsp.diagnostic, 'get_namespace', function()
      error('vim.lsp.diagnostic is unavailable')
    end)
    local ns = vim.api.nvim_create_namespace('nvim.lsp.strudel_lsp.4242')
    local client = { id = 4242, name = 'strudel_lsp' }
    test.eq(lsp.namespace_for(client), ns, 'falls back to the registered LSP namespace')
  end)
end)

test.run('mappings are gated by advertised capabilities', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  local client = {
    id = 99,
    supports_method = function(_, method)
      return method == 'textDocument/hover'
    end,
  }

  local created = require('strdl.keymaps').setup(bufnr, client)
  test.ok(find_map(bufnr, leader_lhs('sd')) ~= nil, 'diagnostics mapping is unconditional')
  test.ok(find_map(bufnr, leader_lhs('sh')) ~= nil, 'hover alias is created when supported')
  test.ok(find_map(bufnr, 'K') ~= nil, 'standard K hover mapping is created when supported')
  test.eq(find_map(bufnr, 'gd'), nil, 'definition mapping is skipped when unsupported')
  test.eq(find_map(bufnr, leader_lhs('sr')), nil, 'rename mapping is skipped when unsupported')
  test.eq(find_map(bufnr, leader_lhs('sF')), nil, 'format mapping is skipped when unsupported')
  for _, lhs in ipairs({ 'se', 'sE', 'sS', 'sH', 'st', 'sm', 'sa', 'ss', 'sl', 'sg', 'sv', 'sn', 'sb', 'sM', 'sC', 'sW', 'sU', 'sp', 'sP', 's1', 's2', 's3', 's4', 's5' }) do
    test.ok(find_map(bufnr, leader_lhs(lhs)) ~= nil, 'core mapping ' .. lhs .. ' is available')
  end
  test.eq(find_map(bufnr, 'gr'), nil, 'bare gr is not shadowed')
  test.eq(#created, 28, 'WP2 gated maps plus WP5/WP6 and live core maps are created')
end)

test.run('live start mappings chain runtime, audio consent, and visuals', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  local client = { id = 100, supports_method = function() return false end }
  local keymaps = require('strdl.keymaps')
  keymaps.setup(bufnr, client)

  local calls = {}
  local fake_api = {
    start = function(opts, callback)
      calls[#calls + 1] = 'start'
      callback(nil, {})
    end,
    grant_autoplay = function(callback)
      calls[#calls + 1] = 'audio'
      callback(nil, { granted = true })
    end,
    set_visual = function(enabled)
      calls[#calls + 1] = 'visual:' .. tostring(enabled)
    end,
    go = function(callback)
      calls[#calls + 1] = 'go'
      callback(nil, { ok = true })
    end,
  }
  local original_api = package.loaded['strdl.api']
  local original_schedule = vim.schedule
  local scheduled = {}
  rawset(vim, 'schedule', function(fn) scheduled[#scheduled + 1] = fn end)
  --- Run every scheduled callback collected during a mapping test.
  --
  -- Executes the deferred `vim.schedule` closures in order and clears the queue
  -- so each scenario observes only its own deferred work.
  ---@private
  local function drain()
    for _, fn in ipairs(scheduled) do
      fn()
    end
    scheduled = {}
  end
  package.loaded['strdl.api'] = fake_api
  local ok, err = pcall(function()
    find_map(bufnr, leader_lhs('ss')).callback()
    drain()
    test.eq(table.concat(calls, ','), 'start,audio', 'start mapping grants audio after runtime start')

    calls = {}
    find_map(bufnr, leader_lhs('sl')).callback()
    drain()
    test.eq(table.concat(calls, ','), 'start,audio,visual:true',
      'live mapping enables visuals after audio consent')

    calls = {}
    find_map(bufnr, leader_lhs('sg')).callback()
    test.eq(table.concat(calls, ','), 'go', 'go mapping calls the canonical go API')
  end)
  package.loaded['strdl.api'] = original_api
  vim.schedule = original_schedule
  if not ok then
    error(err, 0)
  end
end)

test.run('sidebar mapping opens and focuses the sidebar through the canonical API', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  local client = { id = 102, supports_method = function() return false end }
  require('strdl.keymaps').setup(bufnr, client)

  local calls = {}
  local original_api = package.loaded['strdl.api']
  package.loaded['strdl.api'] = {
    sidebar = {
      open = function()
        calls[#calls + 1] = 'open'
      end,
      focus = function()
        calls[#calls + 1] = 'focus'
      end,
    },
  }
  local ok, err = pcall(function()
    find_map(bufnr, leader_lhs('sb')).callback()
    test.eq(table.concat(calls, ','), 'open,focus',
      'sb mapping opens then focuses the sidebar')
  end)
  package.loaded['strdl.api'] = original_api
  if not ok then
    error(err, 0)
  end
end)

test.run('Strudel command mappings override conflicts in the Strudel buffer', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  local keymaps = require('strdl.keymaps')
  local client = { id = 101, supports_method = function() return false end }
  --- Find a normal-mode buffer mapping by an exact left-hand side.
  ---@param buf bufnr Buffer to inspect.
  ---@param wanted string Exact mapping left-hand side to match.
  ---@return table|nil The mapping, or nil when none matches.
  ---@private
  local function find_exact(buf, wanted)
    for _, mapping in ipairs(vim.api.nvim_buf_get_keymap(buf, 'n')) do
      if mapping.lhs == wanted then
        return mapping
      end
    end
    return nil
  end

  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  keymaps.setup(bufnr, client)
  test.ok(find_exact(bufnr, leader_lhs('sg')) ~= nil, 'sg is the default go mapping')
  keymaps.setup(bufnr, client) -- FileType attach followed by LSP attach
  test.eq(find_exact(bufnr, leader_lhs('sG')), nil, 'no sG fallback mapping is installed')

  vim.cmd('enew!')
  local buffer_conflict = vim.api.nvim_get_current_buf()
  local lhs = leader_lhs('sg')
  local eval_lhs = leader_lhs('se')
  vim.keymap.set('n', lhs, function() end, { buffer = buffer_conflict, desc = 'Preexisting buffer go mapping' })
  vim.keymap.set('n', eval_lhs, function() end, { buffer = buffer_conflict, desc = 'Preexisting buffer eval mapping' })
  keymaps.setup(buffer_conflict, client)
  test.eq(find_exact(buffer_conflict, lhs).desc, 'Strudel: go (start, audio, visuals, eval)',
    'the plugin owns sg in the Strudel buffer')
  test.eq(find_exact(buffer_conflict, eval_lhs).desc, 'Strudel: evaluate auto scope',
    'the plugin owns other command shortcuts too')
  test.eq(find_exact(buffer_conflict, leader_lhs('sG')), nil, 'no sG fallback is used')

  vim.cmd('enew!')
  local global_conflict = vim.api.nvim_get_current_buf()
  vim.keymap.set('n', lhs, function() end, { desc = 'Preexisting global go mapping' })
  local ok, err = pcall(function()
    keymaps.setup(global_conflict, client)
    test.eq(find_exact(global_conflict, lhs).desc, 'Strudel: go (start, audio, visuals, eval)',
      'the buffer-local go mapping overrides a global mapping')
  end)
  vim.keymap.del('n', lhs)
  if not ok then
    error(err, 0)
  end
end)

test.run('fake v1 server attaches with gated UX', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  local record = {}
  local completion_calls = {}

  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'strudel'

  protect(function(stub)
    local original_enable = vim.lsp.completion.enable
    stub(vim.lsp.completion, 'enable', function(enabled, client_id, target, opts)
      completion_calls[#completion_calls + 1] = {
        enabled = enabled,
        client_id = client_id,
        bufnr = target,
        opts = opts,
      }
      return original_enable(enabled, client_id, target, opts)
    end)

    local cfg = lsp.config()
    cfg.cmd = fake_lsp.server(record)
    cfg.root_dir = vim.uv.cwd()

    local client_id = vim.lsp.start(cfg, { bufnr = bufnr, attach = true })
    test.ok(client_id ~= nil, 'fake server client started')

    vim.wait(2000, function()
      return record.configuration ~= nil and find_notification(record, 'textDocument/didOpen') ~= nil
    end, 10)

    local initialize = nil
    for _, request in ipairs(record.requests) do
      if request.method == 'initialize' then
        initialize = request
      end
    end
    local init_request = assert(initialize, 'initialize request sent')
    local sent_caps = init_request.params.capabilities
    test.eq(sent_caps.workspace.configuration, true, 'client supports configuration')
    test.eq(sent_caps.textDocument.diagnostic, false, 'client does not request pull diagnostics')
    test.eq(sent_caps.textDocument.semanticTokens.requests.full.delta, false, 'no token deltas')

    test.ok(record.configuration ~= nil, 'server configuration was queried')
    if record.configuration then
      test.eq(record.configuration.err, nil, 'configuration request succeeded')
      test.eq(record.configuration.result[1].diagnostics.enabled, true, 'client returned exact settings')
      test.eq(record.configuration.result[1].bogus, nil, 'unknown setting not returned')
    end

    test.eq(lsp.sync_settings(), 1, 'configuration change sent to fake server')
    local did_change = find_notification(record, 'workspace/didChangeConfiguration')
    test.ok(did_change ~= nil, 'didChangeConfiguration received')
    if did_change then
      test.eq(did_change.params.settings.strudelLsp.diagnostics.enabled, true, 'settings payload exact')
      test.eq(did_change.params.settings.strudelLsp.extra, nil, 'no extra settings key')
    end

    test.eq(#completion_calls, 1, 'completion enabled once')
    test.eq(completion_calls[1].enabled, true, 'completion enabled')
    test.eq(completion_calls[1].bufnr, bufnr, 'completion attached to buffer')
    test.eq(completion_calls[1].opts.autotrigger, true, 'completion autotrigger enabled')
    test.ok(vim.bo[bufnr].completeopt:find('noselect', 1, true) ~= nil, 'completion has no preselect')

    test.ok(find_map(bufnr, leader_lhs('sr')) ~= nil, 'rename mapping created')
    test.ok(find_map(bufnr, leader_lhs('sd')) ~= nil, 'diagnostics mapping created')
    test.ok(find_map(bufnr, 'K') ~= nil, 'K hover mapping is created')
    test.ok(find_map(bufnr, 'gd') ~= nil, 'gd definition mapping is created')
    assert_not_strdl_map(bufnr, 'gr', 'bare gr is not mapped')
    assert_not_strdl_map(bufnr, 'grr', 'grr is not overridden')

    local client = assert(vim.lsp.get_client_by_id(client_id), 'fake LSP client is attached')
    local ns = lsp.namespace_for(client)
    test.ok(ns ~= nil, 'diagnostic namespace resolved')
    local diagnostic_config = vim.diagnostic.config(nil, ns)
    diagnostic_config = assert(diagnostic_config, 'diagnostic_config is available')
    test.eq(diagnostic_config.update_in_insert, false, 'quiet in insert mode')
    diagnostic_config = assert(diagnostic_config, 'diagnostic_config is available')
    test.eq(diagnostic_config.virtual_text.current_line, true, 'current-line virtual text')
    diagnostic_config = assert(diagnostic_config, 'diagnostic_config is available')
    test.eq(diagnostic_config.signs, true, 'diagnostic signs enabled')

    lsp.diagnostics('mute')
    test.eq(vim.diagnostic.is_enabled({ bufnr = bufnr, ns_id = ns }), false, 'mute hides diagnostics')
    lsp.diagnostics('unmute')
    test.eq(vim.diagnostic.is_enabled({ bufnr = bufnr, ns_id = ns }), true, 'unmute restores diagnostics')
    client:stop(true)
  end)
end)

test.run('tempo mapping ignores commented bpm declarations', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  local keymaps = require('strdl.keymaps')
  local client = { id = 102, supports_method = function() return false end }
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, {
    '// setcpm(120)',
    '-- bpm = 90',
    'setcpm(140/4)',
  })
  keymaps.setup(bufnr, client)
  local mapping = find_map(bufnr, leader_lhs('st'))
  test.ok(mapping ~= nil, 'tempo mapping exists')
  local original_feedkeys = vim.api.nvim_feedkeys
  local keys = nil
  vim.api.nvim_feedkeys = function(value)
    keys = value
  end
  local ok, err = pcall(function()
    mapping.callback()
  end)
  vim.api.nvim_feedkeys = original_feedkeys
  test.eq(ok, true, 'tempo mapping callback succeeds: ' .. tostring(err))
  test.ok(type(keys) == 'string' and keys:find(':StrdlTempo 140 ', 1, true) ~= nil,
    'commented tempos are ignored and the real setcpm(140/4) is used')
end)

--- Frozen diagnostic code list from `strudel-lsp-server@1.9.4`
--- `src/configuration/diagnostics.ts` (server ADR-052). Keep this mirror in
--- sync when the server's frozen code list changes; the contract test below
--- refuses unknown or missing keys in this client's severity map.
local SERVER_DIAGNOSTIC_CODES = {
  'syntax-error', 'unknown-global', 'unknown-pattern-method',
  'empty-group', 'unmatched-close', 'mismatched-close', 'empty-step',
}

test.run('diagnostic severity overrides match the server frozen code list', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  local overrides = lsp.config().settings.strudelLsp.diagnostics.severity
  local expected = {}
  for _, code in ipairs(SERVER_DIAGNOSTIC_CODES) do
    expected[code] = true
    local valid = false
    for key in pairs(overrides) do
      if key == code then valid = true end
    end
    test.eq(valid, true, code .. ' is covered by the client severity map')
  end
  for key in pairs(overrides) do
    test.eq(expected[key] == true, true,
      'client severity key ' .. tostring(key) .. ' exists in the server code list')
  end
end)

--- Curated diagnostic defaults and pass-through diagnostics handler (R-117, ADR-0085).
test.run('diagnostics downgrade catalog noise and preserve all server diagnostics', function()
  test.eq(lsp.PIN, '1.9.4', 'LSP client pin matches config defaults')
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  local cfg = lsp.config()
  test.eq(cfg.settings.strudelLsp.diagnostics.severity['unknown-global'], 'hint',
    'unknown-global is downgraded to hint by default')
  test.eq(cfg.settings.strudelLsp.diagnostics.severity['unknown-pattern-method'], 'hint',
    'unknown-pattern-method is downgraded to hint by default')
  test.eq(cfg.settings.strudelLsp.diagnostics.severity['syntax-error'], 'warning',
    'syntax-error keeps its server default severity')
  test.eq(type(cfg.handlers['textDocument/publishDiagnostics']), 'function',
    'scoped publishDiagnostics handler is installed')

  test.eq(config.setup({
    config_version = 1,
    lsp = { settings = { strudelLsp = { diagnostics = {
      severity = { ['unknown-global'] = 'off', ['syntax-error'] = 'info' },
    } } } },
  }), true, 'user severity override is accepted')
  local overridden = config.lsp_settings()
  test.eq(overridden.strudelLsp.diagnostics.severity['unknown-global'], 'off',
    'user may silence unknown-global entirely')
  test.eq(overridden.strudelLsp.diagnostics.severity['syntax-error'], 'info',
    'user may adjust syntax-error severity')

  local function diag(code, message, source)
    return { code = code, message = message, source = source or 'strudel', severity = 'warning' }
  end
  local input = {
    diag('syntax-error', 'Unexpected syntax near `%`'),
    diag('syntax-error', 'Unexpected syntax near `?? 0`'),
    diag('syntax-error', 'Unexpected syntax near `&&`'),
    diag('syntax-error', 'Unexpected syntax near `||`'),
    diag('syntax-error', 'Unexpected syntax near `?.`'),
    diag('syntax-error', 'Unexpected syntax near `é`'),
    diag('syntax-error', 'Unexpected syntax near `café`'),
    diag('syntax-error', 'Unexpected syntax near `let x = (`'),
    diag('syntax-error', 'Unexpected syntax near `const a = 1 % {`'),
    diag('syntax-error', 'Unexpected syntax near `%`', 'other-lsp'),
    diag('empty-group', 'Unexpected syntax near `%`'),
    diag('unknown-global', "Unknown Strudel function 'setcps'"),
    diag('unknown-pattern-method', "Unknown pattern method '_animate'"),
  }
  local filtered = lsp.filter_diagnostics(input)
  test.eq(#filtered, #input, 'every diagnostic is preserved')
  for index, item in ipairs(input) do
    test.eq(filtered[index], item, 'diagnostic ' .. index .. ' is unchanged')
  end
  test.eq(#lsp.filter_diagnostics(nil), 0, 'nil diagnostics yield an empty list')
end)

--- Regression: server 1.9.4 closed the legacy parser gaps, so real syntax-error
--- diagnostics on those tokens must never be suppressed by the client (ADR-0085).
test.run('formerly gapped token syntax errors are not suppressed on server 1.9.4', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  local snippets = {
    '%', '??', '?? 0', '&&', '||', '?.', 'é', 'café',
  }
  local input = {}
  for _, snippet in ipairs(snippets) do
    input[#input + 1] = {
      code = 'syntax-error',
      source = 'strudel',
      severity = vim.diagnostic.severity.WARN,
      message = 'Unexpected syntax near `' .. snippet .. '`',
    }
  end
  local filtered = lsp.filter_diagnostics(input)
  test.eq(#filtered, #input, 'no formerly gapped syntax-error diagnostic is dropped')
  for index, item in ipairs(input) do
    test.eq(filtered[index], item,
      'syntax-error for `' .. snippets[index] .. '` reaches the user')
  end
end)

--- Built-in identifier completion trigger (R-116).
test.run('identifier completion trigger invokes built-in omnifunc on prefixes', function()
  test.eq(config.setup({ config_version = 1 }), true, 'config setup succeeds')
  test.eq(config.get().lsp.completion.identifier_trigger, true,
    'identifier trigger defaults on')
  test.eq(config.set('lsp.completion.identifier_trigger', false), true,
    'identifier trigger is session-settable')
  test.eq(config.set('lsp.completion.identifier_trigger', true), true,
    'identifier trigger can be re-enabled')
  test.eq(config.setup({
    config_version = 1,
    lsp = { completion = { identifier_trigger = 'yes' } },
  }), false, 'invalid identifier_trigger is refused')

  test.eq(config.setup({ config_version = 1 }), true, 'valid config setup succeeds')
  vim.cmd('enew!')
  local bufnr = vim.api.nvim_get_current_buf()
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, {
    'not',
    'note("c4 e4")._pianoroll()',
    '-- not',
  })
  vim.api.nvim_win_set_cursor(0, { 1, 3 })

  local fed = {}
  protect(function(stub)
    stub(vim.lsp.completion, 'enable', function() end)
    stub(vim.api, 'nvim_feedkeys', function(keys)
      fed[#fed + 1] = keys
    end)
    stub(vim.api, 'nvim_get_mode', function()
      return { mode = 'i', blocking = false }
    end)
    stub(vim.fn, 'pumvisible', function()
      return 0
    end)

    local client = { id = 987, supports_method = function() return true end }
    lsp.on_attach(client, bufnr)
    test.ok(vim.api.nvim_get_autocmds({
      event = 'TextChangedI', buffer = bufnr,
      group = 'strdl_identifier_completion_' .. bufnr,
    })[1] ~= nil, 'identifier trigger autocmd registered')

    vim.cmd('startinsert')
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    vim.wait(200, function() return #fed > 0 end, 10)
    test.eq(#fed, 1, 'identifier prefix triggers built-in completion once')
    local ctrl_x, ctrl_o = string.char(24), string.char(15)
    test.ok(fed[1]:find(ctrl_x, 1, true) ~= nil and fed[1]:find(ctrl_o, 1, true) ~= nil,
      'trigger feeds omnifunc completion')

    -- Throttle immediate repeats on the same tick.
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    vim.wait(150, function() return false end, 10)
    test.eq(#fed, 1, 'throttling prevents repeated triggers')

    -- Cursor inside a comment or string must not trigger.
    vim.cmd('stopinsert')
    vim.api.nvim_win_set_cursor(0, { 3, 6 })
    vim.cmd('startinsert')
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    vim.wait(150, function() return false end, 10)
    test.eq(#fed, 1, 'comment position does not trigger')

    -- A member prefix after '.' is left to the built-in dot autotrigger.
    vim.cmd('stopinsert')
    vim.api.nvim_win_set_cursor(0, { 2, 15 })
    vim.cmd('startinsert')
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    vim.wait(150, function() return false end, 10)
    test.eq(#fed, 1, 'member prefix does not duplicate dot trigger')
    vim.cmd('stopinsert')
  end)

  -- Disabling the setting stops the autocmd from feeding keys.
  test.eq(config.set('lsp.completion.identifier_trigger', false), true,
    'identifier trigger disabled')
  protect(function(stub)
    stub(vim.lsp.completion, 'enable', function() end)
    stub(vim.api, 'nvim_feedkeys', function() error('should not trigger') end)
    lsp.on_attach({ id = 988, supports_method = function() return true end }, bufnr)
    vim.api.nvim_win_set_cursor(0, { 1, 3 })
    vim.cmd('startinsert')
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    vim.wait(150, function() return false end, 10)
    vim.cmd('stopinsert')
  end)
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('one doc on call paren and widget option suggestions inside options blocks', function()
  config.set('lsp.completion.identifier_trigger', true)
  config.set('lsp.completion.widget_options', true)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, {
    'note("c4").gain(x)',
    'note("c4")._pianoroll({ pl)',
  })
  local closed, completed = 0, {}
  protect(function(stub)
    stub(vim.lsp.completion, 'enable', function() end)
    stub(vim.fn, 'pumvisible', function() return 1 end)
    stub(vim.fn, 'complete', function(startcol, items)
      closed = closed + 1
      if #items > 0 then completed[#completed + 1] = { startcol = startcol, items = items } end
      return 0
    end)
    stub(vim.api, 'nvim_feedkeys', function() end)
    lsp.on_attach({ id = 989, supports_method = function() return true end }, bufnr)

    vim.cmd('startinsert')
    vim.api.nvim_win_set_cursor(0, { 1, 16 })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    test.eq(closed, 1, 'opening a call closes the duplicate completion popup')
    test.eq(#completed, 0, 'no option suggestions offered outside an options block')

    stub(vim.fn, 'pumvisible', function() return 0 end)
    vim.cmd('stopinsert')
    vim.cmd('startinsert')
    vim.api.nvim_win_set_cursor(0, { 2, 25 })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    test.eq(#completed, 1, 'options block opens widget option suggestions')
    test.ok(#completed[1].items > 0, 'widget option items are non-empty')
    vim.cmd('stopinsert')
  end)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  config.set('lsp.completion.widget_options', true)
  config.set('lsp.completion.identifier_trigger', true)
end)

test.run('late completion docs after call paren are closed on deferred checks', function()
  config.set('lsp.completion.identifier_trigger', true)
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { 'note("c4").gain(' })
  local closed, visible = 0, 1
  protect(function(stub)
    stub(vim.lsp.completion, 'enable', function() end)
    stub(vim.fn, 'pumvisible', function() return visible end)
    stub(vim.fn, 'complete', function()
      closed = closed + 1
      visible = 0
      return 0
    end)
    stub(vim.api, 'nvim_feedkeys', function() end)
    lsp.on_attach({ id = 990, supports_method = function() return true end }, bufnr)

    vim.cmd('startinsert')
    vim.api.nvim_win_set_cursor(0, { 1, 16 })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    test.eq(closed, 1, 'opening a call closes the immediate completion popup')
    visible = 1
    vim.wait(260, function() return closed >= 2 end)
    test.ok(closed >= 2, 'a late completion response after the call paren is closed')
    test.eq(visible, 0, 'only one documentation window remains')
    visible = 0
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    test.ok(closed >= 3, 'a lingering doc popup closes even when pumvisible is 0')
    vim.cmd('stopinsert')
  end)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  config.set('lsp.completion.identifier_trigger', true)
end)

test.run('comma retriggers remaining widget options despite an open popup', function()
  config.set('lsp.completion.identifier_trigger', true)
  config.set('lsp.completion.widget_options', true)
  local line = 'note("c4").pianoroll({ labels: 1,'
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_set_current_buf(bufnr)
  vim.bo[bufnr].filetype = 'strudel'
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, { line })
  local completed = {}
  protect(function(stub)
    stub(vim.lsp.completion, 'enable', function() end)
    stub(vim.fn, 'pumvisible', function() return 1 end)
    stub(vim.fn, 'complete', function(startcol, items)
      if #items > 0 then completed[#completed + 1] = { startcol = startcol, items = items } end
      return 0
    end)
    stub(vim.api, 'nvim_feedkeys', function() end)
    lsp.on_attach({ id = 991, supports_method = function() return true end }, bufnr)

    vim.cmd('startinsert')
    vim.api.nvim_win_set_cursor(0, { 1, #line })
    vim.api.nvim_exec_autocmds('TextChangedI', { buffer = bufnr })
    test.eq(#completed, 1, 'comma reopens widget option completion with pum visible')
    test.eq(completed[1].startcol, #line + 1, 'replacement inserts after the comma')
    local labels = vim.tbl_map(function(item)
      return (item.word:gsub(':$', ''))
    end, completed[1].items)
    test.ok(not vim.tbl_contains(labels, 'labels'), 'used option key is excluded')
    test.ok(vim.tbl_contains(labels, 'cycles'), 'remaining option key is offered')
    vim.cmd('stopinsert')
  end)
  vim.api.nvim_buf_delete(bufnr, { force = true })
  config.set('lsp.completion.widget_options', true)
  config.set('lsp.completion.identifier_trigger', true)
end)

test.finish()
