local M = {}

local accessibility = require('strdl.visual.accessibility')

local WINDOW = 'strdl://visual/native'
local MAX_EVENTS = 256

local function label_of(event, index)
  if event.label and event.label ~= '' then
    return event.label
  end
  if event.value and event.value ~= '' then
    return event.value
  end
  return 'e' .. tostring(index)
end

function M.from_batches(batches, options)
  options = options or {}
  local view = options.view or 'steps'
  local cycle = options.cycle or 0
  local cycle_window = options.cycle_window or 4
  local min_cycle = cycle - cycle_window + 1
  local events = {}

  for _, batch in ipairs(batches or {}) do
    if #events >= MAX_EVENTS then
      break
    end
    if (batch.cycle or 0) >= min_cycle then
      for _, event in ipairs(batch.events or {}) do
        if #events >= MAX_EVENTS then
          break
        end
        events[#events + 1] = event
      end
    end
  end

  if #events == 0 and type(options.latest) == 'table' then
    for _, event in ipairs(options.latest.events or {}) do
      if #events >= MAX_EVENTS then
        break
      end
      events[#events + 1] = event
    end
  end

  local tags = accessibility.tags(options.accessible)
  local header = 'native ' .. view .. ' window=' .. WINDOW
    .. ' cycle=' .. tostring(cycle) .. ' events=' .. tostring(#events)
  if tags ~= '' then
    header = header .. ' ' .. tags
  end
  local text = { header }
  for index, event in ipairs(events) do
    text[#text + 1] = string.format(
      '  %d onset=%.3f duration=%.3f %s%s%s',
      index,
      event.onset or 0,
      event.duration or 0,
      label_of(event, index),
      event.note and (' note=' .. tostring(event.note)) or '',
      event.velocity and (' velocity=' .. tostring(event.velocity)) or ''
    )
  end
  if #events == 0 then
    text[#text + 1] = '  no pattern events'
  end

  return {
    source = 'native',
    view = view,
    window = WINDOW,
    cycle = cycle,
    events = vim.deepcopy(events),
    text = text,
  }
end

function M.from_batch(batch, options)
  batch = batch or {}
  options = options or {}
  return M.from_batches({ batch }, {
    view = batch.view or options.view,
    cycle = batch.cycle or options.cycle,
    cycle_window = options.cycle_window,
    accessible = options.accessible,
    latest = batch,
  })
end

return M
