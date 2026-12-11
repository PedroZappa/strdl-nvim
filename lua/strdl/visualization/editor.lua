local M = {}

local events = require('strdl.visualization.core.events')
local source_map = require('strdl.source_map')
local runtime = require('strdl.runtime')

M.PROVIDER = 'visualization'
M.HIGHLIGHT = 'StrdlVisualSource'
M.MAX_ENTRIES = 64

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

local function entry_key(entry)
  return table.concat({
    tostring(entry.row), tostring(entry.col),
    tostring(entry.end_row), tostring(entry.end_col),
  }, ':')
end

-- Resolve an event range to the mini-notation span already used for editor
-- highlighting, so visual ranges reuse the same source data instead of
-- re-parsing the buffer for every event.
local function containing_span(spans, range)
  for _, span in ipairs(spans) do
    if span.start_row == range.start_row and range.start_col >= span.start_col
      and range.start_col < span.end_col then
      return span
    end
  end
  return nil
end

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

function M.clear(bufnr)
  local target = bufnr or state.bufnr
  if target and vim.api.nvim_buf_is_valid(target) and state.provider then
    pcall(function() state.provider:clear(target) end)
  end
  state.entries = {}
  state.dropped = 0
  return true
end

function M.detach()
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  state.session = nil
  return true
end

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
  if #entries == 0 then
    pcall(function() state.provider:clear(anchor.bufnr) end)
  else
    pcall(function() state.provider:apply(anchor.bufnr, entries) end)
  end
  return #entries
end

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
  state.provider = editor.register_provider(M.PROVIDER)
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

function M.status()
  return {
    enable = state.enabled,
    provider = state.provider and M.PROVIDER or nil,
    bufnr = state.bufnr,
    entries = #state.entries,
    dropped = state.dropped,
    highlight = state.highlight,
    attached = state.unsubscribe ~= nil,
  }
end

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
