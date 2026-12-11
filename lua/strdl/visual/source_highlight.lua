local M = {}

-- Editor-side counterpart of the Strudel REPL's source highlight: fill the
-- mini-notation token that is actually sounding in the hap's colour. This is
-- an editor decoration, not a visual widget: it never writes buffer text, opens
-- a window, or depends on the Editor Engine being enabled (see ADR-0045).

local events = require('strdl.visualization.core.events')
local runtime = require('strdl.runtime')
local source_map = require('strdl.source_map')
local decorations = require('strdl.editor.decorations')

M.PROVIDER = 'strdl_source_highlight'
M.HIGHLIGHT = 'StrdlVisualSource'
M.MAX_ENTRIES = 64

local MAX_COLOR_GROUPS = 32
local MAX_COLOR_LENGTH = 32
local DEFAULT_BG = '#555555'
local STOP_STATES = { absent = true, stopped = true, disconnected = true, error = true }

local state = {
  enabled = false,
  session = nil,
  unsubscribe = nil,
  augroup = nil,
  bufnr = nil,
  highlight = M.HIGHLIGHT,
  max_entries = M.MAX_ENTRIES,
  entries = {},
  dropped = 0,
  groups = {},
  group_count = 0,
  setup_opts = nil,
  decorations = decorations,
  source_map = source_map,
}

local function entry_key(entry)
  return table.concat({
    tostring(entry.row), tostring(entry.col),
    tostring(entry.end_row), tostring(entry.end_col),
  }, ':')
end

local function valid_color(value)
  if type(value) ~= 'string' or value == '' or #value > MAX_COLOR_LENGTH then
    return nil
  end
  if value:match('^#[0-9a-fA-F]+$') or value:match('^[%a]+$') then
    return value
  end
  return nil
end

-- A solid background in the hap's colour fills the sounding token like the
-- REPL's highlighted element. Invert the text from the background brightness so
-- the token stays readable; a configured default covers colourless haps.
-- Groups are bounded and created once per distinct colour.
local function foreground_for(color)
  local rgb
  local hex = color:match('^#(%x+)$')
  if hex then
    if #hex == 3 then
      hex = hex:gsub('%x', function(c) return c .. c end)
    end
    if #hex == 6 then
      rgb = tonumber(hex, 16)
    end
  elseif type(vim.api.nvim_get_color_by_name) == 'function' then
    rgb = vim.api.nvim_get_color_by_name(color)
  end
  if not rgb or rgb < 0 then
    return '#ffffff'
  end
  local function channel(value)
    local srgb = value / 255
    if srgb <= 0.03928 then
      return srgb / 12.92
    end
    return ((srgb + 0.055) / 1.055) ^ 2.4
  end
  local r = channel(math.floor(rgb / 0x10000))
  local g = channel(math.floor(rgb / 0x100) % 0x100)
  local b = channel(rgb % 0x100)
  -- 0.179 is where white and black text have equal contrast; above it the
  -- background is light enough for dark text.
  if 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.179 then
    return '#000000'
  end
  return '#ffffff'
end

local function group_for(color)
  local name = state.highlight
  local chosen = valid_color(color)
  if not chosen or state.group_count >= MAX_COLOR_GROUPS then
    return name
  end
  local key = chosen
  if not state.groups[key] then
    local suffix = chosen:gsub('[^%w]', '')
    local candidate = state.highlight .. '_' .. suffix:sub(1, 24)
    local ok = pcall(vim.api.nvim_set_hl, 0, candidate, {
      bg = chosen, fg = foreground_for(chosen), bold = true,
    })
    if not ok then
      return name
    end
    state.groups[key] = candidate
    state.group_count = state.group_count + 1
  end
  return state.groups[key]
end

local function ensure_default_group()
  pcall(vim.api.nvim_set_hl, 0, state.highlight, {
    bg = DEFAULT_BG, fg = foreground_for(DEFAULT_BG), bold = true, default = true,
  })
end

function M.clear(bufnr)
  local target = bufnr or state.bufnr
  if target and vim.api.nvim_buf_is_valid(target) then
    pcall(function() state.decorations.clear(target, M.PROVIDER) end)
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
    -- Helper callbacks are fast events: source_map resolves buffer lines there,
    -- which Neovim forbids. Defer the decoration work to the main loop.
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(function() M.ingest(params) end)
    else
      M.ingest(params)
    end
  end)
  return true
end

local function in_buffer(range)
  if type(range) ~= 'table' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return false
  end
  if range.start_row ~= range.end_row then
    return false
  end
  local line = vim.api.nvim_buf_get_lines(state.bufnr, range.start_row, range.start_row + 1, false)[1]
  if type(line) ~= 'string' then
    return false
  end
  return range.start_col >= 0 and range.end_col > range.start_col and range.end_col <= #line
end

-- Filters a helper batch down to the tokens sounding right now. The helper
-- supplies precise per-note source ranges and an `active` flag, so no guessing
-- or whole-string snapping is needed. Ties choose the earliest onset, like the
-- REPL's smallest-whole.begin rule.
function M.ingest(batch)
  if not state.enabled then
    return 0
  end
  local anchor = state.source_map.resolve({ bufnr = state.bufnr })
  if not anchor or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    M.clear()
    return 0
  end
  state.bufnr = anchor.bufnr

  local normalized = events.normalize_batch(batch)
  local by_key = {}
  local dropped = 0
  for _, event in ipairs(normalized.events) do
    if event.active ~= true then
      -- Not sounding: the REPL does not highlight it.
    elseif not event.source_start or not event.source_end then
      dropped = dropped + 1
    else
      local range = state.source_map.event_range(anchor, {
        start = event.source_start, ['end'] = event.source_end,
      })
      if not in_buffer(range) then
        dropped = dropped + 1
      else
        local spec = {
          row = range.start_row,
          col = range.start_col,
          end_row = range.end_row,
          end_col = range.end_col,
          hl_group = group_for(event.color),
          priority = state.decorations.PRIORITY and state.decorations.PRIORITY.overlay or nil,
        }
        local key = entry_key(spec)
        local previous = by_key[key]
        if not previous or event.onset < previous.onset then
          by_key[key] = { spec = spec, onset = event.onset }
        end
      end
    end
  end

  local entries = {}
  for _, item in pairs(by_key) do
    if #entries >= state.max_entries then
      dropped = dropped + 1
    else
      entries[#entries + 1] = item.spec
    end
  end
  state.entries = entries
  state.dropped = dropped
  if #entries == 0 then
    pcall(function() state.decorations.clear(anchor.bufnr, M.PROVIDER) end)
  else
    pcall(function() state.decorations.apply(anchor.bufnr, M.PROVIDER, entries) end)
  end
  return #entries
end

local function install_autocmds()
  state.augroup = vim.api.nvim_create_augroup('strdl_source_highlight', { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlEvalPre',
    callback = function(args)
      local data = args.data or {}
      if type(data.bufnr) == 'number' and vim.api.nvim_buf_is_valid(data.bufnr) then
        state.bufnr = data.bufnr
      end
    end,
    desc = 'strdl.nvim source highlight anchor',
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
    desc = 'strdl.nvim source highlight lifecycle',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function() M.shutdown() end,
    desc = 'strdl.nvim source highlight cleanup',
  })
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.setup_opts = opts
  M.shutdown()
  if opts.enable ~= true then
    return false
  end
  state.decorations = opts.decorations or decorations
  state.source_map = opts.source_map or source_map
  state.highlight = type(opts.highlight) == 'string' and opts.highlight or M.HIGHLIGHT
  state.max_entries = math.max(1, math.floor(tonumber(opts.max_entries) or M.MAX_ENTRIES))
  ensure_default_group()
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
    provider = state.enabled and M.PROVIDER or nil,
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
  state.provider = nil
  state.enabled = false
  state.bufnr = nil
  return true
end

return M
