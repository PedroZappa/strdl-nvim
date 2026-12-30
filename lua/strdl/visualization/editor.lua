--- Native inline-image bridge for per-source-range visual decorations.
--
-- Owns the `'visualization'` editor provider. It consumes `pattern_events`
-- batches from a runtime session, maps their `source_range` values through the
-- shared source map onto mini-notation `steps` spans and asks `strdl.editor`
-- to place native inline image decorations. This bridge never opens a visual
-- window, writes text or installs an ASCII/native renderer.
---@module 'strdl.visualization.editor'

local M = {}

local events = require('strdl.visualization.core.events')
local source_map = require('strdl.source_map')
local runtime = require('strdl.runtime')
local notify = require('strdl.notify')

local decoration_errors = 0
local decoration_warned = false

--- Record a provider decoration failure and warn once.
---@param err any Error raised by the visualization provider.
---@return nil Nothing; the error counter and notice are updated.
---@private
local function note_decoration_error(err)
  decoration_errors = decoration_errors + 1
  if not decoration_warned then
    decoration_warned = true
    notify.warn('strdl.nvim visualization decoration failed: ' .. tostring(err))
  end
end

M.PROVIDER = 'visualization'
M.HIGHLIGHT = 'StrdlVisualSource'
M.MAX_ENTRIES = 64

--- Editor provider surface used by this bridge.
---@class strdl.VisualizationProvider
---@field clear fun(self: strdl.VisualizationProvider, bufnr: integer): boolean?
---@field apply fun(self: strdl.VisualizationProvider, bufnr: integer, entries: table[]): boolean?
---@field unregister? fun(self: strdl.VisualizationProvider)

local STOP_STATES = { absent = true, stopped = true, disconnected = true, error = true }

-- Presentation surface: native inline images only. This bridge never
-- opens a visual window, writes text, or installs an ASCII/native renderer.
local state = {
  enabled = false,
  editor = nil,
  decorations = nil,
  editing = nil,
  source_map = source_map,
  provider = nil,
  session = nil,
  unsubscribe = nil,
  bufnr = nil,
  highlight = M.HIGHLIGHT,
  max_entries = M.MAX_ENTRIES,
  priority = nil,
  entries = {},
  dropped = 0,
  augroup = nil,
  setup_opts = nil,
}

--- Build a stable deduplication key for a decoration span.
--
-- Concatenates the four boundary coordinates so two events resolving to the
-- same mini-notation span produce one inline decoration.
---@param entry table Decoration with `row`, `col`, `end_row` and `end_col`.
---@return string Colon-separated boundary key.
---@private
local function entry_key(entry)
  return table.concat({
    tostring(entry.row), tostring(entry.col),
    tostring(entry.end_row), tostring(entry.end_col),
  }, ':')
end

-- Resolve an event range to the mini-notation span already used for editor
-- highlighting, so visual ranges reuse the same source data instead of
-- re-parsing the buffer for every event.
--- Find the mini-notation span that contains an event's source range.
--
-- Compares only `start_row`/`start_col`: an event must start inside a span to
-- reuse that span's source `steps` range for highlighting.
---@param spans table[] Source-map `steps` spans for the current buffer.
---@param range table Mapped event range with `start_row` and `start_col`.
---@return table|nil The containing span, or nil when none matches.
---@private
local function containing_span(spans, range)
  local row, col = range.start_row, range.start_col
  for _, span in ipairs(spans) do
    if row >= span.start_row and row <= span.end_row
      and (row > span.start_row or col >= span.start_col)
      and (row < span.end_row or col < span.end_col) then
      return span
    end
  end
  return nil
end

--- Build one native inline-image decoration spec for a source span.
--
-- Uses the configured highlight group and falls back to the decorations
-- module's overlay priority when no explicit priority was configured.
---@param span table Mini-notation `steps` span with start/end row and column.
---@return table Decoration spec accepted by `provider:apply`.
---@private
local function decoration(span)
  return {
    row = span.start_row,
    col = span.start_col,
    end_row = span.end_row,
    end_col = span.end_col,
    hl_group = state.highlight,
    priority = state.priority or state.decorations.PRIORITY.overlay,
  }
end

--- Clear tracked inline decorations and reset drop counters for a buffer.
--
-- Delegates to `provider:clear` when a valid buffer and provider exist; the
-- call is protected so a provider failure never propagates to the caller.
-- Tracked entries and the dropped count are reset regardless of provider
-- state.
---@param bufnr bufnr|nil Target buffer; defaults to the last anchored buffer.
---@return boolean Always `true`.
function M.clear(bufnr)
  local target = bufnr or state.bufnr
  if target and vim.api.nvim_buf_is_valid(target) and state.provider then
    pcall(function() state.provider:clear(target) end)
  end
  state.entries = {}
  state.dropped = 0
  return true
end

--- Unsubscribe from the session's pattern-event stream.
--
-- Calls the stored unsubscribe function under `pcall` and forgets the session,
-- so later helper events no longer reach `ingest`. Safe to call repeatedly.
---@return boolean Always `true`.
---@see strdl.visualization.editor.attach
function M.detach()
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  state.session = nil
  return true
end

--- Subscribe to a runtime session's `pattern_events` stream.
--
-- Detaches any previous subscription first. Only sessions exposing a
-- `subscribe_events` method are accepted. The callback ignores non-pattern
-- events and defers ingestion to Neovim's main loop when delivered from a
-- fast event context, because source-map lookups use buffer APIs.
---@param session table|nil Runtime session with `subscribe_events`.
---@return boolean `true` when subscribed, `false` for an invalid session.
---@see strdl.visualization.editor.detach
function M.attach(session)
  M.detach()
  if type(session) ~= 'table' or type(session.subscribe_events) ~= 'function' then
    return false
  end
  state.session = session
  state.unsubscribe = session:subscribe_events(function(event)
    if type(event) ~= 'table' or event.type ~= 'pattern_events' then
      return
    end
    local params = event.params
    -- Helper callbacks are fast events; source-map lookups need the main loop.
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(function() M.ingest(params) end)
    else
      M.ingest(params)
    end
  end)
  return true
end

-- Consumes a helper pattern_events batch. Source ranges are mapped through the
-- shared source map; no parsing, buffer mutation, or second highlight engine.
--- Convert one helper `pattern_events` batch into native inline decorations.
--
-- Resolves the source-map anchor for the current buffer, normalizes the batch,
-- maps each event's `source_range` to a mini-notation `steps` span and builds
-- at most `max_entries` unique decorations. Events without a matching span,
-- duplicates and overflow are counted as dropped. The result is applied to
-- the editor provider, or the buffer is cleared when no decoration survives.
-- Returns early when the bridge is disabled or unanchored. No buffer content
-- is mutated and no second parsing or highlight engine is used.
---@param batch table Helper `pattern_events` params containing raw events.
---@return number Count of decorations applied; 0 when disabled or unanchored.
function M.ingest(batch)
  if not state.enabled or not state.provider then
    return 0
  end
  local anchor = state.source_map.resolve({ bufnr = state.bufnr })
  if not anchor or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    M.clear()
    return 0
  end

  local normalized = events.normalize_batch(batch)
  local spans = type(state.editing.mini_spans) == 'function'
    and state.editing.mini_spans(anchor.bufnr) or {}
  local entries = {}
  local seen = {}
  local dropped = 0

  for _, event in ipairs(normalized.events) do
    if event.source_start and event.source_end then
      local range = state.source_map.event_range(anchor, {
        start = event.source_start, ['end'] = event.source_end,
      })
      local span = range and containing_span(spans, range)
      local spec = span and decoration(span) or nil
      if not spec then
        dropped = dropped + 1
      else
        local key = entry_key(spec)
        if seen[key] or #entries >= state.max_entries then
          dropped = dropped + 1
        else
          seen[key] = true
          entries[#entries + 1] = spec
        end
      end
    end
  end

  state.bufnr = anchor.bufnr
  state.entries = entries
  state.dropped = dropped
  local ok, err
  if #entries == 0 then
    ok, err = pcall(state.provider.clear, state.provider, anchor.bufnr)
  else
    ok, err = pcall(state.provider.apply, state.provider, anchor.bufnr, entries)
  end
  if not ok then
    note_decoration_error(err)
    return 0
  end
  return #entries
end

--- Register the autocmds that drive the editor bridge lifecycle.
--
-- Creates the `strdl_visualization_editor` augroup with three handlers:
-- `StrdlEvalPre` anchors or clears the source buffer, `StrdlStatusChanged`
-- attaches on `'ready'` and clears/detaches on stopped states, and
-- `VimLeavePre` shuts the bridge down. Replaces any prior group with the same
-- name so setup is idempotent.
---@note Mutates Neovim autocmd state.
---@private
---@return nil Nothing; the function acts through side effects.
local function install_autocmds()
  state.augroup = vim.api.nvim_create_augroup('strdl_visualization_editor', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlEvalPre',
    callback = function(args)
      local data = args.data or {}
      if type(data.bufnr) == 'number' and vim.api.nvim_buf_is_valid(data.bufnr) then
        state.bufnr = data.bufnr
      else
        M.clear()
      end
    end,
    desc = 'strdl.nvim visualization source anchor',
  })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlStatusChanged',
    callback = function(args)
      local data = args.data or {}
      if STOP_STATES[data.state] then
        M.clear()
        M.detach()
      elseif data.state == 'ready' then
        M.attach(runtime.instance())
      end
    end,
    desc = 'strdl.nvim visualization source lifecycle',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function() M.shutdown() end,
    desc = 'strdl.nvim visualization source cleanup',
  })
end

--- Initialise or reconfigure the native inline-image bridge.
--
-- Tears down any active bridge first, then registers the `'visualization'`
-- provider with the editor when `enable` is true. Editor, decorations,
-- editing, source-map and session collaborators may be injected for testing;
-- otherwise they resolve from the plugin defaults. Defines the configured
-- highlight group, installs lifecycle autocmds and attaches to the session.
-- Options are retained so `set_enabled` can restore the bridge after a
-- runtime toggle.
---@param opts table|nil Setup options: `enable`, `editor`, `decorations`,
--   `editing`, `source_map`, `highlight`, `max_entries`, `priority`, `session`.
---@return boolean `true` when the bridge is active, `false` otherwise.
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  -- Preserve the configured editor provider and decorations across a runtime
  -- toggle so :StrdlVisual on can restore this bridge as well.
  state.setup_opts = opts
  M.shutdown()
  if opts.enable ~= true then
    return false
  end
  local editor = opts.editor or require('strdl.editor')
  if type(editor) ~= 'table' or type(editor.register_provider) ~= 'function' then
    return false
  end
  if type(editor.is_enabled) == 'function' and editor.is_enabled() ~= true then
    return false
  end
  state.editor = editor
  state.decorations = opts.decorations or editor.decorations or require('strdl.editor.decorations')
  state.editing = opts.editing or editor.editing or require('strdl.editor.editing')
  state.source_map = opts.source_map or source_map
  state.highlight = type(opts.highlight) == 'string' and opts.highlight or M.HIGHLIGHT
  state.max_entries = math.max(1, math.floor(tonumber(opts.max_entries) or M.MAX_ENTRIES))
  state.priority = tonumber(opts.priority) or nil
  local registered = editor.register_provider(M.PROVIDER) ---@type strdl.VisualizationProvider|nil
  state.provider = registered
  if type(state.provider) ~= 'table' then
    return false
  end
  if type(state.decorations.highlight) == 'function' then
    pcall(function()
      state.decorations.highlight(state.highlight, { link = 'Search', default = true })
    end)
  end
  state.enabled = true
  install_autocmds()
  M.attach(opts.session or runtime.instance())
  return true
end

--- Enable or disable the native inline-image bridge.
--
-- Disabling delegates to `shutdown`. Enabling reuses the retained setup
-- options with `enable = true` and refreshes the session from the runtime
-- before calling `setup`, so a runtime toggle can restore the bridge.
---@param enabled boolean True to enable; any other value disables.
---@return boolean The resulting active state.
function M.set_enabled(enabled)
  if enabled ~= true then
    return M.shutdown()
  end
  local opts = state.setup_opts or {}
  opts.enable = true
  local session = runtime.instance()
  if session then
    opts.session = session
  end
  return M.setup(opts)
end

--- Report the current state of the editor bridge.
--
-- Read-only snapshot of the enabled flag, provider name, anchored buffer,
-- decoration and drop counts, highlight group and subscription state.
---@return table<string,any> Bridge status fields.
function M.status()
  return {
    enable = state.enabled,
    provider = state.provider and M.PROVIDER or nil,
    bufnr = state.bufnr,
    entries = #state.entries,
    dropped = state.dropped,
    errors = decoration_errors,
    highlight = state.highlight,
    attached = state.unsubscribe ~= nil,
  }
end

--- Tear down the editor bridge and release its resources.
--
-- Deletes the autocmd group, detaches from the session, clears decorations,
-- unregisters the provider and resets all tracked state. Each Neovim or
-- provider call is protected so cleanup continues after partial failures.
---@return boolean Always `true`.
function M.shutdown()
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  M.detach()
  M.clear()
  if state.provider and type(state.provider.unregister) == 'function' then
    pcall(function() state.provider:unregister() end)
  end
  state.provider = nil
  state.editor = nil
  state.enabled = false
  state.bufnr = nil
  return true
end

return M
