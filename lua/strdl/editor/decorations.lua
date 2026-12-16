--- Extmark and namespace registry shared by all editor providers.
--
-- Provides one validation and storage layer for the opt-in editor providers
-- (LSP, treesitter, inspector, formatter, reference). Providers pick a
-- `PRIORITY` layer instead of inventing priorities. Every operation only
-- creates, updates and clears extmarks and namespaces; buffer lines are never
-- mutated. Work is scheduled out of fast events when needed, so a deferred
-- call cannot return an extmark id to its caller. Extmark changes are repainted
-- while the command line is open, where Neovim otherwise leaves the buffer
-- frozen. Editor decorations stay separate from the `strudel-lsp-server`
-- contract.
---@module 'strdl.editor.decorations'

local M = {}

--- Advisory extmark priority layers.
-- Advisory layering values passed to extmarks. Providers pick a layer rather
-- than inventing priorities, but remain free to supply a numeric priority.
---@class strdl.editor.PriorityLayers
---@field background number Passive layers such as diagnostics and mini spans.
---@field content number Primary content layers such as the active node.
---@field overlay number Highest-priority overlays.
M.PRIORITY = { background = 1, content = 100, overlay = 200 }

local namespaces = {}
local tracked = {}
local owned_highlights = {}

--- Extmark option keys copied from a spec into `nvim_buf_set_extmark`.
-- Unknown keys in a decoration spec are ignored.
local ALLOWED = {
  'end_row', 'end_col', 'hl_group', 'virt_text', 'virt_text_pos',
  'virt_lines', 'virt_lines_above', 'virt_lines_overflow', 'priority',
  'sign_text', 'sign_hl_group', 'conceal', 'spell', 'ephemeral', 'id',
}

--- Validate a provider identifier.
---@param provider string Non-empty provider id.
---@throws Error when `provider` is not a non-empty string.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_provider(provider)
  if type(provider) ~= 'string' or provider == '' then
    error('strdl.editor: provider must be a non-empty string', 3)
  end
end

--- Validate a buffer handle before a buffer API call.
---@param bufnr bufnr Valid, open buffer number.
---@throws Error when `bufnr` is not a valid buffer.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_buffer(bufnr)
  if type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    error('strdl.editor: bufnr must be a valid buffer', 3)
  end
end

--- Validate a decoration spec's shape and bounds.
--
-- Requires `row` and `col` to be non-negative numbers and checks the types of
-- the optional `end_row`, `end_col`, `hl_group`, `priority`, `virt_text` and
-- `virt_lines` fields.
---@param spec table Decoration specification.
---@throws Error on any invalid field.
---@private
---@return nil Nothing; the function acts through side effects.
local function check_spec(spec)
  if type(spec) ~= 'table' then
    error('strdl.editor: decoration spec must be a table', 3)
  end
  if type(spec.row) ~= 'number' or spec.row < 0 then
    error('strdl.editor: spec.row must be a non-negative number', 3)
  end
  if type(spec.col) ~= 'number' or spec.col < 0 then
    error('strdl.editor: spec.col must be a non-negative number', 3)
  end
  if spec.end_row ~= nil and (type(spec.end_row) ~= 'number' or spec.end_row < spec.row) then
    error('strdl.editor: spec.end_row must be a number at or after spec.row', 3)
  end
  if spec.end_col ~= nil and type(spec.end_col) ~= 'number' then
    error('strdl.editor: spec.end_col must be a number', 3)
  end
  if spec.hl_group ~= nil and type(spec.hl_group) ~= 'string' then
    error('strdl.editor: spec.hl_group must be a string', 3)
  end
  if spec.priority ~= nil and type(spec.priority) ~= 'number' then
    error('strdl.editor: spec.priority must be a number', 3)
  end
  if spec.virt_text ~= nil and type(spec.virt_text) ~= 'table' then
    error('strdl.editor: spec.virt_text must be a table of chunks', 3)
  end
  if spec.virt_lines ~= nil and type(spec.virt_lines) ~= 'table' then
    error('strdl.editor: spec.virt_lines must be a table of lines', 3)
  end
end

--- Record a provider's mark id so it can be cleared in bulk later.
---@param bufnr bufnr Buffer owning the mark.
---@param provider string Provider id.
---@param mark_id number Extmark id to track.
---@private
---@return nil Nothing; the function acts through side effects.
local function track(bufnr, provider, mark_id)
  tracked[bufnr] = tracked[bufnr] or {}
  tracked[bufnr][provider] = tracked[bufnr][provider] or {}
  tracked[bufnr][provider][mark_id] = true
end

--- Force a repaint when decorations change in command-line mode.
--
-- Neovim does not paint buffer extmark changes while the command line is open,
-- so a moving decoration (for example the current-note highlight) would freeze
-- until the command line closes. `redraw` flushes the pending changes from the
-- main loop, where every decoration operation runs. Outside command-line mode
-- API-driven extmark changes already repaint, so this is a no-op.
---@note Side effect: forces a screen redraw in command-line mode.
---@private
---@return nil Nothing; the function acts through side effects.
local function repaint_in_cmdline()
  local mode = vim.fn.mode()
  if type(mode) ~= 'string' or mode:sub(1, 1) ~= 'c' then
    return
  end
  pcall(vim.cmd, 'redraw')
end

-- Returns true when fn ran immediately, false when it had to be scheduled.
-- A scheduled call cannot return an extmark id to its caller.
--- Run a callback immediately, or defer it out of a fast event.
--
-- When `vim.in_fast_event()` reports a fast event, the callback is handed to
-- `vim.schedule` and no extmark id can be returned synchronously. Either way
-- the callback is followed by a command-line repaint so updated extmarks stay
-- visible while typing an Ex command.
---@param fn callback Callback to run.
---@return boolean `true` when `fn` ran immediately, `false` when it was
--   scheduled.
---@throws Error when `fn` is not a function.
---@note Side effect: may force a redraw in command-line mode.
function M.call(fn)
  if type(fn) ~= 'function' then
    error('strdl.editor: callback must be a function', 2)
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      fn()
      repaint_in_cmdline()
    end)
    return false
  end
  fn()
  repaint_in_cmdline()
  return true
end

--- Get or create the namespace for a provider.
--
-- Namespaces are named `strdl_editor_<provider>` and created lazily, once per
-- provider.
---@param provider string Non-empty provider id.
---@return number The namespace id for `provider`.
function M.namespace(provider)
  check_provider(provider)
  if not namespaces[provider] then
    namespaces[provider] = vim.api.nvim_create_namespace('strdl_editor_' .. provider)
  end
  return namespaces[provider]
end

--- List provider ids that currently have a namespace.
---@return string[] Sorted provider ids.
function M.providers()
  local ids = vim.tbl_keys(namespaces)
  table.sort(ids)
  return ids
end

--- Set one extmark for a provider on a buffer.
--
-- Only keys in `ALLOWED` are forwarded to `nvim_buf_set_extmark`; the created
-- mark is tracked for later cleanup. Buffer lines are not changed.
---@param bufnr bufnr Target buffer.
---@param provider string Provider id.
---@param spec table Validated decoration specification.
---@return number|nil The extmark id, or nil when the call was scheduled from a
--   fast event.
---@see strdl.editor.decorations.call
function M.set(bufnr, provider, spec)
  check_buffer(bufnr)
  check_provider(provider)
  check_spec(spec)
  local ns = M.namespace(provider)
  local opts = {}
  for _, key in ipairs(ALLOWED) do
    if spec[key] ~= nil then
      opts[key] = spec[key]
    end
  end
  local mark_id
  M.call(function()
    mark_id = vim.api.nvim_buf_set_extmark(bufnr, ns, spec.row, spec.col, opts)
    track(bufnr, provider, mark_id)
  end)
  return mark_id
end

-- Replace all of a provider's decorations on one buffer in a single pass:
-- one namespace clear followed by the new extmarks. No buffer lines change.
--- Replace all of a provider's decorations on one buffer in a single pass.
--
-- Clears the provider's namespace, then writes the entries in order. No buffer
-- lines change. When scheduled from a fast event, no ids can be reported.
---@param bufnr bufnr Target buffer.
---@param provider string Provider id.
---@param entries table[] Array of decoration specs.
---@return number[] Extmark ids created for the entries.
---@throws Error when `entries` is not a table or an entry is invalid.
function M.apply(bufnr, provider, entries)
  check_buffer(bufnr)
  check_provider(provider)
  if type(entries) ~= 'table' then
    error('strdl.editor: entries must be an array of decoration specs', 2)
  end
  for _, entry in ipairs(entries) do
    check_spec(entry)
  end
  local ns = M.namespace(provider)
  local ids = {}
  M.call(function()
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    if tracked[bufnr] then
      tracked[bufnr][provider] = nil
    end
    for _, entry in ipairs(entries) do
      local opts = {}
      for _, key in ipairs(ALLOWED) do
        if entry[key] ~= nil then
          opts[key] = entry[key]
        end
      end
      local mark_id = vim.api.nvim_buf_set_extmark(bufnr, ns, entry.row, entry.col, opts)
      ids[#ids + 1] = mark_id
      track(bufnr, provider, mark_id)
    end
  end)
  return ids
end

--- Delete one tracked extmark from a provider's namespace.
---@param bufnr bufnr Buffer owning the mark.
---@param provider string Provider id.
---@param mark_id number Extmark id to delete.
---@return boolean Whether the extmark existed and was removed.
---@throws Error when `mark_id` is not a number.
function M.remove(bufnr, provider, mark_id)
  check_buffer(bufnr)
  check_provider(provider)
  if type(mark_id) ~= 'number' then
    error('strdl.editor: mark id must be a number', 2)
  end
  local ns = M.namespace(provider)
  local removed = false
  M.call(function()
    removed = vim.api.nvim_buf_del_extmark(bufnr, ns, mark_id)
    if tracked[bufnr] and tracked[bufnr][provider] then
      tracked[bufnr][provider][mark_id] = nil
    end
  end)
  return removed
end

--- Clear a provider's decorations on one buffer.
--
-- Removes every extmark in the provider's namespace for `bufnr` and forgets
-- the tracked ids. Buffer content is untouched.
---@param bufnr bufnr Target buffer.
---@param provider string Provider id.
---@return nil Nothing; the function acts through side effects.
function M.clear(bufnr, provider)
  check_buffer(bufnr)
  check_provider(provider)
  local ns = M.namespace(provider)
  M.call(function()
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    if tracked[bufnr] then
      tracked[bufnr][provider] = nil
    end
  end)
end

--- Clear a provider's decorations across all buffers.
---@param provider string Provider id.
---@return boolean `false` when the provider has no namespace, `true`
--   otherwise.
function M.clear_provider(provider)
  check_provider(provider)
  local ns = namespaces[provider]
  if not ns then
    return false
  end
  M.call(function()
    for bufnr, providers in pairs(tracked) do
      if providers[provider] then
        if vim.api.nvim_buf_is_valid(bufnr) then
          vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
        end
        providers[provider] = nil
      end
    end
  end)
  return true
end

--- Clear every tracked provider's decorations on one buffer.
---@param bufnr bufnr Buffer to clear.
---@return boolean `false` when `bufnr` is not a number or has no tracked
--   decorations, `true` otherwise.
function M.clear_buffer(bufnr)
  if type(bufnr) ~= 'number' then
    return false
  end
  local providers = tracked[bufnr]
  if not providers then
    return false
  end
  M.call(function()
    for provider in pairs(providers) do
      local ns = namespaces[provider]
      if ns and vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
      end
    end
    tracked[bufnr] = nil
  end)
  return true
end

--- Clear every tracked decoration on every buffer.
---@note Side effect: empties the tracking table; namespaces are kept.
---@return nil Nothing; the function acts through side effects.
function M.clear_all()
  for bufnr, providers in pairs(tracked) do
    for provider in pairs(providers) do
      local ns = namespaces[provider]
      if ns and vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
      end
    end
  end
  tracked = {}
end

--- Define a plugin-owned highlight group.
--
-- Creates `name` with `default = true` forced on and records it as owned so
-- `clear_highlights` can reset it later.
---@param name string Non-empty highlight group name.
---@param opts table Highlight definition options.
---@throws Error when `name` or `opts` is invalid.
---@return nil Nothing; the function acts through side effects.
function M.highlight(name, opts)
  if type(name) ~= 'string' or name == '' then
    error('strdl.editor: highlight name must be a non-empty string', 2)
  end
  if type(opts) ~= 'table' then
    error('strdl.editor: highlight opts must be a table', 2)
  end
  local definition = vim.tbl_extend('force', { default = true }, opts)
  vim.api.nvim_set_hl(0, name, definition)
  owned_highlights[name] = true
end

--- Reset every plugin-owned highlight group.
---@note Side effect: clears owned groups via `nvim_set_hl` and forgets them.
---@return nil Nothing; the function acts through side effects.
function M.clear_highlights()
  for name in pairs(owned_highlights) do
    vim.api.nvim_set_hl(0, name, {})
  end
  owned_highlights = {}
end

--- Reset all decoration state: marks, highlights, namespaces and tracking.
---@see strdl.editor.decorations.clear_all
---@return nil Nothing; the function acts through side effects.
function M.reset()
  M.clear_all()
  M.clear_highlights()
  namespaces = {}
  tracked = {}
end

return M
