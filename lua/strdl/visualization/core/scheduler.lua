local M = {}

local DEFAULT_INTERVAL = 83

local function default_now()
  local uv = vim.uv or vim.loop
  return uv and type(uv.now) == 'function' and uv.now() or os.clock() * 1000
end

local function default_fast_event()
  return type(vim.in_fast_event) == 'function' and vim.in_fast_event() or false
end

local function default_set_timer(interval, callback)
  if type(vim.defer_fn) == 'function' then
    return vim.defer_fn(callback, interval)
  end
  return nil
end

local function default_clear_timer(timer)
  if timer and type(vim.fn.timer_stop) == 'function' then
    pcall(vim.fn.timer_stop, timer)
  end
end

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

local function defer(state, callback)
  if state.in_fast_event() then
    if type(vim.schedule) == 'function' then
      vim.schedule(callback)
      return
    end
  end
  callback()
end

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

function M.status(state)
  return {
    running = state.running,
    interval = state.interval,
    frames = state.frames,
    errors = state.errors,
  }
end

return M
