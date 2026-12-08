local M = {}

local inline = require('strdl.visual.inline')
local clock = require('strdl.visual.clock')

local ACTIVE_HL = 'StrdlVisualNote'
local PLAYHEAD_HL = 'Search'
local IDLE_HL = 'Comment'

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
  local indexes = {}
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
      indexes[index] = true
    end
  end
  return indexes
end

-- One animated virtual-line frame per widget, built from the current clock
-- and pattern events. No source buffer lines are changed.
function M.frames(widgets, batch, clock_state, opts)
  opts = opts or {}
  local width = math.max(8, math.min(opts.width or 32, 64))
  local phase = clock.playhead(clock_state) or 0
  local frames = {}
  for _, widget in ipairs(widgets or {}) do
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
        row[#row + 1] = { steps[index], active[index] and ACTIVE_HL or IDLE_HL }
        if index == play_index then
          beats[#beats + 1] = { '>', PLAYHEAD_HL }
        elseif (index - 1) % 4 == 0 then
          beats[#beats + 1] = { '|', IDLE_HL }
        else
          beats[#beats + 1] = { ' ', IDLE_HL }
        end
      end
      local header = 'strdl inline ' .. tostring(widget.name)
        .. ' cycle=' .. tostring(batch and batch.cycle or 0)
        .. ' t=' .. string.format('%.2f', phase)
        .. ' pattern=' .. tostring(widget.text)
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
  return frames
end

function M.new(opts)
  local renderer = inline.new({ max_lines = opts and opts.max_lines or 18 })
  return {
    renderer = renderer,
    render = function(self, bufnr, widgets, batch, clock_state)
      local frames = M.frames(widgets, batch, clock_state, opts)
      return renderer:render_frames(bufnr, frames)
    end,
  }
end

return M
