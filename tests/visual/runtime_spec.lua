local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local editor = require('strdl.editor')
local source_map = require('strdl.source_map')
local runtime_visual = require('strdl.visual.runtime')
local INLINE_NS = vim.api.nvim_create_namespace(require('strdl.visual.inline').NAMESPACE)

local buffers = {}

local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'note("c4 e4 g4 b4")' })
  return bufnr
end

local function contains(list, value)
  for _, item in ipairs(list or {}) do
    if item == value then
      return true
    end
  end
  return false
end

local function fake_session(name)
  return {
    name = name or 'default',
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

local function marks(bufnr)
  return vim.api.nvim_buf_get_extmarks(bufnr, editor.decorations.namespace('runtime_visual'), 0, -1, {})
end

test.run('runtime visual config is validated and opt-in', function()
  test.ok(config.setup({ config_version = 1 }), 'config setup succeeds')
  test.eq(config.get().editor.runtime_visual, true, 'animated runtime visuals enabled by default')
  test.eq(config.setup({ config_version = 1, editor = { runtime_visual = 'yes' } }), false,
    'non-boolean runtime_visual rejected')
  config.setup({ config_version = 1 })
end)

test.run('source map records eval anchors from shared intelligence', function()
  source_map.clear()
  local bufnr = scratch()
  test.eq(source_map.note_eval({ bufnr = bufnr, range = { start_row = 0, start_col = 0, end_col = 18 } }), true,
    'valid eval anchor recorded')
  test.eq(source_map.note_eval({ bufnr = 99999, range = {} }), false, 'invalid buffer rejected')
  local anchor = source_map.resolve({ session = 'default' })
  test.ok(anchor ~= nil, 'anchor resolves by session')
  test.eq(anchor.bufnr, bufnr, 'anchor keeps the source buffer')
  source_map.clear('default')
  test.eq(source_map.resolve({ session = 'default' }), nil, 'cleared anchor is unavailable')
end)

test.run('disabled setup registers nothing', function()
  editor.shutdown()
  editor.setup({ enable = true, providers = {} })
  test.eq(runtime_visual.setup({ editor = editor, enable = false }), false, 'disabled setup returns false')
  test.eq(editor.provider('runtime_visual'), nil, 'no provider registered')
end)

test.run('pattern events decorate the mapped source range', function()
  source_map.clear()
  local bufnr = scratch()
  local session = fake_session()
  test.eq(runtime_visual.setup({ editor = editor, session = session, enable = true }), true, 'enabled setup')
  test.ok(editor.provider('runtime_visual') ~= nil, 'provider registered')
  source_map.note_eval({
    bufnr = bufnr, session = 'default',
    range = { start_row = 0, start_col = 0, end_row = 0, end_col = 18 },
  })

  session:emit({ type = 'pattern_events', params = {
    cycle = 3, time = 3.5, session = 'default',
    events = {
      { onset = 0.4, duration = 0.2, note = 60 },
      { onset = 0.5, duration = 0.2, note = 62 },
      { onset = 1.2, duration = 0.2, note = 64 },
    },
  } })
  test.ok(#marks(bufnr) >= 2, 'active events produced decorations')
  test.eq(runtime_visual.status().cycle, 3, 'cycle is recorded')
  test.eq(runtime_visual.status().playing, true, 'playback state recorded')
  local details = vim.api.nvim_buf_get_extmarks(
    bufnr, editor.decorations.namespace('runtime_visual'), 0, -1, { details = true })
  local has_label = false
  for _, mark in ipairs(details) do
    if mark[4] and mark[4].virt_text then
      has_label = true
    end
  end
  test.eq(has_label, true, 'cycle label rendered as virtual text')
end)

test.run('no mapping means no guessed decorations', function()
  source_map.clear()
  local bufnr = scratch()
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  session:emit({ type = 'pattern_events', params = {
    cycle = 1, time = 1.2, session = 'default', events = { { onset = 0.2, duration = 0.2, note = 60 } },
  } })
  test.eq(#marks(bufnr), 0, 'nothing decorated without an eval anchor')
  test.eq(runtime_visual.flush(), false, 'flush reports no mapping')
end)

test.run('rapid updates keep only the latest bounded batch', function()
  source_map.clear()
  local bufnr = scratch()
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  source_map.note_eval({
    bufnr = bufnr, session = 'default',
    range = { start_row = 0, start_col = 0, end_row = 0, end_col = 18 },
  })
  for cycle = 1, 100 do
    local events = {}
    for index = 1, 40 do
      events[index] = { onset = index / 100, duration = 0.01, note = 60 }
    end
    session:emit({ type = 'pattern_events', params = {
      cycle = cycle, time = cycle + 0.5, session = 'default', events = events,
    } })
  end
  test.ok(#marks(bufnr) <= 33, 'active events are capped with one cycle label')
  test.eq(runtime_visual.status().cycle, 100, 'latest cycle wins')
end)

test.run('stop and disconnect clear stale decorations', function()
  source_map.clear()
  local bufnr = scratch()
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  source_map.note_eval({
    bufnr = bufnr, session = 'default',
    range = { start_row = 0, start_col = 0, end_row = 0, end_col = 18 },
  })
  session:emit({ type = 'pattern_events', params = {
    cycle = 2, time = 2.1, session = 'default',
    events = { { onset = 0.1, duration = 0.2, note = 60 } },
  } })
  test.ok(#marks(bufnr) > 0, 'decorations present while playing')
  vim.api.nvim_exec_autocmds('User', { pattern = 'StrdlStatusChanged', data = { state = 'stopped' } })
  test.eq(#marks(bufnr), 0, 'stop clears decorations')
  session:emit({ type = 'status', params = { state = 'disconnected' } })
  test.eq(#marks(bufnr), 0, 'disconnect leaves no decorations')
end)

test.run('explicit active flag selects sounding events', function()
  source_map.clear()
  local bufnr = scratch()
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  source_map.note_eval({
    bufnr = bufnr, session = 'default',
    range = { start_row = 0, start_col = 0, end_row = 0, end_col = 18 },
  })
  session:emit({ type = 'pattern_events', params = {
    cycle = 5, session = 'default',
    events = {
      { onset = 0.1, duration = 0.2, note = 60, active = true },
      { onset = 0.2, duration = 0.2, note = 62, active = false },
    },
  } })
  test.eq(#marks(bufnr), 2, 'only the active event mark plus the cycle label')
end)

test.run('pattern events animate the registered inline widgets', function()
  source_map.clear()
  local bufnr = scratch({ 'note("c4 e4")._pianoroll()' })
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  test.eq(runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4 e4', row = 0, options = {} },
  }), true, 'widget descriptors registered')
  test.eq(runtime_visual.status().widgets, 1, 'widget count reported')

  local function emit(time)
    session:emit({ type = 'pattern_events', params = {
      cycle = 3, time = time, session = 'default', events = {},
    } })
    local marks = vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, { details = true })
    test.eq(#marks, 1, 'animated frame present')
    return vim.inspect(marks[1][4].virt_lines)
  end
  local early = emit(3.25)
  local late = emit(3.75)
  test.ok(early ~= late, 'frame changes as playback time advances')
  test.ok(early:find('|', 1, true) ~= nil, 'playhead glyph rendered')

  runtime_visual.shutdown()
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, {}), 0,
    'shutdown clears animated inline frames')
  runtime_visual.setup({ editor = editor, session = fake_session(), enable = true })
end)

test.run('source offsets resolve to evaluated buffer positions', function()
  source_map.clear()
  local lines = { 'note("c4 e4")', 's("bd sd")' }
  local bufnr = scratch(lines)
  source_map.note_eval({
    bufnr = bufnr, session = 'default', code = table.concat(lines, '\n'),
    range = { start_row = 0, start_col = 0, end_row = 2, end_col = 0 },
  })
  local anchor = source_map.resolve({ session = 'default' })
  test.ok(anchor ~= nil, 'anchor resolved')
  local first = source_map.locate(anchor, 0, 4)
  test.eq(first.start_row, 0, 'first line row')
  test.eq(first.end_col, 4, 'offset mapped to column')
  local second = source_map.locate(anchor, 14, 16)
  test.eq(second.start_row, 1, 'second line row')
  test.eq(second.start_col, 0, 'second line column')
  test.eq(source_map.locate(anchor, 999, 1000), nil, 'out-of-range offset rejected')
end)

test.run('mapped events decorate their exact source range', function()
  source_map.clear()
  local lines = { 'note("c4 e4")', 's("bd sd")' }
  local bufnr = scratch(lines)
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  source_map.note_eval({
    bufnr = bufnr, session = 'default', code = table.concat(lines, '\n'),
    range = { start_row = 0, start_col = 0, end_row = 2, end_col = 0 },
  })
  session:emit({ type = 'pattern_events', params = {
    cycle = 1, time = 1.2, session = 'default',
    events = {
      { onset = 0.1, duration = 0.2, active = true, source_range = { start = 14, ['end'] = 16 } },
      { onset = 0.2, duration = 0.2, active = true, source_range = { start = 999, ['end'] = 1000 } },
    },
  } })
  local detail = vim.api.nvim_buf_get_extmarks(
    bufnr, editor.decorations.namespace('runtime_visual'), 0, -1, { details = true })
  test.eq(#detail, 2, 'one mapped decoration plus the cycle label')
  local found_row = false
  for _, mark in ipairs(detail) do
    if mark[2] == 1 then
      found_row = true
      test.eq(mark[3], 0, 'mapped decoration starts at source column zero')
      test.eq(mark[4].hl_group, 'StrdlSourceOutline', 'source uses an outline-style highlight')
    end
  end
  test.eq(found_row, true, 'event decorated its source line')
end)

test.run('local tick advances inline frames without helper events', function()
  source_map.clear()
  local bufnr = scratch({ 'note("c4 e4")._pianoroll()' })
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4 e4', row = 0, options = {} },
  })
  local function frame_at(time)
    test.eq(runtime_visual.tick(time), true, 'tick rendered a frame')
    local marks = vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, { details = true })
    test.eq(#marks, 1, 'one inline frame')
    return vim.inspect(marks[1][4].virt_lines)
  end
  local early = frame_at(1.25)
  local late = frame_at(1.75)
  test.ok(early ~= late, 'playhead moves on local ticks alone')
end)

test.run('helper phase drives the animated playhead', function()
  source_map.clear()
  local bufnr = scratch({ 'note("c4 e4")._pianoroll()' })
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4 e4 g4 b4', row = 0, options = {} },
  })
  session:emit({ type = 'pattern_events', params = {
    cycle = 3, time = 3.75, phase = 0.75, session = 'default',
    events = { { onset = 0.75, duration = 0.1, active = true } },
  } })
  test.eq(runtime_visual.status().clock.playhead, 0.75, 'scheduler phase reported')
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, { details = true })
  local text = vim.inspect(marks[1][4].virt_lines)
  test.ok(text:find('t=0.75', 1, true) ~= nil, 'playhead uses helper phase')
end)

test.run('visual geometry events drive inline frames', function()
  local bufnr = scratch({ 'note("c4 e4")._pianoroll()' })
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4 e4', row = 0, options = {} },
  })
  session:emit({ type = 'visual_geometry', params = {
    stream_id = 'native-1', source = 'native', view = 'steps', seq = 1,
    time = 3.5, phase = 0.5, widget_type = '_pianoroll',
    shapes = { { kind = 'rect', x = 0, y = 0, w = 250, h = 30, color = 'red', fill = true } },
  } })
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, { details = true })
  test.eq(#marks, 1, 'geometry frame rendered')
  test.ok(vim.inspect(marks[1][4].virt_lines):find('geometry widget=_pianoroll', 1, true) ~= nil,
    'upstream geometry replaces the local approximation')

  session:emit({ type = 'visual_geometry', params = { shapes = { { kind = 'bogus' } } } })
  test.eq(#vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, {}), 1,
    'malformed geometry is ignored')
end)

test.run('pianoroll and punchcard both render with their own geometry', function()
  local bufnr = scratch({
    'note("c4 g3 e4")._pianoroll()',
    's("bd sd")._punchcard()',
  })
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4 g3 e4', row = 0, options = {} },
    { name = '_punchcard', text = 'bd sd', row = 1, options = {} },
  })
  for index, widget_type in ipairs({ '_pianoroll', '_punchcard' }) do
    session:emit({ type = 'visual_geometry', params = {
      stream_id = 'native-1', source = 'native', view = 'steps', seq = index,
      time = 3.5, phase = 0.5, widget_type = widget_type,
      shapes = { { kind = 'rect', x = 10, y = 10, w = 40, h = 5, color = 'white', fill = true } },
    } })
  end
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, INLINE_NS, 0, -1, { details = true })
  test.eq(#marks, 2, 'both widgets rendered')
  local rows = {}
  for _, mark in ipairs(marks) do
    rows[#rows + 1] = mark[2]
  end
  table.sort(rows)
  test.eq(rows[1], 0, 'pianoroll anchored to its source line')
  test.eq(rows[2], 1, 'punchcard anchored to its source line')
  local keyboard = false
  for _, mark in ipairs(marks) do
    local text = vim.inspect(mark[4].virt_lines)
    if text:find('geometry widget=_pianoroll', 1, true) and text:find('=', 1, true) then
      keyboard = true
    end
  end
  test.eq(keyboard, true, 'pianoroll shows a keyboard strip, not a ring')
end)

test.run('visual_image events render through the image backend', function()
  local bufnr = scratch({ 'note("c4")._pianoroll()' })
  local session = fake_session()
  local calls = {}
  local renderer = {
    setup = function() end,
    render = function(_, target, row, opts)
      calls[#calls + 1] = {
        bufnr = target, row = row, path = opts.path,
        width = opts.pixel_width, height = opts.pixel_height, source = opts.source,
      }
      return true
    end,
    clear_all = function() end,
  }
  runtime_visual.setup({
    editor = editor, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer,
  })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4', row = 0, options = {} },
  })
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl-inline.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 1, 'image rendered once')
  test.eq(calls[1].bufnr, bufnr, 'image target buffer')
  test.eq(calls[1].row, 0, 'image target row')
  test.eq(calls[1].path, '/tmp/strdl-inline.png', 'local path routed')
  test.eq(calls[1].width, 500, 'event pixel width is forwarded')
  test.eq(calls[1].height, 60, 'event pixel height is forwarded')
  test.eq(calls[1].source, 'canvas', 'canvas source marker is forwarded')
end)

test.run('canvas frames suppress ASCII only for their own widget', function()
  local bufnr = scratch({ 'note("c4")._pianoroll()', 's("bd")._punchcard()' })
  local session = fake_session()
  local seen = {}
  local can_render = true
  local renderer = {
    render = function() return can_render end,
    clear = function() end,
    clear_all = function() end,
  }
  local animator = {
    renderer = { clear = function() end },
    render = function(_, _, widgets)
      local names = {}
      for _, widget in ipairs(widgets or {}) do
        names[#names + 1] = widget.name
      end
      seen[#seen + 1] = names
    end,
  }
  runtime_visual.setup({
    editor = editor, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer, animator = animator,
  })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4', row = 0, options = {} },
    { name = '_punchcard', text = 'bd', row = 1, options = {} },
  })
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl-canvas.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  session:emit({ type = 'pattern_events', params = { cycle = 1, time = 1, events = {} } })
  test.eq(#seen, 1, 'animation ran')
  test.eq(contains(seen[1], '_pianoroll'), false, 'image-backed widget has no ASCII frame')
  test.eq(contains(seen[1], '_punchcard'), true, 'other widget keeps its ASCII frame')

  can_render = false
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl-canvas.png', seq = 2,
  } })
  session:emit({ type = 'pattern_events', params = { cycle = 2, time = 2, events = {} } })
  test.eq(#seen, 2, 'animation ran again')
  test.eq(contains(seen[2], '_pianoroll'), true, 'failed image falls back to ASCII')
  test.eq(contains(seen[2], '_punchcard'), true, 'failed image does not suppress the other widget')
  runtime_visual.shutdown()
end)

test.run('fast-event image events are deferred before touching buffers', function()
  local bufnr = scratch({ 'note("c4")._pianoroll()' })
  local session = fake_session()
  local calls = {}
  local renderer = {
    render = function()
      calls[#calls + 1] = true
      return true
    end,
    clear = function() end,
    clear_all = function() end,
  }
  runtime_visual.setup({
    editor = editor, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer,
  })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4', row = 0, options = {} },
  })

  local original_in_fast_event = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  vim.in_fast_event = function() return true end
  vim.schedule = function(fn) scheduled[#scheduled + 1] = fn end

  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl-canvas.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  test.eq(#calls, 0, 'no buffer work happens in the fast event')
  test.eq(#scheduled >= 1, true, 'handler was scheduled')

  vim.in_fast_event = original_in_fast_event
  vim.schedule = original_schedule
  for _, fn in ipairs(scheduled) do
    fn()
  end
  test.eq(#calls, 1, 'scheduled handler renders the image')
  runtime_visual.shutdown()
end)

test.run('accessible modes keep native text instead of pixels', function()
  local bufnr = scratch({ 'note("c4")._pianoroll()' })
  local session = fake_session()
  local render_attempts = 0
  local seen = {}
  local renderer = {
    setup = function() end,
    render = function()
      render_attempts = render_attempts + 1
      return true
    end,
    clear = function() end,
    clear_all = function() end,
  }
  local animator = {
    renderer = { clear = function() end },
    render = function(_, _, widgets)
      local names = {}
      for _, widget in ipairs(widgets or {}) do
        names[#names + 1] = widget.name
      end
      seen[#seen + 1] = names
    end,
  }
  runtime_visual.setup({
    editor = editor, session = session, enable = true,
    reduce_motion = true, accessible = { no_color = true },
    image_backend = 'image.nvim', image_renderer = renderer, animator = animator,
  })
  runtime_visual.note_widgets(bufnr, {
    { name = '_pianoroll', text = 'c4', row = 0, options = {} },
  })
  session:emit({ type = 'visual_image', params = {
    widget_type = '_pianoroll', path = '/tmp/strdl-inline.png', seq = 1,
    width = 500, height = 60, source = 'canvas',
  } })
  session:emit({ type = 'pattern_events', params = { cycle = 1, time = 1, events = {} } })
  test.eq(render_attempts, 0, 'accessibility modes do not attempt pixels')
  test.eq(#seen, 1, 'animation still runs')
  test.eq(contains(seen[1], '_pianoroll'), true, 'native text remains available')
  runtime_visual.shutdown()
end)

test.run('shutdown unsubscribes and removes the provider', function()
  local session = fake_session()
  runtime_visual.setup({ editor = editor, session = session, enable = true })
  test.eq(#session.handlers, 1, 'session subscribed')
  runtime_visual.shutdown()
  test.eq(#session.handlers, 0, 'subscription removed')
  test.eq(editor.provider('runtime_visual'), nil, 'provider unregistered')
end)

runtime_visual.shutdown()
editor.shutdown()
config.setup({ config_version = 1 })
for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
