local M = {}

local views = require('strdl.visual.views')

M.SOURCES = { 'draw', 'hydra', 'native' }
M.IMAGE_SOURCES = { 'draw', 'hydra' }
M.WINDOWS = {
  draw = 'strdl://visual/draw',
  hydra = 'strdl://visual/hydra',
  native = 'strdl://visual/native',
}
M.LAYOUTS = { 'float', 'split', 'buffer', 'focus', 'inline' }
M.VIEWS = views.BY_SOURCE

local DEFAULT_QUEUE_LIMIT = 4
local DEFAULT_DIAGNOSTIC_LIMIT = 32

local function contains(list, value)
  for _, item in ipairs(list) do
    if item == value then
      return true
    end
  end
  return false
end

function M.is_source(source)
  return contains(M.SOURCES, source)
end

function M.is_layout(layout)
  return contains(M.LAYOUTS, layout)
end

function M.is_view(source, view)
  return M.VIEWS[source] ~= nil and contains(M.VIEWS[source], view)
end

local function new_source_record(source)
  return {
    source = source,
    window = M.WINDOWS[source],
    active = false,
    stream_id = nil,
    view = nil,
    state = 'stopped',
    fps = 0,
    visible = true,
    paused = false,
    layout = nil,
    focus_origin_win = nil,
    bufnr = nil,
    win = nil,
    anchor_bufnr = nil,
    anchor_row = nil,
    frames = {},
    batches = {},
    history = {},
    latest_frame = nil,
    latest_batch = nil,
    last_seq = 0,
    received = 0,
    dropped = 0,
    rendered = 0,
  }
end

local State = {}
State.__index = State

function M.new(options)
  options = options or {}
  return setmetatable({
    queue_limit = options.queue_limit or DEFAULT_QUEUE_LIMIT,
    diagnostic_limit = options.diagnostic_limit or DEFAULT_DIAGNOSTIC_LIMIT,
    event_window_cycles = options.event_window_cycles or 4,
    sources = {
      draw = new_source_record('draw'),
      hydra = new_source_record('hydra'),
      native = new_source_record('native'),
    },
    streams = {},
    diagnostics = {},
    counters = {
      frame_invalid = 0,
      frame_oversize = 0,
      batch_invalid = 0,
      dropped = 0,
      rendered = 0,
    },
  }, State)
end

function State:source(source)
  if not M.is_source(source) then
    error('unknown visual source: ' .. tostring(source), 2)
  end
  return self.sources[source]
end

function State:activate(source, options)
  options = options or {}
  local record = self:source(source)
  record.active = true
  record.view = options.view or record.view
  record.layout = options.layout or record.layout
  if options.focus_origin_win ~= nil then
    record.focus_origin_win = options.focus_origin_win
  elseif record.layout ~= 'focus' then
    record.focus_origin_win = nil
  end
  record.bufnr = options.bufnr or record.bufnr
  record.win = options.win or record.win
  record.anchor_bufnr = options.anchor_bufnr or record.anchor_bufnr
  record.anchor_row = options.anchor_row or record.anchor_row
  if options.stream_id then
    self:register_stream(source, options.stream_id, options)
  end
  return record
end

function State:deactivate(source)
  local record = self:source(source)
  record.active = false
  record.state = 'stopped'
  record.stream_id = nil
  record.frames = {}
  record.batches = {}
  record.history = {}
  record.latest_frame = nil
  record.latest_batch = nil
  record.visible = true
  record.paused = false
  record.focus_origin_win = nil
  record.bufnr = nil
  record.win = nil
  record.anchor_bufnr = nil
  record.anchor_row = nil
  for stream_id, entry in pairs(self.streams) do
    if entry.source == source then
      self.streams[stream_id] = nil
    end
  end
  return record
end

function State:register_stream(source, stream_id, options)
  if type(stream_id) ~= 'string' or stream_id == '' then
    return nil
  end
  options = options or {}
  local record = self:source(source)
  record.stream_id = stream_id
  self.streams[stream_id] = {
    stream_id = stream_id,
    source = source,
    view = options.view or record.view,
    window = options.window or record.window,
    state = options.state or record.state,
    fps = options.fps or record.fps,
    visible = options.visible,
  }
  return self.streams[stream_id]
end

function State:queue_frame(frame)
  local record = self:source(frame.source)
  if #record.frames >= self.queue_limit then
    table.remove(record.frames, 1)
    record.dropped = record.dropped + 1
    self.counters.dropped = self.counters.dropped + 1
  end
  record.frames[#record.frames + 1] = frame
  record.latest_frame = frame
  record.received = record.received + 1
  if type(frame.seq) == 'number' then
    record.last_seq = math.max(record.last_seq, frame.seq)
  end
  return true
end

function State:pop_frame(source)
  return table.remove(self:source(source).frames, 1)
end

function State:queue_batch(batch)
  local record = self:source(batch.source)
  if #record.batches >= self.queue_limit then
    table.remove(record.batches, 1)
    record.dropped = record.dropped + 1
    self.counters.dropped = self.counters.dropped + 1
  end
  record.batches[#record.batches + 1] = batch
  record.history[#record.history + 1] = batch
  local cutoff = (type(batch.cycle) == 'number' and batch.cycle or 0) - self.event_window_cycles + 1
  while #record.history > 0
    and ((record.history[1].cycle or 0) < cutoff or #record.history > 32) do
    table.remove(record.history, 1)
  end
  record.latest_batch = batch
  record.received = record.received + 1
  if type(batch.seq) == 'number' then
    record.last_seq = math.max(record.last_seq, batch.seq)
  end
  return true
end

function State:pop_batch(source)
  return table.remove(self:source(source).batches, 1)
end

function State:record_diagnostic(code, message, meta)
  meta = meta or {}
  local entry = {
    code = code,
    message = tostring(message),
    source = meta.source,
    stream_id = meta.stream_id,
    seq = meta.seq,
    time = os.time(),
  }
  self.diagnostics[#self.diagnostics + 1] = entry
  while #self.diagnostics > self.diagnostic_limit do
    table.remove(self.diagnostics, 1)
  end
  self.counters[code] = (self.counters[code] or 0) + 1
  return entry
end

function State:mark_rendered(source)
  local record = self:source(source)
  record.rendered = record.rendered + 1
  self.counters.rendered = self.counters.rendered + 1
end

function State:apply_status(status)
  for _, stream in ipairs(status and status.streams or {}) do
    if type(stream) == 'table' and M.is_source(stream.source) then
      local record = self:source(stream.source)
      record.view = stream.view or record.view
      record.window = stream.window or record.window
      record.state = stream.state or record.state
      record.fps = stream.fps or record.fps
      if type(stream.visible) == 'boolean' then
        record.visible = stream.visible
        record.paused = not stream.visible
      end
      if type(stream.stream_id) == 'string' then
        self:register_stream(stream.source, stream.stream_id, stream)
      end
    end
  end
end

function State:set_visibility(source, visible, window)
  local record = self:source(source)
  record.visible = visible == true
  record.paused = not record.visible
  if type(window) == 'string' and window ~= '' then
    record.window = window
  end
  return record
end

function State:status(options)
  options = options or {}
  local names = M.SOURCES
  if options.source and options.source ~= 'all' then
    names = { options.source }
  end

  local sources = {}
  local visibility = {}
  for _, name in ipairs(names) do
    if M.is_source(name) then
      local record = self.sources[name]
      sources[name] = {
        source = name,
        window = record.window,
        active = record.active,
        stream_id = record.stream_id,
        view = record.view,
        state = record.state,
        fps = record.fps,
        visible = record.visible,
        paused = record.paused,
        layout = record.layout,
        focus_origin_win = record.focus_origin_win,
        bufnr = record.bufnr,
        win = record.win,
        anchor_bufnr = record.anchor_bufnr,
        anchor_row = record.anchor_row,
        frames_queued = #record.frames,
        batches_queued = #record.batches,
        events_retained = #record.history,
        last_seq = record.last_seq,
        received = record.received,
        dropped = record.dropped,
        rendered = record.rendered,
        has_frame = record.latest_frame ~= nil,
      }
      visibility[#visibility + 1] = {
        source = name,
        visible = record.visible,
        window = record.window,
      }
    end
  end

  return {
    sources = sources,
    visibility = visibility,
    diagnostics = vim.deepcopy(self.diagnostics),
    counters = vim.deepcopy(self.counters),
  }
end

function State:reset()
  for _, name in ipairs(M.SOURCES) do
    self.sources[name] = new_source_record(name)
  end
  self.streams = {}
end

return M
