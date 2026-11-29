-- Local advisory timing measurement. This script is intentionally outside
-- tests/run.sh and make check/verify: it uses fakes only, never gates CI, and
-- prints counters/durations without composition text or PNG payloads.

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local config = require('strdl.config')
local runtime = require('strdl.runtime')
local perf = require('strdl.perf')
local eval_module = require('strdl.eval')
local visual_state = require('strdl.visual.state')
local visual_stream = require('strdl.visual.stream')
local fake_runtime = require('tests.harness.fake_runtime')

local PNG_B64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg=='
local COMPOSITION_FIXTURE = 'composition_corpus_v1'
local COMPOSITIONS = {
  'note("bd hh [~ sd]")',
  'stack(note("bd"), note("hh*8").gain(0.4))',
  'note("<[bd sd] [hh cp]>").slow(2)',
  '$: bass note("c2 [e2 g2]").lpf(800)',
}

local function fail(message)
  error('[perf] ' .. message, 0)
end

local function env_int(name, default, minimum, maximum)
  local value = tonumber(vim.env[name])
  if value == nil then
    return default
  end
  value = math.floor(value)
  if value < minimum then
    return minimum
  end
  if value > maximum then
    return maximum
  end
  return value
end

local function now_ns()
  local uv = vim.uv or vim.loop
  if uv and uv.hrtime then
    return uv.hrtime()
  end
  return math.floor(os.clock() * 1000000000)
end

local function percentile(values, fraction)
  if #values == 0 then
    return 0
  end
  local sorted = {}
  for index = 1, #values do
    sorted[index] = values[index]
  end
  table.sort(sorted)
  local index = math.ceil(fraction * #sorted)
  if index < 1 then
    index = 1
  elseif index > #sorted then
    index = #sorted
  end
  return sorted[index]
end

local function count_over(values, budget)
  local count = 0
  for _, value in ipairs(values) do
    if value > budget then
      count = count + 1
    end
  end
  return count
end

local function peak_rss_kib()
  local file = io.open('/proc/self/status', 'r')
  if file then
    for line in file:lines() do
      local value = line:match('^VmHWM:%s*(%d+)')
      if value then
        file:close()
        return tonumber(value)
      end
    end
    file:close()
  end

  if vim.fn.executable('ps') == 1 then
    local output = vim.fn.system({ 'ps', '-o', 'rss=', '-p', tostring(vim.fn.getpid()) })
    local value = tostring(output):match('%d+')
    if value then
      return tonumber(value)
    end
  end
  return nil
end

local function tool_versions()
  local uv = vim.uv or vim.loop
  local uname = uv and uv.os_uname and uv.os_uname() or {}
  local host = table.concat({ tostring(uname.sysname or 'unknown'), tostring(uname.release or '') }, ' ')
  local version = vim.version()
  local nvim = table.concat({ version.major, version.minor, version.patch }, '.')
  local node = 'n/a'
  if vim.fn.executable('node') == 1 then
    node = vim.trim(vim.fn.system({ 'node', '--version' }))
  end
  return host, nvim, node
end

local eval_total = env_int('STRDL_PERF_EVAL_SAMPLES', 120, 10, 2000)
local frame_total = env_int('STRDL_PERF_FRAME_SAMPLES', 2000, 100, 20000)
local tick_ms = env_int('STRDL_PERF_TICK_MS', 5, 1, 100)
local seed = env_int('STRDL_PERF_SEED', 20261129, 1, 2147483646)

local ok, cfg = config.setup({
  config_version = 1,
  runtime = {
    eval = { autostart = false },
    performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true },
  },
  debug = { enable = false, level = 'info', include_code = false },
  visual = {
    image = { pause_when_hidden = false },
  },
})
if not ok then
  fail('config setup failed: ' .. table.concat(config.errors(), '; '))
end

eval_module.setup(cfg)

local helper = fake_runtime.new({
  auto_responder = function(envelope)
    if envelope.method == 'hello' then
      return {
        helper_version = 'fake',
        protocol_version = 'strdl/1',
        strudel_packages = {},
        chromium_version = 'fake',
        capabilities = {},
      }
    end
    if envelope.method == 'connect' then
      return { state = 'ready' }
    end
    if envelope.method == 'consent' then
      return { granted = true }
    end
    if envelope.method == 'evaluate' then
      return { ok = true }
    end
    return {}
  end,
})

runtime.setup({
  config = cfg,
  provider = 'headless',
  transport_factory = function()
    return helper.transport
  end,
})
local session = runtime.instance()
session:start()
session:grant_autoplay()

local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, COMPOSITIONS)

local pending_eval_start = nil
local record_eval_sample = false
local eval_samples = {}
local eval_errors = {}
local pre_autocmd = vim.api.nvim_create_autocmd('User', {
  pattern = 'StrdlEvalPre',
  callback = function()
    pending_eval_start = now_ns()
  end,
})
local post_autocmd = vim.api.nvim_create_autocmd('User', {
  pattern = 'StrdlEvalPost',
  callback = function()
    if pending_eval_start == nil then
      return
    end
    if record_eval_sample then
      eval_samples[#eval_samples + 1] = (now_ns() - pending_eval_start) / 1000000
    end
    pending_eval_start = nil
  end,
})

local stream = visual_stream.new({
  state = visual_state.new({ queue_limit = 4 }),
  session = session,
  pause_when_hidden = false,
  on_warning = function() end,
  on_frame = function() end,
})

local frame_samples = {}
local record_frame_sample = false
local dropped_before = 0
local function queue_frame(index)
  local frame = {
    stream_id = 'perf-draw',
    source = 'draw',
    view = 'pianoroll',
    window = 'strdl://visual/draw',
    seq = index,
    ts_ms = index,
    encoding = 'base64-png',
    mime = 'image/png',
    width = 1,
    height = 1,
    bytes = #vim.base64.decode(PNG_B64),
    data = PNG_B64,
  }
  local started = now_ns()
  local queued = stream:queue_frame(frame)
  if record_frame_sample then
    frame_samples[#frame_samples + 1] = (now_ns() - started) / 1000000
  end
  if queued == nil then
    eval_errors[#eval_errors + 1] = 'frame_rejected:' .. tostring(index)
  end
end

local function run_eval(index)
  local err
  eval_module.eval({
    bufnr = bufnr,
    scope = 'buffer',
    autostart = false,
    override_safety = false,
  }, function(e)
    err = e
  end)
  if err then
    eval_errors[#eval_errors + 1] = tostring(err.code or err.message or 'eval_failed') .. ':' .. index
  end
end

local function run_chunks(total, chunk_size, action, done)
  local processed = 0
  local function step()
    local count = math.min(chunk_size, total - processed)
    for offset = 1, count do
      action(processed + offset)
    end
    processed = processed + count
    if processed >= total then
      done()
    else
      vim.defer_fn(step, 0)
    end
  end
  step()
end

local finished = false
local function finish(tick_count, elapsed_ms)
  tick_count = tick_count or 0
  local uv = vim.uv or vim.loop
  if tick_count == 0 and elapsed_ms >= tick_ms then
    eval_errors[#eval_errors + 1] = 'timer_tick_missed'
  end

  stream:detach()
  session:quit(function() end)
  vim.api.nvim_del_autocmd(pre_autocmd)
  vim.api.nvim_del_autocmd(post_autocmd)
  vim.api.nvim_buf_delete(bufnr, { force = true })

  local snapshot = perf.snapshot({ history = eval_module.history({}) })
  if snapshot.complete ~= true or snapshot.advisory ~= true or snapshot.telemetry ~= false then
    eval_errors[#eval_errors + 1] = 'perf_snapshot_contract'
  end

  local host, nvim_version, node_version = tool_versions()
  local eval_budget = cfg.runtime.performance.eval_budget_ms
  local frame_budget = cfg.runtime.performance.frame_budget_ms
  local eval_median = percentile(eval_samples, 0.5)
  local eval_p95 = percentile(eval_samples, 0.95)
  local frame_median = percentile(frame_samples, 0.5)
  local frame_p95 = percentile(frame_samples, 0.95)
  local frame_rate_fps = frame_total > 0
    and (frame_total * 1000 / math.max(elapsed_ms, 1)) or 0
  if frame_total > 0 and frame_rate_fps <= 0 then
    eval_errors[#eval_errors + 1] = 'frame_rate_not_measured'
  end
  local dropped = stream.state.counters.dropped - dropped_before
  local peak_rss = peak_rss_kib()

  print('PERF advisory local synthetic measurement; not a CI gate')
  print('PERF host=' .. host .. ' nvim=' .. nvim_version .. ' node=' .. node_version)
  print('PERF fixture=' .. COMPOSITION_FIXTURE .. ' seed=' .. seed
    .. ' eval_samples=' .. #eval_samples .. ' frame_samples=' .. #frame_samples)
  print(string.format('PERF eval Pre->Post ms median=%.3f p95=%.3f budget=%.1f overruns=%d',
    eval_median, eval_p95, eval_budget, count_over(eval_samples, eval_budget)))
  print(string.format('PERF frame decode+queue ms median=%.3f p95=%.3f budget=%.1f overruns=%d drops=%d',
    frame_median, frame_p95, frame_budget, count_over(frame_samples, frame_budget), dropped))
  print(string.format('PERF frame throughput fps=%.1f samples=%d elapsed_ms=%.1f',
    frame_rate_fps, frame_total, elapsed_ms))
  print('PERF async tick_ms=' .. tick_ms .. ' ticks=' .. tick_count
    .. ' elapsed_ms=' .. string.format('%.1f', elapsed_ms))
  print('PERF peak_rss_kib=' .. (peak_rss or 'n/a')
    .. ' telemetry=false external_io=false')
  print(string.format('PERF row: | %s | %s | %s | %.3f | %.3f | %.3f | %.3f | %.1f | %d | %s | %s | %d |',
    host, nvim_version, node_version, eval_median, eval_p95,
    frame_median, frame_p95, frame_rate_fps, dropped, peak_rss or 'n/a', COMPOSITION_FIXTURE, seed))
  print('PERF counters eval=' .. snapshot.counters.eval.completed
    .. ' frame_queued=' .. snapshot.counters.frame.queued
    .. ' history=' .. snapshot.counters.history)

  finished = true
  if #eval_errors > 0 then
    fail('correctness failures: ' .. table.concat(eval_errors, ', '))
  end
end

local tick_count = 0
local uv = vim.uv or vim.loop
local tick_timer = uv and uv.new_timer and uv.new_timer() or nil
if not tick_timer then
  fail('no libuv timer available')
end
local work_started = now_ns()
tick_timer:start(tick_ms, tick_ms, function()
  tick_count = tick_count + 1
end)

record_eval_sample = false
for _ = 1, 10 do
  run_eval(0)
end
for index = 1, 200 do
  queue_frame(index)
end

perf.reset()
record_eval_sample = true
record_frame_sample = true
eval_samples = {}
frame_samples = {}
eval_errors = {}
dropped_before = stream.state.counters.dropped

run_chunks(eval_total, 10, run_eval, function()
  run_chunks(frame_total, 250, queue_frame, function()
    local elapsed_ms = (now_ns() - work_started) / 1000000
    tick_timer:stop()
    tick_timer:close()
    finish(tick_count, elapsed_ms)
  end)
end)

vim.wait(15000, function()
  return finished
end, 10)
if not finished then
  fail('advisory run did not finish within 15000 ms')
end
