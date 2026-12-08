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

local function check_provider(id)
  if type(id) ~= 'string' or id == '' then
    error('strdl.editor: provider id must be a non-empty string', 2)
  end
end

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

-- Returns true when the engine was enabled, false for the disabled mode.
-- Calling setup again tears down the previous state first.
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

function M.is_enabled()
  return state.enabled
end

function M.provider(id)
  check_provider(id)
  return state.providers[id]
end

function M.providers()
  local ids = vim.tbl_keys(state.providers)
  table.sort(ids)
  return ids
end

-- Returns an existing provider for id, or registers a new one. Each provider
-- gets its own namespace and can only clear its own decorations.
function M.register_provider(id)
  check_provider(id)
  if not state.enabled then
    error('strdl.editor: enable the editor engine before registering providers', 2)
  end
  if state.providers[id] then
    return state.providers[id]
  end
  local provider = { id = id, namespace = decorations.namespace(id) }
  function provider:set(bufnr, spec)
    return decorations.set(bufnr, id, spec)
  end
  function provider:apply(bufnr, entries)
    return decorations.apply(bufnr, id, entries)
  end
  function provider:remove(bufnr, mark_id)
    return decorations.remove(bufnr, id, mark_id)
  end
  function provider:clear(bufnr)
    return decorations.clear(bufnr, id)
  end
  function provider:unregister()
    return M.unregister_provider(id)
  end
  function provider:on_context(handler)
    return interactions.register(id, handler)
  end
  function provider:off_context()
    return interactions.unregister(id)
  end
  state.providers[id] = provider
  return provider
end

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

-- Show contextual information at the current cursor through the shared float.
function M.hover(bufnr)
  if not state.enabled then
    error('strdl.editor: enable the editor engine before showing hover', 2)
  end
  return interactions.show(bufnr)
end

function M.status()
  return { enable = state.enabled, providers = M.providers() }
end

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
