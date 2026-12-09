local M = {}

local runtime = require('strdl.runtime')
local source_map = require('strdl.source_map')
local clock = require('strdl.visual.clock')
local sync = require('strdl.sync')
local inline_image = require('strdl.visual.inline_image')
local animation = require('strdl.visual.animation')

local uv = vim.uv or vim.loop

local editor = nil
local AUGROUP = 'strdl_visual_runtime'
local PROVIDER = 'runtime_visual'
local HIGHLIGHT = 'StrdlVisualNote'
local SOURCE_HL = 'StrdlSourceOutline'
local STOP_STATES = { stopped = true, disconnected = true, absent = true, error = true }
local MAX_ACTIVE = 32

local stop_timer
local animate

local state = {
  enabled = false,
  augroup = nil,
  unsubscribe = nil,
  session = nil,
  cycle = nil,
  playing = false,
  latest = nil,
  clock = nil,
  widgets = {},
  animator = nil,
  timer = nil,
  tick_ms = 83,
  tick_enabled = false,
  last_events = {},
  last_event_at = 0,
  geometry = {},
  geometry_meta = {},
  image_paths = {},
  image_active = {},
  image_renderer = nil,
  reduce_motion = false,
  no_color = false,
}

local function clear()
  stop_timer()
  state.last_events = {}
  if state.image_renderer then
    state.image_renderer:clear_all()
  end
  state.image_paths = {}
  state.image_active = {}
  state.geometry = {}
  state.geometry_meta = {}
  if state.enabled and editor then
    editor.decorations.clear_provider(PROVIDER)
  end
  if state.animator then
    for bufnr in pairs(state.widgets) do
      if vim.api.nvim_buf_is_valid(bufnr) then
        state.animator.renderer:clear(bufnr)
      end
    end
  end
  state.cycle = nil
  state.playing = false
  state.latest = nil
end

local function event_start(event, cycle)
  if type(event.begin) == 'number' then
    return event.begin
  end
  -- The helper sends onset as a cycle-relative fraction in [0, 1).
  return cycle + (type(event.onset) == 'number' and event.onset or 0)
end

local function active_events(batch, cycle)
  local result = {}
  local now = type(batch.time) == 'number' and batch.time or nil
  for _, event in ipairs(batch.events or {}) do
    local start = event_start(event, cycle)
    local active
    if type(event.active) == 'boolean' then
      active = event.active
    elseif now then
      local finish = type(event['end']) == 'number' and event['end']
        or start + (type(event.duration) == 'number' and event.duration or 0)
      active = start <= now and now < finish
    else
      active = start >= cycle and start < cycle + 1
    end
    if active then
      result[#result + 1] = event
      if #result >= MAX_ACTIVE then
        break
      end
    end
  end
  return result
end

local function clock_label(cycle)
  local phase = state.clock and clock.playhead(state.clock) or nil
  return ' cycle ' .. tostring(cycle) .. (phase and (' t=' .. string.format('%.2f', phase)) or '') .. ' '
end

local function render(anchor, batch)
  local bufnr = anchor.bufnr
  if not vim.api.nvim_buf_is_valid(bufnr) or type(anchor.range) ~= 'table' then
    return false
  end
  local range = anchor.range
  if type(range.start_row) ~= 'number' or type(range.start_col) ~= 'number' then
    return false
  end
  local row = math.min(range.start_row, math.max(0, vim.api.nvim_buf_line_count(bufnr) - 1))
  local line = vim.api.nvim_buf_get_lines(bufnr, row, row + 1, false)[1] or ''
  local start_col = math.min(range.start_col, #line)
  local width = math.max(1, math.min(#line - start_col, type(range.end_col) == 'number'
    and range.end_col - start_col or 1))
  local cycle = type(batch.cycle) == 'number' and batch.cycle or 0
  local entries = {}
  for index, event in ipairs(active_events(batch, cycle)) do
    local mapped = type(event.source_range) == 'table'
      and source_map.event_range(anchor, event.source_range) or nil
    if mapped then
      entries[#entries + 1] = {
        row = mapped.start_row,
        col = mapped.start_col,
        end_row = mapped.end_row,
        end_col = mapped.end_col,
        hl_group = SOURCE_HL,
        priority = editor.decorations.PRIORITY.content,
      }
    elseif event.source_range == nil then
      -- Legacy events without source info keep the bounded anchor approximation.
      local col = start_col + ((index - 1) % width)
      if col < #line then
        entries[#entries + 1] = {
          row = row,
          col = col,
          end_row = row,
          end_col = math.min(col + 1, #line),
          hl_group = SOURCE_HL,
          priority = editor.decorations.PRIORITY.overlay,
        }
      end
    end
  end
  entries[#entries + 1] = {
    row = row,
    col = start_col,
    virt_text = { { clock_label(cycle), 'Comment' } },
    virt_text_pos = 'eol',
    priority = editor.decorations.PRIORITY.overlay,
  }
  editor.decorations.apply(bufnr, PROVIDER, entries)
  return true
end

-- Applies the latest collected batch using the shared eval anchor. With no
-- mapping available this is a no-op, not a guess.
function M.flush()
  if not state.latest then
    return false
  end
  local anchor = source_map.resolve({ session = state.latest.session })
  if not anchor then
    return false
  end
  local result = render(anchor, state.latest.batch)
  state.latest = nil
  return result
end

stop_timer = function()
  if state.timer then
    state.timer:stop()
    pcall(function() state.timer:close() end)
    state.timer = nil
  end
end

local function start_timer()
  if state.timer or not uv or type(uv.new_timer) ~= 'function' then
    return
  end
  state.timer = uv.new_timer()
  state.timer:start(state.tick_ms, state.tick_ms, function()
    vim.schedule(function()
      M.tick()
    end)
  end)
end

local function validate_shapes(shapes)
  if type(shapes) ~= 'table' or #shapes == 0 or #shapes > 512 then
    return nil
  end
  local result = {}
  for index, shape in ipairs(shapes) do
    if type(shape) ~= 'table' or type(shape.kind) ~= 'string' then
      return nil
    end
    local entry = { kind = shape.kind }
    for _, key in ipairs({ 'x', 'y', 'w', 'h', 'r', 'from', 'to', 'alpha' }) do
      if shape[key] ~= nil then
        if type(shape[key]) ~= 'number' or math.abs(shape[key]) > 1e4 then
          return nil
        end
        entry[key] = shape[key]
      end
    end
    if shape.color ~= nil and (type(shape.color) ~= 'string' or #shape.color > 64) then
      return nil
    end
    if shape.text ~= nil and (type(shape.text) ~= 'string' or #shape.text > 64) then
      return nil
    end
    if shape.color then
      entry.color = shape.color
    end
    if shape.text then
      entry.text = shape.text
    end
    if type(shape.fill) == 'boolean' then
      entry.fill = shape.fill
    end
    if type(shape.stroke) == 'boolean' then
      entry.stroke = shape.stroke
    end
    if shape.points ~= nil then
      if type(shape.points) ~= 'table' or #shape.points < 2 or #shape.points > 16 then
        return nil
      end
      entry.points = {}
      for point_index, point in ipairs(shape.points) do
        if type(point.x) ~= 'number' or type(point.y) ~= 'number' then
          return nil
        end
        entry.points[point_index] = { x = point.x, y = point.y }
      end
    end
    result[index] = entry
  end
  return result
end

-- Local fallback clock: keeps the inline playhead moving between (or without)
-- helper event batches. Real events still supply the authoritative event state.
function M.tick(now)
  if not state.enabled or not state.animator then
    return false
  end
  local time = sync.time(state.session)
    or (type(now) == 'number' and now
      or (uv and type(uv.now) == 'function' and uv.now() / 1000 or os.clock()))
  local cycle = math.floor(time)
  clock.update(state.clock, { time = time, cycle = cycle })
  clock.flush(state.clock)
  return animate({
    cycle = cycle,
    time = time,
    events = state.last_events,
    session = state.session and state.session.name or 'default',
  })
end

-- Called by the eval hook with the widget descriptors found in evaluated code.
-- They are the target for animated frames driven by later pattern events.
function M.note_widgets(bufnr, sections)
  if not state.enabled or type(bufnr) ~= 'number' or not vim.api.nvim_buf_is_valid(bufnr) then
    return false
  end
  local widgets = {}
  for _, section in ipairs(sections or {}) do
    if type(section.options) == 'table' or section.source then
      widgets[#widgets + 1] = {
        name = section.name,
        text = section.text,
        row = section.row,
        options = section.options,
      }
    end
  end
  if #widgets == 0 then
    state.widgets[bufnr] = nil
    return false
  end
  state.widgets[bufnr] = widgets
  if state.tick_enabled then
    start_timer()
  end
  return true
end

animate = function(params)
  if not state.animator then
    return false
  end
  local rendered = false
  for bufnr, widgets in pairs(state.widgets) do
    if vim.api.nvim_buf_is_valid(bufnr) then
      local images = state.image_active[bufnr] or {}
      local visible = {}
      for _, widget in ipairs(widgets) do
        if not images[widget.name] then
          visible[#visible + 1] = widget
        end
      end
      state.animator:render(bufnr, visible, params, state.clock, state.geometry, state.geometry_meta)
      rendered = true
    else
      state.widgets[bufnr] = nil
    end
  end
  return rendered
end

local function render_image(widget_type, params)
  local path = type(params) == 'table' and params.path or nil
  local rendered = false
  local rendered_bufnr = nil

  -- Pixels replace the quantized text for that widget. Accessible modes and a
  -- missing backend fall back to native text instead of showing both.
  if state.image_renderer and type(path) == 'string'
    and not state.reduce_motion and not state.no_color then
    for bufnr, widgets in pairs(state.widgets) do
      if vim.api.nvim_buf_is_valid(bufnr) then
        for _, widget in ipairs(widgets) do
          if widget.name == widget_type then
            rendered = state.image_renderer:render(bufnr, widget.row, {
              path = path,
              pixel_width = params.width,
              pixel_height = params.height,
              source = params.source,
            })
            if rendered then
              rendered_bufnr = bufnr
            end
            break
          end
        end
      end
      if rendered then
        break
      end
    end
  end

  for bufnr, active in pairs(state.image_active) do
    if active[widget_type] then
      if not (rendered and rendered_bufnr == bufnr)
        and state.image_renderer and type(state.image_renderer.clear) == 'function' then
        state.image_renderer:clear(bufnr)
      end
      active[widget_type] = nil
    end
  end
  if rendered and rendered_bufnr then
    state.image_active[rendered_bufnr] = state.image_active[rendered_bufnr] or {}
    state.image_active[rendered_bufnr][widget_type] = true
  end
  return rendered
end

function M.on_event(event)
  if type(event) ~= 'table' then
    return false
  end
  -- Helper events arrive in a fast event context where buffer and window APIs
  -- are forbidden. Defer the whole handler so image rendering and extmark work
  -- happen on the main loop instead of being swallowed as E5560 errors.
  if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
    vim.schedule(function()
      M.on_event(event)
    end)
    return true
  end
  local params = event.params or {}
  if event.type == 'pattern_events' then
    if type(params.events) ~= 'table' then
      return false
    end
    state.playing = true
    state.cycle = params.cycle
    if state.session then
      sync.update(state.session, event)
    end
    state.last_events = params.events
    state.last_event_at = uv and type(uv.now) == 'function' and uv.now() or 0
    if state.clock then
      clock.set_paused(state.clock, false)
      clock.update(state.clock, params)
      clock.flush(state.clock)
    end
    state.latest = {
      batch = params,
      session = params.session or (state.session and state.session.name) or 'default',
    }
    animate(params)
    -- Runtime callbacks can run in a fast event; window/buffer work is
    -- scheduled through Neovim's event loop. Tests call flush directly.
    if type(vim.in_fast_event) == 'function' and vim.in_fast_event() then
      vim.schedule(function()
        M.flush()
      end)
      return true
    end
    return M.flush()
  elseif event.type == 'visual_geometry' then
    local shapes = validate_shapes(params.shapes)
    if not shapes then
      return false
    end
    local widget_type = params.widget_type or '_pianoroll'
    state.geometry[widget_type] = shapes
    state.geometry_meta[widget_type] = {
      widget_type = widget_type,
      time = params.time,
      phase = params.phase,
    }
    if state.clock then
      clock.update(state.clock, { time = params.time, cycle = params.time and math.floor(params.time) or nil,
        phase = params.phase })
      clock.flush(state.clock)
    end
    animate(params)
    return true
  elseif event.type == 'visual_image' then
    local widget_type = params.widget_type
    if type(widget_type) ~= 'string' or type(params.path) ~= 'string' then
      return false
    end
    state.image_paths[widget_type] = params.path
    return render_image(widget_type, params)
  elseif event.type == 'status' and STOP_STATES[params.state] then
    if state.clock then
      clock.set_paused(state.clock, true)
    end
    clear()
  end
  return false
end

function M.attach(session)
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  state.session = type(session) == 'table' and session or nil
  if state.session and type(state.session.subscribe_events) == 'function' then
    state.unsubscribe = state.session:subscribe_events(function(event)
      M.on_event(event)
    end)
  end
end

function M.setup(opts)
  opts = type(opts) == 'table' and opts or {}
  M.shutdown()
  if opts.enable ~= true or type(opts.editor) ~= 'table' then
    return false
  end
  editor = opts.editor
  pcall(editor.decorations.highlight, SOURCE_HL, {
    link = 'Search', default = true, underline = true,
  })
  state.reduce_motion = opts.reduce_motion == true
  state.no_color = type(opts.accessible) == 'table' and opts.accessible.no_color == true
  state.clock = clock.new({ reduce_motion = state.reduce_motion })
  state.animator = opts.animator or animation.new({
    max_lines = opts.max_lines,
    accessible = opts.accessible,
  })
  state.image_renderer = opts.image_renderer or inline_image
  if state.image_renderer == inline_image then
    state.image_renderer.setup({ backend = opts.image_backend })
  end
  state.tick_enabled = opts.tick == true
  state.tick_ms = type(opts.tick_ms) == 'number' and opts.tick_ms or 83
  state.last_events = {}
  source_map.setup()
  if editor.is_enabled() then
    editor.register_provider(PROVIDER)
  end
  state.enabled = true
  state.augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  vim.api.nvim_create_autocmd('User', {
    group = state.augroup,
    pattern = 'StrdlStatusChanged',
    callback = function(args)
      local data = args.data or {}
      if STOP_STATES[data.state] then
        if state.clock then
          clock.set_paused(state.clock, true)
        end
        clear()
      elseif data.state == 'ready' and not state.unsubscribe then
        M.attach(runtime.instance())
      end
    end,
    desc = 'strdl.nvim runtime visual lifecycle',
  })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = state.augroup,
    callback = function()
      M.shutdown()
    end,
    desc = 'strdl.nvim runtime visual cleanup',
  })
  if opts.session then
    M.attach(opts.session)
  end
  return true
end

function M.status()
  return {
    enable = state.enabled,
    session = state.session and state.session.name or nil,
    cycle = state.cycle,
    playing = state.playing,
    anchor = source_map.status(),
    clock = state.clock and clock.status(state.clock) or nil,
    widgets = vim.tbl_count(state.widgets),
    widget_names = (function()
      local names = {}
      for _, widgets in pairs(state.widgets) do
        for _, widget in ipairs(widgets) do
          names[#names + 1] = widget.name
        end
      end
      table.sort(names)
      return names
    end)(),
    image_paths = vim.tbl_count(state.image_paths),
    image_active = (function()
      local count = 0
      for _, active in pairs(state.image_active) do
        count = count + vim.tbl_count(active)
      end
      return count
    end)(),
    reduce_motion = state.reduce_motion,
    no_color = state.no_color,
  }
end

function M.shutdown()
  stop_timer()
  if state.unsubscribe then
    pcall(state.unsubscribe)
    state.unsubscribe = nil
  end
  if state.augroup then
    pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
    state.augroup = nil
  end
  if editor and editor.is_enabled() then
    pcall(editor.unregister_provider, PROVIDER)
  end
  clear()
  source_map.shutdown()
  if state.image_renderer then
    state.image_renderer:clear_all()
    state.image_renderer = nil
  end
  state.session = nil
  state.clock = nil
  state.animator = nil
  state.widgets = {}
  state.image_active = {}
  state.reduce_motion = false
  state.no_color = false
  state.enabled = false
  editor = nil
end

return M
