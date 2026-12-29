--- Editor source bridge: mapping pattern `source` ranges to editor decorations.
--
-- Validates that mini notation spans become source decorations, that duplicate
-- or unresolvable ranges are dropped rather than guessed, that a missing source
-- anchor clears stale decorations, and that pattern events subscribe through
-- the runtime session while image events are ignored. Decorations are separate
-- from the `strdl://visual/draw|hydra|native` windows and their
-- `float|split|buffer|focus` layouts.
-- Specs use deterministic local fakes only: no real browser, visible window,
-- network or telemetry.
---@module 'tests.visualization.editor_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local viz = require('strdl.visualization')

local buffers = {}

--- Create a temporary source buffer for source-range decoration specs.
--
-- Registers the buffer in the module-level `buffers` list for cleanup after the
-- spec run. Default lines mimic a short Strudel pattern.
---@param lines string[]|nil Buffer lines; defaults to a two-line pattern.
---@return bufnr The newly created temporary buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'note("c4 e4")', 's("bd sd")' })
  return bufnr
end

--- Build fake editor, provider and source-map dependencies for the bridge.
--
-- Records every provider `apply`, `clear` and `unregister` call in `calls`,
-- returns `spans` as mini notation spans and resolves the source anchor from
-- `anchor` so source-range mapping stays deterministic.
---@param calls table Accumulator for recorded provider calls.
---@param spans table Mini notation spans returned by the fake editor.
---@param anchor table Source anchor returned by the fake source map.
---@return table Fake editor subsystem.
---@return table Fake source map used to translate source ranges.
---@private
local function harness(calls, spans, anchor)
  local provider = {
    apply = function(_, bufnr, entries)
      calls[#calls + 1] = { kind = 'apply', bufnr = bufnr, entries = entries }
      return #entries
    end,
    clear = function(_, bufnr)
      calls[#calls + 1] = { kind = 'clear', bufnr = bufnr }
    end,
    unregister = function()
      calls[#calls + 1] = { kind = 'unregister' }
    end,
  }
  local editor = {
    decorations = { PRIORITY = { overlay = 200 }, highlight = function() end },
    editing = { mini_spans = function() return spans end },
    register_provider = function(_) return provider end,
    unregister_provider = function() return true end,
  }
  local map = {
    resolve = function() return anchor end,
    event_range = function(_, range)
      return {
        start_row = 0, start_col = range.start,
        end_row = 0, end_col = range['end'],
      }
    end,
  }
  return editor, map
end

--- Build a raw pattern event carrying an explicit mini notation source range.
--
---@param source_start number Start offset of the source range.
---@param source_end number End offset of the source range.
---@return table Raw event with `source_range` for decoration mapping.
---@private
local function event(source_start, source_end)
  return { begin = 0, duration = 1,
    source_range = { start = source_start, ['end'] = source_end } }
end

test.run('bridge stays inert when the editor engine is disabled', function()
  local editor = {
    is_enabled = function() return false end,
    register_provider = function() error('must not register a provider') end,
  }
  test.eq(viz.editor.setup({ enable = true, editor = editor }), false, 'disabled engine rejected')
  test.eq(viz.editor.status().enable, false, 'bridge remains disabled')
  test.eq(viz.editor.status().attached, false, 'no session subscription')
  viz.editor.shutdown()
end)

test.run('source ranges reuse mini notation spans as editor decorations', function()
  local bufnr = scratch()
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local spans = { { start_row = 0, start_col = 2, end_row = 0, end_col = 8, text = 'c4 e4' } }
  local calls = {}
  local editor, map = harness(calls, spans, anchor)
  test.eq(viz.editor.setup({ enable = true, editor = editor, source_map = map }), true,
    'bridge enabled')

  local count = viz.editor.ingest({ events = { event(3, 5) } })
  test.eq(count, 1, 'one decoration emitted')
  test.eq(calls[#calls].kind, 'apply', 'provider applied the decoration')
  local spec = calls[#calls].entries[1]
  test.eq(spec.row, 0, 'span row reused')
  test.eq(spec.col, 2, 'mini notation start reused')
  test.eq(spec.end_col, 8, 'mini notation end reused')
  test.eq(spec.hl_group, viz.editor.HIGHLIGHT, 'dedicated highlight group')
  test.eq(spec.priority, 200, 'overlay layer priority')
  test.eq(viz.editor.status().entries, 1, 'status tracks entries')
  viz.editor.shutdown()
end)

test.run('multi-row mini spans decorate interior rows', function()
  local bufnr = scratch()
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local spans = { { start_row = 0, start_col = 3, end_row = 2, end_col = 2,
    text = '\nbd hh\nsd' } }
  local calls = {}
  local editor, map = harness(calls, spans, anchor)
  map.event_range = function()
    return { start_row = 1, start_col = 0, end_row = 1, end_col = 0 }
  end
  test.eq(viz.editor.setup({ enable = true, editor = editor, source_map = map }), true,
    'bridge enabled')
  local count = viz.editor.ingest({ events = { event(0, 0) } })
  test.eq(count, 1, 'interior row event emits one decoration')
  test.eq(calls[#calls].entries[1].row, 0, 'decoration uses the span start row')
  test.eq(calls[#calls].entries[1].col, 3, 'decoration uses the span start col')
  viz.editor.shutdown()
end)

test.run('duplicate and unresolvable ranges are dropped without guessing', function()
  local bufnr = scratch()
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local calls = {}
  local editor, map = harness(calls, {}, anchor)
  viz.editor.setup({ enable = true, editor = editor, source_map = map })

  local count = viz.editor.ingest({ events = {
    event(1, 2), event(1, 2), { begin = 0, duration = 1 },
  } })
  test.eq(count, 0, 'no mini span means no decoration')
  test.eq(viz.editor.status().dropped, 2, 'unmapped source ranges counted as dropped')
  test.eq(calls[#calls].kind, 'clear', 'stale decorations removed')

  local spanned = {
    { start_row = 0, start_col = 0, end_row = 0, end_col = 2 },
    { start_row = 0, start_col = 2, end_row = 0, end_col = 4 },
    { start_row = 0, start_col = 4, end_row = 0, end_col = 6 },
  }
  local editor2, map2 = harness(calls, spanned, anchor)
  viz.editor.setup({ enable = true, editor = editor2, source_map = map2, max_entries = 2 })
  count = viz.editor.ingest({ events = {
    event(0, 2), event(0, 2), event(2, 4), event(4, 6),
  } })
  test.eq(count, 2, 'duplicates deduped and entries capped')
  test.eq(viz.editor.status().dropped, 2, 'duplicate and overflow counted')
  viz.editor.shutdown()
end)

test.run('missing source anchor clears rather than guessing a buffer', function()
  local bufnr = scratch()
  local calls = {}
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local editor, map = harness(calls, {}, anchor)
  viz.editor.setup({ enable = true, editor = editor, source_map = {
    resolve = function() return nil end,
    event_range = map.event_range,
  } })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre', data = { bufnr = bufnr },
  })
  test.eq(viz.editor.ingest({ events = { event(0, 2) } }), 0, 'nothing rendered without an anchor')
  test.eq(calls[#calls].kind, 'clear', 'previous decorations cleared')
  viz.editor.shutdown()
end)

test.run('pattern events subscribe through the runtime session', function()
  local bufnr = scratch()
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local spans = { { start_row = 0, start_col = 1, end_row = 0, end_col = 9 } }
  local calls = {}
  local editor, map = harness(calls, spans, anchor)
  local handlers = {}
  local session = {
    name = 'default',
    subscribe_events = function(_, handler)
      handlers[#handlers + 1] = handler
      return function()
        handlers = {}
      end
    end,
  }
  viz.editor.setup({ enable = true, editor = editor, source_map = map, session = session })
  test.eq(viz.editor.status().attached, true, 'session subscribed')

  handlers[1]({ type = 'visual_image', params = {} })
  test.eq(#calls, 0, 'image events are not source events')
  handlers[1]({ type = 'pattern_events', params = { events = { event(2, 4) } } })
  test.eq(calls[#calls].kind, 'apply', 'pattern events drive source decorations')
  test.eq(#calls[#calls].entries, 1, 'one source decoration')

  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlStatusChanged', data = { state = 'stopped' },
  })
  test.eq(calls[#calls].kind, 'clear', 'stop state clears decorations')
  test.eq(viz.editor.status().attached, false, 'shutdown detaches cleanly')
  viz.editor.shutdown()
end)

test.run('source bridge can be toggled after startup', function()
  local bufnr = scratch()
  local anchor = { bufnr = bufnr, range = { start_row = 0 }, session = 'default' }
  local calls = {}
  local editor, map = harness(calls, {}, anchor)
  test.eq(viz.editor.setup({ enable = false, editor = editor, source_map = map }), false,
    'bridge stays inert at startup')
  test.eq(viz.editor.set_enabled(true), true, 'runtime enable succeeds')
  test.eq(viz.editor.status().enable, true, 'bridge is enabled after the toggle')
  test.eq(viz.editor.set_enabled(false), true, 'runtime disable succeeds')
  test.eq(viz.editor.status().enable, false, 'bridge is disabled again')
  test.eq(viz.editor.status().attached, false, 'session is detached on disable')
  viz.editor.shutdown()
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
