--- Deterministic spec for source highlighting from pattern events.
--
-- Feeds `strdl.visual.source_highlight` fake pattern events and source ranges
-- to assert exact token spans, earliest-onset colouring, bounded entries and
-- fast-event deferral. Highlighting applies decorations only; it never mutates
-- buffer text. No real runtime, browser, LSP server or window is involved.
---@module 'tests.visual.source_highlight_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local highlight = require('strdl.visual.source_highlight')

local buffers = {}
--- Create a tracked scratch buffer for source-highlight fixtures.
---@param lines string[]|nil Buffer lines; defaults to a mini-notation call.
---@return bufnr The new scratch buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'note("c4 e4 g4 b4")' })
  return bufnr
end

--- Build fake decorations and a source map for highlight assertions.
--
-- `decorations.apply` and `clear` record calls for the target buffer;
-- `map.resolve` reports a fixed buffer and range, and `map.event_range`
-- resolves a helper offset to a column span or nil when unmapped.
---@param bufnr bufnr Buffer targeted by the fake decorations.
---@param calls table Accumulator for decoration call tables.
---@param spans table<string,number[]> Map of helper offsets to `{start, end}` columns.
---@return table Fake decorations object.
---@return table Fake source-map object.
---@private
local function harness(bufnr, calls, spans)
  local decorations = {
    PRIORITY = { overlay = 200 },
    apply = function(_, target, entries)
      calls[#calls + 1] = { kind = 'apply', bufnr = target, entries = entries }
      return #entries
    end,
    clear = function(_, target)
      calls[#calls + 1] = { kind = 'clear', bufnr = target }
    end,
  }
  local map = {
    resolve = function() return { bufnr = bufnr, range = { start_row = 0 }, session = 'default' } end,
    event_range = function(_, range)
      local span = spans[range.start]
      if not span then return nil end
      return { start_row = 0, start_col = span[1], end_row = 0, end_col = span[2] }
    end,
  }
  return decorations, map
end

--- Build one fake pattern event with a helper source range.
---@param onset number Event onset used to pick the earliest active colour.
---@param start_offset number Helper source offset for the event token.
---@param active boolean Whether the event should be highlighted.
---@param color string|nil Hap colour for the generated highlight group.
---@return table Fake event with onset, active flag, colour and source range.
---@private
local function event(onset, start_offset, active, color)
  return {
    begin = onset, duration = 1, onset = onset,
    active = active, color = color,
    source_range = { start = start_offset, ['end'] = start_offset + 2 },
  }
end

--- Source highlighting stays inert when disabled.
test.run('source highlight stays inert when disabled', function()
  local calls = {}
  local decorations, map = harness(scratch(), calls, {})
  test.eq(highlight.setup({ enable = false, decorations = decorations, source_map = map }), false,
    'disabled setup is rejected')
  test.eq(highlight.status().enable, false, 'module stays disabled')
  test.eq(#calls, 0, 'no decoration work')
  highlight.shutdown()
end)

--- Only active events light their exact mini-notation token span.
test.run('only active events light their exact mini-notation token', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 }, [9] = { 9, 11 } })
  test.eq(highlight.setup({ enable = true, decorations = decorations, source_map = map }), true,
    'bridge enabled without an Editor Engine')
  test.eq(highlight.ingest({ events = {
    event(0, 6, false), event(1, 9, true),
  } }), 1, 'only the active event is highlighted')
  local last = calls[#calls]
  test.eq(last.kind, 'apply', 'decoration applied')
  test.eq(last.entries[1].col, 9, 'exact token start column from the source range')
  test.eq(last.entries[1].end_col, 11, 'exact token end column from the source range')
  test.eq(last.entries[1].priority, 200, 'overlay priority')
  test.eq(highlight.status().dropped, 0, 'inactive events are filtered, not counted as dropped')
  highlight.shutdown()
end)

--- Both the sounding motif token and the synth binding are highlighted.
test.run('voice_range adds a second extmark for the synth binding', function()
  local bufnr = scratch()
  local voice_calls = {}
  local voice_decorations, voice_map = harness(bufnr, voice_calls, {
    [6] = { 6, 7 }, [40] = { 14, 18 },
  })
  highlight.setup({ enable = true, decorations = voice_decorations, source_map = voice_map })
  test.eq(highlight.ingest({ events = {
    {
      begin = 1, duration = 1, onset = 1, active = true, color = '#ff0000',
      source_range = { start = 6, ['end'] = 7 },
      voice_range = { start = 40, ['end'] = 44 },
    },
  } }), 2, 'the motif and voice tokens are both highlighted')
  local voice_last = voice_calls[#voice_calls]
  local cols = {}
  for _, entry in ipairs(voice_last.entries) do
    cols[#cols + 1] = tostring(entry.col) .. ':' .. tostring(entry.end_col)
  end
  table.sort(cols)
  test.eq(table.concat(cols, ','), '14:18,6:7',
    'both decoration entries land on the motif and the voice binding')
  highlight.shutdown()
end)

--- The earliest onset wins per token and decoration entries stay bounded.
test.run('earliest onset wins per token and entries stay bounded', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map, max_entries = 1 })
  test.eq(highlight.ingest({ events = {
    event(2, 6, true, '#ff0000'), event(0, 6, true, '#00ff00'),
  } }), 1, 'one decoration for one token')
  local spec = calls[#calls].entries[1]
  test.eq(spec.hl_group, 'StrdlVisualSource_00ff00', 'earliest onset chooses the colour')
  test.eq(highlight.status().entries, 1, 'status tracks the entry')
  highlight.shutdown()
end)

--- Simultaneous notes on separate source lines all receive a mark.
test.run('simultaneous notes on separate lines are all highlighted', function()
  local bufnr = scratch({ string.rep('x', 32), string.rep('y', 32) })
  local calls = {}
  local decorations = {
    PRIORITY = { overlay = 200 },
    apply = function(_, _, entries) calls[#calls + 1] = { kind = 'apply', entries = entries } end,
    clear = function() calls[#calls + 1] = { kind = 'clear' } end,
  }
  local map = {
    resolve = function() return { bufnr = bufnr, range = { start_row = 0 }, session = 'x' } end,
    event_range = function(_, range)
      if range.start == 6 then
        return { start_row = 0, start_col = 6, end_row = 0, end_col = 8 }
      elseif range.start == 40 then
        return { start_row = 1, start_col = 4, end_row = 1, end_col = 6 }
      end
      return nil
    end,
  }
  local clock = 0
  highlight.setup({ enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end })
  local first = { onset = 0, begin = 4, duration = 0.25, value = 'x',
    source_range = { start = 6, ['end'] = 8 } }
  local second = { onset = 0, begin = 4, duration = 0.25, value = 'x',
    source_range = { start = 40, ['end'] = 42 } }
  test.eq(highlight.ingest({ events = { first, second }, time = 4, phase = 0, playing = true }), 2,
    'both simultaneous tokens are marked')
  test.eq(calls[#calls].entries[1].row, 0, 'first line is marked')
  test.eq(calls[#calls].entries[2].row, 1, 'second line is marked')
  highlight.shutdown()
end)

--- A refresh-only batch with no playing set clears the current-note mark.
test.run('refresh-only batches leave no current-note mark', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  local clock = 0
  test.eq(highlight.setup({
    enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end,
  }), true, 'highlight setup for a stopped set')
  local note = { onset = 0, begin = 0, duration = 0.05, value = 'x',
    active = true, source_range = { start = 6, ['end'] = 8 } }
  test.eq(highlight.ingest({ events = { note } }), 1, 'an anchored batch marks the note first')
  local before = #calls
  test.eq(highlight.ingest({ events = { note }, time = 4, phase = 0, playing = false }), 0,
    'no note is highlighted while the set is stopped')
  test.eq(#calls, before + 1, 'one decoration call')
  test.eq(calls[#calls].kind, 'clear', 'stale decorations are removed')
  highlight.shutdown()
end)

--- Timed batches light one token and a 30 fps tick advances to the next.
test.run('timed batches highlight one token and ticks follow the pattern', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 }, [10] = { 10, 12 } })
  local clock = 0
  test.eq(highlight.setup({
    enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end,
  }), true, 'timed highlight setup')
  local first = { onset = 0, begin = 4, duration = 0.05, value = 'x',
    source_range = { start = 6, ['end'] = 8 } }
  local second = { onset = 0.05, begin = 4.05, duration = 0.05, value = 'x',
    source_range = { start = 10, ['end'] = 12 } }
  test.eq(highlight.ingest({ events = { first, second }, time = 4, phase = 0 }), 1,
    'only the token at the batch phase is lit')
  test.eq(calls[#calls].entries[1].col, 6, 'first note is marked')
  test.eq(#calls[#calls].entries, 1, 'no overlapping marks')

  clock = 100
  test.eq(highlight.tick(clock), 1, 'a 30 fps tick still applies one mark')
  test.eq(calls[#calls].entries[1].col, 10, 'the next note takes over')
  test.eq(#calls[#calls].entries, 1, 'still exactly one mark')
  highlight.shutdown()
end)

--- An empty batch clears cached state so a later tick cannot reapply a stale mark.
test.run('empty batch clears cached marks and stops stale reapply', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  local clock = 0
  test.eq(highlight.setup({
    enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end,
  }), true, 'empty-batch setup')
  local first = { onset = 0, begin = 4, duration = 0.05, value = 'x',
    source_range = { start = 6, ['end'] = 8 } }
  test.eq(highlight.ingest({ events = { first }, time = 4, phase = 0 }), 1,
    'timed batch applies one mark')
  local calls_before = #calls

  clock = 16
  test.eq(highlight.ingest({ events = {} }), 0, 'empty batch clears decorations')
  test.eq(calls[#calls].kind, 'clear', 'a clear follows the empty batch')
  test.eq(highlight.status().entries, 0, 'no entries remain cached')
  test.eq(highlight.tick(clock), 0, 'a later tick applies no stale mark')
  test.eq(#calls, calls_before + 1, 'no clear/reapply oscillation')
  highlight.shutdown()
end)

--- A batch whose time jumps beyond the cached window rebases the playhead.
test.run('a time jump past the cached window rebases the playhead', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, {
    [6] = { 6, 8 }, [10] = { 10, 12 },
  })
  local clock = 0
  test.eq(highlight.setup({
    enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end,
  }), true, 'jump setup')
  local first = { onset = 0, begin = 10, duration = 0.05, value = 'x',
    source_range = { start = 6, ['end'] = 8 } }
  test.eq(highlight.ingest({ events = { first }, time = 10, phase = 0 }), 1,
    'first window applies a mark')

  clock = 100
  local second = { onset = 0, begin = 20, duration = 0.05, value = 'x',
    source_range = { start = 6, ['end'] = 8 } }
  test.eq(highlight.ingest({ events = { second }, time = 20, phase = 0 }), 1,
    'the new window still applies a mark')
  test.eq(calls[#calls].kind, 'apply', 'the new window is applied, not cleared')
  test.eq(calls[#calls].entries[1].col, 6, 'the new section token is marked')
  highlight.shutdown()
end)

--- An unchanged token keeps its existing marks instead of being cleared.
test.run('identical batches do not clear and reapply decorations', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  local batch = { events = { event(0, 6, true) } }
  test.eq(highlight.ingest(batch), 1, 'first batch applies one mark')
  test.eq(#calls, 1, 'one decoration call for the first batch')
  test.eq(highlight.ingest(batch), 1, 'identical batch still reports the mark')
  test.eq(#calls, 1, 'unchanged marks are not cleared and reapplied')
  highlight.shutdown()
end)

--- Source highlights are not limited to 64 tokens in a long pattern.
test.run('source highlighting marks more than 64 distinct notes by default', function()
  local bufnr = scratch({ string.rep('x', 512) })
  local calls = {}
  local spans = {}
  local events_list = {}
  for i = 1, 100 do
    local offset = i * 4
    spans[offset] = { offset, offset + 2 }
    events_list[i] = event(i / 100, offset, true)
  end
  local decorations, map = harness(bufnr, calls, spans)
  test.eq(highlight.setup({ enable = true, decorations = decorations, source_map = map }), true,
    'default setup uses the raised entry cap')
  test.eq(highlight.ingest({ events = events_list }), 100, 'all 100 active notes are highlighted')
  test.eq(#calls[#calls].entries, 100, 'decorations receive all 100 marks')
  test.eq(highlight.status().dropped, 0, 'no note is dropped by the entry cap')
  highlight.shutdown()
end)

--- Hap colours become bounded background groups; invalid colours fall back.
test.run('hap colour becomes a bounded background group, invalid colours fall back', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 }, [9] = { 9, 11 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  test.eq(highlight.ingest({ events = {
    event(0, 6, true, '#ff0000'), event(1, 9, true, 'not a colour!!'),
  } }), 2, 'both active tokens highlighted')
  local groups = {}
  for _, spec in ipairs(calls[#calls].entries) do
    groups[spec.hl_group] = true
  end
  test.eq(groups['StrdlVisualSource_ff0000'], true, 'valid colour gets its own group')
  test.eq(groups[highlight.HIGHLIGHT], true, 'invalid colour falls back to the default group')
  local data = vim.api.nvim_get_hl(0, { name = 'StrdlVisualSource_ff0000' })
  test.eq(data.bg, 0xff0000, 'the note colour fills the token background')
  test.eq(data.fg, 0x000000, 'a bright background gets dark text')
  test.eq(data.sp, nil, 'no underline remains')
  highlight.shutdown()
end)

--- Dark and named colours keep readable contrast on the background.
test.run('background highlight keeps dark and named colours readable', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 }, [9] = { 9, 11 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  test.eq(highlight.ingest({ events = {
    event(0, 6, true, '#101010'), event(1, 9, true, 'red'),
  } }), 2, 'both active tokens highlighted')
  local dark = vim.api.nvim_get_hl(0, { name = 'StrdlVisualSource_101010' })
  test.eq(dark.bg, 0x101010, 'dark note colour still fills the background')
  test.eq(dark.fg, 0xffffff, 'a dark background gets light text')
  local named = vim.api.nvim_get_hl(0, { name = 'StrdlVisualSource_red' })
  test.eq(named.bg, 0xff0000, 'CSS colour names resolve to a background')
  test.eq(named.fg, 0x000000, 'named colours use the same contrast rule')
  local default = vim.api.nvim_get_hl(0, { name = highlight.HIGHLIGHT })
  test.eq(default.bg, 0x555555, 'colourless haps get the neutral default background')
  highlight.shutdown()
end)

--- Unmapped or out-of-buffer ranges clear decorations instead of guessing.
test.run('unmapped and out-of-buffer ranges clear rather than guess', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, {})
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  test.eq(highlight.ingest({ events = { event(0, 6, true) } }), 0,
    'unmapped range is dropped')
  test.eq(calls[#calls].kind, 'clear', 'stale decorations are removed')
  test.eq(highlight.status().dropped, 1, 'drop is reported')
  highlight.shutdown()
end)

--- Pattern-event subscription and stop state tear the highlight down.
test.run('pattern events subscribe and stop state tears down', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  local handlers = {}
  local session = {
    name = 'default',
    subscribe_events = function(_, handler)
      handlers[#handlers + 1] = handler
      return function() handlers = {} end
    end,
  }
  highlight.setup({ enable = true, decorations = decorations, source_map = map, session = session })
  test.eq(highlight.status().attached, true, 'session subscribed')
  handlers[1]({ type = 'visual_image', params = {} })
  test.eq(#calls, 0, 'image events are ignored')
  handlers[1]({ type = 'pattern_events', params = { events = { event(0, 6, true) } } })
  test.eq(calls[#calls].kind, 'apply', 'pattern events drive the highlight')
  vim.api.nvim_exec_autocmds('User', { pattern = 'StrdlStatusChanged', data = { state = 'stopped' } })
  test.eq(calls[#calls].kind, 'clear', 'stop clears decorations')
  test.eq(highlight.status().attached, false, 'stop detaches')
  highlight.shutdown()
end)

--- The real source map places a helper token extmark without changing buffer text.
test.run('real source map places a helper token range as an extmark', function()
  local bufnr = scratch({ 'note("c4 e4 g4 b4")' })
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default',
    code = 'note("c4 e4 g4 b4")',
  })
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true, 'real bridge setup')
  test.eq(highlight.ingest({ events = { event(0, 6, true, '#ff0000') } }), 1,
    'helper offsets resolve to one active token')
  local ns = decorations.namespace(highlight.PROVIDER)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.eq(#marks, 1, 'one real extmark placed')
  test.eq(marks[1][3], 6, 'start column matches the helper offset')
  test.eq(marks[1][4].end_col, 8, 'end column matches the helper offset')
  test.eq(marks[1][4].hl_group, 'StrdlVisualSource_ff0000', 'token keeps the hap colour group')
  local hl = vim.api.nvim_get_hl(0, { name = marks[1][4].hl_group })
  test.eq(hl.bg, 0xff0000, 'the real extmark paints the filled note-colour group')
  highlight.shutdown()
  map.shutdown()
end)

--- Prepending definitions from later lines must keep composed offsets aligned.
test.run('source map finds a prepended definition below the evaluated range', function()
  local bufnr = scratch({
    '$: s("bd")',
    'const k = note("c4 e4")',
    '$: k',
  })
  local map = require('strdl.source_map')
  map.setup()
  local code = 'const k = note("c4 e4")\n$: s("bd")'
  test.eq(map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default', code = code,
  }), true, 'anchor recorded')
  local anchor = assert(map.resolve({ bufnr = bufnr, session = 'default' }))
  test.eq(anchor.code_start_row, 1, 'first composed line resolved to its later buffer row')
  local located = map.locate(anchor, code:find('bd') - 1, code:find('bd') + 1)
  test.ok(located ~= nil, 'composed offset resolves')
  located = assert(located, 'located is available')
  test.eq(located.start_row, 0, 'bd maps to the actual pattern line')
  test.eq(located.start_col, 6, 'bd maps to the correct column')
  map.shutdown()
end)

--- Non-ASCII source text must not shift helper offsets into earlier columns.
test.run('utf8 source text keeps extmarks on the helper token', function()
  local header = '-- note — here'
  local pattern = 'note("c4 e4 g4")'
  local bufnr = scratch({ header, pattern })
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default',
    code = table.concat({ header, pattern }, '\n'),
  })
  local token_column = pattern:find('c4') - 1
  -- Helper offsets count UTF-16 code units, not UTF-8 bytes.
  local token_offset = vim.str_utfindex(header, #header, true) + 1 + token_column
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true, 'real bridge setup')
  test.eq(highlight.ingest({ events = { event(0, token_offset, true, '#ff0000') } }), 1,
    'helper offset resolves to the note token')
  local ns = decorations.namespace(highlight.PROVIDER)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.eq(#marks, 1, 'one real extmark placed')
  test.eq(marks[1][2], 1, 'the mark stays on the pattern line')
  test.eq(marks[1][3], token_column, 'the mark starts on c4, not two columns early')
  test.eq(marks[1][4].end_col, token_column + 2, 'the mark ends after c4')
  highlight.shutdown()
  map.shutdown()
end)

--- Fragment evaluation prepends definitions; offsets must stay on those lines.
test.run('fragment definitions keep source offsets on their own lines', function()
  local bufnr = scratch({
    'const notes = note("<0 2 1 3 2>*2")',
    'stack(notes)',
  })
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 1 }, session = 'default',
    code = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), '\n'),
  })
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true, 'real bridge setup')
  test.eq(highlight.ingest({ events = { event(0, 21, true, '#ff0000') } }), 1,
    'helper offset resolves to the variable mini-notation token')
  local ns = decorations.namespace(highlight.PROVIDER)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.eq(#marks, 1, 'one real extmark placed')
  test.eq(marks[1][2], 0, 'the mark stays on the definition line')
  test.eq(marks[1][3], 21, 'the mark starts on the mini notation digit, not the fragment row')
  highlight.shutdown()
  map.shutdown()
end)

--- The joint roll marks each mini-notation digit with its own hap colour.
test.run('joint pianoroll digits keep distinct ranges and colours', function()
  local source = {
    'const notes = note("<0 2 1 3 2>*2")',
    '  .euclid(5, 8)',
    '  .sound("saw")',
    '  .gain(0.6)',
    '  .color("cyan magenta")',
    '',
    'const drums = s("bd sd hh*2 cp")',
    '  .gain(0.2)',
    '',
    'stack(notes, drums)',
    '  ._pianoroll({ labels: 1, cycles: 4, playhead: 0.5 })',
  }
  local bufnr = scratch(source)
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default',
    code = table.concat(source, '\n'),
  })
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true,
    'joint roll setup')
  local digits = {
    { 21, '0', 'cyan' }, { 23, '2', 'magenta' },
    { 25, '1', 'cyan' }, { 27, '3', 'magenta' },
  }
  local ns = decorations.namespace(highlight.PROVIDER)
  for index, digit in ipairs(digits) do
    highlight.ingest({
      events = {
        {
          begin = index - 1, onset = 0, duration = 1, value = digit[2],
          color = digit[3],
          source_range = { start = digit[1], ['end'] = digit[1] + 1 },
        },
      },
      time = index - 1, phase = 0,
    })
    local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
    test.eq(#marks, 1, 'one active digit mark in cycle ' .. index)
    test.eq(marks[1][2], 0, 'the mark stays on the definition line')
    test.eq(marks[1][3], digit[1], 'the mark starts on digit ' .. digit[2])
    test.eq(marks[1][4].end_col, digit[1] + 1, 'the mark covers one digit')
    test.ok(marks[1][4].hl_group:find(digit[3], 1, true) ~= nil,
      'the mark uses the ' .. digit[3] .. ' highlight group')
  end
  highlight.shutdown()
  map.shutdown()
end)

--- Pattern events from fast events are deferred to the main loop.
test.run('pattern events from fast events are deferred to the main loop', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  local handlers = {}
  local session = {
    subscribe_events = function(_, handler)
      handlers[#handlers + 1] = handler
      return function() handlers = {} end
    end,
  }
  highlight.setup({ enable = true, decorations = decorations, source_map = map, session = session })

  local original_in_fast_event = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  rawset(vim, 'in_fast_event', function() return true end)
  rawset(vim, 'schedule', function(fn) scheduled[#scheduled + 1] = fn end)
  local ok = pcall(function()
    handlers[1]({ type = 'pattern_events', params = { events = { event(0, 6, true) } } })
  end)
  vim.in_fast_event = original_in_fast_event
  vim.schedule = original_schedule
  test.eq(ok, true, 'fast-event handler does not error')
  test.eq(#scheduled, 1, 'ingest is deferred out of the fast event')
  test.eq(highlight.status().entries, 0, 'nothing applied during the fast event')
  scheduled[1]()
  test.eq(highlight.status().entries, 1, 'deferred ingest applies on the main loop')
  highlight.shutdown()
end)

--- Plugin setup installs the shared source-map listener.
test.run('plugin setup installs the shared source-map listener', function()
  local map = require('strdl.source_map')
  map.shutdown()
  local ok = require('strdl').setup({
    config_version = 1,
    visual = { enable = false },
    parser = { auto_install = false },
  })
  test.eq(ok ~= false, true, 'setup succeeded')
  local autocmds = vim.api.nvim_get_autocmds({
    group = 'strdl_source_map', event = 'User', pattern = 'StrdlEvalPre',
  })
  test.ok(#autocmds > 0, 'StrdlEvalPre listener is installed by plugin setup')
  map.shutdown()
end)

--- Source highlighting can be toggled after startup.
test.run('source highlight can be toggled after startup', function()
  local bufnr = scratch()
  local calls = {}
  local decorations, map = harness(bufnr, calls, {})
  test.eq(highlight.setup({ enable = false, decorations = decorations, source_map = map }), false,
    'startup can leave it off')
  test.eq(highlight.set_enabled(true), true, 'runtime enable succeeds')
  test.eq(highlight.status().enable, true, 'enabled after toggle')
  test.eq(highlight.set_enabled(false), true, 'runtime disable succeeds')
  test.eq(highlight.status().enable, false, 'disabled again')
  test.eq(highlight.status().attached, false, 'detached on disable')
  highlight.shutdown()
end)

--- An insertion above the evaluated code moves the extmark to the new row.
test.run('inserting a line above moves real source extmarks to the new row', function()
  local bufnr = scratch({ 'note("c4 e4 g4")' })
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default',
    code = 'note("c4 e4 g4")',
  })
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true, 'real bridge setup')
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { '// inserted above' })
  test.eq(highlight.ingest({ events = { event(0, 6, true, '#ff0000') } }), 1,
    'the event still resolves after the insertion')
  local ns = decorations.namespace(highlight.PROVIDER)
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, { details = true })
  test.eq(#marks, 1, 'one real extmark after the insertion')
  test.eq(marks[1][2], 1, 'the mark follows the pattern to its new row')
  test.eq(marks[1][3], 6, 'the mark keeps its exact column')
  highlight.shutdown()
  map.shutdown()
end)

--- The resolved anchor range follows edits without a re-evaluation.
test.run('resolved source range follows insertions and deletions', function()
  local bufnr = scratch({ 'note("c4 e4 g4")' })
  local map = require('strdl.source_map')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0, end_row = 0 }, session = 'default',
    code = 'note("c4 e4 g4")',
  })
  vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, { '// first insertion', '// second insertion' })
  local anchor = map.resolve({ bufnr = bufnr })
  anchor = assert(anchor, 'anchor is available')
  test.eq(anchor.range.start_row, 2, 'the range follows two insertions')
  anchor = assert(anchor, 'anchor is available')
  test.eq(anchor.range.end_row, 2, 'the range end follows too')
  local range = map.locate(anchor, 6, 8)
  range = assert(range, 'range is available')
  test.eq(range.start_row, 2, 'offsets resolve from the current code row')
  range = assert(range, 'range is available')
  test.eq(range.start_col, 6, 'columns stay exact')
  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, {})
  test.eq(map.resolve({ bufnr = bufnr }).range.start_row, 1, 'the range follows a deletion')
  map.shutdown()
end)

--- Lines inserted inside the evaluated code keep offsets on their own tokens.
test.run('insertions inside evaluated code keep exact token rows', function()
  local prefix = table.concat({ '// padding above', '// padding above' }, '\n')
  local code = table.concat({ prefix, 'note("c4 e4 g4 b4")', '// padding below' }, '\n')
  local bufnr = scratch(vim.split(code, '\n'))
  local map = require('strdl.source_map')
  local decorations = require('strdl.editor.decorations')
  map.setup()
  map.note_eval({
    bufnr = bufnr, range = { start_row = 0 }, session = 'default', code = code,
  })
  local session = { subscribe_events = function() return function() end end }
  test.eq(highlight.setup({ enable = true, session = session }), true, 'real bridge setup')
  local offset = #prefix + 1 + 6
  local ns = decorations.namespace(highlight.PROVIDER)

  --- Probe one event and assert the row and column of its single mark.
  ---@param row number Expected 1-based buffer row.
  ---@private
  local function expect_mark(row)
    test.eq(highlight.ingest({ events = { event(0, offset, true, '#ff0000') } }), 1,
      'one active token resolves')
    local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
    test.eq(#marks, 1, 'one real extmark is placed')
    test.eq(marks[1][2], row - 1, 'mark is on the expected zero-based row')
    test.eq(marks[1][3], 6, 'mark starts on c4')
  end

  expect_mark(3)
  vim.api.nvim_buf_set_lines(bufnr, 2, 2, false, { '// inserted inside' })
  expect_mark(4)
  vim.api.nvim_buf_set_lines(bufnr, 1, 1, false, { '// second insertion' })
  expect_mark(5)
  vim.api.nvim_buf_set_lines(bufnr, 1, 2, false, {})
  expect_mark(4)
  highlight.shutdown()
  map.shutdown()
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

--- The active arrange section line is highlighted while the set plays.
test.run('active arrange section line is highlighted through the timeline', function()
  local scaffold = require('strdl.scaffold')
  local lines = scaffold.lines()
  local bufnr = scratch(lines)
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  local rows = {}
  for index, line in ipairs(lines) do
    if line:find('[4, introMix]', 1, true) then rows.intro = index - 1 end
    if line:find('[8, verseMix]', 1, true) then rows.verse = index - 1 end
    if line:find('[8, chorusMix]', 1, true) then rows.chorus = index - 1 end
    if line:find('[4, outroMix]', 1, true) then rows.outro = index - 1 end
  end
  test.eq(highlight.ingest({ events = {}, time = 5, phase = 0, playing = true }),
    1, 'sparse passage still highlights the playing arrange section')
  local spec = calls[#calls].entries[1]
  test.eq(spec.row, rows.verse, 'cycle five highlights the verse arrange line')
  test.eq(spec.hl_group, 'StrdlVisualArrange', 'arrange uses its own highlight group')
  test.eq(lines[rows.verse + 1]:sub(spec.col + 1, spec.end_col), 'verse',
    'only the active section name is marked')

  highlight.ingest({ events = {}, time = 12.5, phase = 0, playing = true })
  test.eq(calls[#calls].entries[1].row, rows.chorus,
    'chorus becomes active at cycle twelve')
  highlight.ingest({ events = {}, time = 25, phase = 0, playing = true })
  test.eq(calls[#calls].entries[1].row, rows.intro,
    'timeline wraps back to intro after twenty-four cycles')
  highlight.ingest({ events = { event(20, 6, true) }, time = 21, phase = 0, playing = true })
  local found_verse = false
  for _, entry in ipairs(calls[#calls].entries) do
    if entry.hl_group == 'StrdlVisualArrange' then
      found_verse = entry.row == rows.outro
    end
  end
  test.eq(found_verse, true, 'note events and the arrange highlight coexist')
  highlight.ingest({ events = {}, time = 0, phase = 0, playing = false })
  test.eq(calls[#calls].kind, 'clear', 'stopping the set clears all decorations')
  highlight.shutdown()
end)

--- Voice binding extmarks light only while that synth is actually sounding.
test.run('voice extmarks clear as soon as the sounding note ends', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, {
    [6] = { 6, 8 }, [40] = { 14, 18 }, [50] = { 20, 24 },
  })
  local clock = 0
  highlight.setup({ enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end })
  local stale = {
    begin = 1, ['end'] = 2, duration = 1, onset = 1, active = false,
    color = '#00ff00', source_range = { start = 6, ['end'] = 8 },
    voice_range = { start = 50, ['end'] = 54 },
  }
  local sounding = {
    begin = 4, ['end'] = 4.25, duration = 0.25, onset = 4, active = true,
    color = '#ff0000', source_range = { start = 6, ['end'] = 8 },
    voice_range = { start = 40, ['end'] = 44 },
  }
  highlight.ingest({ events = { stale, sounding }, time = 4, phase = 0,
    playing = true })
  local cols = {}
  for _, entry in ipairs(calls[#calls].entries) do
    cols[#cols + 1] = tostring(entry.col)
  end
  table.sort(cols)
  test.eq(table.concat(cols, ','), '14,6',
    'only the sounding motif and its own voice binding are marked')

  clock = 900
  local count = highlight.tick(clock)
  test.eq(count, 0, 'no token or voice extmark remains after the note ends')
  test.eq(calls[#calls].kind, 'clear', 'decorations are cleared between notes')
  highlight.shutdown()
end)

--- Sustained layers keep their own voice binding lit alongside a faster lead.
test.run('all sounding voices light together and clear individually', function()
  local bufnr = scratch({ string.rep('x', 64) })
  local calls = {}
  local decorations, map = harness(bufnr, calls, {
    [6] = { 6, 8 }, [40] = { 14, 18 },
    [70] = { 24, 26 }, [80] = { 30, 35 },
  })
  local clock = 0
  highlight.setup({ enable = true, decorations = decorations, source_map = map,
    fps = 30, now = function() return clock end })
  local synth = {
    begin = 3.5, ['end'] = 5, duration = 1.5, onset = 3.5, active = true,
    color = '#00ff00', source_range = { start = 70, ['end'] = 72 },
    voice_range = { start = 80, ['end'] = 84 },
  }
  local lead = {
    begin = 4, ['end'] = 4.25, duration = 0.25, onset = 4, active = true,
    color = '#ff0000', source_range = { start = 6, ['end'] = 8 },
    voice_range = { start = 40, ['end'] = 44 },
  }
  highlight.ingest({ events = { synth, lead }, time = 4, phase = 0,
    playing = true })
  local function cols()
    local out = {}
    for _, entry in ipairs(calls[#calls].entries) do
      out[#out + 1] = tostring(entry.col)
    end
    table.sort(out)
    return table.concat(out, ',')
  end
  test.eq(cols(), '14,24,30,6',
    'both the lead and the sustained synth light their motif and voice bindings')

  clock = 900
  highlight.tick(clock)
  test.eq(cols(), '24,30',
    'sustained synth stays lit after the faster lead ends')
  clock = 1800
  highlight.tick(clock)
  clock = 2700
  local count = highlight.tick(clock)
  test.eq(count, 0, 'all voice extmarks clear once the last voice ends')
  test.eq(calls[#calls].kind, 'clear', 'the provider namespace is cleared')
  highlight.shutdown()
end)

--- Buffer edits and re-evaluation drop stale event extmarks immediately.
test.run('edits and re-evaluation invalidate stale source extmarks', function()
  local lines = require('strdl.scaffold').lines()
  local bufnr = scratch(lines)
  local calls = {}
  local decorations, map = harness(bufnr, calls, { [6] = { 6, 8 }, [40] = { 14, 18 } })
  highlight.setup({ enable = true, decorations = decorations, source_map = map })
  local event = {
    begin = 4, ['end'] = 4.5, duration = 0.5, onset = 4, active = true,
    source_range = { start = 6, ['end'] = 8 },
    voice_range = { start = 40, ['end'] = 44 },
  }
  highlight.ingest({ events = { event }, time = 4, phase = 0, playing = true })
  test.eq(#calls[#calls].entries, 3, 'motif, voice and arrange marks are shown')

  vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { '// ' .. string.rep('x', 64) })
  vim.api.nvim_exec_autocmds('TextChanged', { buffer = bufnr })
  local only_arrange = true
  for _, entry in ipairs(calls[#calls].entries) do
    if entry.hl_group ~= 'StrdlVisualArrange' then only_arrange = false end
  end
  test.eq(only_arrange, true, 'editing drops stale token and voice extmarks')
  test.eq(#calls[#calls].entries, 1, 'the arrange section-name mark remains')

  highlight.ingest({ events = { event }, time = 4, phase = 0, playing = true })
  test.eq(#calls[#calls].entries, 3, 'fresh event batch restores all marks')
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre', data = { bufnr = bufnr },
  })
  only_arrange = true
  for _, entry in ipairs(calls[#calls].entries) do
    if entry.hl_group ~= 'StrdlVisualArrange' then only_arrange = false end
  end
  test.eq(only_arrange, true, 're-evaluation clears stale marks until new events arrive')
  highlight.shutdown()
end)

--- Section notices fire on forward changes only, never on loops or seeks.
test.run('arrange announcements avoid loop, seek and rapid-change spam', function()
  local scaffold = require('strdl.scaffold')
  local notify = require('strdl.notify')
  local original_safe = notify.safe
  local notices = {}
  notify.safe = function(message, _, opts)
    notices[#notices + 1] = { message = message, opts = opts }
  end
  local lines = scaffold.lines()
  local bufnr = scratch(lines)
  local calls = {}
  local decorations, map = harness(bufnr, calls, {})
  local hud = { updates = {}, closes = 0 }
  hud.update = function(target, info)
    hud.updates[#hud.updates + 1] = { bufnr = target, info = info }
    return true
  end
  hud.close = function()
    hud.closes = hud.closes + 1
  end
  local clock = 0
  highlight.setup({ enable = true, decorations = decorations, source_map = map,
    section_float = hud, arrange_announce = 'both',
    now = function() return clock end })
  local function at(cycle, delta)
    clock = clock + (delta or 600)
    highlight.ingest({ events = {}, time = cycle, phase = 0, playing = true })
  end
  at(0, 100)
  test.eq(vim.b[bufnr].strdl_arrange_section, 'intro',
    'buffer variable exposes the active section')
  test.eq(#notices, 0, 'first observed section is not announced')
  local arrange_entry = calls[#calls].entries[1]
  test.eq(arrange_entry.virt_text, nil,
    'arrange cue uses extmarks only, without end-of-line virtual text')
  test.eq(arrange_entry.virt_text_pos, nil,
    'no virtual-text position is attached to the arrange extmark')
  test.eq(#hud.updates, 1, 'default mode updates the section HUD')
  test.eq(hud.updates[1].bufnr, bufnr, 'HUD follows the active code buffer')
  test.eq(hud.updates[1].info.name, 'intro', 'HUD displays the active section')
  test.eq(hud.updates[1].info.cycle_in_section, 1,
    'HUD reports the first cycle of intro')

  at(4)
  test.eq(#notices, 1, 'forward intro to verse emits one notice')
  test.ok(notices[1].message:find('verse', 1, true) ~= nil,
    'notice names the new section')
  test.eq(notices[1].opts.replace, true, 'notice requests single-slot replacement')
  at(4.2, 100)
  test.eq(#notices, 1, 'repeated frames in the same section stay silent')
  at(12)
  at(20)
  test.eq(#notices, 3, 'chorus and outro each announce once')
  at(24.5, 100)
  test.eq(vim.b[bufnr].strdl_arrange_section, 'intro',
    'loop wrap updates the section variable')
  test.eq(#notices, 3, 'loop wrap does not emit a notice')
  at(12, 100)
  test.eq(#notices, 3, 'seeking to another section does not emit a notice')
  at(16, 100)
  test.eq(#notices, 3, 'rapid forward change inside the cooldown is suppressed')
  at(24.5, 100)
  at(4)
  test.eq(#notices, 4, 'forward change after the cooldown announces again')

  local updates_before_off = #hud.updates
  highlight.setup({ enable = true, decorations = decorations, source_map = map,
    section_float = hud, arrange_announce = 'off',
    now = function() return clock end })
  at(4)
  test.eq(#hud.updates, updates_before_off, 'off mode omits HUD updates')
  test.ok(hud.closes > 0, 'off mode closes the HUD')
  test.eq(calls[#calls].entries[1].virt_text, nil,
    'off mode omits virtual text')
  test.eq(#notices, 4, 'off mode omits notices')
  test.eq(vim.b[bufnr].strdl_arrange_section, 'verse',
    'off mode still keeps the buffer variable current')

  notify.safe = original_safe
  highlight.shutdown()
end)

test.finish()
