local M = {}

-- Bounded animation clock for inline widgets. It never starts a timer itself:
-- pattern-event batches advance it, and consumers flush at most one frame.
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  return {
    time = nil,
    cycle = nil,
    latest = nil,
    pending = nil,
    frames = 0,
    applied = 0,
    reduce_motion = opts.reduce_motion == true,
    hidden = false,
    paused = false,
  }
end

function M.update(clock, frame)
  if type(clock) ~= 'table' or type(frame) ~= 'table' then
    return false
  end
  local time = type(frame.time) == 'number' and frame.time or nil
  local cycle = type(frame.cycle) == 'number' and frame.cycle or nil
  if not time and not cycle then
    return false
  end
  if clock.hidden or clock.paused then
    return false
  end
  clock.pending = {
    time = time,
    cycle = cycle,
    phase = type(frame.phase) == 'number' and frame.phase or nil,
  }
  if time then
    clock.time = time
  end
  if cycle then
    clock.cycle = cycle
  end
  clock.frames = clock.frames + 1
  return true
end

function M.flush(clock)
  if type(clock) ~= 'table' or not clock.pending then
    return nil
  end
  local frame = clock.pending
  clock.pending = nil
  clock.latest = frame
  clock.applied = clock.applied + 1
  return frame
end

-- Fractional position within the current cycle. Reduced motion freezes the
-- sweep at a stable midpoint while discrete event state may still update.
function M.playhead(clock)
  if type(clock) ~= 'table' or clock.reduce_motion then
    return clock and clock.reduce_motion and 0.5 or nil
  end
  local frame = clock.latest or clock.pending
  if not frame or not frame.time or not frame.cycle then
    return nil
  end
  local phase = frame.phase or (frame.time - frame.cycle)
  return math.max(0, math.min(1, phase - math.floor(phase)))
end

function M.set_hidden(clock, hidden)
  if type(clock) ~= 'table' then
    return false
  end
  clock.hidden = hidden == true
  if clock.hidden then
    clock.pending = nil
  end
  return true
end

function M.set_paused(clock, paused)
  if type(clock) ~= 'table' then
    return false
  end
  clock.paused = paused == true
  if clock.paused then
    clock.pending = nil
  end
  return true
end

function M.set_reduced_motion(clock, enabled)
  if type(clock) ~= 'table' then
    return false
  end
  clock.reduce_motion = enabled == true
  return true
end

function M.status(clock)
  if type(clock) ~= 'table' then
    return {}
  end
  return {
    time = clock.time,
    cycle = clock.cycle,
    playhead = M.playhead(clock),
    frames = clock.frames,
    applied = clock.applied,
    pending = clock.pending ~= nil,
    hidden = clock.hidden,
    paused = clock.paused,
    reduce_motion = clock.reduce_motion,
  }
end

-- Defer buffer work out of fast events, matching the visual UI convention.
function M.call(fn)
  if type(fn) ~= 'function' then
    error('strdl.clock: callback must be a function', 2)
  end
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(fn)
    return false
  end
  fn()
  return true
end

return M
