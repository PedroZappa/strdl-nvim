--- Frame scheduler: start/stop idempotence, frame errors and fast-event deferral.
--
-- Validates deterministic frame scheduling through an injected timer and clock,
-- that a failing frame callback is reported without halting subsequent frames,
-- and that a start from Neovim's fast event context is deferred. No real timer,
-- browser or `strdl://visual/draw|hydra|native` window is involved.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.scheduler_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local scheduler = require('strdl.visualization.core.scheduler')

--- Build an injected scheduler dependency set with deterministic timers.
--
-- Returns the scheduler state, the timer map and a probe closure exposing frame
-- and error counts. `overrides` may replace any injected callback.
---@param overrides table|nil Optional callbacks applied after the defaults.
---@return table Scheduler state created by `scheduler.new`.
---@return table Map of timer id to callback.
---@return fun(): number, table[] Probe returning `(frames, errors)`.
---@private
local function harness(overrides)
  local timers = {}
  local next_id = 0
  local frames = 0
  local errors = {}
  local opts = {
    interval = 10,
    now = function() return 100 end,
    in_fast_event = function() return false end,
    set_timer = function(_, callback)
      next_id = next_id + 1
      timers[next_id] = callback
      return next_id
    end,
    clear_timer = function(id) timers[id] = nil end,
    on_frame = function() frames = frames + 1 end,
    on_error = function(err) errors[#errors + 1] = tostring(err) end,
  }
  for key, value in pairs(overrides or {}) do
    opts[key] = value
  end
  local state = scheduler.new(opts)
  return state, timers, function()
    return state.frames, errors
  end
end

--- Fire one queued scheduler timer and remove it from the map.
--
---@param timers table Map of timer id to callback.
---@return boolean True when a callback was invoked, false when empty.
---@private
local function tick(timers)
  local id, callback = next(timers)
  if not id then
    return false
  end
  timers[id] = nil
  assert(callback ~= nil, 'queued timer callback')
  callback()
  return true
end

test.run('scheduler starts once and stops deterministically', function()
  local state, timers, counts = harness()
  test.eq(scheduler.start(state), true, 'first start succeeds')
  test.eq(scheduler.start(state), false, 'duplicate start rejected')
  test.eq(tick(timers), true, 'timer queued')
  local frames = counts()
  test.eq(frames, 1, 'frame callback ran')
  test.eq(scheduler.stop(state), true, 'stop succeeds')
  test.eq(next(timers), nil, 'timer cleared')
  test.eq(tick(timers), false, 'no queued work remains')
  test.eq(counts(), 1, 'no frames after stop')
end)

test.run('scheduler reports frame errors and keeps advancing', function()
  local calls = 0
  local state, timers, counts = harness({
    on_frame = function()
      calls = calls + 1
      if calls == 1 then
        error('boom')
      end
    end,
  })
  scheduler.start(state)
  tick(timers)
  tick(timers)
  local frames, errors = counts()
  test.eq(frames, 2, 'both frames attempted')
  test.eq(#errors, 1, 'one error reported')
  test.ok(errors[1]:find('boom', 1, true) ~= nil, 'error message preserved')
  scheduler.stop(state)
end)

test.run('fast event starts are deferred', function()
  local original = vim.schedule
  local scheduled
  rawset(vim, 'schedule', function(fn) scheduled = fn end)
  local state, timers = harness({ in_fast_event = function() return true end })
  scheduler.start(state)
  test.eq(scheduled ~= nil, true, 'start was scheduled')
  test.eq(next(timers), nil, 'no timer before scheduled callback')
  scheduled()
  test.ok(next(timers) ~= nil, 'timer queued after scheduled callback')
  vim.schedule = original
  scheduler.stop(state)
end)

test.finish()
