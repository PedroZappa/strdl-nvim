--- Structural editing helper specs for strdl.nvim.
--
-- Covers `strdl.editor.editing` mini-notation spans, step navigation, scope
-- selection, per-buffer incremental selection opt-in, bracket matching and
-- indentation, plus the guarantee that no mappings or query files are added.
-- Deterministic and local: `eval.node_range` and the Tree-sitter root are
-- injected, and no real LSP, browser, network, or visible window is involved.
---@module 'tests.unit.editor_editing_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local editing = editor.editing
local eval = require('strdl.eval')
local cst = require('tests.harness.cst_fake')

local buffers = {}
local original_node_range = eval.node_range

--- Create a scratch buffer filled with the given lines.
--
-- Creates an unlisted, unsaved buffer, sets its contents and makes it the
-- current buffer. The buffer is tracked for cleanup at the end of the spec.
---@param lines string[] Lines to place in the buffer.
---@return bufnr The new buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines)
  vim.api.nvim_win_set_buf(0, bufnr)
  return bufnr
end

config.setup({ config_version = 1 })
editor.shutdown()

test.run('editing helpers require the enabled engine', function()
  local bufnr = scratch({ 'note("c4 e4")' })
  cst.with_root({ cst.mini('string', 0, 6, 0, 12) }, function()
    test.eq(pcall(editing.mini_spans, bufnr), false, 'disabled engine refuses editing helpers')
    editor.setup({ enable = true })
    test.eq(editing.is_enabled(), true, 'editing enabled with the engine')
    test.eq(#editing.mini_spans(bufnr), 1, 'mini span detected once enabled')
  end)
end)

test.run('mini spans respect grammar-recognized quotes and nesting', function()
  local bufnr = scratch({
    'note("c4 e4 [g4 b4] sd")',
    's("bd sd")',
    'let bad = "unclosed',
    'let url = \'http://example.com/s("fake")\'',
  })
  cst.with_root({
    cst.mini('string', 0, 6, 0, 22),
    cst.mini('string', 1, 3, 1, 8),
    cst.plain(),
    cst.plain(),
  }, function()
    local spans = editing.mini_spans(bufnr)
    test.eq(#spans, 2, 'only grammar-recognized mini strings are reported')
    test.eq(spans[1].text, 'c4 e4 [g4 b4] sd', 'double-quoted mini string captured')
    test.eq(spans[1].start_col, 6, 'inner text starts after the opening quote')
    test.eq(spans[2].text, 'bd sd', 'second mini string captured')
    vim.api.nvim_win_set_cursor(0, { 1, 8 })
    local at = editing.mini_at_cursor(bufnr)
    test.ok(at ~= nil, 'cursor inside mini string resolves a span')
    at = assert(at, 'at is available')
    test.eq(at.text, spans[1].text, 'resolved span matches')
  end)
end)

test.run('mini step navigation handles nested brackets and wraps', function()
  local bufnr = scratch({ 'note("c4 e4 [g4 b4] sd")' })
  vim.api.nvim_win_set_cursor(0, { 1, 8 })
  cst.with_root({ cst.mini('string', 0, 6, 0, 22) }, function()
    test.eq(editing.goto_mini_step(bufnr, 2), 2, 'second step selected')
    local cursor = vim.api.nvim_win_get_cursor(0)
    test.eq(cursor[2], 10, 'cursor moves to the second step inside the quotes')
    test.eq(editing.goto_mini_step(bufnr, 4), 4, 'step after nested bracket selected')
    test.eq(editing.goto_mini_step(bufnr, 5), 1, 'index wraps')
  end)
end)

test.run('structural selection sets marks without mutating the buffer', function()
  local bufnr = scratch({ 'let x = 1', 'note("c4 e4")' })
  local before = vim.api.nvim_buf_get_lines(bufnr, 0, -1, true)
  eval.node_range = function()
    return { start_row = 0, start_col = 0, end_row = 0, end_col = 9 }
  end
  local range = editing.select_scope(bufnr, 'node')
  range = assert(range, 'range is available')
  test.eq(range.end_col, 9, 'Tree-sitter range is reused')
  test.eq(vim.api.nvim_buf_get_mark(bufnr, '<')[1], 1, 'start mark set with 1-based row')
  test.eq(vim.api.nvim_buf_get_mark(bufnr, '>')[1], 1, 'end mark set with 1-based row')
  test.eq(vim.deep_equal(vim.api.nvim_buf_get_lines(bufnr, 0, -1, true), before), true,
    'selection never changes lines')
  vim.api.nvim_win_set_cursor(0, { 2, 0 })
  local line = editing.select_scope(bufnr, 'line')
  line = assert(line, 'line is available')
  test.eq(line.start_row, 1, 'line scope resolves current line')
  vim.api.nvim_win_set_cursor(0, { 2, 8 })
  cst.with_root({ cst.mini('string', 1, 6, 1, 11) }, function()
    local mini = editing.select_scope(bufnr, 'auto')
    mini = assert(mini, 'mini is available')
    test.eq(mini.text, 'c4 e4', 'auto scope prefers the mini span')
  end)
end)

test.run('incremental selection is opt-in per buffer', function()
  local bufnr = scratch({ 'note("c4 e4")' })
  vim.api.nvim_win_set_cursor(0, { 1, 8 })
  cst.with_root({ cst.mini('string', 0, 6, 0, 11) }, function()
    vim.b[bufnr].strdl_incremental_selection = false
    test.eq(editing.expand(bufnr), nil, 'no expansion without the buffer flag')
    vim.b[bufnr].strdl_incremental_selection = true
    local range = editing.expand(bufnr)
    test.ok(range ~= nil, 'flag enables structural expansion')
    range = assert(range, 'range is available')
    test.eq(range.text, 'c4 e4', 'expansion resolves the mini span')
  end)
end)

test.run('bracket matching skips quoted text and handles nesting', function()
  local bufnr = scratch({ 'stack({ [1, 2], ")" })' })
  local match = editing.match_bracket(bufnr, 0, 6)
  test.ok(match ~= nil, 'outer brace matched')
  match = assert(match, 'match is available')
  test.eq(match.col, 20, 'closing brace position')
  local reverse = editing.match_bracket(bufnr, 0, 20)
  reverse = assert(reverse, 'reverse is available')
  test.eq(reverse.col, 6, 'reverse match returns the opening brace')
  test.eq(editing.match_bracket(bufnr, 0, 17), nil, 'quote content is not a bracket')
end)

test.run('indent follows bracket balance and keeps edits to one line', function()
  local bufnr = scratch({ 'stack({', 'x', '}' })
  vim.bo[bufnr].shiftwidth = 2
  test.eq(editing.indent(bufnr, 1), true, 'indent changed the middle line')
  test.eq(vim.api.nvim_buf_get_lines(bufnr, 1, 2, false)[1], '  x', 'indent increased after open bracket')
  test.eq(editing.indent(bufnr, 2), false, 'closing brace already at base indent')
end)

test.run('editing adds no mappings and does not modify queries', function()
  test.eq(vim.fn.maparg('ic', 'x'), '', 'no inner text object mapping added')
  test.eq(vim.fn.maparg('ac', 'x'), '', 'no around text object mapping added')
  local queries = vim.api.nvim_get_runtime_file('queries/strudel/*.scm', true)
  table.sort(queries)
  test.eq(#queries, 2, 'only the two official queries ship')
end)

test.run('mini spans and bracket matching ignore comments and URL strings', function()
  local bufnr = scratch({
    '// note("fake") with "quotes"',
    '-- note("dash")',
    '/* block ( with "mini" */',
    'note("bd [hh hh]") // trailing "c4"',
  })
  cst.with_root({ cst.mini('string', 3, 6, 3, 16) }, function()
    local spans = editing.mini_spans(bufnr)
    test.eq(#spans, 1, 'only the real mini string is reported')
    test.eq(spans[1].text, 'bd [hh hh]', 'comment strings are excluded')
  end)

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, {
    'note("c4") // )',
    'stack(',
    '  s("bd"),',
    ')',
  })
  local match = editing.match_bracket(bufnr, 1, 5)
  test.ok(match ~= nil, 'opening paren matched')
  match = assert(match, 'match is available')
  test.eq(match.row, 3, 'commented closing paren is ignored')
end)

test.run('mini spans use grammar-recognized double quotes and template literals', function()
  local bufnr = scratch({
    'let url = \'http://site/s("fake")\'',
    's("bd sd")',
    'stack(`c4 e4`, `bd [hh hh]`)',
  })
  cst.with_root({
    cst.plain(),
    cst.mini('string', 1, 3, 1, 8),
    cst.mini('template_string', 2, 7, 2, 12),
    cst.mini('template_string', 2, 16, 2, 26),
  }, function()
    local spans = editing.mini_spans(bufnr)
    test.eq(#spans, 3, 'single-quoted strings are excluded and templates included')
    test.eq(spans[1].text, 'bd sd', 'double-quoted mini string captured')
    test.eq(spans[1].start_col, 3, 'inner text starts after the opening quote')
    test.eq(spans[2].text, 'c4 e4', 'static template literal captured')
    test.eq(spans[2].start_row, 2, 'template row recorded')
    test.eq(spans[2].start_col, 7, 'template inner text starts after the backtick')
    test.eq(spans[3].text, 'bd [hh hh]', 'second template literal captured')
    test.eq(spans[3].end_col, 26, 'template inner text ends before the backtick')
  end)
end)

test.run('multi-row mini spans use half-open containment and whitespace steps', function()
  local bufnr = scratch({ 's(`', 'bd hh', 'sd`)' })
  cst.with_root({ cst.mini('template_string', 0, 3, 2, 2) }, function()
    local spans = editing.mini_spans(bufnr)
    test.eq(#spans, 1, 'multi-row mini pattern is reported')
    test.eq(spans[1].text, '\nbd hh\nsd', 'multi-row text is extracted')
    test.eq(editing.mini_contains(spans[1], 1, 2), true,
      'interior row matches at any column')
    test.eq(editing.mini_contains(spans[1], 2, 0), true,
      'end row before end_col matches')
    test.eq(editing.mini_contains(spans[1], 2, 2), false,
      'end row at end_col is excluded')
    test.eq(editing.mini_contains(spans[1], 0, 2), false,
      'start row before start_col is excluded')
    test.eq(editing.mini_at_cursor(bufnr, 1, 2).text, '\nbd hh\nsd',
      'cursor on a continuation row resolves the span')
    vim.api.nvim_win_set_cursor(0, { 2, 1 })
    test.eq(editing.goto_mini_step(bufnr, 2), 2,
      'newline-separated steps are counted')
  end)
end)

test.run('mini spans degrade safely when the Tree-sitter root is unavailable', function()
  local ts = require('strdl.ts')
  local original = ts.root
  local bufnr = scratch({ 's("bd")' })
  ts.root = function() error('parser removed') end
  local ok, spans = pcall(editing.mini_spans, bufnr)
  ts.root = original
  test.eq(ok, true, 'unavailable parser does not propagate an error')
  test.eq(#spans, 0, 'no mini spans are fabricated without a parser')
end)

eval.node_range = original_node_range
editor.shutdown()
config.setup({ config_version = 1 })
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
