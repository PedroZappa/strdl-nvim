--- Timer-driven frame scheduler for visual refreshes.
--
-- Drives `on_frame(now)` at a configurable interval using injectable clock,
-- timer and fast-event hooks so tests stay deterministic. Work is deferred
-- through `vim.schedule` when started from a fast event context. A failing frame
-- increments `errors` and is reported through `on_error` while the loop keeps
-- running; `stop` cancels the pending timer. No rendering is done here.
---@module 'strdl.visualization.core.scheduler'

local M = {}

--- Default frame interval in milliseconds (about 12 fps).
---@private
local DEFAULT_INTERVAL = 83

--- Read a millisecond clock for frame timestamps.
--
-- Prefers `vim.uv`/`vim.loop` `now`, falling back to `os.clock() * 1000`.
---@return number Current time in milliseconds.
---@private
local function default_now()
  local uv = vim.uv or vim.loop
  return uv and type(uv.now) == 'function' and uv.now() or os.clock() * 1000
end

--- Report whether the current callback runs in Neovim's fast event context.
---@return boolean True when `vim.in_fast_event()` reports fast context.
---@private
local function default_fast_event()
  return type(vim.in_fast_event) == 'function' and vim.in_fast_event() or false
end

--- Schedule a callback after an interval using `vim.defer_fn`.
--
-- Returns nil when `vim.defer_fn` is unavailable; frame loops still run on
-- subsequent ticks driven by whichever hook was injected.
---@param interval number Delay in milliseconds.
---@param callback function Callback to schedule.
---@return any Timer handle from `vim.defer_fn`, or nil.
---@private
local function default_set_timer(interval, callback)
  if type(vim.defer_fn) == 'function' then
    return vim.defer_fn(callback, interval)
  end
  return nil
end

--- Cancel a previously scheduled timer, ignoring errors.
--
--- Neovim 0.13's `vim.defer_fn` returns a uv_timer_t handle, while older
--- versions return a numeric `timer_start` id. Both shapes are accepted so
--- stopping a frame loop never passes userdata to `timer_stop`.
---@param timer any Timer handle returned by `set_timer`; nil is a no-op.
---@private
---@return nil Nothing; the function acts through side effects.
local function default_clear_timer(timer)
  if not timer then return end
  if type(timer) == 'number' then
    if type(vim.fn.timer_stop) == 'function' then
      pcall(vim.fn.timer_stop, timer)
    end
  elseif type(timer) == 'userdata' and type(timer.stop) == 'function' then
    pcall(timer.stop, timer)
    if type(timer.close) == 'function' then
      pcall(timer.close, timer)
    end
  end
end

--- Create scheduler state with injectable timing hooks.
--
-- Defaults to an 83 ms interval. `now`, `set_timer`, `clear_timer` and
-- `in_fast_event` may be overridden for deterministic tests.
---@param opts table|nil Options: `interval`, `now`, `set_timer`, `clear_timer`,
--   `in_fast_event`, `on_frame`, `on_error`.
---@return table Scheduler state with `running`, `timer`, counters and hooks.
---@see strdl.visualization.core.scheduler.start
function M.new(opts)
  opts = type(opts) == 'table' and opts or {}
  return {
    interval = math.max(1, tonumber(opts.interval) or DEFAULT_INTERVAL),
    running = false,
    timer = nil,
    now = opts.now or default_now,
    set_timer = opts.set_timer or default_set_timer,
    clear_timer = opts.clear_timer or default_clear_timer,
    in_fast_event = opts.in_fast_event or default_fast_event,
    on_frame = opts.on_frame,
    on_error = opts.on_error,
    frames = 0,
    errors = 0,
  }
end

--- Run a callback outside Neovim's fast event context.
--
-- In fast context the callback is scheduled with `vim.schedule` when available;
-- otherwise it runs immediately.
---@param state table Scheduler state from `new`.
---@param callback function Work to run.
---@private
---@return nil Nothing; the function acts through side effects.
local function defer(state, callback)
  if state.in_fast_event() then
    if type(vim.schedule) == 'function' then
      vim.schedule(callback)
      return
    end
  end
  callback()
end

--- Execute one frame and schedule the next tick.
--
-- Calls `state.on_frame(state.now())` under `pcall`; failures increment
-- `errors` and are forwarded to `on_error`. Reschedules only while `running`
-- stays true, so `stop` called from inside a frame cancels the loop.
---@param state table Scheduler state from `new`.
---@private
---@return nil Nothing; the function acts through side effects.
local function frame(state)
  if not state.running then
    return
  end
  local ok, err = pcall(state.on_frame, state.now())
  if not ok then
    state.errors = state.errors + 1
    if state.on_error then
      pcall(state.on_error, err)
    end
  end
  state.frames = state.frames + 1
  if state.running then
    state.timer = state.set_timer(state.interval, function() frame(state) end)
  end
end

--- Start the frame loop.
--
-- Returns false when already running or when `on_frame` is not a function. The
-- first timer is armed through `defer`, so starting from a fast event context
-- is safe.
---@param state table Scheduler state from `new`.
---@return boolean True when the loop was started, false otherwise.
---@see strdl.visualization.core.scheduler.stop
function M.start(state)
  if state.running then
    return false
  end
  if type(state.on_frame) ~= 'function' then
    return false
  end
  state.running = true
  defer(state, function()
    if not state.running then
      return
    end
    state.timer = state.set_timer(state.interval, function() frame(state) end)
  end)
  return true
end

--- Stop the frame loop and cancel its pending timer.
--
-- Returns false when the loop was not running. Timer cancellation is delegated
-- to `state.clear_timer`.
---@param state table Scheduler state from `new`.
---@return boolean True when a running loop was stopped, false otherwise.
function M.stop(state)
  if not state.running then
    return false
  end
  state.running = false
  if state.timer then
    state.clear_timer(state.timer)
    state.timer = nil
  end
  return true
end

--- Return a read-only diagnostic snapshot of scheduler state.
---@param state table Scheduler state from `new`.
---@return table Status with `running`, `interval`, `frames` and `errors`.
function M.status(state)
  return {
    running = state.running,
    interval = state.interval,
    frames = state.frames,
    errors = state.errors,
  }
end

return M
