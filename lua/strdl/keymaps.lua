--- Buffer-local keymaps for strdl.nvim.
--
-- Installs Strudel evaluation, runtime, visual, snippet and sidebar mappings on
-- a buffer. They are buffer-local, so they take precedence over global and
-- user mappings while that Strudel buffer is active, and conflicting
-- buffer-local mappings are replaced. LSP mappings remain gated on client
-- capabilities via `client:supports_method()`. The returned list records every
-- mapping installed here.
---@module 'strdl.keymaps'

local M = {}

local config = require('strdl.config')
local notify = require('strdl.notify')

--- Report a keymap-triggered runtime or evaluation failure non-modally.
---
--- Suppresses benign supersession/cancellation results that are part of
--- latest-wins evaluation and auto-eval teardown.
---@param err table|string|nil Error from an API callback.
---@return nil Nothing; a warning is emitted when the error is actionable.
---@private
local function keymap_error(err)
  if not err then
    return
  end
  local code = type(err) == 'table' and err.code or nil
  if code == 'eval_cancelled' or code == 'eval_superseded' then
    return
  end
  local message = (type(err) == 'table' and (err.message or code)) or tostring(err)
  if message ~= '' then
    notify.warn(message)
  end
end

--- Resolve the public Lua API module lazily.
--
-- Deferring `require` avoids a load-time cycle between keymaps and api.
---@return table The `strdl.api` module.
---@private
local function get_api()
  return require('strdl.api')
end

--- Check whether an LSP client supports a method.
--
-- Guards against a missing client or `supports_method` implementation so
-- mappings can be gated safely.
---@param client client|nil An LSP client object.
---@param method string LSP method name.
---@return boolean True only when the client reports support.
---@private
local function supports(client, method)
  return type(client) == 'table'
    and type(client.supports_method) == 'function'
    and client:supports_method(method) == true
end

-- One-keystroke first set: the API reports failures through a callback, so the
-- keymap must supply one just like the :StrdlGo command wrapper does.
--- Run the one-keystroke first-set flow.
--
-- Calls `strdl.api.go` with a callback because the API reports failures
-- asynchronously; errors are shown as warnings.
---@return nil
---@note The keypress is the explicit audio gesture; no autoplay is fabricated.
---@private
local function live_go()
  get_api().go(function(err)
    if err then
      notify.safe('strdl.nvim: could not start set: '
        .. tostring(err.message or err), vim.log.levels.WARN, { title = 'strdl.nvim' })
    end
  end)
end

--- Install a mapping that owns its left-hand side in this Strudel buffer.
--
-- The mapping is buffer-local, so it wins over global mappings while the
-- buffer is active, and it replaces any conflicting buffer-local mapping.
-- Records the mapping in `created` for later teardown.
---@param bufnr bufnr Target buffer.
---@param created table[] Accumulator of `{ mode, lhs, desc }` records.
---@param mode string Neovim mode.
---@param lhs string Left-hand side.
---@param rhs callback|string Mapping target.
---@param desc string Mapping description.
---@return boolean True when the mapping was installed.
---@private
local function map(bufnr, created, mode, lhs, rhs, desc)
  vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, silent = true, desc = desc })
  created[#created + 1] = { mode = mode, lhs = lhs, desc = desc }
  return true
end

-- Start the owned runtime, then grant audio. Consent needs a ready session, so
-- it must follow `start` rather than being requested in parallel. The keypress
-- itself is the explicit gesture; no autoplay is fabricated.
--- Start the runtime, grant audio consent and optionally enable visuals.
--
-- Chains `start` then `grant_autoplay` because consent needs a ready session.
-- With visuals, the toggle and confirmation are scheduled on the main loop
-- because consent callbacks arrive from a fast event context.
---@param with_visual boolean|nil Whether to enable inline visuals after consent.
---@return nil
---@note The keypress is the explicit gesture; no autoplay is fabricated.
---@private
local function live_start(with_visual)
  local api = get_api()
  api.start({}, function(start_err)
    if start_err then
      notify.safe('strdl.nvim: could not start the runtime: '
        .. tostring(start_err.message or start_err), vim.log.levels.WARN,
        { title = 'strdl.nvim' })
      return
    end
    api.grant_autoplay(function(grant_err)
      if grant_err then
        notify.safe('strdl.nvim: audio consent failed: '
          .. tostring(grant_err.message or grant_err), vim.log.levels.WARN,
          { title = 'strdl.nvim' })
        return
      end
      if with_visual then
        -- Consent callbacks are fast events; run the toggle on the main loop
        -- so the image bridges attach immediately, then confirm visibly.
        vim.schedule(function()
          api.set_visual(true)
          notify.safe('strdl.nvim: runtime ready, audio enabled, inline visuals on',
            vim.log.levels.INFO, { title = 'strdl.nvim' })
        end)
      else
        notify.safe('strdl.nvim: runtime ready, audio enabled',
          vim.log.levels.INFO, { title = 'strdl.nvim' })
      end
    end)
  end)
end

--- Install Strudel keymaps on a buffer.
--
-- Honours `keymaps.enable`, optionally sets up textobjects, and installs
-- buffer-local evaluation, runtime, visual, snippet and sidebar mappings that
-- override conflicting mappings while this Strudel buffer is active. LSP
-- mappings are still gated on `client:supports_method()`; text objects keep
-- their own opt-in, non-clobbering policy. The first set always uses
-- `<leader>sg`.
---@param bufnr bufnr Target buffer.
---@param client client|nil LSP client used for capability gating.
---@return table[] Descriptions of every mapping installed by this call.
function M.setup(bufnr, client)
  local client_id = client and client.id or nil
  local cfg = config.get() or config.defaults()
  local created = {}
  if not cfg.keymaps.enable then
    return created
  end

  if cfg.keymaps.textobjects == true then
    local ok, textobjects = pcall(require, 'strdl.textobjects')
    if ok then
      textobjects.setup({ enable = true })
    else
      notify.warn('strdl.nvim textobjects unavailable: ' .. tostring(textobjects))
    end
  end

  map(bufnr, created, 'n', '<leader>sd', function()
    get_api().diagnostics('toggle')
  end, 'Strudel: toggle diagnostics')

  -- Conventional LSP bindings. These are buffer-local and capability-gated;
  -- the leader mappings below remain as aliases for existing users.
  if supports(client, 'textDocument/hover') then
    map(bufnr, created, 'n', 'K', vim.lsp.buf.hover, 'Strudel: hover')
  end
  if supports(client, 'textDocument/definition') then
    map(bufnr, created, 'n', 'gd', vim.lsp.buf.definition, 'Strudel: goto definition')
  end

  --- Evaluate a fixed scope in the current buffer.
  --
  -- Nested helper for the leader evaluation mappings; passes the current
  -- buffer explicitly so no hidden buffer state is used.
  ---@param scope string Scope name forwarded to `api.eval`.
  ---@return nil
  ---@private
  local function eval_scope(scope)
    get_api().eval({ scope = scope, bufnr = vim.api.nvim_get_current_buf() }, keymap_error)
  end
  map(bufnr, created, 'n', '<leader>se', function()
    eval_scope('auto')
  end, 'Strudel: evaluate auto scope')
  map(bufnr, created, 'v', '<leader>se', ":'<,'>StrdlEval selection<CR>", 'Strudel: evaluate selection')
  map(bufnr, created, 'n', '<leader>sE', function()
    eval_scope('buffer')
  end, 'Strudel: evaluate whole buffer')
  map(bufnr, created, 'n', '<leader>sS', function()
    get_api().stop(keymap_error)
  end, 'Strudel: stop scheduler')
  map(bufnr, created, 'n', '<leader>sH', function()
    get_api().panic(keymap_error)
  end, 'Strudel: panic mute, stop, and hush')
  map(bufnr, created, 'n', '<leader>sm', function()
    get_api().mute(nil, keymap_error)
  end, 'Strudel: toggle mute')
  map(bufnr, created, 'n', '<leader>sa', function()
    get_api().toggle_auto_eval()
  end, 'Strudel: toggle auto-eval')
  map(bufnr, created, 'n', '<leader>ss', function()
    live_start(false)
  end, 'Strudel: start runtime and grant audio')
  map(bufnr, created, 'n', '<leader>sl', function()
    live_start(true)
  end, 'Strudel: start runtime with audio and visuals')
  map(bufnr, created, 'n', '<leader>sg', live_go, 'Strudel: go (start, audio, visuals, eval)')
  map(bufnr, created, 'n', '<leader>sv', function()
    local enabled = get_api().toggle_visual()
    notify.safe('strdl.nvim inline visuals ' .. (enabled and 'on' or 'off'),
      vim.log.levels.INFO, { title = 'strdl.nvim' })
  end, 'Strudel: toggle visual output')
  map(bufnr, created, 'n', '<leader>sn', function()
    get_api().snippets.pick({ bufnr = bufnr })
  end, 'Strudel: browse snippets')
  map(bufnr, created, 'n', '<leader>sM', function()
    get_api().metadata()
  end, 'Strudel: add or update @strdl metadata')
  map(bufnr, created, 'n', '<leader>sC', function()
    get_api().scaffold()
  end, 'Strudel: insert song scaffold')
  map(bufnr, created, 'n', '<leader>sW', function()
    get_api().scaffold_wizard()
  end, 'Strudel: song setup wizard')
  map(bufnr, created, 'n', '<leader>sU', function()
    get_api().scaffold_wizard({ mode = 'retune' })
  end, 'Strudel: retune scaffold key and tempo')
  map(bufnr, created, 'n', '<leader>sp', function()
    vim.cmd('StrdlEffect')
  end, 'Strudel: apply an effect chain to the instrument under the cursor')
  map(bufnr, created, 'n', '<leader>sP', function()
    vim.cmd('StrdlMixer')
  end, 'Strudel: apply the active global mixer preset')
  for index, layer in ipairs({ 'drums', 'bass', 'synth', 'counter', 'chords' }) do
    map(bufnr, created, 'n', '<leader>s' .. index, function()
      get_api().scaffold_layer(layer)
    end, 'Strudel: toggle scaffold ' .. layer .. ' layer')
  end
  map(bufnr, created, 'n', '<leader>sb', function()
    get_api().sidebar.open()
    get_api().sidebar.focus()
  end, 'Strudel: open and focus sidebar')

  map(bufnr, created, 'n', '<leader>st', function()
    local bpm
    for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)) do
      local code = line:gsub('%s*//.*$', ''):gsub('%s*%-%-.*$', '')
      bpm = code:match('bpm%s*=%s*(%d+)') or code:match('setcpm%s*%(%s*(%d+)')
      if bpm then
        break
      end
    end
    vim.api.nvim_feedkeys(':StrdlTempo ' .. (bpm or '') .. ' ', 'n', false)
  end, 'Strudel: prefill tempo command')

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
      vim.lsp.buf.format({ bufnr = bufnr, id = client_id, async = true })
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
