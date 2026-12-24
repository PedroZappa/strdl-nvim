--- Deterministic spec for the runtime-to-visual image bridge.
--
-- Drives `strdl.visual.runtime` with a fake session and fake image renderer to
-- assert source-row placement, per-occurrence widget keys, fast-event deferral,
-- delayed facade attachment and opt-in enable/disable. Visual windows use
-- `strdl://visual/draw|hydra|native` with filetype `strdl-visual`, and native
-- images go through `vim.ui.img` when available. No real runtime, browser or
-- visible window is started.
---@module 'tests.visual.runtime_spec'

local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime_visual = require('strdl.visual.runtime')
local native_img = require('strdl.visual.native_img')
local runtime = require('strdl.runtime')
local visual = require('strdl.visual')

local buffers = {}

--- Create a tracked scratch buffer with Strudel-looking lines.
--
-- The buffer is registered for cleanup after the suite and filled with the
-- supplied lines or a default `_pianoroll` call.
---@param lines string[]|nil Buffer lines; defaults to one pianoroll call.
---@return bufnr The new scratch buffer number.
---@private
local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'note("c4")._pianoroll()' })
  return bufnr
end

--- Build a fake runtime session with event subscribe/emit recording.
--
-- `subscribe_events` registers a handler and returns an unsubscribe closure;
-- `emit` delivers an event to a copy of the handler list. No real helper is
-- contacted, so cases stay deterministic and local.
---@return table Fake session with `handlers`, `subscribe_events` and `emit`.
---@private
local function fake_session()
  return {
    name = 'default',
    handlers = {},
    subscribe_events = function(self, handler)
      self.handlers[#self.handlers + 1] = handler
      return function()
        for index, candidate in ipairs(self.handlers) do
          if candidate == handler then
            table.remove(self.handlers, index)
            break
          end
        end
      end
    end,
    emit = function(self, event)
      for _, handler in ipairs(vim.deepcopy(self.handlers)) do
        handler(event)
      end
    end,
  }
end

--- Build a fake image renderer that records render calls.
--
-- `setup`, `clear` and `clear_all` are inert; `render` records the buffer, row
-- and options, then returns `result` (default `true`) so failure paths can be
-- forced without a real `vim.ui.img` backend.
---@param calls table Accumulator for recorded render call tables.
---@param result boolean|nil Result returned by `render`; defaults to true.
---@param clears table|nil Optional accumulator for recorded `clear` calls.
---@return table Fake image renderer with a `status` reporting recorded calls.
---@private
local function renderer(calls, result, clears)
  return {
    setup = function() end,
    render = function(bufnr, row, opts)
      calls[#calls + 1] = { bufnr = bufnr, row = row, opts = opts }
      return result == nil and true or result
    end,
    clear = function(bufnr, key)
      if clears then clears[#clears + 1] = { bufnr = bufnr, key = key } end
    end,
    clear_all = function() end,
    status = function() return { images = #calls } end,
  }
end

--- Count inline visual extmarks in a buffer.
--
-- Reads the `strdl_visual_inline` namespace only; buffer text is never mutated.
---@param bufnr bufnr Buffer to inspect.
---@return number Number of extmarks in the namespace.
---@private
local function extmark_count(bufnr)
  local ns = vim.api.nvim_create_namespace('strdl_visual_inline')
  return #vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
end

--- Config exposes only the image-only visual surface.
test.run('config exposes only the image-only visual surface', function()
  local ok, cfg = config.setup({})
  test.ok(ok, 'config setup succeeds')
  test.eq(cfg.visual.inline.image_backend, 'vim.ui.img', 'image backend by default')
  test.eq(cfg.visual.sources, nil, 'no source registry')
  test.eq(cfg.visual.native, nil, 'no native renderer config')
  test.eq(cfg.visual.accessible, nil, 'no ASCII glyph config')
end)

--- Source rows are recorded for image placement only, with no text extmarks.
test.run('source rows are recorded for image placement only', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  test.eq(runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', row = 1 }, { name = '_punchcard', row = 2 },
  }), true, 'widgets recorded')
  session:emit({ type = 'visual_image', params = {
    widget_type = '_punchcard', path = '/tmp/strdl.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 1, 'image renderer called')
  test.eq(calls[1].row, 2, 'placed at its own source row')
  test.eq(calls[1].opts.pixel_width, 500, 'pixel width forwarded')
  test.eq(calls[1].opts.source, 'canvas', 'source marker forwarded')
  test.eq(extmark_count(bufnr), 0, 'no text extmarks are written')
  runtime_visual.shutdown()
end)

--- Hydra background frames render without a widget anchor.
test.run('hydra background frames render without a widget anchor', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch({ 'osc(10, 0.1, 1.2).out(o0)' })
  vim.api.nvim_set_current_buf(bufnr)
  test.eq(runtime_visual.set_source('hydra', 'background'), true, 'source selected')
  session:emit({ type = 'visual_image', params = {
    source = 'hydra', path = '/tmp/strdl.png', seq = 3, width = 160, height = 90,
  } })
  test.eq(#calls, 1, 'background frame rendered')
  test.eq(calls[1].opts.presentation, 'background', 'presentation forwarded')
  test.eq(calls[1].opts.widget_key, 'hydra:background', 'dedicated cache key used')
  test.eq(calls[1].opts.seq, 3, 'frame sequence forwarded')
  test.eq(extmark_count(bufnr), 0, 'no source extmark was added')
  runtime_visual.shutdown()
end)

--- Underscoreless full-window draw frames render without a widget anchor.
test.run('full-window background frames render without a widget anchor', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch({ 'note("c4 e4").pianoroll({ cycles: 2 })' })
  vim.api.nvim_set_current_buf(bufnr)
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-full.png', seq = 7, width = 960, height = 540,
  } })
  test.eq(#calls, 1, 'full-window background frame rendered')
  test.eq(calls[1].opts.presentation, 'background', 'background presentation forwarded')
  test.eq(calls[1].opts.widget_key, 'pianoroll:background', 'method-specific cache key used')
  test.eq(calls[1].opts.pixel_width, 960, 'width forwarded')
  test.eq(calls[1].opts.pixel_height, 540, 'height forwarded')
  test.eq(calls[1].opts.seq, 7, 'sequence forwarded')
  test.eq(extmark_count(bufnr), 0, 'no source extmark was added')
  runtime_visual.shutdown()
end)

--- Switching full-window methods removes the previous background placement.
test.run('switching full-window methods clears stale background frames', function()
  local session = fake_session()
  local calls, clears = {}, {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, nil, clears),
  })
  local bufnr = scratch({ 'note("c4 e4").pianoroll()' })
  vim.api.nvim_set_current_buf(bufnr)
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-roll.png', seq = 1, width = 960, height = 540,
  } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'spiral',
    widget_key = 'spiral:background', presentation = 'background',
    path = '/tmp/strdl-spiral.png', seq = 2, width = 960, height = 540,
  } })
  test.eq(#calls, 2, 'both method frames rendered')
  test.eq(#clears, 1, 'previous background cleared once')
  test.eq(clears[1].key, 'pianoroll:background', 'stale method key was removed')
  runtime_visual.shutdown()
end)

--- Stop, pause, hush and panic clear backgrounds without touching inline frames.
test.run('clear_backgrounds removes backgrounds and keeps inline placements', function()
  local session = fake_session()
  local calls, clears = {}, {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, nil, clears),
  })
  local bufnr = scratch({ 'note("c4")._pianoroll()', 'note("c4").pianoroll()' })
  vim.api.nvim_set_current_buf(bufnr)
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = '_pianoroll',
    widget_key = '_pianoroll:1', path = '/tmp/strdl-inline.png', seq = 1,
    width = 500, height = 60,
  } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-full.png', seq = 2, width = 960, height = 540,
  } })
  test.eq(runtime_visual.clear_backgrounds(), true, 'clear_backgrounds succeeds')
  test.eq(#clears, 1, 'one background placement removed')
  test.eq(clears[1].key, 'pianoroll:background', 'background key cleared')
  runtime_visual.shutdown()
end)

--- Hydra and full-window draw backgrounds coexist on ordered negative-z layers.
test.run('hydra and draw backgrounds coexist on ordered layers', function()
  local session = fake_session()
  local calls, clears = {}, {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, nil, clears),
  })
  local bufnr = scratch({ 'await initHydra();', 'note("c4").pianoroll()' })
  vim.api.nvim_set_current_buf(bufnr)
  test.eq(runtime_visual.set_source('hydra', 'background'), true, 'hydra selected')
  session:emit({ type = 'visual_image', params = {
    source = 'hydra', path = '/tmp/strdl-hydra.png', seq = 1, width = 960, height = 540,
  } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-roll.png', seq = 2, width = 960, height = 540,
  } })
  test.eq(#calls, 2, 'both background layers rendered')
  test.eq(calls[1].opts.zindex, -10, 'hydra uses the base negative-z layer')
  test.eq(calls[2].opts.zindex, -9, 'draw frames overlay the hydra layer')
  test.eq(#clears, 0, 'neither layer clears the other')
  test.eq(runtime_visual.clear_backgrounds(), true, 'stop clears both layers')
  test.eq(#clears, 2, 'stop removed both background placements')
  runtime_visual.shutdown()
end)

--- Animate and painter backgrounds coexist on ordered negative-z layers.
test.run('animate and painter backgrounds do not clear each other', function()
  local session = fake_session()
  local calls, clears = {}, {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, nil, clears),
  })
  local bufnr = scratch({ 'note("c4").pianoroll().animate()' })
  vim.api.nvim_set_current_buf(bufnr)
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'animate',
    widget_key = 'animate:background', presentation = 'background',
    path = '/tmp/strdl-animate.png', seq = 1, width = 960, height = 540,
  } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-roll.png', seq = 2, width = 960, height = 540,
  } })
  test.eq(#calls, 2, 'both background layers rendered')
  test.eq(calls[1].opts.zindex, -10, 'animate uses the base negative-z layer')
  test.eq(calls[2].opts.zindex, -9, 'painter overlays animate')
  test.eq(#clears, 0, 'animate and painter frames never clear each other')
  runtime_visual.shutdown()
end)

--- Duplicate graphic methods render once at every recorded source row.
test.run('duplicate graphic methods render at every source row', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  test.eq(runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', row = 1 },
    { name = '_punchcard', row = 2 },
    { name = '_pianoroll', row = 4 },
  }), true, 'widgets recorded')
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 2, 'both pianoroll anchors rendered')
  local rows = {}
  for _, call in ipairs(calls) do
    rows[#rows + 1] = call.row
  end
  table.sort(rows)
  test.eq(rows[1], 1, 'first anchor row')
  test.eq(rows[2], 4, 'second anchor row')
  test.ok(calls[1].opts.widget_key ~= calls[2].opts.widget_key,
    'each anchor has its own image key')
  runtime_visual.shutdown()
end)

--- Repeated frames update only their own widget occurrence.
test.run('repeated widget frames only update their own occurrence', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  test.eq(runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', row = 0 },
    { name = '_pianoroll', row = 2 },
    { name = '_pianoroll', row = 4 },
  }), true, 'three occurrences recorded')
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', widget_key = '_pianoroll:1',
    path = '/tmp/second.png', seq = 1,
    width = 500, height = 80, source = 'canvas',
  } })
  test.eq(#calls, 1, 'only one anchor rendered')
  test.eq(calls[1].row, 2, 'frame lands on its own source row')
  test.eq(calls[1].opts.widget_key, '_pianoroll:1', 'occurrence key is preserved')
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', widget_key = '_pianoroll:2',
    path = '/tmp/third.png', seq = 2,
    width = 500, height = 100, source = 'canvas',
  } })
  test.eq(#calls, 2, 'second occurrence renders separately')
  test.eq(calls[2].row, 4, 'second frame keeps its own row')
  test.eq(runtime_visual.status().images, 2, 'both occurrences stay active')
  runtime_visual.shutdown()
end)

--- A failed image render produces no visual and one unavailable notice.
test.run('failed image render produces no visual and one notice', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, false),
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })
  for index = 1, 3 do
    session:emit({ type = 'visual_image', params = {
      widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = index,
      width = 500, height = 60, source = 'canvas',
    } })
  end
  test.eq(extmark_count(bufnr), 0, 'no text fallback')
  test.eq(runtime_visual.status().images, 0, 'no image is active')
  test.ok(runtime_visual.status().notices >= 1, 'unavailable notice emitted')
  runtime_visual.shutdown()
end)

--- The event path drives the real native image renderer through `vim.ui.img`.
test.run('event path drives the real native image renderer', function()
  local records = {}
  local api = {
    set = function(data_or_id, opts)
      if type(data_or_id) == 'string' then
        records[#records + 1] = { kind = 'create', opts = opts }
        return 7
      end
      records[#records + 1] = { kind = 'update', opts = opts }
      return data_or_id
    end,
    del = function() records[#records + 1] = { kind = 'delete' } end,
  }
  native_img.setup({ backend = 'vim.ui.img' }, api)
  local session = fake_session()
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = native_img,
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 2 } })
  local path = vim.fn.tempname() .. '.png'
  local file = assert(io.open(path, 'wb'))
  file:write('\137PNG\r\n\26\n' .. string.rep('x', 32))
  file:close()
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = path, seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#records, 1, 'native renderer received the frame')
  test.eq(records[1].kind, 'create', 'frame creates a native image')
  test.eq(records[1].opts.width, 50, 'pixel width forwarded as cells')
  test.eq(records[1].opts.height, 3, 'pixel height forwarded as cells')
  test.eq(runtime_visual.status().images, 1, 'image active')
  runtime_visual.shutdown()
  native_img.shutdown()
end)

--- Unanchored widget frames do not emit a false unavailable notice.
test.run('unanchored widget images do not emit an unavailable notice', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, false),
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })
  local baseline = runtime_visual.status().notices
  for index = 1, 3 do
    session:emit({ type = 'visual_image', params = {
      widget_type = '_pitchwheel', path = '/tmp/strdl.png', seq = index,
      width = 500, height = 60, source = 'canvas',
    } })
  end
  test.eq(#calls, 0, 'unanchored widget is not rendered')
  test.eq(runtime_visual.status().notices, baseline, 'no false unavailable notice')
  runtime_visual.shutdown()
end)

--- Fast-event image frames are deferred before any buffer access.
test.run('fast-event image events are deferred before touching buffers', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })

  local original_in_fast_event = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  rawset(vim, 'in_fast_event', function() return true end)
  rawset(vim, 'schedule', function(fn) scheduled[#scheduled + 1] = fn end)

  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = 1,
  } })
  test.eq(#calls, 0, 'no buffer work in the fast event')
  test.ok(#scheduled >= 1, 'handler was scheduled')

  vim.in_fast_event = original_in_fast_event
  vim.schedule = original_schedule
  for _, fn in ipairs(scheduled) do
    fn()
  end
  test.eq(#calls, 1, 'scheduled handler renders the image')
  runtime_visual.shutdown()
end)

--- Non-image runtime events are ignored by the image bridge.
test.run('non-image events are ignored', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  session:emit({ type = 'visual_geometry', params = { shapes = {} } })
  session:emit({ type = 'pattern_events', params = { events = {} } })
  test.eq(#calls, 0, 'no rendering from other events')
  runtime_visual.shutdown()
end)

--- Visual consumers attach when the runtime later reports ready.
test.run('visual consumers attach when the runtime reports ready', function()
  local session = fake_session()
  local calls = {}
  local original_instance = runtime.instance
  local ready = false
  rawset(runtime, 'instance', function()
    return ready and session or nil
  end)

  runtime_visual.setup({
    editor = {}, enable = true, image_backend = 'vim.ui.img',
    image_renderer = renderer(calls),
  })
  visual.setup({ visual = { enable = true, inline = { image_backend = 'vim.ui.img' } } })
  test.eq(visual.status().session, nil, 'no session before runtime is ready')
  test.eq(#session.handlers, 0, 'no subscription before runtime is ready')

  ready = true
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlStatusChanged', data = { state = 'ready' },
  })
  test.eq(visual.status().session, 'default', 'facade attaches to ready session')
  test.eq(#session.handlers, 1, 'event consumer subscribes to ready session')

  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 1, 'image event renders after delayed attach')

  runtime.instance = original_instance
  visual.shutdown()
  runtime_visual.shutdown()
end)

--- A post with no code still uses the eval-pre widget anchors.
test.run('eval post without code uses the eval pre anchor', function()
  runtime_visual.setup({
    editor = {}, enable = true, image_backend = 'vim.ui.img',
    image_renderer = renderer({}),
  })
  visual.setup({ visual = { enable = true, inline = { image_backend = 'vim.ui.img' } } })
  local bufnr = scratch({ 'note("c4")._pianoroll()', 's("bd")._punchcard()' })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 1 },
      code = 'note("c4")._pianoroll()\ns("bd")._punchcard()' },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = { start_row = 0, end_row = 1 }, ok = true },
  })
  test.eq(runtime_visual.status().widgets, 2, 'widget rows registered from pre anchor')
  visual.shutdown()
  runtime_visual.shutdown()
end)

--- A plain mini-notation eval still starts the native source-event stream.
test.run('a plain mini-notation eval still starts the source-event stream', function()
  local session = fake_session()
  local controls = {}
  session.control = function(_, method, params, callback)
    controls[#controls + 1] = { method = method, params = params }
    if callback then callback(nil, { ok = true }) end
    return true
  end
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer({}),
  })
  visual.setup(
    { visual = { enable = true, inline = { image_backend = 'vim.ui.img' } } },
    { session = session }
  )
  local bufnr = scratch({ 'note("c4 e4 g4 b4")' })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPre',
    data = { bufnr = bufnr, range = { start_row = 0 }, code = 'note("c4 e4 g4 b4")' },
  })
  vim.api.nvim_exec_autocmds('User', {
    pattern = 'StrdlEvalPost',
    data = { bufnr = bufnr, range = { start_row = 0 }, ok = true },
  })
  local started
  for _, control in ipairs(controls) do
    if control.method == 'start_visual' then
      started = control.params
    end
  end
  test.ok(started ~= nil, 'native stream starts even without a graphics widget')
  test.eq(started and started[1] and started[1].source, 'native',
    'the transport is the native stream')
  test.eq(runtime_visual.status().widgets, 0, 'no image widgets were registered')
  visual.shutdown()
  runtime_visual.shutdown()
end)

--- Cursor redraw is deferred until after Neovim paints.
test.run('cursor redraw is deferred after Neovim paints', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 1 } })
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  local before = #calls
  runtime_visual.schedule_redraw()
  test.eq(#calls, before, 'no synchronous render during the cursor autocmd')
  vim.wait(100)
  test.eq(#calls, before + 1, 'placeholders are re-asserted after the redraw')
  runtime_visual.shutdown()
end)

--- Inline visuals are opt-in through the visual facade.
test.run('inline visuals are opt-in through the visual facade', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = false,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  visual.setup({ visual = { enable = false, inline = { image_backend = 'vim.ui.img' } } })
  test.eq(visual.status().enable, false, 'eval-only by default')
  test.eq(runtime_visual.status().enable, false, 'image bridge starts disabled')

  test.eq(visual.set_enabled(true), true, 'enabling visuals succeeds')
  test.eq(visual.status().enable, true, 'status reflects the toggle')
  test.eq(runtime_visual.status().enable, true, 'image bridge starts with the facade')

  local bufnr = scratch()
  test.eq(runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } }), true,
    'widgets recorded after runtime enable')
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 1, 'a frame renders after :StrdlVisual on')

  test.eq(visual.set_enabled(false), false, 'disabling visuals succeeds')
  test.eq(visual.status().enable, false, 'status reflects the disable')
  test.eq(runtime_visual.status().enable, false, 'image bridge stops with the facade')
  test.eq(runtime_visual.status().images, 0, 'images cleared on disable')
  visual.shutdown()
  runtime_visual.shutdown()
end)

--- A visual toggle from a fast event is deferred to the main loop.
test.run('visual toggle from a fast event is deferred to the main loop', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = false,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls),
  })
  visual.setup({ visual = { enable = false, inline = { image_backend = 'vim.ui.img' } } })

  local original_fast = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  rawset(vim, 'in_fast_event', function() return true end)
  rawset(vim, 'schedule', function(fn) scheduled[#scheduled + 1] = fn end)
  local ok, err = pcall(function()
    test.eq(visual.set_enabled(true), true, 'toggle accepted inside a fast event')
    test.eq(runtime_visual.status().enable, false, 'bridge untouched inside the fast event')
    test.eq(#scheduled, 1, 'bridge work deferred to the main loop')
    table.remove(scheduled, 1)()
    test.eq(runtime_visual.status().enable, true, 'bridge enabled once on the main loop')
    test.eq(visual.status().enable, true, 'visual state remains enabled')
  end)
  vim.in_fast_event = original_fast
  vim.schedule = original_schedule
  if not ok then
    error(err, 0)
  end
  visual.shutdown()
  runtime_visual.shutdown()
end)

test.run('WinLeave clears full-window backgrounds without touching inline frames', function()
  local session = fake_session()
  local calls, clears = {}, {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'vim.ui.img', image_renderer = renderer(calls, nil, clears),
  })
  local bufnr = scratch({ 'note("c4")._pianoroll()', 'note("c4").pianoroll()' })
  vim.api.nvim_set_current_buf(bufnr)
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = '_pianoroll',
    widget_key = '_pianoroll:0', path = '/tmp/strdl-inline.png', seq = 1,
    width = 500, height = 60,
  } })
  session:emit({ type = 'visual_image', params = {
    source = 'canvas', widget_type = 'pianoroll',
    widget_key = 'pianoroll:background', presentation = 'background',
    path = '/tmp/strdl-full.png', seq = 2, width = 960, height = 540,
  } })
  visual.setup({ visual = { enable = true, inline = { image_backend = 'vim.ui.img' } } })
  test.eq(#calls, 2, 'inline and background frames render')
  test.eq(#clears, 0, 'no clearance before leaving the window')

  vim.api.nvim_exec_autocmds('WinLeave', { buffer = bufnr })
  test.eq(#clears, 1, 'leaving the window clears the background placement')
  test.eq(clears[1].key, 'pianoroll:background', 'stale background key was removed')
  test.eq(runtime_visual.status().enable, true, 'visual bridge remains enabled')
  test.eq(#clears, 1, 'inline placement was not cleared on WinLeave')

  visual.shutdown()
  runtime_visual.shutdown()
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
