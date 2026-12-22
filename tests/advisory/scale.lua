--- Advisory-only scale benchmark for measured Lua hot paths; never a CI gate.
--
-- Exercises three scale-dependent paths on a synthetic 6780-line buffer and a
-- 629-entry expanded reference sidebar: `source_map.event_range`,
-- `visual/source_highlight.tick` with 8 concurrent events, and
-- `sidebar.refresh` / `sidebar.filter`. Uses fakes only, gates nothing and
-- emits no telemetry. Run with `make perf-scale`.
---@module 'tests.advisory.scale'

local root = vim.env.STRDL_ROOT or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local uv = vim.uv or vim.loop
local config = require('strdl.config')
local runtime = require('strdl.runtime')
local eval_mod = require('strdl.eval')
local source_map = require('strdl.source_map')
local source_highlight = require('strdl.visual.source_highlight')
local sidebar = require('strdl.sidebar')
local reference = require('strdl.reference')
local fake_runtime = require('tests.harness.fake_runtime')

--- Return a high-resolution millisecond timestamp.
---@return number Milliseconds on a monotonic clock.
---@private
local function now_ms()
  return (uv and uv.hrtime and uv.hrtime() or os.clock() * 1e9) / 1e6
end

--- Summarise duration samples with mean, median and nearest-rank p95.
---@param values number[] Samples in milliseconds.
---@return string One-line summary suitable for local advisory output.
---@private
local function summarize(values)
  table.sort(values)
  local sum = 0
  for _, value in ipairs(values) do sum = sum + value end
  return string.format('n=%d mean=%.3f median=%.3f p95=%.3f',
    #values, sum / #values,
    values[math.ceil(#values * 0.5)], values[math.ceil(#values * 0.95)])
end

--- Build a repeatable large Strudel-like buffer.
---@param count number Number of lines to generate.
---@return string[] Generated buffer lines.
---@private
local function make_lines(count)
  local lines = {}
  for index = 1, count do
    lines[index] = '  note("bd hh [~ sd]").degradeBy(0.1) -- line ' .. index
  end
  return lines
end

local ok, cfg = config.setup({
  config_version = 1,
  runtime = { eval = { autostart = false } },
  reference = { sidebar = { enable = true } },
})
assert(ok, 'config setup succeeds')
local helper = fake_runtime.new({
  auto_responder = function(env)
    if env.method == 'hello' then
      return { helper_version = 'fake', protocol_version = 'strdl/1',
        strudel_packages = {}, chromium_version = 'fake', capabilities = {} }
    end
    return { state = 'ready' }
  end,
})
runtime.setup({
  config = cfg, provider = 'headless',
  transport_factory = function() return helper.transport end,
})
local session = assert(runtime.instance())
session:start()
eval_mod.setup(cfg)

local big = make_lines(6780)
local bufnr = vim.api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, big)
source_map.note_eval({
  bufnr = bufnr,
  range = { start_row = 0, start_col = 0, end_row = 10, end_col = 0 },
  code = table.concat(vim.list_slice(big, 1, 10), '\n'),
  session = 'scale',
})
local anchor = source_map.resolve({ bufnr = bufnr, session = 'scale' })

local samples = {}
for _ = 1, 100 do
  local started = now_ms()
  assert(source_map.event_range(anchor, { start = 10, ['end'] = 30 }),
    'event_range resolves')
  samples[#samples + 1] = now_ms() - started
end
print('SCALE source_map.event_range (6780 lines) ' .. summarize(samples))

local events = {}
for index = 1, 8 do
  events[index] = { begin = 0, duration = 100, active = true, onset = 0,
    source_range = { start = 10 + index * 30, ['end'] = 30 + index * 30 },
    color = '#ff0000' }
end
local apply_calls = 0
local fake_decorations = {
  PRIORITY = { overlay = 100 },
  apply = function() apply_calls = apply_calls + 1 end,
  clear = function() end,
}
source_highlight.setup({
  enable = true, bufnr = bufnr, decorations = fake_decorations,
  source_map = source_map, fps = 30, max_entries = 256,
})
source_highlight.ingest({ phase = 0.1, time = 0.1, playing = true, events = events })
samples = {}
for index = 1, 60 do
  local started = now_ms()
  source_highlight.tick(100 + index * 33.33)
  samples[#samples + 1] = now_ms() - started
end
print('SCALE source_highlight.tick (8 events, 6780 lines) '
  .. summarize(samples) .. ' apply_calls=' .. apply_calls)
source_highlight.shutdown()

sidebar.setup({ enable = true, default_section = 'reference' })
sidebar.open()
for _, category in ipairs(reference.categories()) do
  sidebar.expand_node('reference/' .. category.name)
end
samples = {}
for _ = 1, 10 do
  local started = now_ms()
  sidebar.refresh()
  samples[#samples + 1] = now_ms() - started
end
print('SCALE sidebar.refresh (629 entries, 9 expanded) ' .. summarize(samples))

samples = {}
for _ = 1, 10 do
  local started = now_ms()
  sidebar.filter('n')
  samples[#samples + 1] = now_ms() - started
end
print('SCALE sidebar.filter("n") ' .. summarize(samples))
sidebar.filter('')
sidebar.close()

local widgets = require('strdl.visual.widgets')
local big_text = table.concat(big, '\n')
samples = {}
for _ = 1, 10 do
  local started = now_ms()
  widgets.text_detect(big_text)
  samples[#samples + 1] = now_ms() - started
end
print('SCALE widgets.text_detect (6780 lines) ' .. summarize(samples))

samples = {}
for _ = 1, 20 do
  local started = now_ms()
  widgets.buffer_calls(bufnr)
  samples[#samples + 1] = now_ms() - started
end
print('SCALE widgets.buffer_calls warm (6780 lines) ' .. summarize(samples))

samples = {}
for _ = 1, 20 do
  local started = now_ms()
  source_map.note_eval({
    bufnr = bufnr,
    range = { start_row = 0, start_col = 0, end_row = 10, end_col = 0 },
    code = table.concat(vim.list_slice(big, 1, 256), '\n'),
    session = 'scale-index',
  })
  samples[#samples + 1] = now_ms() - started
end
print('SCALE source_map.note_eval (256 code lines / 6780 buffer) '
  .. summarize(samples))

vim.api.nvim_buf_delete(bufnr, { force = true })
