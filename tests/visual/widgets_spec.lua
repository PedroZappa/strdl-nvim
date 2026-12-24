--- Deterministic spec for visual widget detection in source text.
--
-- Exercises `strdl.visual.widgets` text detection and parser paths against the
-- fixture corpus: chained and bare graphics methods, option literals,
-- multi-line calls, per-occurrence rows and keys. Detection is syntax-only and
-- local; no real browser, LSP server or evaluation is involved.
---@module 'tests.visual.widgets_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
-- Register the already-installed pinned parser so parser-first detection works.
require('strdl.ts').setup()
local widgets = require('strdl.visual.widgets')

local original_parser = vim.treesitter.get_string_parser
local original_node_text = vim.treesitter.get_node_text

--- Text detection finds chained and bare graphics methods.
test.run('text detection finds chained and bare graphics methods', function()
  local calls = widgets.text_detect(table.concat({
    'note("c4 e4")._pianoroll()',
    '_punchcard(s("bd sd"))',
    'note("c4").color("red")._foo("x")',
  }, '\n'))
  test.eq(#calls, 2, 'only graphics methods are detected')
  test.eq(calls[1].name, '_pianoroll', 'chained method name')
  test.eq(calls[1].text, 'c4 e4', 'receiver mini string')
  test.eq(calls[1].row, 0, 'first call source row')
  test.eq(calls[2].name, '_punchcard', 'bare shorthand name')
  test.eq(calls[2].text, 'bd sd', 'nested mini string')
  test.eq(calls[2].row, 1, 'second call source row')
  test.eq(calls[1].source, 'text', 'text detection is labeled')
end)

--- Variable-backed graphics calls keep an anchor from their receiver name.
test.run('variable receivers are detected as graphics calls', function()
  local calls = widgets.text_detect(table.concat({
    'const p = note("c4 e4").gain(0.02);',
    'p._pianoroll()._punchcard()',
  }, '\n'))
  test.eq(#calls, 2, 'both chained variable calls are detected')
  test.eq(calls[1].name, '_pianoroll', 'first method name')
  test.eq(calls[1].text, 'p', 'variable receiver is the label')
  test.eq(calls[1].row, 1, 'first call sits on the chained line')
  test.eq(calls[2].name, '_punchcard', 'second method name')
  test.eq(calls[2].text, 'p', 'chained variable receiver is the label')
  test.eq(calls[2].row, 1, 'second call sits on the same line')
end)

--- Option literals are parsed without a Tree-sitter parser.
test.run('option literals are parsed without a parser', function()
  local calls = widgets.text_detect(
    'note("c4")._pianoroll({ cycles: 2, playhead: true, vertical: false, labels: true })')
  test.eq(#calls, 1, 'one widget found')
  test.eq(calls[1].options.cycles, 2, 'numeric option')
  test.eq(calls[1].options.playhead, true, 'boolean true option')
  test.eq(calls[1].options.vertical, false, 'boolean false option')
  test.eq(calls[1].options.labels, true, 'second boolean option')
end)

--- Text detection handles formatter-produced multi-line calls.
test.run('text detection handles formatter-produced multi-line calls', function()
  local calls = widgets.text_detect(table.concat({
    'note("c4 e4 g4")',
    '  .gain(0.02)',
    '  ._pianoroll(',
    '    {',
    '      cycles: 2,',
    '      vertical: true,',
    '      id: 1,',
    '    },',
    '  )',
  }, '\n'))
  test.eq(#calls, 1, 'the chained call is one widget')
  test.eq(calls[1].name, '_pianoroll', 'method is found on its own line')
  test.eq(calls[1].text, 'c4 e4 g4', 'receiver from an earlier line is kept')
  test.eq(calls[1].row, 2, 'source row points at the graphics call')
  test.eq(calls[1].col, 3, 'source column points at the method name')
  test.eq(calls[1].options.vertical, true, 'multi-line options are parsed')
  test.eq(calls[1].options.id, 1, 'every option survives formatting')
end)

--- `_animate` is detected with options and a stable fallback label.
test.run('_animate is detected with options and no quoted pattern', function()
  local calls = widgets.text_detect(table.concat({
    'note("c4")._animate({ smear: 0.25 })',
    '_animate()',
  }, '\n'))
  test.eq(#calls, 2, 'both chained and bare forms are detected')
  test.eq(calls[1].name, '_animate', 'plugin-specific widget name')
  test.eq(calls[1].text, 'c4', 'receiver mini string is the fallback label')
  test.eq(calls[1].options.smear, 0.25, 'smear option is parsed')
  test.eq(calls[2].text, 'animate', 'bare call gets a stable label')
end)

--- The parser path uses call expressions and member properties.
test.run('parser path uses call expressions and member properties', function()
  --- Build a fake Tree-sitter node for the parser-path test.
  ---@param kind string Node type name.
  ---@param text string Node text returned by `get_node_text`.
  ---@param fields table<string,any>|nil Named child fields.
  ---@param range number[]|nil Four-element node range.
  ---@param children table[]|nil Child nodes used by `iter_children`.
  ---@return table Fake node with `type`, `field`, `range` and `iter_children`.
  ---@private
  local function fake_node(kind, text, fields, range, children)
    return {
      _kind = kind, _text = text, _fields = fields or {}, _range = range or { 0, 0, 0, 1 },
      _children = children or {},
      type = function(self) return self._kind end,
      field = function(self, name)
        local value = self._fields[name]
        return value and { value } or {}
      end,
      range = function(self) return unpack(self._range) end,
      iter_children = function(self)
        local index = 0
        return function()
          index = index + 1
          return self._children[index]
        end
      end,
    }
  end
  local property = fake_node('identifier', '_pianoroll')
  local object = fake_node('call_expression', 'note("c4 e4")')
  local callee = fake_node('member_expression', 'note("c4 e4")._pianoroll', {
    property = property, object = object,
  })
  local arguments = fake_node('object', '{ cycles: 2, labels: true }')
  local call = fake_node('call_expression', 'note("c4 e4")._pianoroll({ cycles: 2 })', {
    ['function'] = callee, arguments = arguments,
  }, { 0, 0, 0, 12 })
  local tree = { root = function() return fake_node('program', '', {}, nil, { call }) end }

  rawset(vim.treesitter, 'get_string_parser', function()
    return { parse = function() return { tree } end }
  end)
  rawset(vim.treesitter, 'get_node_text', function(node)
    return node._text
  end)

  local calls, source = widgets.detect('note("c4 e4")._pianoroll({ cycles: 2 })')
  test.eq(source, 'parser', 'parser path selected')
  test.eq(#calls, 1, 'one parser-detected widget')
  test.eq(calls[1].name, '_pianoroll', 'method from member property')
  test.eq(calls[1].text, 'c4 e4', 'mini string from receiver node')
  test.eq(calls[1].options.cycles, 2, 'options from arguments node')
  test.eq(calls[1].source_range.start_row, 0, 'source range row')

  vim.treesitter.get_string_parser = original_parser
  vim.treesitter.get_node_text = original_node_text
end)

--- Fixture descriptors match the expected graphics-method corpus.
test.run('fixture corpus descriptors match expected methods', function()
  local directory = root .. '/tests/fixtures/inline/'
  local expected = vim.json.decode(table.concat({
    '{',
    '"fixtures":[',
    '{"file":"pianoroll.strudel","widget":"_pianoroll"},',
    '{"file":"pianoroll-options-geometry.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll"},',
    '{"file":"pianoroll-options-style.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll"},',
    '{"file":"pianoroll-options-range.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll"},',
    '{"file":"pianoroll-options-interactions.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll+_pianoroll"},',
    '{"file":"pianoroll-options-many.strudel","widget":"_pianoroll"},',
    '{"file":"pianoroll-two.strudel","widget":"_pianoroll+_pianoroll"},',
    '{"file":"same-line-two.strudel","widget":"_pianoroll+_pianoroll"},',
    '{"file":"mixed-heights.strudel","widget":"_animate+_pianoroll+_punchcard"},',
    '{"file":"spaced-lines.strudel","widget":"_pianoroll+_punchcard"},',
    '{"file":"punchcard.strudel","widget":"_punchcard"},',
    '{"file":"multiple.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_punchcard"},',
    '{"file":"widgets/widget-pianoroll.strudel","widget":"_pianoroll"},',
    '{"file":"widgets/widget-punchcard.strudel","widget":"_punchcard"},',
    '{"file":"widgets/widget-spiral.strudel","widget":"_spiral"},',
    '{"file":"widgets/widget-pitchwheel.strudel","widget":"_pitchwheel"},',
    '{"file":"widgets/widget-scope.strudel","widget":"_scope+_scope"},',
    '{"file":"widgets/widget-spectrum.strudel","widget":"_spectrum"},',
    '{"file":"widgets/widget-animate.strudel","widget":"_animate"},',
    '{"file":"widgets/combo-two.strudel","widget":"_pianoroll+_punchcard"},',
    '{"file":"widgets/combo-three.strudel","widget":"_pianoroll+_punchcard+_spiral"},',
    '{"file":"widgets/stress-five.strudel","widget":"_pianoroll+_pitchwheel+_punchcard+_spectrum+_spiral"},',
    '{"file":"widgets/stress-seven.strudel","widget":"_animate+_pianoroll+_pitchwheel+_punchcard+_scope+_spectrum+_spiral"},',
    '{"file":"widgets/stress-repeats.strudel","widget":"_pianoroll+_pianoroll+_pianoroll+_punchcard+_punchcard+_spiral+_spiral"}',
    ']}',
  }))
  for _, entry in ipairs(expected.fixtures) do
    local file = io.open(directory .. entry.file, 'r')
    file = assert(file, 'file is available')
    local code = file:read('*a')
    file = assert(file, 'file is available')
    file:close()
    local calls = widgets.text_detect(code)
    local names = {}
    for _, call in ipairs(calls) do
      names[#names + 1] = call.name
    end
    table.sort(names)
    local expected_names = vim.split(entry.widget, '+')
    table.sort(expected_names)
    test.eq(table.concat(names, ','), table.concat(expected_names, ','),
      entry.file .. ' methods match the corpus')
  end
end)

--- Multi-widget fixtures keep source rows and occurrence keys distinct.
test.run('multi-widget corpus keeps source rows and occurrence keys distinct', function()
  local directory = root .. '/tests/fixtures/inline/'
  --- Detect widgets in a named inline fixture file.
  ---@param name string Fixture file name under the inline directory.
  ---@return table[] Detected widget call descriptors.
  ---@private
  local function detect(name)
    local file = assert(io.open(directory .. name, 'r'))
    local code = file:read('*a')
    file:close()
    return widgets.text_detect(code)
  end

  local two = detect('pianoroll-two.strudel')
  test.eq(#two, 2, 'two separate piano-roll calls are detected')
  test.ok(two[1].row ~= two[2].row, 'separate lines keep different source rows')

  local same = detect('same-line-two.strudel')
  test.eq(#same, 2, 'two calls on one line are both detected')
  test.eq(same[1].row, same[2].row, 'same-line calls share a source row')

  local heights = detect('mixed-heights.strudel')
  test.eq(#heights, 3, 'mixed widget types are detected')
  test.eq(heights[1].name, '_animate', 'animated widget comes first')
  test.ok(heights[1].row < heights[2].row and heights[2].row < heights[3].row,
    'mixed widgets stay in source order')

  local spaced = detect('spaced-lines.strudel')
  test.eq(#spaced, 2, 'blank lines and comments do not hide calls')
  test.ok(spaced[2].row - spaced[1].row >= 2, 'source rows include skipped lines')
end)

--- Text detection keeps exact source positions after a long prefix.
test.run('text detection keeps source positions on large buffers', function()
  local lines = {}
  for index = 1, 300 do
    lines[index] = 'let filler' .. index .. ' = 1;'
  end
  lines[101] = 'note("c4")._pianoroll({ steps: 8 })'
  lines[250] = 'note("e4").gain(0.5)._scope({})'
  lines[260] = 'note("g4")'
  lines[261] = '  .gain(0.5)'
  lines[262] = '  ._punchcard({})'
  local calls = widgets.text_detect(table.concat(lines, '\n'))

  test.eq(#calls, 3, 'all three calls are found after long prefixes')
  test.eq(calls[1].row, 100, 'first call keeps its zero-based row')
  test.eq(calls[2].row, 249, 'chained call keeps its zero-based row')
  test.eq(calls[3].row, 261, 'multi-line chained call keeps its zero-based row')
  test.eq(calls[1].text, 'c4', 'first call keeps its quoted pattern')
  test.eq(calls[2].text, 'e4', 'chained call keeps its quoted pattern')
  test.eq(calls[3].text, 'g4', 'multi-line chain recovers the earlier quoted pattern')
  test.ok(calls[1].col > 0, 'column is measured from the call line start')
end)

--- Single-widget fixtures cover every graphics method.
test.run('single-widget fixtures cover every graphics method', function()
  local directory = root .. '/tests/fixtures/inline/widgets/'
  for name in pairs(widgets.GRAPHIC_METHODS) do
    local path = directory .. 'widget-' .. name:gsub('^_', '') .. '.strudel'
    local file = assert(io.open(path, 'r'), 'missing ' .. path)
    local code = file:read('*a')
    file:close()
    local calls = widgets.text_detect(code)
    test.ok(#calls >= 1, name .. ' fixture has a graphics call')
    for _, call in ipairs(calls) do
      test.eq(call.name, name, name .. ' fixture detects the right method')
    end
  end
end)

--- Stress fixtures layer several widgets on separate rows.
test.run('stress fixtures layer several widgets on separate rows', function()
  local directory = root .. '/tests/fixtures/inline/widgets/'
  --- Detect widgets in a named widget fixture file.
  ---@param name string Fixture file name under the widgets directory.
  ---@return table[] Detected widget call descriptors.
  ---@private
  local function calls_of(name)
    local file = assert(io.open(directory .. name, 'r'), 'missing ' .. name)
    local code = file:read('*a')
    file:close()
    return widgets.text_detect(code)
  end

  local five = calls_of('stress-five.strudel')
  test.eq(#five, 5, 'five stress case has five graphics calls')
  local unique = {}
  for _, call in ipairs(five) do
    unique[call.name] = true
  end
  test.eq(vim.tbl_count(unique), 5, 'five stress case uses five distinct methods')

  local seven = calls_of('stress-seven.strudel')
  test.eq(#seven, 7, 'seven stress case has seven graphics calls')
  local methods = {}
  for _, call in ipairs(seven) do
    methods[call.name] = true
  end
  for name in pairs(widgets.GRAPHIC_METHODS) do
    test.eq(methods[name], true, name .. ' is present in the seven stress case')
  end

  local repeats = calls_of('stress-repeats.strudel')
  test.eq(#repeats, 7, 'repeat stress case has seven graphics calls')
  local counts = {}
  local rows = {}
  for _, call in ipairs(repeats) do
    counts[call.name] = (counts[call.name] or 0) + 1
    rows[call.row] = true
  end
  test.eq(counts._pianoroll, 3, 'three piano roll occurrences')
  test.eq(counts._punchcard, 2, 'two punchcard occurrences')
  test.eq(counts._spiral, 2, 'two spiral occurrences')
  test.eq(vim.tbl_count(rows), 7, 'every occurrence has its own source row')
end)

test.run('widget detection ignores comments and URL strings', function()
  local calls = widgets.text_detect(table.concat({
    '/* note("d4")._scope() */',
    'note("https://example.com/bd.wav")._pianoroll()',
    'const p = s("bd"); p._punchcard({ label: "kick" })',
  }, '\n'))
  test.eq(#calls, 2, 'commented widget is ignored and URL call is kept')
  test.eq(calls[1].name, '_pianoroll', 'URL string does not hide the widget')
  test.eq(calls[2].text, 'bd', 'receiver quote is preferred over option strings')
end)

test.finish()
