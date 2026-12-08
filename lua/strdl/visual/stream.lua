local M = {}

local visual_state = require('strdl.visual.state')
local notify = require('strdl.notify')
local image = require('strdl.visual.image')
local perf = require('strdl.perf')

local FRAME_EVENTS = { visual_frame = true, frame = true }
local HANDLED_EVENTS = {
  visual_frame = true,
  frame = true,
  pattern_events = true,
  visual_status = true,
  visual_visibility = true,
}

local function is_integer(value)
  return type(value) == 'number' and value == math.floor(value)
end

local function is_number(value)
  return type(value) == 'number' and value == value and value ~= math.huge and value ~= -math.huge
end

local Stream = {}
Stream.__index = Stream

function M.new(options)
  options = options or {}
  local stream = setmetatable({
    state = options.state or visual_state.new(options),
    session = options.session,
    max_frame_bytes = options.max_frame_bytes or 1048576,
    pause_when_hidden = options.pause_when_hidden ~= false,
    on_warning = options.on_warning or function() end,
    on_frame = options.on_frame or function() end,
    on_batch = options.on_batch or function() end,
    on_visibility = options.on_visibility or function() end,
    unsubscribe = nil,
  }, Stream)

  if stream.session then
    stream:attach(stream.session)
  end
  return stream
end

function M.event_types()
  local names = {}
  for name in pairs(HANDLED_EVENTS) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

function Stream:attach(session)
  if type(session) ~= 'table' or type(session.subscribe_events) ~= 'function' then
    return false
  end
  self:detach()
  self.session = session
  self.unsubscribe = session:subscribe_events(function(event)
    self:handle_event(event)
  end)
  return true
end

function Stream:detach()
  if self.unsubscribe then
    self.unsubscribe()
    self.unsubscribe = nil
  end
  self.session = nil
end

function Stream:warn(code, message, meta)
  local entry = self.state:record_diagnostic(code, message, meta)
  local ok, err = pcall(self.on_warning, code, message, meta)
  if not ok then
    notify.safe('strdl visual warning handler failed: ' .. tostring(err), vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
  end
  return entry
end

function Stream:sync_pause_flags()
  for _, source in ipairs(visual_state.SOURCES) do
    local record = self.state:source(source)
    record.paused = not record.visible and self.pause_when_hidden
  end
end

function Stream:drop_paused(source)
  local record = self.state:source(source)
  record.dropped = record.dropped + 1
  self.state.counters.dropped = self.state.counters.dropped + 1
  return nil, { code = 'frame_paused', message = 'visual payload discarded while source is hidden' }
end

function Stream:validate_frame(frame)
  if type(frame) ~= 'table' then
    return nil, 'frame_invalid', 'visual_frame params must be a table'
  end
  if not visual_state.is_source(frame.source) or frame.source == 'native' then
    return nil, 'frame_invalid', 'visual_frame source must be draw or hydra'
  end
  if not visual_state.is_view(frame.source, frame.view) then
    return nil, 'invalid_view', 'visual_frame view is not supported for ' .. frame.source
  end
  if type(frame.stream_id) ~= 'string' or frame.stream_id == '' then
    return nil, 'frame_invalid', 'visual_frame stream_id must be a non-empty string'
  end
  if frame.encoding ~= 'base64-png' or frame.mime ~= 'image/png' then
    return nil, 'frame_invalid', 'visual_frame must be a base64 PNG'
  end
  if not is_integer(frame.width) or frame.width <= 0
    or not is_integer(frame.height) or frame.height <= 0 then
    return nil, 'frame_invalid', 'visual_frame dimensions must be positive integers'
  end
  if not is_integer(frame.seq) or frame.seq < 0 then
    return nil, 'frame_invalid', 'visual_frame seq must be a non-negative integer'
  end
  if frame.ts_ms ~= nil and (not is_integer(frame.ts_ms) or frame.ts_ms < 0) then
    return nil, 'frame_invalid', 'visual_frame ts_ms must be a non-negative integer'
  end
  if frame.window ~= visual_state.WINDOWS[frame.source] then
    return nil, 'frame_invalid', 'visual_frame window does not match its source'
  end
  if type(frame.data) ~= 'string' or frame.data == '' then
    return nil, 'frame_invalid', 'visual_frame data must be a non-empty base64 string'
  end

  local decoded_ok, png = pcall(vim.base64.decode, frame.data)
  if not decoded_ok or not image.valid_png(png, frame.width, frame.height) then
    return nil, 'frame_invalid', 'visual_frame data is not a valid PNG'
  end

  if (is_integer(frame.bytes) and frame.bytes > self.max_frame_bytes)
    or #png > self.max_frame_bytes then
    return nil, 'frame_oversize', 'visual_frame exceeds max_frame_bytes'
  end
  if not is_integer(frame.bytes) or frame.bytes < 0 or frame.bytes ~= #png then
    return nil, 'frame_invalid', 'visual_frame bytes must match the decoded PNG length'
  end

  local record = vim.deepcopy(frame)
  record.png = png
  record.bytes = #png
  return record
end

function Stream:validate_batch(batch)
  if type(batch) ~= 'table' then
    return nil, 'frame_invalid', 'pattern_events params must be a table'
  end
  if batch.source ~= 'native' then
    return nil, 'frame_invalid', 'pattern_events source must be native'
  end
  if type(batch.stream_id) ~= 'string' or batch.stream_id == '' then
    return nil, 'frame_invalid', 'pattern_events stream_id must be a non-empty string'
  end
  if not visual_state.is_view('native', batch.view) then
    return nil, 'frame_invalid', 'pattern_events view must be a canonical native view'
  end
  if batch.window ~= visual_state.WINDOWS.native then
    return nil, 'frame_invalid', 'pattern_events window must be strdl://visual/native'
  end
  if not is_integer(batch.seq) or batch.seq < 0 then
    return nil, 'frame_invalid', 'pattern_events seq must be a non-negative integer'
  end
  if not is_number(batch.cycle) then
    return nil, 'frame_invalid', 'pattern_events cycle must be a number'
  end
  if batch.time ~= nil and (not is_number(batch.time) or batch.time < 0) then
    return nil, 'frame_invalid', 'pattern_events time must be a non-negative number'
  end
  if batch.phase ~= nil and (not is_number(batch.phase) or batch.phase < 0 or batch.phase > 1) then
    return nil, 'frame_invalid', 'pattern_events phase must be between 0 and 1'
  end
  if type(batch.events) ~= 'table' then
    return nil, 'frame_invalid', 'pattern_events events must be a list'
  end
  local analyzer = nil
  if batch.analyzer ~= nil then
    if type(batch.analyzer) ~= 'table' then
      return nil, 'frame_invalid', 'pattern_events analyzer must be a table'
    end
    analyzer = {}
    for _, kind in ipairs({ 'time', 'frequency' }) do
      local values = batch.analyzer[kind]
      if values ~= nil then
        if type(values) ~= 'table' or #values > 64 then
          return nil, 'frame_invalid', 'analyzer samples are out of bounds'
        end
        local samples = {}
        for _, value in ipairs(values) do
          if not is_number(value) or value < -1e3 or value > 1e3 then
            return nil, 'frame_invalid', 'analyzer sample is not finite'
          end
          samples[#samples + 1] = value
        end
        analyzer[kind] = samples
      end
    end
    if next(analyzer) == nil then
      return nil, 'frame_invalid', 'analyzer payload is empty'
    end
  end

  local events = {}
  for index, event in ipairs(batch.events) do
    if type(event) ~= 'table' or not is_number(event.onset) then
      return nil, 'frame_invalid', 'pattern event ' .. index .. ' needs a numeric onset'
    end
    if event.duration ~= nil and (not is_number(event.duration) or event.duration < 0) then
      return nil, 'frame_invalid', 'pattern event ' .. index .. ' has an invalid duration'
    end
    events[index] = {
      onset = event.onset,
      duration = event.duration or 0,
      value = type(event.value) == 'string' and event.value or nil,
      note = is_number(event.note) and event.note or nil,
      velocity = is_number(event.velocity) and event.velocity or nil,
      label = type(event.label) == 'string' and event.label or nil,
    }
    if is_number(event.begin) then
      events[index].begin = event.begin
    end
    if is_number(event['end']) then
      events[index]['end'] = event['end']
    end
    for _, field in ipairs({ 'color', 's', 'activeLabel' }) do
      if type(event[field]) == 'string' and event[field] ~= '' and #event[field] <= 64 then
        events[index][field] = event[field]
      end
    end
    for _, field in ipairs({ 'gain', 'freq' }) do
      if is_number(event[field]) and event[field] >= 0 and event[field] <= 1e6 then
        events[index][field] = event[field]
      end
    end
    if type(event.active) == 'boolean' then
      events[index].active = event.active
    end
    if type(event.source_range) == 'table' and is_number(event.source_range.start)
      and is_number(event.source_range['end']) and event.source_range.start >= 0
      and event.source_range['end'] >= event.source_range.start then
      events[index].source_range = {
        start = event.source_range.start,
        ['end'] = event.source_range['end'],
      }
    end
    if type(event.tags) == 'table' and #event.tags <= 8 then
      local tags = {}
      for _, tag in ipairs(event.tags) do
        if type(tag) == 'string' and tag ~= '' and #tag <= 64 then
          tags[#tags + 1] = tag
        end
      end
      if #tags > 0 then
        events[index].tags = tags
      end
    end
  end

  local record = vim.deepcopy(batch)
  record.events = events
  if analyzer then
    record.analyzer = analyzer
  end
  return record
end

function Stream:queue_frame(frame)
  local started = perf.now()
  if self.pause_when_hidden and type(frame) == 'table' and visual_state.is_source(frame.source)
    and self.state:source(frame.source).paused then
    perf.record_frame('paused', perf.now() - started)
    return self:drop_paused(frame.source)
  end
  local record, code, message = self:validate_frame(frame)
  if not record then
    perf.record_frame(code == 'frame_oversize' and 'oversize' or 'invalid', perf.now() - started)
    local meta = type(frame) == 'table' and {
      source = frame.source,
      stream_id = frame.stream_id,
      seq = frame.seq,
    } or {}
    self:warn(code, message, meta)
    return nil, { code = code, message = message }
  end

  self.state:queue_frame(record)
  perf.record_frame('queued', perf.now() - started)
  self.state:register_stream(record.source, record.stream_id, {
    view = record.view,
    window = record.window,
  })
  local ok, err = pcall(self.on_frame, record)
  if not ok then
    notify.safe('strdl visual frame handler failed: ' .. tostring(err), vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
  end
  return record
end

function Stream:queue_batch(batch)
  local started = perf.now()
  if self.pause_when_hidden and type(batch) == 'table' and batch.source == 'native'
    and self.state:source('native').paused then
    perf.record_frame('paused', perf.now() - started)
    return self:drop_paused('native')
  end
  local record, code, message = self:validate_batch(batch)
  if not record then
    perf.record_frame('invalid', perf.now() - started)
    local meta = type(batch) == 'table' and {
      source = batch.source,
      stream_id = batch.stream_id,
      seq = batch.seq,
    } or {}
    self:warn(code, message, meta)
    return nil, { code = code, message = message }
  end

  self.state:queue_batch(record)
  perf.record_frame('queued', perf.now() - started)
  self.state:register_stream('native', record.stream_id, {
    view = record.view,
    window = record.window,
  })
  local ok, err = pcall(self.on_batch, record)
  if not ok then
    notify.safe('strdl visual batch handler failed: ' .. tostring(err), vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
  end
  return record
end

function Stream:set_visibility(options)
  options = options or {}
  if not visual_state.is_source(options.source) then
    return nil, { code = 'frame_invalid', message = 'visibility source must be draw, hydra, or native' }
  end
  if type(options.visible) ~= 'boolean' then
    return nil, { code = 'frame_invalid', message = 'visibility visible must be a boolean' }
  end
  if options.window and options.window ~= visual_state.WINDOWS[options.source] then
    return nil, { code = 'frame_invalid', message = 'visibility window does not match its source' }
  end

  local window = options.window or visual_state.WINDOWS[options.source]
  local record = self.state:set_visibility(options.source, options.visible, window)
  self:sync_pause_flags()
  local result = {
    source = options.source,
    visible = record.visible,
    window = record.window,
  }
  local ok, err = pcall(self.on_visibility, result)
  if not ok then
    notify.safe('strdl visual visibility handler failed: ' .. tostring(err), vim.log.levels.WARN, {
      title = 'strdl.nvim',
    })
  end
  return result
end

function Stream:handle_event(event)
  if type(event) ~= 'table' or not HANDLED_EVENTS[event.type] then
    return false
  end
  local params = event.params or {}
  if FRAME_EVENTS[event.type] then
    return self:queue_frame(params) ~= nil
  elseif event.type == 'pattern_events' then
    return self:queue_batch(params) ~= nil
  elseif event.type == 'visual_status' then
    self.state:apply_status(params)
    self:sync_pause_flags()
    return true
  elseif event.type == 'visual_visibility' then
    return self:set_visibility(params) ~= nil
  end
  return false
end

return M
