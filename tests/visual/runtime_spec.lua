local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local runtime_visual = require('strdl.visual.runtime')

local buffers = {}

local function scratch(lines)
  local bufnr = vim.api.nvim_create_buf(false, true)
  buffers[#buffers + 1] = bufnr
  vim.api.nvim_buf_set_lines(bufnr, 0, -1, true, lines or { 'note("c4")._pianoroll()' })
  return bufnr
end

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

local function renderer(calls, result)
  return {
    setup = function() end,
    render = function(_, bufnr, row, opts)
      calls[#calls + 1] = { bufnr = bufnr, row = row, opts = opts }
      return result == nil and true or result
    end,
    clear = function() end,
    clear_all = function() end,
    status = function() return { images = #calls } end,
  }
end

local function extmark_count(bufnr)
  local ns = vim.api.nvim_create_namespace('strdl_visual_inline')
  return #vim.api.nvim_buf_get_extmarks(bufnr, ns, 0, -1, {})
end

test.run('config exposes only the image-only visual surface', function()
  local ok, cfg = config.setup({})
  test.ok(ok, 'config setup succeeds')
  test.eq(cfg.visual.inline.image_backend, 'image.nvim', 'image backend by default')
  test.eq(cfg.visual.sources, nil, 'no source registry')
  test.eq(cfg.visual.native, nil, 'no native renderer config')
  test.eq(cfg.visual.accessible, nil, 'no ASCII glyph config')
end)

test.run('source rows are recorded for image placement only', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer(calls),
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

test.run('failed image render produces no visual and one notice', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer(calls, false),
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

test.run('fast-event image events are deferred before touching buffers', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer(calls),
  })
  local bufnr = scratch()
  runtime_visual.note_widgets(bufnr, { { name = '_pianoroll', row = 0 } })

  local original_in_fast_event = vim.in_fast_event
  local original_schedule = vim.schedule
  local scheduled = {}
  vim.in_fast_event = function() return true end
  vim.schedule = function(fn) scheduled[#scheduled + 1] = fn end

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

test.run('non-image events are ignored', function()
  local session = fake_session()
  local calls = {}
  runtime_visual.setup({
    editor = {}, session = session, enable = true,
    image_backend = 'image.nvim', image_renderer = renderer(calls),
  })
  session:emit({ type = 'visual_geometry', params = { shapes = {} } })
  session:emit({ type = 'pattern_events', params = { events = {} } })
  test.eq(#calls, 0, 'no rendering from other events')
  runtime_visual.shutdown()
end)

for _, bufnr in ipairs(buffers) do
  if vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_buf_delete(bufnr, { force = true })
  end
end

test.finish()
