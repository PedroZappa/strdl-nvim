--- Editor-engine facade and provider registry for strdl.nvim.
--
-- Owns the R-45 engine lifecycle, the autocmd group that clears buffer
-- decorations on unload and exit, and the registry of named editor providers
-- (LSP, treesitter, inspector, formatter, reference). The engine is opt-in via
-- `config.editor.enable` and never mutates buffer contents for editing setup,
-- folds or highlighting; it stays separate from the `strudel-lsp-server`
-- contract.
---@module 'strdl.editor'

local M = {}

local decorations = require('strdl.editor.decorations')
local interactions = require('strdl.editor.interactions')
local editing = require('strdl.editor.editing')
local providers = require('strdl.editor.providers')
local advanced = require('strdl.editor.advanced')

M.decorations = decorations
M.interactions = interactions
M.editing = editing
M.builtin_providers = providers
M.advanced = advanced

local AUGROUP = 'strdl_editor'
local state = { enabled = false, augroup = nil, providers = {} }

--- Validate a provider id.
---@param id string Non-empty provider identifier.
---@throws Error when `id` is not a non-empty string.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_provider(id)
  if type(id) ~= 'string' or id == '' then
    error('strdl.editor: provider id must be a non-empty string', 2)
  end
end

--- Create the engine autocmd group once.
--
-- Registers BufDelete/BufUnload cleanup of buffer decorations and a
-- VimLeavePre hook that shuts the engine down.
---@note Side effect: creates the `strdl_editor` augroup and its autocmds.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_autocmds()
  if state.augroup then
    return
  end
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd({ 'BufDelete', 'BufUnload' }, {
    group = state.augroup,
    callback = function(event)
      decorations.clear_buffer(event.buf)
    end,
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      M.shutdown()
    end,
  })
end

--- Initialise or tear down the editor engine from options.
--
-- Calling setup again tears down previous state first. Disabling clears the
-- editing helpers and returns `false`; enabling registers autocmds and sets up
-- the built-in providers.
---@param opts table|nil Options: `enable` boolean and `providers` table of
--   per-provider flags.
---@return boolean Whether the engine was enabled.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  M.shutdown()
  if opts.enable ~= true then
    editing.setup({ enable = false })
    return false
  end
  state.enabled = true
  editing.setup({ enable = true })
  ensure_autocmds()
  providers.setup(M, opts.providers)
  return true
end

--- Report whether the editor engine is enabled.
---@return boolean True while the engine is enabled.
function M.is_enabled()
  return state.enabled
end

--- Look up a registered provider by id.
---@param id string Non-empty provider id.
---@return table|nil The provider object, or nil when not registered.
function M.provider(id)
  check_provider(id)
  return state.providers[id]
end

--- List registered provider ids.
---@return string[] Sorted provider ids.
function M.providers()
  local ids = vim.tbl_keys(state.providers)
  table.sort(ids)
  return ids
end

--- Get an existing provider or register a new one.
--
-- Each provider gets its own namespace and can clear only its own decorations.
---@param id string Non-empty provider id.
---@return table Provider with `set`, `apply`, `remove`, `clear`, `unregister`,
--   `on_context` and `off_context` methods.
---@throws Error when the engine is disabled or `id` is invalid.
function M.register_provider(id)
  check_provider(id)
  if not state.enabled then
    error('strdl.editor: enable the editor engine before registering providers', 2)
  end
  if state.providers[id] then
    return state.providers[id]
  end
  local provider = { id = id, namespace = decorations.namespace(id) }
  --- Set one extmark through this provider's namespace.
  ---@param bufnr bufnr Target buffer.
  ---@param spec table Decoration specification.
  ---@return number|nil The extmark id.
  ---@see strdl.editor.decorations.set
  function provider:set(bufnr, spec)
    return decorations.set(bufnr, id, spec)
  end
  --- Replace this provider's decorations on a buffer in one pass.
  ---@param bufnr bufnr Target buffer.
  ---@param entries table[] Decoration specs.
  ---@return number[] Created extmark ids.
  ---@see strdl.editor.decorations.apply
  function provider:apply(bufnr, entries)
    return decorations.apply(bufnr, id, entries)
  end
  --- Remove one of this provider's extmarks.
  ---@param bufnr bufnr Buffer owning the mark.
  ---@param mark_id number Extmark id.
  ---@return boolean Whether the mark was removed.
  ---@see strdl.editor.decorations.remove
  function provider:remove(bufnr, mark_id)
    return decorations.remove(bufnr, id, mark_id)
  end
  --- Clear this provider's decorations on a buffer.
  ---@param bufnr bufnr Target buffer.
  ---@see strdl.editor.decorations.clear
  function provider:clear(bufnr)
    return decorations.clear(bufnr, id)
  end
  --- Unregister this provider from the engine.
  ---@return boolean Whether it was registered.
  ---@see strdl.editor.unregister_provider
  function provider:unregister()
    return M.unregister_provider(id)
  end
  --- Register a context handler for this provider.
  ---@param handler callback Called as `(bufnr, row, col)` in interactions.
  ---@return boolean Whether registration succeeded.
  ---@see strdl.editor.interactions.register
  function provider:on_context(handler)
    return interactions.register(id, handler)
  end
  --- Remove this provider's context handler.
  ---@return boolean Whether a handler was removed.
  ---@see strdl.editor.interactions.unregister
  function provider:off_context()
    return interactions.unregister(id)
  end
  state.providers[id] = provider
  return provider
end

--- Unregister a provider and clear its decorations and context handler.
---@param id string Non-empty provider id.
---@return boolean `false` when the provider was not registered.
function M.unregister_provider(id)
  check_provider(id)
  if not state.providers[id] then
    return false
  end
  decorations.clear_provider(id)
  interactions.unregister(id)
  state.providers[id] = nil
  return true
end

--- Show contextual information at the cursor in the shared hover float.
---@param bufnr bufnr|nil Source buffer.
---@return any The `interactions.show` result.
---@throws Error when the engine is disabled.
---@see strdl.editor.interactions.show
function M.hover(bufnr)
  if not state.enabled then
    error('strdl.editor: enable the editor engine before showing hover', 2)
  end
  return interactions.show(bufnr)
end

--- Report the engine state and registered providers.
---@return table With `enable` boolean and `providers` string list.
function M.status()
  return { enable = state.enabled, providers = M.providers() }
end

--- Tear down the engine: autocmds, providers, decorations and editing state.
--
-- Deletes the augroup, shuts down advanced features and providers, clears all
-- decorations and highlights, closes the hover float and disables the editing
-- helpers. Safe to call more than once.
---@note Side effect: resets all engine state.
---@return nil Nothing; the function acts through side effects.
function M.shutdown()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  advanced.shutdown()
  providers.shutdown()
  decorations.clear_all()
  decorations.clear_highlights()
  interactions.shutdown()
  editing.setup({ enable = false })
  state.providers = {}
  state.enabled = false
end

return M
