local root = os.getenv('STRDL_ROOT') or vim.fn.getcwd()
vim.opt.rtp:prepend(root)
package.path = root .. '/?.lua;' .. root .. '/lua/?.lua;' .. package.path

local test = require('tests.testutil')
local config = require('strdl.config')
local visual = require('strdl.visual')
local backend = require('strdl.visual.backend')
local native = require('strdl.visual.native')

local function new_session()
  local handlers = {}
  local session = { requests = {}, logs = {} }

  function session:subscribe_events(handler)
    handlers[#handlers + 1] = handler
    return function()
      for index, candidate in ipairs(handlers) do
        if candidate == handler then
          table.remove(handlers, index)
          break
        end
      end
    end
  end

  function session:control(method, args, callback)
    self.requests[#self.requests + 1] = { method = method, params = args[1] }
    local result = {}
    if method == 'start_visual' then
      result.stream_id = args[1].source .. '-a11y'
    end
    if callback then
      callback(nil, result)
    end
  end

  function session:log(level, message, data)
    self.logs[#self.logs + 1] = { level = level, message = message, data = data }
  end

  function session:emit(event)
    for _, handler in ipairs(vim.deepcopy(handlers)) do
      handler(event)
    end
  end

  return session
end

local function setup_visual(session, accessible)
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
    visual = { accessible = accessible or {} },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, {
    session = session,
    features = {
      ['vim.ui.img'] = false,
      ['image.nvim'] = false,
      ueberzugpp = false,
      ansi = false,
      ascii = { render = function() end },
    },
    notify = function() end,
  })
end

local function make_batch(view, cycle, events)
  return {
    stream_id = 'native-a11y',
    source = 'native',
    view = view or 'steps',
    window = 'strdl://visual/native',
    seq = cycle or 1,
    cycle = cycle or 1,
    events = events or {
      { onset = 0.25, duration = 0.25, value = 'bd', note = 36, velocity = 0.9, label = 'bd' },
    },
  }
end

local function new_buffer()
  local existing = vim.fn.bufnr('strdl://visual/native')
  if existing > 0 then
    pcall(vim.api.nvim_buf_delete, existing, { force = true })
  end
  local bufnr = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(bufnr, 'strdl://visual/native')
  return bufnr
end

test.run('accessible config fields are validated and retained', function()
  local flags = {
    palette = 'colorblind',
    no_color = true,
    reduce_motion = true,
    ascii_only = true,
    event_summary = true,
  }
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
    visual = { accessible = flags },
  })
  test.ok(ok, 'accessible config setup succeeds: ' .. table.concat(config.errors(), '; '))
  test.eq(cfg.visual.accessible.palette, 'colorblind', 'palette retained')
  test.eq(cfg.visual.accessible.no_color, true, 'no_color retained')
  test.eq(cfg.visual.accessible.reduce_motion, true, 'reduce_motion retained')
  test.eq(cfg.visual.accessible.ascii_only, true, 'ascii_only retained')
  test.eq(cfg.visual.accessible.event_summary, true, 'event_summary retained')

  ok = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
    visual = { accessible = { no_color = 'yes' } },
  })
  test.eq(ok, false, 'non-boolean accessible flag is rejected')
  test.ok(vim.tbl_contains(config.errors(), 'visual.accessible.no_color must be a boolean'), 'flag error is explicit')
end)

test.run('configure_visual forwards the full accessibility surface', function()
  local session = new_session()
  setup_visual(session, {
    palette = 'colorblind',
    no_color = true,
    reduce_motion = true,
    ascii_only = true,
    event_summary = true,
  })

  local result, err = visual.show({ source = 'draw' })
  test.eq(err, nil, 'show succeeds: ' .. tostring(err and err.message))
  test.eq(result.sources.draw.active, true, 'source active')
  local configure
  for _, request in ipairs(session.requests) do
    if request.method == 'configure_visual' then
      configure = request
    end
  end
  test.ok(configure ~= nil, 'configure_visual was sent')
  test.eq(configure.params.accessible.palette, 'colorblind', 'palette forwarded')
  test.eq(configure.params.accessible.no_color, true, 'no_color forwarded')
  test.eq(configure.params.accessible.reduce_motion, true, 'reduce_motion forwarded')
  test.eq(configure.params.accessible.ascii_only, true, 'ascii_only forwarded')
  test.eq(configure.params.accessible.event_summary, true, 'event_summary forwarded')
end)

test.run('native rendering applies palette, no_color, ascii_only, and reduce_motion', function()
  local default_renderer = native.new({ width = 16, height = 6 })
  local colorblind = native.new({ width = 16, height = 6, accessible = { palette = 'colorblind' } })
  local no_color = native.new({ width = 16, height = 6, accessible = { no_color = true } })
  local ascii_only = native.new({ width = 16, height = 6, accessible = { ascii_only = true } })
  local reduce_motion = native.new({ width = 16, height = 6, accessible = { reduce_motion = true } })

  local batch = make_batch('steps', 1, {
    { onset = 0.25, duration = 0.25, value = '♪', note = 36, label = '♪' },
  })
  local plain = default_renderer:render(new_buffer(), batch, { view = 'steps' })
  local cb = colorblind:render(new_buffer(), batch, { view = 'steps' })
  local plain_color = no_color:render(new_buffer(), batch, { view = 'steps' })
  local ascii = ascii_only:render(new_buffer(), batch, { view = 'steps' })

  test.eq(plain.highlight, native.HIGHLIGHT, 'default palette uses the default highlight group')
  test.eq(cb.highlight, native.COLORBLIND_HIGHLIGHT, 'colorblind palette selects its own group')
  test.eq(plain_color.highlight, '', 'no_color removes highlight attributes')
  test.ok(table.concat(plain.lines, '\n'):find('♪', 1, true) ~= nil, 'unicode label kept by default')
  test.eq(table.concat(ascii.lines, '\n'):find('♪', 1, true), nil, 'ascii_only removes unicode glyphs')
  test.ok(table.concat(ascii.lines, '\n'):find('glyphs=ascii', 1, true) ~= nil, 'ascii_only is reported in output')

  local first = reduce_motion:render(new_buffer(), make_batch('spiral', 1), { view = 'spiral' })
  local later = reduce_motion:render(new_buffer(), make_batch('spiral', 4), { view = 'spiral' })
  local default_first = default_renderer:render(new_buffer(), make_batch('spiral', 1), { view = 'spiral' })
  local default_later = default_renderer:render(new_buffer(), make_batch('spiral', 4), { view = 'spiral' })
  test.eq(table.concat(first.lines, '\n', 2), table.concat(later.lines, '\n', 2),
    'reduce_motion keeps the projection discrete across cycles')
  test.ok(table.concat(default_first.lines, '\n', 2) ~= table.concat(default_later.lines, '\n', 2),
    'default spiral projection still uses cycle motion')
  test.ok(table.concat(first.lines, '\n'):find('motion=discrete', 1, true) ~= nil,
    'reduce_motion is reported in output')
end)

test.run('event_summary emits a structured textual summary with all images disabled', function()
  local session = new_session()
  local ok, cfg = config.setup({
    config_version = 1,
    runtime = { enable = false, provider = 'noop' },
    visual = {
      image = { backend = false },
      accessible = { event_summary = true, ascii_only = true },
    },
  })
  test.ok(ok, 'config setup succeeds: ' .. table.concat(config.errors(), '; '))
  visual.setup(cfg, { session = session, notify = function() end })

  visual.show({ source = 'native' })
  session:emit({ type = 'pattern_events', params = make_batch('steps', 3) })

  local found
  for _, entry in ipairs(session.logs) do
    if entry.data and entry.data.code == 'visual_event_summary' then
      found = entry
    end
  end
  test.ok(found ~= nil, 'event_summary emitted a structured log entry')
  test.eq(found.data.source, 'native', 'summary log source')
  test.eq(found.data.view, 'steps', 'summary log view')
  test.ok(found.message:find('bd', 1, true) ~= nil, 'summary log contains readable event text')

  local summary, err = visual.summary({ source = 'native' })
  test.eq(err, nil, 'summary succeeds with image backend disabled')
  test.eq(summary.source, 'native', 'summary source tag')
  test.ok(table.concat(summary.text, '\n'):find('summary=on', 1, true) ~= nil, 'summary reports event_summary')
  test.ok(table.concat(summary.text, '\n'):find('glyphs=ascii', 1, true) ~= nil, 'summary reports ascii_only')
end)

test.run('image backend receives and renders accessibility context', function()
  local captured
  local selector, err = backend.new({
    backend = 'ascii',
    features = { ascii = {} },
    accessible = { palette = 'colorblind', ascii_only = true, event_summary = true },
    write_lines = function(_, lines)
      captured = lines
      return true
    end,
  })
  test.eq(err, nil, 'backend selector created: ' .. tostring(err and err.message))

  local frame = {
    stream_id = 'draw-a11y', source = 'draw', view = 'spiral', window = 'strdl://visual/draw',
    seq = 1, width = 1, height = 1, bytes = 1, data = 'x', png = 'x',
  }
  local rendered = selector:render(frame, { bufnr = 1, layout = 'float', source = 'draw' })
  test.eq(rendered, true, 'text fallback renders')
  test.ok(table.concat(captured, '\n'):find('palette=colorblind', 1, true) ~= nil,
    'text fallback reports colorblind palette')
  test.ok(table.concat(captured, '\n'):find('summary=on', 1, true) ~= nil,
    'text fallback reports event_summary')

  local context_seen
  local inspect, inspect_err = backend.new({
    backend = 'ascii',
    features = { ascii = { render = function(_, context)
      context_seen = context
    end } },
  })
  test.eq(inspect_err, nil, 'inspecting selector created')
  inspect:render(frame, { bufnr = 1, accessible = { no_color = true } })
  test.eq(context_seen.accessible.no_color, true, 'explicit context accessibility reaches the renderer')
end)

test.finish()
