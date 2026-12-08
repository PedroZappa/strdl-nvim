local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local clock = require('strdl.visual.clock')

test.run('new clock starts empty', function()
  local state = clock.new()
  test.eq(state.frames, 0, 'no frames yet')
  test.eq(state.applied, 0, 'no applied frames')
  test.eq(clock.playhead(state), nil, 'no playhead without time')
  test.eq(clock.flush(state), nil, 'nothing to flush')
end)

test.run('rapid batches coalesce to the latest frame', function()
  local state = clock.new()
  for cycle = 1, 100 do
    test.eq(clock.update(state, { cycle = cycle, time = cycle + 0.25 }), true, 'batch accepted')
  end
  test.eq(state.frames, 100, 'all batches counted')
  test.eq(state.pending.cycle, 100, 'latest batch pending')
  test.eq(clock.flush(state).cycle, 100, 'flush returns latest')
  test.eq(state.pending, nil, 'pending cleared')
  clock.flush(state)
  test.eq(state.applied, 1, 'only one frame applied')
end)

test.run('playhead is derived from scheduler time within the cycle', function()
  local state = clock.new()
  clock.update(state, { cycle = 3, time = 3.5 })
  clock.flush(state)
  test.eq(clock.playhead(state), 0.5, 'mid-cycle playhead')
  clock.update(state, { cycle = 3, time = 3.75 })
  clock.flush(state)
  test.eq(clock.playhead(state), 0.75, 'playhead advances')
end)

test.run('reduced motion freezes the sweep', function()
  local state = clock.new({ reduce_motion = true })
  clock.update(state, { cycle = 3, time = 3.9 })
  clock.flush(state)
  test.eq(clock.playhead(state), 0.5, 'playhead frozen at midpoint')
  test.eq(clock.status(state).reduce_motion, true, 'status reports reduced motion')
end)

test.run('hidden and paused clocks reject updates', function()
  local state = clock.new()
  test.eq(clock.set_hidden(state, true), true, 'hidden set')
  test.eq(clock.update(state, { cycle = 1, time = 1.2 }), false, 'hidden clock ignores batches')
  test.eq(clock.set_hidden(state, false), true, 'hidden cleared')
  test.eq(clock.set_paused(state, true), true, 'paused set')
  test.eq(clock.update(state, { cycle = 1, time = 1.2 }), false, 'paused clock ignores batches')
  test.eq(clock.set_paused(state, false), true, 'paused cleared')
  test.eq(clock.update(state, { cycle = 1, time = 1.2 }), true, 'clock accepts again')
end)

test.run('call runs immediately outside fast events', function()
  local ran = false
  test.eq(clock.call(function() ran = true end), true, 'immediate call reported')
  test.eq(ran, true, 'callback ran')
end)

test.finish()
