local M = {}

local inline = require('strdl.visual.inline')
local clock = require('strdl.visual.clock')
local decorations = require('strdl.editor.decorations')
local accessibility = require('strdl.visual.accessibility')

local ACTIVE_HL = 'StrdlVisualNote'
local PLAYHEAD_HL = 'Search'
local IDLE_HL = 'Comment'
local RAMP = ' .:-=+*#%@'

local COLOR_LINKS = {
  red = 'DiagnosticError', green = 'DiagnosticOk', blue = 'DiagnosticInfo',
  yellow = 'DiagnosticWarn', magenta = 'DiagnosticHint', cyan = 'Search',
}
for key, link in pairs(COLOR_LINKS) do
  pcall(decorations.highlight, 'StrdlVisualColor' .. key, { link = link, default = true })
end

local function color_hl(color)
  if type(color) ~= 'string' then
    return ACTIVE_HL
  end
  local key = color:lower():match('^%a+')
  if not key or not COLOR_LINKS[key] then
    return ACTIVE_HL
  end
  return 'StrdlVisualColor' .. key
end

local function ramp(value)
  local index = math.floor(math.max(0, math.min(1, value)) * (#RAMP - 1)) + 1
  return RAMP:sub(index, index)
end

local function glyphs(text, width)
  local out = {}
  for token in tostring(text or ''):gmatch('%S+') do
    local name, count = token:match('^(.-)%*(%d+)$')
    name = name or token
    count = math.min(tonumber(count or '1') or 1, width)
    local glyph = name:sub(1, 1)
    for _ = 1, count do
      if #out >= width then
        break
      end
      out[#out + 1] = glyph
    end
    if #out >= width then
      break
    end
  end
  return out
end

local function active_indexes(events, count, time)
  local found = {}
  for _, event in ipairs(events or {}) do
    local onset = type(event.onset) == 'number' and event.onset or 0
    local active = event.active
    if active == nil and time and type(event.begin) == 'number' and type(event['end']) == 'number' then
      active = event.begin <= time and time < event['end']
    end
    if active ~= false and count > 0 then
      local index = math.floor(onset * count) + 1
      if index < 1 then
        index = 1
      elseif index > count then
        index = count
      end
      found[index] = event
    end
  end
  return found
end

local function is_active(event, time)
  if type(event.active) == 'boolean' then
    return event.active
  end
  if time and type(event.begin) == 'number' and type(event['end']) == 'number' then
    return event.begin <= time and time < event['end']
  end
  return event.active ~= false
end

local function event_note(event)
  if type(event.note) == 'number' then
    return event.note
  end
  if type(event.freq) == 'number' and event.freq > 0 then
    return math.floor(12 * math.log(event.freq / 440, 2) + 69)
  end
  return nil
end

local function pitchwheel_frame(widget, batch, state, opts)
  local options = type(widget.options) == 'table' and widget.options or {}
  local edo = tonumber(options.edo) or 12
  edo = math.max(2, math.min(24, math.floor(edo)))
  local root = tonumber(options.root) or 36 -- C2, matching the pinned painter
  local root_freq = 440 * 2 ^ ((root - 69) / 12)
  local cells = {}
  for index = 1, edo do
    cells[index] = { tostring((index - 1) % 10), IDLE_HL }
  end
  for _, event in ipairs(batch and batch.events or {}) do
    if is_active(event, batch and batch.time) then
      local note = event_note(event)
      local freq = type(event.freq) == 'number' and event.freq > 0 and event.freq
        or (note and 440 * 2 ^ ((note - 69) / 12) or nil)
      if freq then
        local pitch_phase = 0.5 - (math.log(freq / root_freq, 2) % 1)
        local index = math.floor(pitch_phase * edo) + 1
        if index < 1 then
          index = 1
        elseif index > edo then
          index = edo
        end
        cells[index] = { tostring(index - 1), color_hl(event.color) }
      end
    end
  end
  local header = 'strdl inline ' .. tostring(widget.name)
    .. ' edo=' .. tostring(edo) .. ' root=' .. tostring(root)
  return {
    row = widget.row or 0,
    chunks = { { { header, 'Comment' } }, cells },
  }
end

local function spiral_frame(widget, batch, state, opts)
  local options = type(widget.options) == 'table' and widget.options or {}
  local width = math.max(12, math.min(opts.width or 32, 48))
  local height = math.max(3, math.min(opts.height or 7, 12))
  local phase = clock.playhead(state) or 0
  local steady = tonumber(options.steady) or 0
  local rotation = steady * phase * 2 * math.pi
  local grid = {}
  for row = 1, height do
    grid[row] = {}
    for col = 1, width do
      grid[row][col] = { ' ', IDLE_HL }
    end
  end
  for _, event in ipairs(batch and batch.events or {}) do
    if is_active(event, batch and batch.time) then
      local onset = type(event.onset) == 'number' and event.onset or 0
      local note = event_note(event) or 60
      local angle = (onset - phase) * 2 * math.pi + rotation
      -- Strudel's spiral radius comes from time (margin * t), not pitch.
      local relative = (onset - phase + 2) % 4
      local radius = math.floor(relative / 4 * math.max(1, math.floor(height / 2))) + 1
      local col = math.floor(width / 2 + math.cos(angle) * radius * 2) + 1
      local row = math.floor(height / 2 + math.sin(angle) * radius) + 1
      if row >= 1 and row <= height and col >= 1 and col <= width then
        grid[row][col] = { tostring(math.floor(note) % 10), ACTIVE_HL }
      end
    end
  end
  local marker_col = math.floor(width / 2 + math.cos(-math.pi / 2 + rotation) * 4) + 1
  local marker_row = math.floor(height / 2 + math.sin(-math.pi / 2 + rotation) * 2) + 1
  if marker_row >= 1 and marker_row <= height and marker_col >= 1 and marker_col <= width then
    grid[marker_row][marker_col] = { '>', PLAYHEAD_HL }
  end
  local header = 'strdl inline ' .. tostring(widget.name)
    .. ' cycle=' .. tostring(batch and batch.cycle or 0)
    .. ' t=' .. string.format('%.2f', phase)
  local chunks = { { { header, 'Comment' } } }
  for row = 1, height do
    chunks[#chunks + 1] = grid[row]
  end
  return { row = widget.row or 0, chunks = chunks }
end

local function scope_frame(widget, batch, opts)
  local samples = batch and batch.analyzer and batch.analyzer.time or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
  local line = {}
  for index = 1, width do
    if #samples == 0 then
      line[index] = { '-', IDLE_HL }
    else
      local sample = samples[((index - 1) % #samples) + 1] or 0
      line[index] = { ramp((sample + 1) / 2), ACTIVE_HL }
    end
  end
  return {
    row = widget.row or 0,
    chunks = {
      { { 'strdl inline ' .. tostring(widget.name) .. ' samples=' .. tostring(#samples), 'Comment' } },
      line,
    },
  }
end

local function spectrum_frame(widget, batch, opts)
  local samples = batch and batch.analyzer and batch.analyzer.frequency or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
  local line = {}
  for index = 1, width do
    if #samples == 0 then
      line[index] = { '-', IDLE_HL }
    else
      local sample = samples[((index - 1) % #samples) + 1] or -100
      line[index] = { ramp((sample + 100) / 100), ACTIVE_HL }
    end
  end
  local history = opts.history or {}
  local key = opts.bufnr or 0
  local frames = history[key] or {}
  frames[#frames + 1] = line
  local limit = math.max(2, math.min(opts.height or 6, 12))
  while #frames > limit do
    table.remove(frames, 1)
  end
  history[key] = frames
  local chunks = {
    { { 'strdl inline ' .. tostring(widget.name) .. ' bins=' .. tostring(#samples), 'Comment' } },
  }
  for _, frame in ipairs(frames) do
    chunks[#chunks + 1] = frame
  end
  return { row = widget.row or 0, chunks = chunks }
end

local function event_value(event)
  if type(event.note) == 'number' then
    return event.note
  end
  if type(event.freq) == 'number' and event.freq > 0 then
    return math.floor(12 * math.log(event.freq / 440, 2) + 69)
  end
  if type(event.s) == 'string' and event.s ~= '' then
    return 60 + (#event.s % 24)
  end
  return nil
end

-- Four-cycle roll with a rank axis, duration spans and a centre playhead,
-- following the vendored draw painter (draw/dist/index.mjs:334-449).
local function pianoroll_frame(widget, batch, clock_state, opts, phase)
  local options = type(widget.options) == 'table' and widget.options or {}
  local cycles = tonumber(options.cycles) or 4
  cycles = math.max(1, math.min(16, cycles))
  local playhead = tonumber(options.playhead) or 0.5
  playhead = math.max(0, math.min(1, playhead))
  local width = math.max(8, math.min(opts.width or 32, 64))
  local height = math.max(2, math.min(opts.height or 12, 18))
  local time = type(batch.time) == 'number' and batch.time or 0
  local events = batch and batch.events or {}
  local accessible = accessibility.normalize(opts.accessible)
  local fold = options.fold ~= false and options.fold ~= 0
  local min_midi = tonumber(options.minMidi) or 10
  local max_midi = tonumber(options.maxMidi) or 90

  local values, seen = {}, {}
  for _, event in ipairs(events) do
    local value = event_value(event)
    if value and not seen[value] and #values < height then
      seen[value] = true
      values[#values + 1] = value
    end
  end
  if #values == 0 then
    values[1] = 60
  end
  table.sort(values)

  local grid = {}
  for row = 1, #values do
    grid[row] = {}
    for col = 1, width do
      grid[row][col] = { '.', IDLE_HL }
    end
  end

  for _, event in ipairs(events) do
    local begin = type(event.begin) == 'number' and event.begin
      or time + (type(event.onset) == 'number' and event.onset or 0)
    local duration = type(event.duration) == 'number' and event.duration or 0.25
    local active = event.active
    if active == nil then
      active = begin <= time and time < begin + duration
    end
    if active or not (options.hideInactive == true or options.hideInactive == 1) then
      local value = event_value(event) or values[1]
      local row
      if fold then
        row = 1
        for index, candidate in ipairs(values) do
          if candidate <= value then
            row = index
          end
        end
      else
        row = math.floor((value - min_midi) / math.max(1, max_midi - min_midi) * #values) + 1
      end
      row = math.max(1, math.min(#values, row))
      if options.flipValues then
        row = #values - row + 1
      end
      local x0 = ((begin - time) / cycles + playhead) * width
      local x1 = ((begin - time + duration) / cycles + playhead) * width
      local from_col = math.floor(x0) + 1
      local to_col = math.max(from_col, math.ceil(x1))
      if options.flipTime then
        from_col, to_col = width - to_col + 1, width - from_col + 1
      end
      from_col = math.max(1, math.min(width, from_col))
      to_col = math.max(1, math.min(width, to_col))
      local alpha = (type(event.velocity) == 'number' and event.velocity or 1)
        * (type(event.gain) == 'number' and event.gain or 1)
      local glyph = accessibility.glyph(accessible, event.activeLabel or event.label,
        active and '#' or (alpha < 0.4 and '.' or 'o'))
      local base = active and color_hl(event.color or options.active)
        or color_hl(options.inactive or event.color)
      if not active and not (options.colorizeInactive == true or options.colorizeInactive == 1) then
        base = color_hl(options.inactive)
      end
      local hl = accessibility.highlight(accessible, base, 'StrdlVisualNoteColorblind')
      for col = from_col, to_col do
        grid[row][col] = { glyph, hl }
        if options.labels and col == from_col then
          grid[row][col] = {
            accessibility.glyph(accessible, event.activeLabel or event.label or tostring(value)),
            hl,
          }
        end
      end
    end
  end

  local play_col = math.floor(playhead * width) + 1
  for row = 1, #values do
    grid[row][play_col] = { '|', PLAYHEAD_HL }
  end
  local header = 'strdl inline ' .. tostring(widget.name)
    .. ' cycle=' .. tostring(batch and batch.cycle or 0)
    .. ' t=' .. string.format('%.2f', phase)
    .. ' cycles=' .. tostring(cycles) .. ' rows=' .. tostring(#values)
  local chunks = { { { header, 'Comment' } } }
  for row = 1, #values do
    chunks[#chunks + 1] = grid[row]
  end
  return { row = widget.row or 0, chunks = chunks }
end

-- Upstream geometry shapes are canvas coordinates; quantise them onto the
-- same bounded virtual-line grid used by the local renderers.
-- Native fallback for the canvas-only _animate widget: a bounded grid whose
-- active cells follow the event payload. No pixel fidelity is claimed.
local function animate_frame(widget, batch, clock_state, opts, phase)
  local width = math.max(8, math.min(opts.width or 32, 64))
  local options = type(widget.options) == 'table' and widget.options or {}
  local smear = tonumber(options.smear) or 0.5
  local steps = glyphs(widget.text, width)
  if #steps == 0 then
    steps = glyphs('animate', width)
  end
  local active = active_indexes(batch and batch.events, #steps, batch and batch.time)
  local play_index = math.floor(phase * #steps) + 1
  if play_index < 1 then
    play_index = 1
  elseif play_index > #steps then
    play_index = #steps
  end
  local row = {}
  local beats = {}
  for index = 1, #steps do
    local event = active[index]
    row[#row + 1] = { steps[index], event and color_hl(event.color) or IDLE_HL }
    if index == play_index then
      beats[#beats + 1] = { '>', PLAYHEAD_HL }
    elseif (index - 1) % 4 == 0 then
      beats[#beats + 1] = { '|', IDLE_HL }
    else
      beats[#beats + 1] = { ' ', IDLE_HL }
    end
  end
  local header = 'strdl inline _animate cycle=' .. tostring(batch and batch.cycle or 0)
    .. ' t=' .. string.format('%.2f', phase)
    .. ' smear=' .. string.format('%.2f', smear)
    .. ' pattern=' .. tostring(widget.text)
  return { row = widget.row or 0, chunks = { { { header, 'Comment' } }, beats, row } }
end

local function geometry_frame(geometry, opts, meta, widget_row)
  local width = math.max(8, math.min(opts.width or 32, 64))
  local height = math.max(3, math.min(opts.height or 12, 18))
  local widget_type = meta and meta.widget_type or ''
  local canvas_width, canvas_height = 500, 60
  if widget_type == '_pitchwheel' then
    canvas_width, canvas_height = 200, 200
  elseif widget_type == '_spiral' then
    canvas_width, canvas_height = 275, 275
  end
  local accessible = accessibility.normalize(opts.accessible)
  local grid = {}
  for row = 1, height do
    grid[row] = {}
    for col = 1, width do
      grid[row][col] = { ' ', IDLE_HL }
    end
  end
  local function put(x, y, glyph, hl)
    local col = math.floor((x or 0) / canvas_width * width) + 1
    local row = math.floor((y or 0) / canvas_height * height) + 1
    if row >= 1 and row <= height and col >= 1 and col <= width then
      grid[row][col] = { glyph, hl }
    end
  end
  for _, shape in ipairs(geometry or {}) do
    local hl = accessibility.highlight(accessible, color_hl(shape.color), 'StrdlVisualNoteColorblind')
    if shape.kind == 'rect' then
      local x0, y0 = shape.x or 0, shape.y or 0
      local from_col = math.floor(x0 / canvas_width * width) + 1
      local to_col = math.floor((x0 + (shape.w or 0)) / canvas_width * width) + 1
      local from_row = math.floor(y0 / canvas_height * height) + 1
      local to_row = math.floor((y0 + (shape.h or 0)) / canvas_height * height) + 1
      local glyph = shape.text and tostring(shape.text):sub(1, 1) or (shape.fill and '#' or '.')
      for row = math.max(1, from_row), math.min(height, to_row) do
        for col = math.max(1, from_col), math.min(width, to_col) do
          grid[row][col] = { glyph, hl }
        end
      end
    elseif shape.kind == 'text' then
      local label = tostring(shape.text)
      for index = 1, #label do
        local char = accessibility.glyph(accessible, label:sub(index, index), label:sub(index, index))
        put(shape.x + (index - 1) * canvas_width / width, shape.y, char, hl)
      end
    elseif shape.kind == 'arc' then
      put(shape.x, shape.y, 'o', hl)
    elseif shape.kind == 'poly' and shape.points then
      for _, point in ipairs(shape.points) do
        put(point.x, point.y, '-', hl)
      end
    end
  end
  local header = 'strdl inline geometry widget=' .. tostring(meta and meta.widget_type or 'native')
    .. ' shapes=' .. tostring(#geometry)
  local chunks = { { { header, 'Comment' } } }
  for row = 1, height do
    chunks[#chunks + 1] = grid[row]
  end
  if widget_type == '_pianoroll' or widget_type == '_punchcard' then
    -- A keyboard strip: black-key positions follow the 12-tone layout so the
    -- piano roll reads as notes on keys rather than a ring of glyphs.
    local keys = {}
    for row = 1, height do
      local pitch_class = (row - 1) % 12
      local black = pitch_class == 1 or pitch_class == 3 or pitch_class == 6
        or pitch_class == 8 or pitch_class == 10
      keys[#keys + 1] = { black and '#' or '=', IDLE_HL }
    end
    chunks[#chunks + 1] = keys
  end
  return { row = widget_row or 0, chunks = chunks }
end

-- One animated virtual-line frame per widget, built from the current clock
-- and pattern events. No source buffer lines are changed.
function M.frames(widgets, batch, clock_state, opts)
  opts = opts or {}
  local geometry_map = opts.geometry_map or {}
  local geometry_meta = opts.geometry_meta or {}
  if geometry_meta.widget_type then
    geometry_meta = { [geometry_meta.widget_type] = geometry_meta }
  end
  if not next(geometry_map) and opts.geometry and #opts.geometry > 0 then
    local key = next(geometry_meta) or '_pianoroll'
    geometry_map[key] = opts.geometry
  end
  local width = math.max(8, math.min(opts.width or 32, 64))
  local phase = clock.playhead(clock_state) or 0
  local frames = {}
  for _, widget in ipairs(widgets or {}) do
    if geometry_map[widget.name] then
      frames[#frames + 1] = geometry_frame(
        geometry_map[widget.name], opts,
        geometry_meta[widget.name], widget.row)
    elseif widget.name == '_pianoroll' or widget.name == '_punchcard' then
      frames[#frames + 1] = pianoroll_frame(widget, batch, clock_state, opts, phase)
    elseif widget.name == '_pitchwheel' then
      frames[#frames + 1] = pitchwheel_frame(widget, batch, clock_state, opts)
    elseif widget.name == '_spiral' then
      frames[#frames + 1] = spiral_frame(widget, batch, clock_state, opts)
    elseif widget.name == '_scope' then
      frames[#frames + 1] = scope_frame(widget, batch, opts)
    elseif widget.name == '_spectrum' then
      frames[#frames + 1] = spectrum_frame(widget, batch, opts)
    elseif widget.name == '_animate' then
      frames[#frames + 1] = animate_frame(widget, batch, clock_state, opts, phase)
    else
      local steps = glyphs(widget.text, width)
      if #steps > 0 then
        local active = active_indexes(batch and batch.events, #steps, batch and batch.time)
        local play_index = math.floor(phase * #steps) + 1
        if play_index < 1 then
          play_index = 1
        elseif play_index > #steps then
          play_index = #steps
        end
        local beats = {}
        local row = {}
        for index = 1, #steps do
          local event = active[index]
          row[#row + 1] = {
            steps[index],
            event and color_hl(event.color) or IDLE_HL,
          }
          if index == play_index then
            beats[#beats + 1] = { '>', PLAYHEAD_HL }
          elseif (index - 1) % 4 == 0 then
            beats[#beats + 1] = { '|', IDLE_HL }
          else
            beats[#beats + 1] = { ' ', IDLE_HL }
          end
        end
        local label = nil
        for index = 1, #steps do
          if active[index] then
            label = active[index].activeLabel or active[index].label
            if label then
              break
            end
          end
        end
        local header = 'strdl inline ' .. tostring(widget.name)
          .. ' cycle=' .. tostring(batch and batch.cycle or 0)
          .. ' t=' .. string.format('%.2f', phase)
          .. ' pattern=' .. tostring(widget.text)
          .. (label and (' label=' .. tostring(label)) or '')
        frames[#frames + 1] = {
          row = widget.row or 0,
          chunks = {
            { { header, 'Comment' } },
            beats,
            row,
          },
        }
      end
    end
  end
  return frames
end

function M.new(opts)
  opts = opts or {}
  local renderer = inline.new({ max_lines = opts.max_lines or 18 })
  local history = {}
  return {
    renderer = renderer,
    history = history,
    render = function(self, bufnr, widgets, batch, clock_state, geometry, meta)
      local frame_opts = vim.tbl_extend('force', {}, opts)
      frame_opts.bufnr = bufnr
      frame_opts.history = history
      frame_opts.geometry_map = geometry
      frame_opts.geometry_meta = meta
      local frames = M.frames(widgets, batch, clock_state, frame_opts)
      return renderer:render_frames(bufnr, frames)
    end,
  }
end

return M
