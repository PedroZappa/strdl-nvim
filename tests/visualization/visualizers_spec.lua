--- Roll, piano roll and punchcard visualizers: geometry, colours and payload shapes.
--
-- Validates time-window rect geometry, playhead and native style `steps`
-- output, fallback versus preserved post-painter colours, and the `meta` flags
-- distinguishing direct call-site drawing from transformation-aware `source`
-- data reuse. Frames derive from normalized events for the `strdl://visual/draw`
-- window in `float|split|buffer|focus` layouts.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.visualizers_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')

--- Normalize a minimal source event with explicit timing and field overrides.
--
---@param begin number Event onset time.
---@param duration number Event duration.
---@param overrides table|nil Fields merged over the default event shape.
---@return table A normalized event suitable for frame rendering.
---@throws Error through `assert` when normalization rejects the event.
---@private
local function event(begin, duration, overrides)
  local raw = { begin = begin, duration = duration, value = 'x' }
  for key, value in pairs(overrides or {}) do
    raw[key] = value
  end
  return assert(viz.events.normalize(raw))
end

--- Collect the rectangle operations from a rendered frame.
--
-- Native style `steps` are represented as `rect` operations; this helper
-- extracts them for geometry and colour assertions.
---@param result table Rendered frame with an `operations` list.
---@return table[] The `rect` operations in emission order.
---@private
local function rects(result)
  local out = {}
  for _, op in ipairs(result.operations) do
    if op.op == 'rect' then
      out[#out + 1] = op
    end
  end
  return out
end

test.run('roll geometry produces rects duration active state and playhead', function()
  local events = {
    event(0.5, 1, { note = 60, label = 'c4', color = '#ff0000', velocity = 0.8 }),
    event(1.5, 0.5, { note = 64, label = 'e4' }),
    event(3.5, 0.25, { note = 67 }),
  }
  local result = viz.visualizers.roll.render({
    events = events, time = 1, cycles = 4, playhead = 0.5,
    width = 80, height = 16,
  })
  local boxes = rects(result)
  test.eq(#boxes, 2, 'events outside the visible window are excluded')
  test.eq(boxes[1].active, true, 'event containing current time is active')
  test.eq(boxes[2].active, false, 'later event is inactive')
  test.eq(boxes[1].color, '#ff0000', 'active event color is preserved')
  test.eq(boxes[2].color, '#7491d2', 'inactive fallback color')
  test.eq(result.meta.active, 1, 'active count')
  test.eq(result.meta.from, -1, 'window start')
  test.eq(result.meta.to, 3, 'window end')
  local line = result.operations[#result.operations]
  test.eq(line.op, 'line', 'playhead line is emitted')
  test.ok(line.x1 == line.x2, 'horizontal playhead is vertical line')
end)

test.run('roll supports labels fold and autorange', function()
  local events = {
    event(0.5, 0.5, { note = 60, label = 'c4' }),
    event(0.5, 0.5, { note = 67, label = 'g4' }),
  }
  local result = viz.visualizers.roll.render({
    events = events, time = 0.75, cycles = 4, playhead = 0.5,
    width = 40, height = 8, labels = true, fold = true, autorange = true,
  })
  test.eq(#rects(result), 2, 'both folded values rendered')
  test.eq(result.meta.fold, true, 'fold recorded')
  test.eq(result.meta.min, 60, 'autorange minimum')
  test.eq(result.meta.max, 67, 'autorange maximum')
  local texts = 0
  for _, op in ipairs(result.operations) do
    if op.op == 'text' then
      texts = texts + 1
    end
  end
  test.eq(texts, 2, 'labels emitted')
end)

test.run('piano roll is call-site direct and does not reuse source data', function()
  local events = { event(0.5, 0.25, { note = 60, source_range = { start = 2, ['end'] = 5 } }) }
  local result = viz.visualizers.pianoroll.render({
    events = events, time = 0.6, cycles = 4, playhead = 0.5,
  })
  test.eq(result.meta.direct, true, 'direct flag')
  test.eq(result.meta.transformation_aware, false, 'not transformation aware')
  test.eq(result.meta.reuses_source_data, false, 'no source data reuse claim')
  local boxes = rects(result)
  test.eq(#boxes, 1, 'event rendered')
  test.eq(boxes[1].source_start, 2, 'source range retained for editor consumers')
end)

test.run('punchcard derives its window from draw time and is transformation aware', function()
  local events = {
    event(0.5, 0.25, { note = 60, color = '#00ff00',
      source_range = { start = 2, ['end'] = 5 }, tags = { 'punch' } }),
  }
  local result = viz.visualizers.punchcard.render({
    events = events, time = 0.6, draw_time = { -2, 2 }, width = 40, height = 8,
  })
  test.eq(result.meta.cycles, 4, 'draw time becomes cycles')
  test.eq(result.meta.playhead, 0.5, 'draw time becomes playhead')
  test.eq(result.meta.fold, true, 'punchcard folds values by default')
  test.eq(result.meta.direct, false, 'not direct')
  test.eq(result.meta.transformation_aware, true, 'transformation aware')
  test.eq(result.meta.reuses_source_data, true, 'source data reuse')
  local boxes = rects(result)
  test.eq(#boxes, 1, 'event rendered')
  test.eq(boxes[1].color, '#00ff00', 'post-painter color preserved')
  test.eq(boxes[1].source_start, 2, 'mini-notation source range preserved')
  test.eq(boxes[1].tags[1], 'punch', 'tags preserved')
end)

test.run('punchcard differs from piano roll for post-painter transformations', function()
  local base = { event(0.5, 0.25, { note = 60, label = 'c4' }) }
  local transformed = { event(0.5, 0.25, {
    note = 60, label = 'c4', color = '#00ff00',
    source_range = { start = 2, ['end'] = 5 },
  }) }
  local piano = viz.visualizers.pianoroll.render({
    events = base, time = 0.6, cycles = 4, playhead = 0.5,
  })
  local punch = viz.visualizers.punchcard.render({
    events = transformed, time = 0.6, draw_time = { -2, 2 },
  })
  test.eq(rects(piano)[1].color, '#ffca28', 'piano roll uses direct call-site color')
  test.eq(rects(punch)[1].color, '#00ff00', 'punchcard reflects later color')
  test.eq(rects(piano)[1].source_start, nil, 'piano roll base event has no transform range')
  test.ok(rects(punch)[1].source_start ~= nil, 'punchcard keeps transform source range')
end)

test.finish()
