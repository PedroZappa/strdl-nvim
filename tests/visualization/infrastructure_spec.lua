--- Visualization infrastructure: history, painter registry and frame collector.
--
-- Validates deduplication and pruning of `source` events, deterministic painter
-- ordering and lifecycle, and the collector's single shared event view,
-- dirty-driven redraw and error isolation. This covers frame scheduling and
-- payload shapes without any real rendering or visual window.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.infrastructure_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')

test.run('history deduplicates prunes and invalidates events', function()
  local state = viz.history.new({ max = 8 })
  viz.history.ingest(state, { events = {
    { begin = 1, duration = 0.5, value = 'a' },
    { begin = 1, duration = 0.5, value = 'a' },
    { begin = 2, duration = 0.5, value = 'b' },
  } }, 1.5, -2, 2)
  test.eq(#state.events, 2, 'duplicate event dropped')
  test.eq(#viz.history.visible(state, 1.5, -2, 2), 2, 'both events visible')
  test.eq(#viz.history.future(state, 1), 1, 'future events found')

  viz.history.prune(state, 10, -2, 2)
  test.eq(#state.events, 0, 'stale events removed')

  viz.history.ingest(state, { events = {
    { begin = 1, duration = 0.5, value = 'a' },
    { begin = 2, duration = 0.5, value = 'b' },
  } }, 1.5, -2, 2)
  viz.history.invalidate(state, 1.5)
  test.eq(#state.events, 1, 'future events removed on invalidate')
  test.eq(state.events[1].begin, 1, 'past event retained')
  viz.history.cleanup(state)
  test.eq(#state.events, 0, 'cleanup empties history')
end)

test.run('history evicts oldest events in batches without losing dedup', function()
  local state = viz.history.new({ max = 4 })
  local batch = { events = {} }
  for index = 1, 6 do
    batch.events[index] = { begin = index * 0.1, duration = 0.05, value = tostring(index) }
  end
  viz.history.ingest(state, batch, 0.35, -1, 1)

  test.eq(#state.events, 4, 'cap is enforced after a batch')
  test.eq(state.events[1].value, '3', 'the oldest two events were evicted')
  test.eq(state.events[4].value, '6', 'the newest event is retained')
  test.eq(state.dropped, 2, 'evictions are counted')

  local duplicate = viz.history.ingest(state, { events = {
    { begin = 0.3, duration = 0.05, value = '3' },
  } }, 0.35, -1, 1)
  test.eq(#state.events, 4, 'a repeated retained event is deduplicated')
  test.eq(duplicate.dropped, 1, 'the duplicate is counted in the ingest result')
  test.eq(state.dropped, 2, 'history drops still count evictions only')

  viz.history.ingest(state, { events = {
    { begin = 0.7, duration = 0.05, value = '7' },
  } }, 0.35, -1, 1)
  test.eq(#state.events, 4, 'cap holds after a later batch')
  test.eq(state.events[1].value, '4', 'later eviction removes the new oldest event')
  test.eq(state.dropped, 3, 'the later eviction is counted')
end)

test.run('painter registry is deterministic and lifecycle explicit', function()
  local state = viz.painters.new()
  local calls = {}
  viz.painters.register(state, 'a', function() calls[#calls + 1] = 'a' end)
  viz.painters.register(state, 'b', function() calls[#calls + 1] = 'b' end, { priority = 2 })
  viz.painters.register(state, 'c', function() calls[#calls + 1] = 'c' end)
  local ok, err = viz.painters.register(state, 'a', function() end)
  test.eq(ok, false, 'duplicate registration rejected')
  test.eq(err, 'duplicate_painter', 'reason reported')

  local ordered = viz.painters.collect(state)
  local names = {}
  for _, painter in ipairs(ordered) do
    names[#names + 1] = painter.id
  end
  test.eq(table.concat(names, ','), 'b,a,c', 'priority then registration order')

  for _, painter in ipairs(ordered) do
    painter.callback()
  end
  test.eq(table.concat(calls, ','), 'b,a,c', 'call order follows registry')

  test.eq(viz.painters.enable(state, 'a', false), true, 'painter disabled')
  test.eq(#viz.painters.collect(state), 2, 'disabled painter excluded')
  test.eq(viz.painters.unregister(state, 'b'), true, 'painter removed')
  test.eq(viz.painters.status(state).registered, 2, 'registry count updated')
  viz.painters.clear(state)
  test.eq(#viz.painters.collect(state), 0, 'clear removes all painters')
end)

test.run('collector shares one event view and redraws only when dirty', function()
  local errors = {}
  local state = viz.collector.new({ time = 1, lookbehind = -2, lookahead = 2,
    on_error = function(id, err) errors[#errors + 1] = id .. ':' .. tostring(err) end })
  local payloads = {}
  viz.collector.register_painter(state, 'pianoroll', function(payload)
    payloads[#payloads + 1] = payload
    return { op = 'pianoroll' }
  end)
  viz.collector.register_painter(state, 'punchcard', function(payload)
    payloads[#payloads + 1] = payload
    return { op = 'punchcard' }
  end)

  viz.collector.ingest(state, { time = 1.5, cycle = 1, phase = 0.5, events = {
    { begin = 1.25, duration = 0.5, value = 'c4', note = 60 },
  } })
  local outputs = viz.collector.draw(state)
  test.eq(#payloads, 2, 'both painters received the shared event view')
  test.eq(outputs.pianoroll.op, 'pianoroll', 'first painter output')
  test.eq(outputs.punchcard.op, 'punchcard', 'second painter output')
  test.eq(#payloads[1].events, 1, 'event passed to painter')
  test.eq(payloads[1].events[1], payloads[2].events[1], 'same event object shared')
  test.eq(payloads[1].draw_time[1], -2, 'lookbehind on wire')
  test.eq(state.dirty, false, 'frame is clean after draw')

  viz.collector.draw(state)
  test.eq(#payloads, 2, 'clean frame does not redraw')
  viz.collector.update(state, { time = 2.5 })
  test.eq(state.dirty, true, 'time update invalidates frame')
  viz.collector.draw(state)
  test.eq(#payloads, 4, 'dirty frame redraws all painters')
end)

test.run('collector reports painter errors and cleans up', function()
  local errors = {}
  local state = viz.collector.new({ time = 1, on_error = function(id, err)
    errors[#errors + 1] = id .. ':' .. tostring(err)
  end })
  local ok = true
  viz.collector.register_painter(state, 'bad', function() error('boom') end)
  viz.collector.register_painter(state, 'good', function() return ok end)
  viz.collector.ingest(state, { time = 1, events = {
    { begin = 1, duration = 1, value = 'x' },
  } })
  local outputs = viz.collector.draw(state)
  test.eq(outputs.good, true, 'healthy painter still runs')
  test.eq(state.errors, 1, 'error counted')
  test.eq(#errors, 1, 'error callback invoked')
  test.ok(errors[1]:find('boom', 1, true) ~= nil, 'error message preserved')

  viz.collector.invalidate(state, 1)
  test.eq(state.dirty, true, 'invalidate marks dirty')
  viz.collector.cleanup(state)
  test.eq(viz.collector.status(state).history.events, 0, 'history cleared')
  test.eq(viz.collector.status(state).painters.registered, 0, 'painters cleared')
end)

test.finish()
