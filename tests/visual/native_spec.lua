local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local visual_state = require('strdl.visual.state')
local native = require('strdl.visual.native')

local function new_buffer()
  local existing = vim.fn.bufnr('strdl://visual/native')
  if existing > 0 then
    pcall(vim.api.nvim_buf_delete, existing, { force = true })
  end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'strdl://visual/native')
  vim.api.nvim_buf_set_option(bufnr, 'filetype', 'strdl-visual')
  return bufnr
end

local function make_batch(view, events)
  return {
    stream_id = 'native-1',
    source = 'native',
    view = view,
    window = 'strdl://visual/native',
    seq = 3,
    cycle = 4,
    events = events or {
      { onset = 0, duration = 0.25, value = 'bd', note = 36, velocity = 0.9, label = 'bd' },
      { onset = 0.5, duration = 0.25, value = 'hh', note = 42, velocity = 0.5, label = 'hh' },
    },
  }
end

local function mark_count(renderer, bufnr)
  return #vim.api.nvim_buf_get_extmarks(bufnr, renderer.ns, 0, -1, {})
end

test.run('native steps render uses highlights and extmarks without an image backend', function()
  test.eq(package.loaded['strdl.visual.image'], nil, 'image module is not loaded')
  test.eq(package.loaded['strdl.visual.backend'], nil, 'backend module is not loaded')

  local renderer = native.new({ width = 16, height = 6 })
  local bufnr = new_buffer()
  local result, err = renderer:render(bufnr, make_batch('steps'), { view = 'steps' })

  test.eq(err, nil, 'render succeeds')
  test.eq(result.view, 'steps', 'canonical steps token')
  test.eq(result.source, 'native', 'native source tag')
  test.eq(result.window, 'strdl://visual/native', 'native window name')
  test.ok(result.lines[1]:find('steps', 1, true) ~= nil, 'header names steps')
  test.eq(table.concat(result.lines, '\n'):find('step-grid', 1, true), nil, 'no legacy token appears')
  test.eq(#result.marks, 2, 'two extmarks recorded')
  test.eq(mark_count(renderer, bufnr), 2, 'two extmarks installed in the buffer')
  test.eq(result.marks[1].label, 'bd', 'first mark label')
  test.eq(result.marks[2].label, 'hh', 'second mark label')
end)

test.run('pianoroll and spiral produce distinct native output', function()
  local renderer = native.new({ width = 16, height = 6 })
  local bufnr = new_buffer()
  local batch = make_batch('steps')

  local steps = renderer:render(bufnr, batch, { view = 'steps' })
  local pianoroll = renderer:render(bufnr, batch, { view = 'pianoroll' })
  local spiral = renderer:render(bufnr, batch, { view = 'spiral' })

  test.eq(pianoroll.view, 'pianoroll', 'pianoroll view')
  test.eq(spiral.view, 'spiral', 'spiral view')
  test.ok(pianoroll.lines[1]:find('pianoroll', 1, true) ~= nil, 'pianoroll header')
  test.ok(spiral.lines[1]:find('spiral', 1, true) ~= nil, 'spiral header')
  test.ok(table.concat(steps.lines, '\n') ~= table.concat(pianoroll.lines, '\n'), 'steps and pianoroll differ')
  test.ok(table.concat(pianoroll.lines, '\n') ~= table.concat(spiral.lines, '\n'), 'pianoroll and spiral differ')
  test.eq(#spiral.marks, 2, 'spiral keeps event marks')
  test.ok(spiral.marks[1].col ~= spiral.marks[2].col, 'spiral events occupy distinct columns')
end)

test.run('native summary bounds retained events by cycle window', function()
  local renderer = native.new({ width = 16, height = 6, event_window_cycles = 2 })
  local visual = visual_state.new({ event_window_cycles = 2 })
  for cycle = 1, 3 do
    local batch = make_batch('steps')
    batch.cycle = cycle
    batch.events = { { onset = 0, duration = 0.25, value = 'e' .. cycle, label = 'e' .. cycle } }
    visual:queue_batch(batch)
  end

  local summary = renderer:summary(visual, {})
  test.eq(#summary.events, 2, 'only events from the last two cycles are retained')
  test.ok(table.concat(summary.text, '\n'):find('e1', 1, true) == nil, 'oldest cycle was dropped')
  test.ok(table.concat(summary.text, '\n'):find('e3', 1, true) ~= nil, 'newest cycle is retained')
end)

test.run('native summary is readable text from the event state', function()
  local renderer = native.new({ width = 16, height = 6 })
  local visual = visual_state.new()
  visual:queue_batch(make_batch('steps'))

  local summary = renderer:summary(visual, {})
  test.eq(summary.source, 'native', 'summary source tag')
  test.eq(summary.view, 'steps', 'summary view')
  test.eq(summary.window, 'strdl://visual/native', 'summary window')
  test.eq(summary.cycle, 4, 'summary cycle')
  test.eq(#summary.events, 2, 'summary events')
  test.ok(summary.text[1]:find('native steps', 1, true) ~= nil, 'summary header text')
  test.ok(table.concat(summary.text, '\n'):find('bd', 1, true) ~= nil, 'summary includes note label')
  test.ok(table.concat(summary.text, '\n'):find('note=36', 1, true) ~= nil, 'summary includes note number')
end)

test.run('native render replaces lines and clears previous extmarks', function()
  local renderer = native.new({ width = 16, height = 6 })
  local bufnr = new_buffer()

  local first = renderer:render(bufnr, make_batch('steps', {
    { onset = 0, duration = 0.25, value = 'bd', note = 36, label = 'bd' },
  }), { view = 'steps' })
  test.eq(#first.marks, 1, 'first render has one mark')

  local second = renderer:render(bufnr, make_batch('steps', {
    { onset = 0.25, duration = 0.25, value = 'hh', note = 42, label = 'hh' },
    { onset = 0.75, duration = 0.25, value = 'sd', note = 38, label = 'sd' },
  }), { view = 'steps' })
  test.eq(#second.marks, 2, 'second render has two marks')
  test.eq(mark_count(renderer, bufnr), 2, 'stale extmarks were cleared')
  test.eq(second.marks[1].label, 'hh', 'new event label appears in marks')
  test.ok(table.concat(second.lines, '\n'):find('h', 1, true) ~= nil, 'new event glyph appears in lines')

  test.eq(renderer:clear(bufnr), true, 'clear succeeds')
  test.eq(mark_count(renderer, bufnr), 0, 'clear removes extmarks')
end)

test.finish()
