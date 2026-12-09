local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local animation = require('strdl.visual.animation')
local clock = require('strdl.visual.clock')

local function state_at(time, cycle, reduce_motion)
  local state = clock.new({ reduce_motion = reduce_motion == true })
  clock.update(state, { time = time, cycle = cycle })
  clock.flush(state)
  return state
end

local function frame_text(frame)
  local out = ''
  for _, line in ipairs(frame.chunks) do
    for _, chunk in ipairs(line) do
      out = out .. chunk[1]
    end
    out = out .. '\n'
  end
  return out
end

local function playhead_column(frame)
  for index, chunk in ipairs(frame.chunks[2]) do
    if chunk[1] == '|' then
      return index
    end
  end
  return nil
end

test.run('playhead moves with the animation clock', function()
  local widgets = { { name = '_pianoroll', text = 'c4 e4 g4 b4', row = 0 } }
  local early = animation.frames(widgets, { cycle = 3, time = 3.25, events = {} }, state_at(3.25, 3))
  local late = animation.frames(widgets, { cycle = 3, time = 3.75, events = {} }, state_at(3.75, 3))
  test.eq(#early, 1, 'one frame per widget')
  test.eq(playhead_column(early[1]), 17, 'playhead stays centred in the four-cycle window')
  test.eq(playhead_column(late[1]), 17, 'playhead is time-invariant like the REPL')
  test.ok(frame_text(early[1]):find('t=0.25', 1, true) ~= nil, 'early phase in header')
  test.ok(frame_text(late[1]):find('t=0.75', 1, true) ~= nil, 'late phase in header')
  test.ok(frame_text(early[1]) ~= frame_text(late[1]), 'header advances with playback')
end)

test.run('sounding events highlight their step', function()
  local widgets = { { name = '_punchcard', text = 'bd sd hh cp', row = 0 } }
  local batch = {
    cycle = 3, time = 3.5,
    events = {
      { onset = 0.6, begin = 3.6, ['end'] = 3.85, duration = 0.25, note = 60, active = true },
      { onset = 0.7, begin = 3.7, ['end'] = 3.95, duration = 0.25, note = 64, active = false },
    },
  }
  local frames = animation.frames(widgets, batch, state_at(3.5, 3))
  test.eq(frames[1].chunks[2][19][1], '#', 'sounding step is drawn')
  test.eq(frames[1].chunks[2][19][2], 'StrdlVisualNote', 'sounding step highlighted')
  test.eq(frames[1].chunks[3][22][2], 'Comment', 'inactive step stays quiet')
  test.eq(#frames[1].chunks, 3, 'one grid row per distinct pitch')
end)

test.run('reduced motion freezes the playhead', function()
  local widgets = { { name = '_pianoroll', text = 'c4 e4 g4 b4', row = 0 } }
  local first = animation.frames(widgets, { cycle = 3, time = 3.1, events = {} }, state_at(3.1, 3, true))
  local second = animation.frames(widgets, { cycle = 3, time = 3.9, events = {} }, state_at(3.9, 3, true))
  test.eq(frame_text(first[1]), frame_text(second[1]), 'no sweep under reduced motion')
  test.eq(playhead_column(first[1]), 17, 'frozen midpoint marker')
end)

test.run('_animate falls back to a bounded native grid', function()
  local widgets = {
    { name = '_animate', text = 'c4 e4', row = 0, options = { smear = 0.25 } },
  }
  local batch = {
    cycle = 2, time = 2.5,
    events = { { onset = 0.5, begin = 2.5, ['end'] = 2.75, active = true, color = 'red' } },
  }
  local frames = animation.frames(widgets, batch, state_at(2.5, 2))
  test.eq(#frames, 1, 'one frame for _animate')
  local text = frame_text(frames[1])
  test.ok(text:find('strdl inline _animate', 1, true) ~= nil, 'named header')
  test.ok(text:find('smear=0.25', 1, true) ~= nil, 'smear option reaches the fallback')
  test.eq(#frames[1].chunks, 3, 'bounded header, beat, and step rows')

  local frozen_first = animation.frames(widgets, batch, state_at(2.1, 2, true))
  local frozen_second = animation.frames(widgets, batch, state_at(2.9, 2, true))
  test.eq(frame_text(frozen_first[1]), frame_text(frozen_second[1]), 'reduced motion freezes the sweep')
end)

test.run('render writes animated frames into the inline namespace', function()
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, { 'note("c4 e4")._pianoroll()' })
  local renderer = require('strdl.visual.inline').new({ max_lines = 18 })
  local widgets = { { name = '_pianoroll', text = 'c4 e4', row = 0 } }
  local frames = animation.frames(widgets, { cycle = 1, time = 1.25, events = {} }, state_at(1.25, 1))
  test.eq(renderer:render_frames(bufnr, frames), true, 'frames rendered')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, renderer.ns, 0, -1, { details = true })
  test.eq(#marks, 1, 'one extmark for the widget')
  local text = vim.inspect(marks[1][4].virt_lines)
  test.ok(text:find('|', 1, true) ~= nil, 'playhead glyph present')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.run('pitchwheel highlights active pitch classes', function()
  local widgets = { {
    name = '_pitchwheel', text = '', row = 0,
    options = { edo = 12 },
  } }
  local batch = {
    cycle = 1, time = 1.5,
    events = {
      { onset = 0.1, note = 60, active = true },
      { onset = 0.2, note = 64, active = false },
    },
  }
  local frames = animation.frames(widgets, batch, state_at(1.5, 1))
  test.eq(#frames, 1, 'pitchwheel frame produced')
  test.eq(#frames[1].chunks[2], 12, 'default edo grid')
  local lit = 0
  for _, cell in ipairs(frames[1].chunks[2]) do
    if cell[2] == 'StrdlVisualNote' then
      lit = lit + 1
    end
  end
  test.eq(lit, 1, 'only the active note lights a pitch class')
  test.ok(frame_text(frames[1]):find('root=36', 1, true) ~= nil, 'C2 root shown in header')
end)

test.run('spiral rotates with playback and freezes under reduced motion', function()
  local widgets = { {
    name = '_spiral', text = '', row = 0,
    options = { steady = 1 },
  } }
  local batch = {
    cycle = 2, time = 2.25,
    events = { { onset = 0.25, note = 64, active = true } },
  }
  local early = animation.frames(widgets, batch, state_at(2.25, 2))
  local late = animation.frames(widgets, batch, state_at(2.75, 2))
  test.eq(#early, 1, 'spiral frame produced')
  test.ok(#early[1].chunks > 3, 'spiral renders a grid')
  test.ok(frame_text(early[1]) ~= frame_text(late[1]), 'spiral changes with phase')
  local frozen_a = animation.frames(widgets, batch, state_at(2.25, 2, true))
  local frozen_b = animation.frames(widgets, batch, state_at(2.75, 2, true))
  test.eq(frame_text(frozen_a[1]), frame_text(frozen_b[1]), 'reduced motion freezes rotation')
end)

test.run('scope renders analyser samples and a flat line when absent', function()
  local widgets = { { name = '_scope', text = '', row = 0 } }
  local with_data = animation.frames(widgets, {
    cycle = 1, time = 1.1, analyzer = { time = { -1, 0, 1 } }, events = {},
  }, state_at(1.1, 1), { width = 12 })
  local text = frame_text(with_data[1])
  test.ok(text:find('samples=3', 1, true) ~= nil, 'sample count shown')
  test.ok(text:find('@', 1, true) ~= nil, 'peak amplitude rendered')
  local flat = animation.frames(widgets, { cycle = 1, time = 1.2, events = {} },
    state_at(1.2, 1), { width = 12 })
  test.ok(frame_text(flat[1]):find('-----', 1, true) ~= nil, 'missing analyser gives a flat line')
end)

test.run('spectrum keeps a bounded scrolling history', function()
  local widgets = { { name = '_spectrum', text = '', row = 0 } }
  local history = {}
  local opts = { width = 12, height = 3, bufnr = 7, history = history }
  local first = animation.frames(widgets, {
    cycle = 1, time = 1.1, analyzer = { frequency = { -90 } }, events = {},
  }, state_at(1.1, 1), opts)
  test.eq(#first[1].chunks, 2, 'one history line after first frame')
  animation.frames(widgets, {
    cycle = 1, time = 1.2, analyzer = { frequency = { -20 } }, events = {},
  }, state_at(1.2, 1), opts)
  local third = animation.frames(widgets, {
    cycle = 1, time = 1.3, analyzer = { frequency = { -60 } }, events = {},
  }, state_at(1.3, 1), opts)
  test.eq(#third[1].chunks, 4, 'header plus three bounded history lines')
  animation.frames(widgets, {
    cycle = 1, time = 1.4, analyzer = { frequency = { -10 } }, events = {},
  }, state_at(1.4, 1), opts)
  test.eq(#history[7], 3, 'history capped at configured height')
end)

test.run('event labels and colors reach inline frames', function()
  local widgets = { {
    name = '_pianoroll', text = 'bd sd hh cp', row = 0,
    options = { labels = true },
  } }
  local batch = {
    cycle = 3, time = 3.5,
    events = {
      {
        onset = 0.7, begin = 3.7, ['end'] = 3.95, duration = 0.25,
        note = 60, active = true, color = 'red', activeLabel = 'BD', label = 'bd',
      },
    },
  }
  local frames = animation.frames(widgets, batch, state_at(3.5, 3))
  test.eq(frames[1].chunks[2][18][1], 'B', 'active label glyph drawn at the event')
  test.eq(frames[1].chunks[2][18][2], 'StrdlVisualColorred', 'event color maps to a highlight')
end)

test.run('pianoroll honours reduced colour and ASCII modes', function()
  local widgets = { { name = '_pianoroll', text = 'bd sd', row = 0 } }
  local batch = {
    cycle = 3, time = 3.5,
    events = {
      { onset = 0.6, begin = 3.6, ['end'] = 3.85, duration = 0.25, note = 60,
        active = true, color = 'red' },
    },
  }
  local plain = animation.frames(widgets, batch, state_at(3.5, 3), {
    accessible = { no_color = true },
  })
  test.eq(plain[1].chunks[2][19][2], '', 'no_color removes highlight')
  local ascii = animation.frames(widgets, batch, state_at(3.5, 3), {
    accessible = { ascii_only = true },
  })
  test.ok(frame_text(ascii[1]):find('#', 1, true) ~= nil, 'ASCII glyphs remain readable')
end)

test.run('upstream geometry shapes replace the local frame', function()
  local widgets = { { name = '_pianoroll', text = 'c4', row = 0, options = {} } }
  local frames = animation.frames(widgets, {}, state_at(1.5, 1), {
    geometry = {
      { kind = 'rect', x = 0, y = 0, w = 250, h = 30, color = 'red', fill = true },
      { kind = 'text', x = 10, y = 12, text = 'c4' },
    },
    geometry_meta = { widget_type = '_pianoroll' },
  })
  test.eq(#frames, 1, 'one geometry frame')
  test.ok(frame_text(frames[1]):find('geometry widget=_pianoroll', 1, true) ~= nil,
    'widget attribution shown')
  test.ok(frame_text(frames[1]):find('#', 1, true) ~= nil, 'rects quantised to glyphs')
  test.ok(frame_text(frames[1]):find('c4', 1, true) ~= nil, 'text shape preserved')
end)

test.run('pitchwheel and spiral geometry use their own canvas sizes', function()
  local shapes = { { kind = 'arc', x = 100, y = 100, r = 12, color = 'white' } }
  local wheel = animation.frames(
    { { name = '_pitchwheel', text = '', row = 0, options = {} } }, {}, state_at(1.5, 1), {
      geometry = shapes, geometry_meta = { widget_type = '_pitchwheel' },
    })
  local spiral = animation.frames(
    { { name = '_spiral', text = '', row = 0, options = {} } }, {}, state_at(1.5, 1), {
      geometry = shapes, geometry_meta = { widget_type = '_spiral' },
    })
  test.ok(frame_text(wheel[1]):find('geometry widget=_pitchwheel', 1, true) ~= nil,
    'pitchwheel geometry attributed')
  test.ok(frame_text(spiral[1]):find('geometry widget=_spiral', 1, true) ~= nil,
    'spiral geometry attributed')
  test.ok(frame_text(wheel[1]):find('o', 1, true) ~= nil, 'arc quantised on the wheel grid')
end)

test.finish()
