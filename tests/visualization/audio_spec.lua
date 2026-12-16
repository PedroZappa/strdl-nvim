--- Analyser-driven scope and spectrum visualizers: samples, frames and colours.
--
-- Validates that analyser samples stay separate from pattern `source` events,
-- then checks geometry (baseline, line segments, bar rects), colours (dB values
-- normalized into bar heights) and payload shapes (`operations` and
-- `meta.uses_analyser`) emitted for the `strdl://visual/draw` window in
-- `float|split|buffer|focus` layouts.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.audio_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')
local scope = viz.visualizers.scope
local spectrum = viz.visualizers.spectrum

--- Assert that a numeric analyser value is within floating-point tolerance.
--
---@param actual any Value produced by sample normalization or frame geometry.
---@param expected number Expected numeric value.
---@param label string Assertion message.
---@throws Error through `test.ok` when the values differ beyond tolerance.
---@private
---@return nil Nothing; the function acts through side effects.
local function close(actual, expected, label)
  test.ok(type(actual) == 'number' and math.abs(actual - expected) < 1e-9, label)
end

test.run('analyser samples are bounded and kept separate from pattern events', function()
  local batch = viz.events.normalize_batch({
    cycle = 2,
    events = { { begin = 0, duration = 1 } },
    analyzer = {
      time = { 0, -0.5, 0.5, 'bad', 0.25 },
      frequency = { -80, -40, 0 },
    },
  })
  test.eq(#batch.events, 1, 'pattern events still normalized')
  test.eq(batch.analyzer and #batch.analyzer.time or 0, 4, 'invalid sample dropped')
  close(batch.analyzer.time[2], -0.5, 'negative time sample preserved')
  test.eq(#batch.analyzer.frequency, 3, 'frequency samples preserved')

  local many = {}
  for index = 1, 100 do
    many[index] = index / 100
  end
  local capped = assert(viz.events.normalize_analyzer({ time = many }))
  test.eq(#capped.time, 64, 'samples capped at the helper limit')
  test.eq(viz.events.normalize_analyzer({}), nil, 'empty analyser is not forwarded')
  test.eq(viz.events.normalize_analyzer('bad'), nil, 'invalid analyser is rejected')
end)

test.run('scope aligns to the first trigger crossing', function()
  local samples = { 0.5, -0.1, -0.5, 0.2 }
  test.eq(scope.trigger_index(samples, 0, false), 1, 'alignment can be disabled')
  test.eq(scope.trigger_index(samples, 0, true), 2, 'falls at the first negative crossing')
  test.eq(scope.trigger_index({ 0.1, 0.2 }, 0, true), 1, 'no crossing falls back to start')
  test.eq(scope.trigger_index({}, 0, true), 1, 'empty samples fall back to start')
end)

test.run('scope frames use real samples and a baseline without data', function()
  local empty = scope.frame({}, { width = 500, height = 60 })
  test.eq(empty.meta.baseline, true, 'missing analyser yields a baseline')
  test.eq(#empty.operations, 2, 'clear plus baseline')
  close(empty.operations[2].y1, 45, 'baseline at default pos')
  close(empty.operations[2].y2, 45, 'baseline spans the width')
  close(empty.operations[2].x2, 500, 'baseline reaches full width')

  local samples = { 0.5, 1, -1 }
  local result = scope.frame(samples, { width = 500, height = 60,
    scale = 0.25, pos = 0.75, align = false })
  test.eq(result.meta.samples, 3, 'sample count recorded')
  test.eq(result.meta.segments, 2, 'one line per adjacent pair')
  close(result.operations[2].y1, 37.5, 'sample 0.5 maps above baseline')
  close(result.operations[2].y2, 30, 'sample 1 maps to 0.5 of the height')
  close(result.operations[3].y2, 60, 'sample -1 maps to the bottom')
  close(result.operations[3].x2, 500 * 2 / 3, 'last segment uses the upstream slice stride')
  test.eq(result.operations[2].thickness, 3, 'upstream default thickness')
  test.eq(result.meta.uses_analyser, true, 'frame marked as analyser-driven')
end)

test.run('spectrum frames normalize dB samples into bars', function()
  local result = spectrum.frame({ -80, -40, 0, 10 },
    { width = 200, height = 200, min = -80, max = 0 })
  test.eq(#result.operations, 5, 'clear plus four bars')
  test.eq(result.operations[2].op, 'rect', 'bar shape')
  close(result.operations[2].normalized, 0, 'minimum dB maps to zero')
  close(result.operations[3].normalized, 0.5, 'midpoint dB maps to half')
  close(result.operations[4].normalized, 1, 'maximum dB maps to full scale')
  close(result.operations[5].normalized, 1, 'over-range dB is clamped')
  close(result.operations[4].h, 50, 'bar height from scale and canvas')
  close(result.operations[4].y, 125, 'bar top from pos and lean')
  test.eq(result.meta.bars, 4, 'bar count recorded')
  test.eq(result.meta.uses_analyser, true, 'frame marked as analyser-driven')

  local invalid = spectrum.frame({}, { min = 0, max = 0 })
  test.eq(#invalid.operations, 1, 'no samples means only a clear')
  close(spectrum.normalized(-40, 0, 0), 0, 'invalid db range does not divide by zero')
end)

test.finish()
