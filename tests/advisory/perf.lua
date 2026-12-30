--- Advisory-only local timing measurement for strdl.nvim; never a CI gate.
--
-- Runs synthetic evaluation and visual-frame workloads against fake runtime
-- and visual state, then prints median/p95 durations, budget overruns,
-- throughput and peak RSS. It is intentionally outside `tests/run.sh` and
-- `make check` / `make verify`: it uses fakes only, gates nothing and prints
-- counters without composition text or PNG payloads. Sample counts, tick
-- interval and seed come from `STRDL_PERF_*` environment variables.
---@module 'tests.advisory.perf'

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
local visual_runtime = require('strdl.visual.runtime')
local fake_runtime = require('tests.harness.fake_runtime')

local PNG_B64 = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg=='
local COMPOSITION_FIXTURE = 'composition_corpus_v1'
local R142_ADVISORY_P99_MS = 2.0
local PNG_PATH = vim.fn.tempname() .. '.png'
do
  local png = assert(io.open(PNG_PATH, 'wb'))
  png:write(vim.base64.decode(PNG_B64))
  png:close()
end
local COMPOSITIONS = {
  'note("bd hh [~ sd]")',
  'stack(note("bd"), note("hh*8").gain(0.4))',
  'note("<[bd sd] [hh cp]>").slow(2)',
  '$: bass note("c2 [e2 g2]").lpf(800)',
}

--- Abort the advisory run with a prefixed error.
---@param message string Diagnostic text appended to the `[perf]` prefix.
---@throws Error raised at level 0 so no source line is reported.
---@private
---@return nil Nothing; the function acts through side effects.
local function fail(message)
  error('[perf] ' .. message, 0)
end

--- Read a clamped integer setting from a `STRDL_PERF_*` environment variable.
---@param name string Variable name looked up in `vim.env`.
---@param default number Value used when the variable is unset or empty.
---@param minimum number Inclusive lower bound applied after flooring.
---@param maximum number Inclusive upper bound applied after flooring.
---@return number The floored and clamped configuration value.
---@private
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

--- Return a high-resolution monotonic timestamp in nanoseconds.
--
-- Uses libuv `hrtime` when available and falls back to `os.clock`.
---@return number Nanosecond timestamp used to derive duration samples.
---@private
local function now_ns()
  local uv = vim.uv or vim.loop
  if uv and uv.hrtime then
    return uv.hrtime()
  end
  return math.floor(os.clock() * 1000000000)
end

--- Compute a nearest-rank percentile over a sample list.
--
-- Sorts a copy of `values`, leaving the input untouched, and clamps the rank to
-- the list bounds. Returns 0 for an empty sample list.
---@param values number[] Duration samples in milliseconds.
---@param fraction number Rank fraction in `[0, 1]`, for example `0.95`.
---@return number The sampled value at the computed rank, or 0 when empty.
---@private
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

--- Count samples that exceed a latency budget.
---@param values number[] Duration samples in milliseconds.
---@param budget number Budget threshold in milliseconds.
---@return number Count of samples strictly greater than `budget`.
---@private
local function count_over(values, budget)
  local count = 0
  for _, value in ipairs(values) do
    if value > budget then
      count = count + 1
    end
  end
  return count
end

--- Report peak resident memory in KiB from local process information.
--
-- Reads `VmHWM` from `/proc/self/status` and falls back to `ps -o rss=`. This
-- is local-only; no network or telemetry I/O is performed.
---@return number|nil Peak RSS in KiB, or nil when neither source is available.
---@private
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

--- Collect host and tool version strings for the advisory report.
---@return string Host OS name and release reported by libuv `os_uname`.
---@return string Neovim version as `major.minor.patch`.
---@return string Node `--version` output, or `'n/a'` when Node is absent.
---@private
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
local session = assert(runtime.instance(), 'runtime session')
session:start()
session:grant_autoplay()

local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, COMPOSITIONS)

local pending_eval_start = nil
local record_eval_sample = false
local record_auto_eval_sample = false
local eval_samples = {}
local auto_eval_samples = {}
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
    if record_auto_eval_sample then
      auto_eval_samples[#auto_eval_samples + 1] = (now_ns() - pending_eval_start) / 1000000
    elseif record_eval_sample then
      eval_samples[#eval_samples + 1] = (now_ns() - pending_eval_start) / 1000000
    end
    pending_eval_start = nil
  end,
})

local render_calls = 0
local renderer = {
  setup = function() end,
  render = function()
    render_calls = render_calls + 1
    return true
  end,
  clear = function() end,
  clear_all = function() end,
  status = function() return { images = render_calls } end,
}
visual_runtime.setup({
  enable = true, editor = {}, session = session,
  image_backend = 'vim.ui.img', image_renderer = renderer,
})
visual_runtime.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })

local frame_samples = {}
local record_frame_sample = false
local rendered_before = 0
--- Deliver one synthetic inline-image frame and optionally time it.
--
-- Calls the current `strdl.visual.runtime` bridge with a minimal 1x1 PNG path,
-- matching the `visual_image` contract used by the hidden helper. An unhandled
-- event is recorded as an `eval_errors` entry; measured handling times are
-- appended to `frame_samples` only while `record_frame_sample` is enabled.
---@param index number Sequence number used for `widget_key` and error tags.
---@note Reads and writes module-local advisory sample state.
---@private
---@return nil Nothing; the function acts through side effects.
local function queue_frame(index)
  local event = {
    type = 'visual_image',
    params = {
      widget_type = '_pianoroll',
      widget_key = '_pianoroll:0',
      path = PNG_PATH,
      seq = index,
      ts_ms = index,
      source = 'canvas',
      width = 1,
      height = 1,
    },
  }
  local started = now_ns()
  local handled = visual_runtime.on_event(event)
  if record_frame_sample then
    frame_samples[#frame_samples + 1] = (now_ns() - started) / 1000000
  end
  if not handled then
    eval_errors[#eval_errors + 1] = 'frame_rejected:' .. tostring(index)
  end
end

--- Run one whole-buffer evaluation and capture any reported error.
--
-- Calls `eval_module.eval` with the scratch buffer and adapter options set up
-- by the harness; callback errors are appended to module-local `eval_errors`.
---@param index number Sample index used in error identifiers.
---@private
---@return nil Nothing; the function acts through side effects.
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

--- Run one whole-buffer auto-eval and capture any reported error.
--
-- Uses the same scratch buffer as `run_eval` with `auto_eval = true`, R-142's
-- second Lua-side workload. Errors are appended to module-local `eval_errors`.
---@param index number Sample index used in error identifiers.
---@private
---@return nil Nothing; the function acts through side effects.
local function run_auto_eval(index)
  local err
  eval_module.eval({
    bufnr = bufnr,
    scope = 'buffer',
    autostart = false,
    auto_eval = true,
  }, function(e)
    err = e
  end)
  if err then
    eval_errors[#eval_errors + 1] = 'auto_eval_failed:' .. index
  end
end

--- Process a number of samples in bounded, non-blocking chunks.
--
-- Schedules each chunk with `vim.defer_fn` so the advisory run does not block
-- Neovim's main loop, then calls `done` once the final chunk completes.
---@param total number Total number of actions to invoke.
---@param chunk_size number Maximum actions executed per scheduled step.
---@param action callback Invoked once per sample with its 1-based index.
---@param done callback Invoked after the final chunk completes.
---@private
---@return nil Nothing; the function acts through side effects.
local function run_chunks(total, chunk_size, action, done)
  local processed = 0
  --- Process the next chunk and reschedule or signal completion.
  --
  -- Closes over `run_chunks`' `processed` counter and the caller's `done`
  -- callback; takes no parameters and returns nothing.
  ---@private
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
local finished_quit = false
local tick_timer = nil
--- Stop the tick timer and remove the temporary PNG on every exit path.
---@return nil Nothing; the function acts through side effects.
---@private
local function cleanup()
  if tick_timer and not tick_timer:is_closing() then
    tick_timer:stop()
    tick_timer:close()
  end
  vim.fn.delete(PNG_PATH)
end

--- Tear down the synthetic run, validate the contract and report results.
--
-- Detaches the visual stream, quits the session, deletes autocommands and the
-- scratch buffer, checks the `strdl.perf` snapshot contract, then prints
-- host/tool versions, sample counts, median/p95 durations, budget overruns,
-- throughput, tick health, peak RSS and a markdown row. A recorded
-- correctness error aborts the run through `fail`.
---@param tick_count number|nil Observed libuv timer ticks; defaults to 0.
---@param elapsed_ms number|nil Wall-clock duration in milliseconds.
---@throws Error when any correctness error was recorded during the run.
---@private
---@return nil Nothing; the function acts through side effects.
local function finish(tick_count, elapsed_ms)
  tick_count = tick_count or 0
  local uv = vim.uv or vim.loop
  if tick_count == 0 and elapsed_ms >= tick_ms then
    eval_errors[#eval_errors + 1] = 'timer_tick_missed'
  end

  visual_runtime.shutdown()
  session:quit(function() finished_quit = true end)
  vim.wait(5000, function() return finished_quit end, 10)
  cleanup()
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
  local rendered = render_calls - rendered_before
  local peak_rss = peak_rss_kib()

  print('PERF advisory local synthetic measurement; not a CI gate')
  print('PERF host=' .. host .. ' nvim=' .. nvim_version .. ' node=' .. node_version)
  print('PERF fixture=' .. COMPOSITION_FIXTURE .. ' seed=' .. seed
    .. ' eval_samples=' .. #eval_samples .. ' frame_samples=' .. #frame_samples)
  print(string.format('PERF eval Pre->Post ms median=%.3f p95=%.3f budget=%.1f overruns=%d',
    eval_median, eval_p95, eval_budget, count_over(eval_samples, eval_budget)))
  if #auto_eval_samples > 0 then
    local auto_sorted = { unpack(auto_eval_samples) }
    table.sort(auto_sorted)
    local eval_p99 = percentile(eval_samples, 0.99)
    local auto_p99 = percentile(auto_sorted, 0.99)
    print(string.format(
      'PERF R-142 percentiles ms eval p50=%.3f p95=%.3f p99=%.3f auto_eval p50=%.3f p95=%.3f p99=%.3f',
      percentile(eval_samples, 0.5), eval_p95, eval_p99,
      percentile(auto_sorted, 0.5), percentile(auto_sorted, 0.95),
      auto_p99))
    if eval_p99 > R142_ADVISORY_P99_MS or auto_p99 > R142_ADVISORY_P99_MS then
      print(string.format(
        'PERF R-142 ADVISORY WARN eval_p99=%.3f auto_eval_p99=%.3f limit=%.1f (not a gate)',
        eval_p99, auto_p99, R142_ADVISORY_P99_MS))
    end
  end
  print(string.format('PERF frame handle ms median=%.3f p95=%.3f budget=%.1f overruns=%d rejected=%d',
    frame_median, frame_p95, frame_budget, count_over(frame_samples, frame_budget), frame_total - rendered))
  print(string.format('PERF frame throughput fps=%.1f samples=%d elapsed_ms=%.1f',
    frame_rate_fps, frame_total, elapsed_ms))
  print('PERF async tick_ms=' .. tick_ms .. ' ticks=' .. tick_count
    .. ' elapsed_ms=' .. string.format('%.1f', elapsed_ms))
  print('PERF peak_rss_kib=' .. (peak_rss or 'n/a')
    .. ' telemetry=false external_io=false')
  print(string.format('PERF row: | %s | %s | %s | %.3f | %.3f | %.3f | %.3f | %.1f | %d | %s | %s | %d |',
    host, nvim_version, node_version, eval_median, eval_p95,
    frame_median, frame_p95, frame_rate_fps, frame_total - rendered,
    peak_rss or 'n/a', COMPOSITION_FIXTURE, seed))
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
tick_timer = uv and uv.new_timer and uv.new_timer() or nil
if not tick_timer then
  fail('no libuv timer available')
end
tick_timer = assert(tick_timer, 'no libuv timer available')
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
auto_eval_samples = {}
frame_samples = {}
eval_errors = {}
rendered_before = render_calls

run_chunks(eval_total, 10, run_eval, function()
  record_eval_sample = false
  record_auto_eval_sample = true
  run_chunks(eval_total, 10, run_auto_eval, function()
    record_auto_eval_sample = false
    run_chunks(frame_total, 250, queue_frame, function()
      local elapsed_ms = (now_ns() - work_started) / 1000000
      finish(tick_count, elapsed_ms)
    end)
  end)
end)

vim.wait(15000, function()
  return finished
end, 10)
if not finished then
  cleanup()
  fail('advisory run did not finish within 15000 ms')
end
