local M = {}

local inline = require('strdl.visual.inline')
local clock = require('strdl.visual.clock')
local decorations = require('strdl.editor.decorations')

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
  local root = tonumber(options.root) or 0
  local cells = {}
  for index = 1, edo do
    cells[index] = { tostring((index - 1) % 10), IDLE_HL }
  end
  for _, event in ipairs(batch and batch.events or {}) do
    if is_active(event, batch and batch.time) then
      local note = event_note(event)
      if note then
        local index = ((math.floor(note) - math.floor(root)) % edo) + 1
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
      local radius = 1 + (math.floor(note) % math.max(1, math.floor(height / 2)))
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

-- One animated virtual-line frame per widget, built from the current clock
-- and pattern events. No source buffer lines are changed.
function M.frames(widgets, batch, clock_state, opts)
  opts = opts or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
  local phase = clock.playhead(clock_state) or 0
  local frames = {}
  for _, widget in ipairs(widgets or {}) do
    if widget.name == '_pitchwheel' then
      frames[#frames + 1] = pitchwheel_frame(widget, batch, clock_state, opts)
    elseif widget.name == '_spiral' then
      frames[#frames + 1] = spiral_frame(widget, batch, clock_state, opts)
    elseif widget.name == '_scope' then
      frames[#frames + 1] = scope_frame(widget, batch, opts)
    elseif widget.name == '_spectrum' then
      frames[#frames + 1] = spectrum_frame(widget, batch, opts)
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
    render = function(self, bufnr, widgets, batch, clock_state)
      local frame_opts = vim.tbl_extend('force', {}, opts)
      frame_opts.bufnr = bufnr
      frame_opts.history = history
      local frames = M.frames(widgets, batch, clock_state, frame_opts)
      return renderer:render_frames(bufnr, frames)
    end,
  }
end

return M
