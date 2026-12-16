--- Deterministic spec for pianoroll option parsing in the visual widgets detector.
--
-- Parses every documented `@strudel/draw` pianoroll option, its numeric
-- boundaries, quoted values containing commas and parentheses, and the
-- fixture corpus. Detection is text-based and local: no parser build, real
-- browser, LSP server or evaluation is involved.
---@module 'tests.visual.pianoroll_options_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local widgets = require('strdl.visual.widgets')

--- Compare two values recursively by table contents.
--
-- Tables match only when they carry the same key set and recursively equal
-- values; non-tables compare with `==`. Used to assert exact parsed options.
---@param a any First value.
---@param b any Second value.
---@return boolean True when both values are structurally equal.
---@private
local function same(a, b)
  if type(a) ~= type(b) then
    return false
  end
  if type(a) ~= 'table' then
    return a == b
  end
  for key, value in pairs(a) do
    if not same(value, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

--- Parse one `_pianoroll` settings literal and return its options table.
--
-- Wraps the detector around a synthetic call and asserts that exactly one
-- call is found before returning its options.
---@param settings string Source text of the options literal.
---@return table Parsed options for the single detected widget.
---@private
local function parsed(settings)
  local calls = widgets.text_detect('note("c4 e4 g4")._pianoroll(' .. settings .. ')')
  test.eq(#calls, 1, 'one call parsed for ' .. settings:sub(1, 32))
  return calls[1].options
end

-- Authoritative option set: vendored @strudel/draw pianoroll wrapper and painter.
--- Every documented pianoroll option parses with its own value.
test.run('every documented pianoroll option parses with its own value', function()
  local cases = {
    ['{ cycles: 1 }'] = { cycles = 1 },
    ['{ playhead: 0 }'] = { playhead = 0 },
    ['{ overscan: 2 }'] = { overscan = 2 },
    ['{ hideNegative: true }'] = { hideNegative = true },
    ['{ id: 2 }'] = { id = 2 },
    ['{ flipTime: 1 }'] = { flipTime = 1 },
    ['{ flipValues: 1 }'] = { flipValues = 1 },
    ['{ inactive: "#ff0000" }'] = { inactive = '#ff0000' },
    ['{ active: "#00ff00" }'] = { active = '#00ff00' },
    ['{ background: "#102030" }'] = { background = '#102030' },
    ['{ playheadColor: "blue" }'] = { playheadColor = 'blue' },
    ['{ smear: 0.5 }'] = { smear = 0.5 },
    ['{ minMidi: 40 }'] = { minMidi = 40 },
    ['{ maxMidi: 70 }'] = { maxMidi = 70 },
    ['{ autorange: 1 }'] = { autorange = 1 },
    ['{ timeframe: 2 }'] = { timeframe = 2 },
    ['{ fold: 2 }'] = { fold = 2 },
    ['{ vertical: true }'] = { vertical = true },
    ['{ labels: true }'] = { labels = true },
    ['{ fill: 0 }'] = { fill = 0 },
    ['{ fillActive: true }'] = { fillActive = true },
    ['{ strokeActive: false }'] = { strokeActive = false },
    ['{ stroke: "yellow" }'] = { stroke = 'yellow' },
    ['{ hideInactive: 1 }'] = { hideInactive = 1 },
    ['{ colorizeInactive: 0 }'] = { colorizeInactive = 0 },
    ['{ fontFamily: "monospace" }'] = { fontFamily = 'monospace' },
  }
  for settings, expected in pairs(cases) do
    test.ok(same(parsed(settings), expected), settings .. ' parses exactly')
  end
end)

--- Numeric boundaries and option interactions parse without loss.
test.run('pianoroll numeric boundaries and interactions parse', function()
  test.ok(same(parsed('{ cycles: 0 }'), { cycles = 0 }), 'zero cycles')
  test.ok(same(parsed('{ cycles: 8 }'), { cycles = 8 }), 'large cycles')
  test.ok(same(parsed('{ playhead: 1 }'), { playhead = 1 }), 'playhead at end')
  test.ok(same(parsed('{ minMidi: 100, maxMidi: 20 }'), { minMidi = 100, maxMidi = 20 }),
    'inverted range')
  test.ok(same(parsed('{ fold: 0 }'), { fold = 0 }), 'zero fold')
  test.ok(same(parsed('{ smear: 1 }'), { smear = 1 }), 'full smear')
  test.ok(same(parsed('{ vertical: true, labels: true, fillActive: true }'),
    { vertical = true, labels = true, fillActive = true }), 'vertical label fill interaction')
  test.ok(same(parsed('{ autorange: 1, minMidi: 40, maxMidi: 70 }'),
    { autorange = 1, minMidi = 40, maxMidi = 70 }), 'autorange interaction')
end)

--- Quoted commas, parentheses and the full key set survive parsing.
test.run('quoted commas parentheses and many keys survive parsing', function()
  test.ok(same(parsed('{ background: "rgba(0,0,0,0.5)", labels: true, cycles: 2 }'), {
    background = 'rgba(0,0,0,0.5)', labels = true, cycles = 2,
  }), 'quoted comma and parentheses do not truncate options')
  test.ok(same(parsed('{ background: "rgb(10,20,30)", playhead: 0.25 }'), {
    background = 'rgb(10,20,30)', playhead = 0.25,
  }), 'quoted nested parentheses parse')
  local many = parsed('{ cycles: 2, playhead: 0.25, overscan: 1, hideNegative: true, '
    .. 'flipTime: 1, flipValues: 1, inactive: "#4444ff", active: "#ffdd00", '
    .. 'background: "#001122", playheadColor: "white", smear: 0.25, '
    .. 'minMidi: 30, maxMidi: 80, autorange: 1, fold: 2, vertical: true, '
    .. 'labels: true, fill: 1, fillActive: true, strokeActive: false, '
    .. 'stroke: "white", hideInactive: 0, colorizeInactive: 1, '
    .. 'fontFamily: "monospace", id: 1 }')
  local count = 0
  for _ in pairs(many) do count = count + 1 end
  test.eq(count, 25, 'all 25 documented keys survive the old 16-key limit')
end)

--- Pianoroll fixture files stay detectable with the expected call counts.
test.run('pianoroll settings fixtures stay detectable', function()
  local directory = root .. '/tests/fixtures/inline/'
  local expected = {
    ['pianoroll-options-geometry.strudel'] = 12,
    ['pianoroll-options-style.strudel'] = 13,
    ['pianoroll-options-range.strudel'] = 7,
    ['pianoroll-options-interactions.strudel'] = 9,
    ['pianoroll-options-many.strudel'] = 1,
  }
  for name, count in pairs(expected) do
    local file = assert(io.open(directory .. name, 'r'))
    local code = file:read('*a')
    file:close()
    local calls = widgets.text_detect(code)
    test.eq(#calls, count, name .. ' call count')
    for _, call in ipairs(calls) do
      test.eq(call.name, '_pianoroll', name .. ' only contains pianoroll')
      test.ok(type(call.options) == 'table', name .. ' exposes an options table')
    end
  end
end)

test.finish()
