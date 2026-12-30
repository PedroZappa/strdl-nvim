--- Editor-side highlighting of the sounding mini-notation token.
--
-- Fills the token that is actually sounding with the hap's colour, mirroring
-- the Strudel REPL. Source tokens are editor decorations only: never buffer
-- text edits or visual widgets, and no Editor Engine dependency (ADR-0045).
-- Active notes come from `pattern_events` ranges resolved through
-- `strdl.source_map` and are applied via `strdl.editor.decorations`. The
-- optional arrange section HUD lives in `strdl.visual.section_float`.
---@module 'strdl.visual.source_highlight'

local M = {}

-- Editor-side counterpart of the Strudel REPL's source highlight: fill the
-- mini-notation token that is actually sounding in the hap's colour. This is
-- an editor decoration, not a visual widget: it never writes buffer text or
-- depends on the Editor Engine being enabled (see ADR-0045). Arrange section
-- announcements use a separate anchored HUD float (ADR-0088).

local events = require('strdl.visualization.core.events')
local runtime = require('strdl.runtime')
local source_map = require('strdl.source_map')
local decorations = require('strdl.editor.decorations')
local current_token = require('strdl.visual.current_token')
local scheduler = require('strdl.visualization.core.scheduler')
local notify = require('strdl.notify')
local section_float = require('strdl.visual.section_float')

local decoration_errors = 0
local decoration_warned = false
local arrange_cache = {}

--- Record a decoration apply/clear failure and warn once.
---@param err any Error raised by the decoration backend.
---@return nil Nothing; the error counter and notice are updated.
---@private
local function note_decoration_error(err)
  decoration_errors = decoration_errors + 1
  if not decoration_warned then
    decoration_warned = true
    notify.warn('strdl.nvim source highlight decoration failed: ' .. tostring(err))
  end
end

M.PROVIDER = 'strdl_source_highlight'
M.HIGHLIGHT = 'StrdlVisualSource'
M.ARRANGE_HIGHLIGHT = 'StrdlVisualArrange'
M.MAX_ENTRIES = 256
M.FPS = 30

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
  arrange_highlight = M.ARRANGE_HIGHLIGHT,
  arrange_announce = 'both',
  arrange_section = nil,
  arrange_index = nil,
  arrange_notified_at = nil,
  scaffold = require('strdl.scaffold'),
  max_entries = M.MAX_ENTRIES,
  entries = {},
  dropped = 0,
  groups = {},
  group_count = 0,
  setup_opts = nil,
  decorations = decorations,
  source_map = source_map,
  section_float = section_float,
  fps = 30,
  now = nil,
  set_timer = nil,
  clear_timer = nil,
  fast_event = nil,
  scheduler = nil,
  cached_events = {},
  batch_phase = nil,
  batch_time = nil,
  batch_at = nil,
  playhead = nil,
  playhead_at = nil,
  last_cycle = nil,
  cps = 0.5,
}

--- Return the source ranges to decorate for one sounding event.
---
--- The mini-notation token and the voice/synth binding carry separate ranges
--- from the helper; either one alone is enough to light its own extmark.
---@param event table Normalized pattern event.
---@return table[] Ranges with `start` and `end` offsets.
---@private
local function event_ranges(event)
  local ranges = {}
  if event.source_start and event.source_end then
    ranges[#ranges + 1] = { start = event.source_start, ['end'] = event.source_end }
  end
  if event.voice_start and event.voice_end then
    ranges[#ranges + 1] = { start = event.voice_start, ['end'] = event.voice_end }
  end
  return ranges
end

--- Build a deduplication key for a decoration entry.
---@param entry table Entry with `row`, `col`, `end_row` and `end_col`.
---@return string Colon-joined four-coordinate key.
---@private
local function entry_key(entry)
  return table.concat({
    tostring(entry.row), tostring(entry.col),
    tostring(entry.end_row), tostring(entry.end_col),
  }, ':')
end

--- Validate a colour string from a helper event.
--
-- Accepts hex (`#rgb`/`#rrggbb`) and plain alphabetic colour names up to 32
-- characters; rejects empty, overlong and malformed values.
---@param value any Candidate colour.
---@return string|nil The accepted colour, or nil when invalid.
---@private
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
--- Pick black or white text for a solid highlight background.
--
-- Expands 3-digit hex, resolves named colours through `nvim_get_color_by_name`,
-- computes relative luminance and chooses the contrasting foreground. Falls
-- back to white for an unresolvable colour.
---@param color string Hex or named background colour.
---@return string '#000000' on light backgrounds, '#ffffff' otherwise.
---@private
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
  --- Convert an 8-bit colour channel to linear sRGB.
  --
  -- Helper used by `foreground_for` for the luminance calculation.
  ---@param value number Channel value in 0-255.
  ---@return number Linearised channel value.
  ---@private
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

--- Resolve or create the highlight group for a hap colour.
--
-- Reuses a group already created for the same colour; creates a new, bounded
-- `state.highlight`-prefixed group once per distinct colour. Falls back to the
-- default group on invalid colours or when the 32-group cap is reached.
---@param color string|nil Hap colour.
---@return string Highlight group name safe for a decoration.
---@note Side effect: may define a global highlight group via `nvim_set_hl`.
---@private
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

--- Define the fallback highlight group when it is not already set.
--
-- Uses `DEFAULT_BG` with a contrasting foreground and `default = true`, so a
-- user's own `StrdlVisualSource` highlight takes precedence.
---@note Side effect: defines the global `state.highlight` group.
---@private
---@return nil Nothing; the function acts through side effects.
local function ensure_default_group()
  pcall(vim.api.nvim_set_hl, 0, state.highlight, {
    bg = DEFAULT_BG, fg = foreground_for(DEFAULT_BG), bold = true, default = true,
  })
  pcall(vim.api.nvim_set_hl, 0, state.arrange_highlight, {
    bg = '#3f5f8f', fg = '#f2f5ff', bold = true, default = true,
  })
end

--- Clear source-highlight decorations and cached timing state.
--
-- Always stops the scheduler and drops cached events and playhead state, so a
-- stale mark cannot be reapplied. Clears the given buffer and the tracked one
-- when they differ. Safe on invalid buffers.
---@param bufnr bufnr|nil Buffer to clear; defaults to the tracked buffer.
---@return boolean Always true.
---@note Side effect: removes decorations; mutates cached state, entries and dropped.
function M.clear(bufnr)
  if state.scheduler then
    scheduler.stop(state.scheduler)
    state.scheduler = nil
  end
  state.cached_events = {}
  state.batch_at = nil
  state.playhead = nil
  state.playhead_at = nil
  arrange_cache = {}

  local target = bufnr or state.bufnr
  if target and vim.api.nvim_buf_is_valid(target) then
    pcall(function() state.decorations.clear(target, M.PROVIDER) end)
  end
  if bufnr and bufnr ~= state.bufnr and state.bufnr
    and vim.api.nvim_buf_is_valid(state.bufnr) then
    pcall(function() state.decorations.clear(state.bufnr, M.PROVIDER) end)
  end
  state.entries = {}
  state.dropped = 0
  return true
end

--- Unsubscribe from the runtime session.
---@return boolean Always true.
---@note Side effect: calls the stored unsubscribe callback and clears it.
function M.detach()
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  state.session = nil
  return true
end

--- Subscribe to a session's `pattern_events` stream.
--
-- Detaches first, then subscribes and routes `pattern_events` to `ingest`.
-- Helper callbacks can be fast events, so ingestion is deferred to the main
-- loop when needed. Non-conforming sessions are ignored.
---@param session table|nil Session exposing `subscribe_events`.
---@return boolean True when a subscription was established.
---@see strdl.visual.source_highlight.ingest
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

--- Validate a helper source range against the current buffer line.
--
-- Requires a valid tracked buffer, a single-row range and columns within that
-- line. Used to reject stale or malformed ranges.
---@param range table|nil Range with `start_row`, `end_row`, `start_col` and
--   `end_col`.
---@return boolean True when the range can be decorated.
---@private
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
--- Apply one set of decoration specs, skipping an unchanged set.
--
-- Compares the resolved specs with the last applied set so a token that keeps
-- sounding is not cleared and recreated between updates. Empty sets still
-- clear the provider namespace.
---@param entries table[] Decoration specs to apply.
---@return number Number of entries in the set.
---@private
local function apply_entries(entries)
  local unchanged = #entries > 0 and #entries == #state.entries
  if unchanged then
    for index, spec in ipairs(entries) do
      for _, key in ipairs({ 'row', 'col', 'end_row', 'end_col', 'hl_group',
        'priority' }) do
        if spec[key] ~= state.entries[index][key] then
          unchanged = false
          break
        end
      end
      if not unchanged then break end
    end
  end
  state.entries = entries
  if not unchanged then
    local ok, err
    if #entries == 0 then
      ok, err = pcall(state.decorations.clear, state.bufnr, M.PROVIDER)
    else
      ok, err = pcall(state.decorations.apply, state.bufnr, M.PROVIDER, entries)
    end
    if not ok then
      note_decoration_error(err)
      return 0
    end
  end
  return #entries
end

--- Resolve `arrange(...)` entries for the tracked buffer, cached by changedtick.
---@return table[]|nil Ordered section entries with zero-based `row` fields.
---@private
local function arrange_entries()
  if type(state.bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(state.bufnr) then
    return nil
  end
  local tick = vim.api.nvim_buf_get_changedtick(state.bufnr)
  if arrange_cache.bufnr == state.bufnr and arrange_cache.tick == tick then
    return arrange_cache.entries
  end
  local entries = type(state.scaffold) == 'table'
    and type(state.scaffold.arrange_sections) == 'function'
    and state.scaffold.arrange_sections(state.bufnr) or nil
  arrange_cache = { bufnr = state.bufnr, tick = tick, entries = entries }
  return entries
end

--- Resolve the active `arrange(...)` entry for one global cycle position.
---
--- Wraps the playhead modulo the timeline length so looping sets keep the
--- section highlight visible after the last section.
---@param cycle number|nil Global cycle position from the helper playhead.
---@return table|nil Active entry `{ cycles, name, start, row, name_col }`.
---@return number|nil One-based index of the active entry in the timeline.
---@private
local function active_arrange_entry(cycle)
  if type(cycle) ~= 'number' or cycle ~= cycle then
    return nil
  end
  local entries = arrange_entries()
  if not entries or #entries == 0 then
    return nil
  end
  local total = entries[#entries].start + entries[#entries].cycles
  if total <= 0 then
    return nil
  end
  local at = math.floor(cycle) % total
  for index, entry in ipairs(entries) do
    if at >= entry.start and at < entry.start + entry.cycles then
      return entry, index
    end
  end
  return nil
end

--- Build the decoration for the active `arrange(...)` section name.
---
--- Only the section name token inside `[cycles, name]` gets a range extmark;
--- the section HUD float carries the announced name (ADR-0088).
---@param cycle number|nil Global cycle position from the helper playhead.
---@return table|nil Decoration spec, or nil when no arrange timeline is active.
---@private
local function arrange_spec(cycle)
  local entry = active_arrange_entry(cycle)
  if not entry then
    return nil
  end
  local line = vim.api.nvim_buf_get_lines(state.bufnr, entry.row, entry.row + 1, false)[1]
  local col = entry.name_col
  if type(line) ~= 'string' or type(col) ~= 'number'
    or line:sub(col + 1, col + #entry.name) ~= entry.name then
    return nil
  end
  return {
    row = entry.row,
    col = col,
    end_row = entry.row,
    end_col = col + #entry.name,
    hl_group = state.arrange_highlight,
    priority = state.decorations.PRIORITY
      and state.decorations.PRIORITY.overlay or nil,
  }
end

--- Announce the active arrange section on forward transitions.
---
--- Exposes `vim.b.strdl_arrange_section` for statuslines on every frame, and
--- drives the anchored section HUD when `arrange_announce` includes `'float'`
--- (or its legacy `'virt_text'` alias). The optional notice fires only on a
--- forward step to the next adjacent section, never on the first observed
--- section, loop wrap-around (`outro` → `intro`) or seeks/jumps, and is
--- rate-limited to one notice per 500 ms. Notices use `replace = true` so
--- notification plugins do not stack them in history.
---@param cycle number|nil Global cycle position from the helper playhead.
---@param now number|nil Millisecond clock used to throttle notices.
---@return nil Nothing; updates buffer state, HUD and optional notice.
---@private
local function announce_section(cycle, now)
  local entry, index = active_arrange_entry(cycle)
  local name = entry and entry.name or nil
  if entry and vim.api.nvim_buf_is_valid(state.bufnr) then
    pcall(vim.api.nvim_buf_set_var, state.bufnr, 'strdl_arrange_section', name)
  end
  local previous = state.arrange_section
  local previous_index = state.arrange_index
  state.arrange_section = name
  state.arrange_index = index
  local floating = state.arrange_announce == 'float'
    or state.arrange_announce == 'virt_text'
    or state.arrange_announce == 'both'
  if floating and entry and vim.api.nvim_buf_is_valid(state.bufnr) then
    local entries = arrange_entries() or {}
    state.section_float.update(state.bufnr, {
      name = entry.name,
      cycles = entry.cycles,
      cycle_in_section = math.floor(cycle or entry.start)
        - entry.start + 1,
      index = index,
      total = #entries,
    })
  else
    state.section_float.close()
  end
  local notifying = state.arrange_announce == 'notify'
    or state.arrange_announce == 'both'
  local forward = previous and index and previous_index
    and index == previous_index + 1
  local cooled = type(now) ~= 'number'
    or type(state.arrange_notified_at) ~= 'number'
    or now - state.arrange_notified_at >= 500
  if notifying and entry and forward and cooled then
    state.arrange_notified_at = now
    notify.safe('arrange → ' .. name .. ' (' .. entry.cycles .. ' cycles)',
      vim.log.levels.INFO, { title = 'strdl.nvim', replace = true })
  end
end

--- Append the active arrange-line decoration, reserving one entry slot for it.
---@param entries table[] Decoration specs collected for this frame.
---@param cycle number|nil Global cycle position.
---@param now number|nil Millisecond clock used to throttle notices.
---@return table[] Entries including the arrange highlight when available.
---@private
local function append_arrange(entries, cycle, now)
  announce_section(cycle, now)
  local spec = arrange_spec(cycle)
  if spec then
    if #entries >= state.max_entries then
      entries[state.max_entries] = spec
    else
      entries[#entries + 1] = spec
    end
  end
  return entries
end

--- Start the bounded current-token update loop for timed batches.
---@private
---@return nil Nothing; the function acts through side effects.
local function start_scheduler()
  if state.scheduler then return end
  state.scheduler = scheduler.new({
    interval = math.max(1, math.floor(1000 / state.fps)),
    now = state.now,
    set_timer = state.set_timer,
    clear_timer = state.clear_timer,
    in_fast_event = state.fast_event,
    on_frame = function(now_ms) M.tick(now_ms) end,
  })
  scheduler.start(state.scheduler)
end

--- Apply one decoration for the token sounding at the interpolated playhead.
--
-- Also marks the active `arrange(...)` section line with `StrdlVisualArrange`.
-- Uses the cached full event batch, so a 30 fps update loop can follow notes
-- shorter than the 12 fps event poll without any extra protocol traffic. The
-- playhead is absolute in cycles and advances at a smoothed cycle rate; it is
-- never rebased to a batch's relative phase, which used to make the mark jump.
---@param now number|nil Millisecond clock; defaults to the injected clock.
---@return number Number of decorations applied (one per simultaneous token).
function M.tick(now)
  if not state.enabled or #state.cached_events == 0 then return 0 end
  if type(now) ~= 'number' then now = state.now() end
  if type(state.playhead) ~= 'number' then return 0 end
  local delta = state.playhead_at and now > state.playhead_at
    and (now - state.playhead_at) / 1000 or 0
  if delta > 0 and delta < 1 then
    state.playhead = state.playhead + delta * state.cps
  end
  state.playhead_at = now
  local chosen = current_token.select_all_at(state.cached_events, state.playhead)
  local entries = {}
  local seen = {}
  local dropped = 0
  local anchor = state.source_map.resolve({ bufnr = state.bufnr })
  if anchor and vim.api.nvim_buf_is_valid(anchor.bufnr) then
    state.bufnr = anchor.bufnr
    for _, event in ipairs(chosen) do
      for _, source_range in ipairs(event_ranges(event)) do
        local range = state.source_map.event_range(anchor, source_range)
        if not range or not in_buffer(range) then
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
          if seen[key] or #entries >= state.max_entries then
            dropped = dropped + 1
          else
            seen[key] = true
            entries[#entries + 1] = spec
          end
        end
      end
    end
  end
  state.dropped = dropped
  return apply_entries(append_arrange(entries, state.playhead, now))
end

--- Apply a batch of pattern events as source decorations.
--
-- Filters to active notes with resolvable ranges, maps each to the sounding
-- mini-notation token through `source_map`, chooses the earliest onset on ties
-- and caps entries at `max_entries`. Replaces the provider's decorations in the
-- resolved buffer, clearing them when nothing is active. An empty batch clears
-- the cached event/playhead state as well, so the tick loop cannot reapply a
-- stale mark between polls; a playhead stranded outside a new event window is
-- rebased. An identical set of entries is not reapplied, so a token that keeps
-- sounding does not flicker between polls.
---@param batch table Batch of pattern events from the helper.
---@return number Number of decoration entries applied.
---@note Side effect: applies or clears decorations; mutates tracked entries
--   and the dropped counter.
function M.ingest(batch)
  if not state.enabled then
    return 0
  end
  local normalized = events.normalize_batch(batch)
  if type(normalized.time) == 'number' then
    state.last_cycle = normalized.time
  end
  if normalized.playing == false then
    M.clear()
    return 0
  end
  if type(normalized.phase) == 'number' and type(normalized.time) == 'number'
    and #normalized.events > 0 then
    local now = state.now()
    if type(state.playhead) == 'number' and state.batch_time and state.batch_at
      and now > state.batch_at then
      local measured = (normalized.time - state.batch_time) / ((now - state.batch_at) / 1000)
      if measured > 0.1 and measured < 4 then
        state.cps = state.cps * 0.8 + measured * 0.2
      end
      local correction = normalized.time - state.playhead
      if math.abs(correction) < 2 then
        state.playhead = state.playhead + correction * 0.25
      end
    else
      state.playhead = normalized.time
    end
    -- A sparse batch can leave the playhead outside the new event window; the
    -- <2 correction guard above cannot recover from that. Rebase explicitly so
    -- the cached events and the interpolated playhead stay consistent.
    local min_begin, max_end
    for _, item in ipairs(normalized.events) do
      if type(item.begin) == 'number' then
        local finish = type(item['end']) == 'number' and item['end'] or item.begin
        min_begin = min_begin and math.min(min_begin, item.begin) or item.begin
        max_end = max_end and math.max(max_end, finish) or finish
      end
    end
    if min_begin and type(state.playhead) == 'number'
      and (state.playhead < min_begin or state.playhead > max_end) then
      state.playhead = normalized.time
    end
    state.cached_events = normalized.events
    state.batch_time = normalized.time
    state.batch_at = now
    state.playhead_at = now
    start_scheduler()
    return M.tick(now)
  end
  -- With no usable events there is nothing to interpolate. Clear the cached
  -- batch and stop the scheduler as M.clear does, otherwise tick re-applies
  -- stale marks between empty batches and the highlight flickers.
  if #normalized.events == 0 then
    M.clear()
    if type(normalized.time) == 'number' then
      local anchor = state.source_map.resolve({ bufnr = state.bufnr })
      if anchor and vim.api.nvim_buf_is_valid(anchor.bufnr) then
        state.bufnr = anchor.bufnr
      end
      return apply_entries(append_arrange({}, normalized.time, state.now()))
    end
    return 0
  end
  local anchor = state.source_map.resolve({ bufnr = state.bufnr })
  if not anchor or not vim.api.nvim_buf_is_valid(anchor.bufnr) then
    M.clear()
    return 0
  end
  state.bufnr = anchor.bufnr

  local by_key = {}
  local dropped = 0
  for _, event in ipairs(normalized.events) do
    if event.active ~= true then
      -- Not sounding: the REPL does not highlight it.
    else
      local ranges = event_ranges(event)
      if #ranges == 0 then
        dropped = dropped + 1
      end
      -- Highlight the sounding voice/synth binding too, like the Strudel REPL.
      for _, source_range in ipairs(ranges) do
        local range = state.source_map.event_range(anchor, source_range)
        if not in_buffer(range) then
          dropped = dropped + 1
        else
          local resolved = range or {}
          local spec = {
            row = resolved.start_row,
            col = resolved.start_col,
            end_row = resolved.end_row,
            end_col = resolved.end_col,
            hl_group = group_for(event.color),
            priority = state.decorations.PRIORITY
              and state.decorations.PRIORITY.overlay or nil,
          }
          local key = entry_key(spec)
          local previous = by_key[key]
          if not previous or event.onset < previous.onset then
            by_key[key] = { spec = spec, onset = event.onset }
          end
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
  state.dropped = dropped
  return apply_entries(append_arrange(entries, normalized.time, now))
end

--- Drop cached note/voice marks after an edit or re-evaluation.
---
--- Pattern event offsets belong to the evaluated text; resolving them against
--- edited lines puts extmarks on the wrong tokens until the next helper poll.
--- Cached events and the tick scheduler are stopped immediately, while the
--- arrange section-name mark is recomputed from the current buffer.
---@private
---@return nil Nothing; clears and reapplies arrange decorations.
local function invalidate_stale()
  local cycle = state.last_cycle or state.playhead
  M.clear()
  if cycle then
    apply_entries(append_arrange({}, cycle, state.now()))
  end
end

--- Install lifecycle autocmds for source highlighting.
--
-- Watches `StrdlEvalPre` to record the evaluated buffer, `StrdlStatusChanged`
-- to attach on ready and clear/detach on stop states, and `VimLeavePre` for
-- cleanup. Idempotent through a cleared augroup.
---@note Side effect: creates the `strdl_source_highlight` augroup.
---@private
---@return nil Nothing; the function acts through side effects.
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
      invalidate_stale()
    end,
    desc = 'strdl.nvim source highlight anchor and re-eval invalidation',
  })
  vim.api.nvim_create_autocmd({ 'TextChanged', 'TextChangedI' }, {
    group = state.augroup,
    callback = function(args)
      if args.buf == state.bufnr then
        invalidate_stale()
      end
    end,
    desc = 'strdl.nvim source highlight edit invalidation',
  })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlStatusChanged',
    callback = function(args)
      local data = args.data or {}
      if STOP_STATES[data.state] then
        M.clear()
        M.detach()
        if state.section_float and type(state.section_float.close) == 'function' then
          state.section_float.close()
        end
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

--- Initialise source highlighting.
--
-- Keeps options for re-enabling, shuts down existing state and enables only
-- when `opts.enable == true`. Allows injection of decorations and source_map
-- for tests, resolves the base highlight name and entry cap, defines the
-- default group, installs autocmds and attaches to a session.
---@param opts table|nil Options: `enable`, `decorations`, `source_map`,
--   `section_float`, `highlight`, `max_entries`, `arrange_announce`, `session`,
--   `fps`, and injectable `now`, `set_timer`, `clear_timer` and `fast_event`
--   hooks for tests.
---@return boolean Whether the subsystem was enabled.
---@see strdl.visual.source_highlight.set_enabled
function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  state.setup_opts = opts
  M.shutdown()
  if opts.enable ~= true then
    return false
  end
  state.decorations = opts.decorations or decorations
  state.source_map = opts.source_map or source_map
  state.section_float = opts.section_float or section_float
  state.scaffold = type(opts.scaffold) == 'table' and opts.scaffold
    or require('strdl.scaffold')
  state.highlight = type(opts.highlight) == 'string' and opts.highlight or M.HIGHLIGHT
  state.arrange_highlight = type(opts.arrange_highlight) == 'string'
    and opts.arrange_highlight or M.ARRANGE_HIGHLIGHT
  state.arrange_announce = ({ both = true, float = true, virt_text = true,
    notify = true, off = true })[opts.arrange_announce]
    and opts.arrange_announce or 'both'
  state.max_entries = math.max(1, math.floor(tonumber(opts.max_entries) or M.MAX_ENTRIES))
  state.fps = math.max(1, math.floor(tonumber(opts.fps) or M.FPS))
  state.now = opts.now or function()
    local uv = vim.uv or vim.loop
    return uv and type(uv.now) == 'function' and uv.now() or os.clock() * 1000
  end
  state.set_timer = opts.set_timer
  state.clear_timer = opts.clear_timer
  state.fast_event = opts.fast_event
  state.cached_events = {}
  state.cps = 0.5
  state.batch_at = nil
  state.playhead = nil
  state.playhead_at = nil
  ensure_default_group()
  if type(state.section_float.setup) == 'function' then
    state.section_float.setup()
  end
  state.enabled = true
  install_autocmds()
  M.attach(opts.session or runtime.instance())
  return true
end

--- Enable or disable source highlighting.
--
-- Disabling shuts the subsystem down; enabling reuses saved setup options and
-- the current runtime instance so it can be toggled after startup.
---@param enabled boolean `true` enables the subsystem.
---@return boolean The resulting enabled state.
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

--- Report source-highlight state.
---@return table Status with `enable`, `provider`, `bufnr`, `entries`,
--   `dropped`, `errors`, `highlight` and `attached`.
function M.status()
  return {
    enable = state.enabled,
    provider = state.enabled and M.PROVIDER or nil,
    bufnr = state.bufnr,
    entries = #state.entries,
    dropped = state.dropped,
    errors = decoration_errors,
    highlight = state.highlight,
    attached = state.unsubscribe ~= nil,
  }
end

--- Tear down source highlighting.
--
-- Deletes the augroup, detaches from the session and clears decorations and
-- tracked state. Idempotent.
---@return boolean Always true.
---@note Side effect: removes autocmds and decorations.
function M.shutdown()
  if state.scheduler then
    scheduler.stop(state.scheduler)
    state.scheduler = nil
  end
  state.cached_events = {}
  state.batch_at = nil
  state.last_cycle = nil
  state.arrange_section = nil
  state.arrange_index = nil
  state.arrange_notified_at = nil
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  M.detach()
  M.clear()
  if state.section_float and type(state.section_float.shutdown) == 'function' then
    state.section_float.shutdown()
  end
  state.provider = nil
  state.enabled = false
  state.bufnr = nil
  return true
end

return M
