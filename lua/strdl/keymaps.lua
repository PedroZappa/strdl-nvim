--- Buffer-local keymaps for strdl.nvim.
--
-- Installs Strudel evaluation, runtime, visual, snippet and sidebar mappings on
-- a buffer. LSP mappings are gated on client capabilities via
-- `client:supports_method()`, and existing buffer-local mappings are never
-- overwritten. The returned list records every mapping installed here.
---@module 'strdl.keymaps'

local M = {}

local config = require('strdl.config')
local notify = require('strdl.notify')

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

--- Check whether a buffer-local mapping already exists.
--
-- Uses `maparg` with the buffer so `<leader>` in `lhs` is expanded before the
-- lookup; `nvim_buf_get_keymap` returns the expanded form and a raw comparison
-- would miss an existing `<leader>...` mapping.
---@param bufnr bufnr Target buffer.
---@param mode string Neovim mode, e.g. `n` or `v`.
---@param lhs string Left-hand side to look for.
---@return boolean True when `lhs` is already mapped in that buffer and mode.
---@private
local function has_buffer_map(bufnr, mode, lhs)
  local mapped = vim.fn.maparg(lhs, mode, false, bufnr)
  if type(mapped) == 'table' then
    return next(mapped) ~= nil
  end
  return mapped ~= nil and mapped ~= ''
end

local GO_DESC = 'Strudel: go (start, audio, visuals, eval)'

-- maparg expands <leader>, so this catches user mappings written either as
-- '<leader>sg' or as the expanded leader string. Our own mapping (installed by
-- an earlier FileType or LSP attach) is not a conflict. With a buffer argument
-- maparg returns a dict with a desc; without one it returns an rhs string that
-- also includes the current buffer's local maps.
--- Decide whether the default first-set left-hand side is already taken.
--
-- Checks both buffer-local and global `maparg` results, so `<leader>` and its
-- expanded form are handled. A mapping installed by this module, identified by
-- its description, is not treated as a conflict.
---@param bufnr bufnr Target buffer.
---@param lhs string Candidate left-hand side.
---@return boolean True when another mapping owns `lhs`.
---@private
local function go_lhs_taken(bufnr, lhs)
  local buffer_map = vim.fn.maparg(lhs, 'n', false, bufnr)
  if type(buffer_map) == 'table' then
    if next(buffer_map) ~= nil then
      return buffer_map.desc ~= GO_DESC
    end
  elseif buffer_map ~= nil and buffer_map ~= '' then
    return true
  end
  local other_map = vim.fn.maparg(lhs, 'n', false, false)
  return other_map ~= nil and other_map ~= ''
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

--- Install a buffer-local mapping when its left-hand side is free.
--
-- Records successful mappings in `created` for later teardown and returns false
-- without touching Neovim state when a mapping already exists.
---@param bufnr bufnr Target buffer.
---@param created table[] Accumulator of `{ mode, lhs, desc }` records.
---@param mode string Neovim mode.
---@param lhs string Left-hand side.
---@param rhs callback|string Mapping target.
---@param desc string Mapping description.
---@return boolean True when the mapping was installed.
---@private
local function map(bufnr, created, mode, lhs, rhs, desc)
  if has_buffer_map(bufnr, mode, lhs) then
    return false
  end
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
-- buffer-local evaluation, runtime, visual, snippet and sidebar mappings. LSP
-- mappings are gated on `client:supports_method()` and never override existing
-- buffer-local mappings; the first-set mapping falls back from `sg` to `sG`
-- when `sg` is already taken.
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
    get_api().eval({ scope = scope, bufnr = vim.api.nvim_get_current_buf() })
  end
  map(bufnr, created, 'n', '<leader>se', function()
    eval_scope('auto')
  end, 'Strudel: evaluate auto scope')
  map(bufnr, created, 'v', '<leader>se', ":'<,'>StrdlEval selection<CR>", 'Strudel: evaluate selection')
  map(bufnr, created, 'n', '<leader>sE', function()
    eval_scope('buffer')
  end, 'Strudel: evaluate whole buffer')
  map(bufnr, created, 'n', '<leader>sS', function()
    get_api().stop()
  end, 'Strudel: stop scheduler')
  map(bufnr, created, 'n', '<leader>sH', function()
    get_api().panic()
  end, 'Strudel: panic mute, stop, and hush')
  map(bufnr, created, 'n', '<leader>sm', function()
    get_api().mute(nil)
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
  local go_lhs = '<leader>sg'
  if go_lhs_taken(bufnr, go_lhs) then
    go_lhs = '<leader>sG'
  end
  map(bufnr, created, 'n', go_lhs, live_go, GO_DESC)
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
  map(bufnr, created, 'n', '<leader>sb', function()
    get_api().sidebar.open()
    get_api().sidebar.focus()
  end, 'Strudel: open and focus sidebar')

  map(bufnr, created, 'n', '<leader>st', function()
    local bpm
    for _, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)) do
      bpm = line:match('bpm%s*=%s*(%d+)') or line:match('setcpm%s*%(%s*(%d+)')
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
