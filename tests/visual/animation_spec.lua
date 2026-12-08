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
    if chunk[1] == '>' then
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
  test.eq(playhead_column(early[1]), 2, 'quarter cycle marker')
  test.eq(playhead_column(late[1]), 4, 'three-quarter cycle marker')
  test.ok(frame_text(early[1]):find('t=0.25', 1, true) ~= nil, 'early phase in header')
  test.ok(frame_text(late[1]):find('t=0.75', 1, true) ~= nil, 'late phase in header')
end)

test.run('sounding events highlight their step', function()
  local widgets = { { name = '_punchcard', text = 'bd sd hh cp', row = 0 } }
  local batch = {
    cycle = 3, time = 3.5,
    events = { { onset = 0.5, duration = 0.25, value = 'hh', active = true } },
  }
  local frames = animation.frames(widgets, batch, state_at(3.5, 3))
  test.eq(frames[1].chunks[3][3][2], 'StrdlVisualNote', 'active step highlighted')
  test.eq(frames[1].chunks[3][1][2], 'Comment', 'inactive step stays quiet')
end)

test.run('reduced motion freezes the playhead', function()
  local widgets = { { name = '_pianoroll', text = 'c4 e4 g4 b4', row = 0 } }
  local first = animation.frames(widgets, { cycle = 3, time = 3.1, events = {} }, state_at(3.1, 3, true))
  local second = animation.frames(widgets, { cycle = 3, time = 3.9, events = {} }, state_at(3.9, 3, true))
  test.eq(frame_text(first[1]), frame_text(second[1]), 'no sweep under reduced motion')
  test.eq(playhead_column(first[1]), 3, 'frozen midpoint marker')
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
  test.ok(text:find('>', 1, true) ~= nil, 'playhead glyph present')
  vim.api.nvim_buf_delete(bufnr, { force = true })
end)

test.finish()
