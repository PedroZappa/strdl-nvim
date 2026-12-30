--- Normalization and filtering of helper pattern events for visuals.
--
-- Converts raw helper events into a bounded shared representation: unknown or
-- malformed fields are dropped, strings and arrays are length-capped and
-- absolute times are bounded. Real analyser samples are kept separate from
-- pattern events. Dropped counts stay explicit so callers can report loss.
-- Filtering is data-level only: no rendering and no Neovim state is touched.
---@module 'strdl.visualization.core.events'

local M = {}

local coordinates = require('strdl.visualization.core.coordinates')

--- Maximum number of pattern events retained from a single helper batch.
---@private
local MAX_EVENTS = 256
--- Maximum number of tags kept on a normalized event.
---@private
local MAX_TAGS = 8
--- Magnitude bound applied to bounded numeric event fields.
---@private
local MAX_ABS_TIME = 1e6
-- The helper downsamples analyser data to this many samples per domain.
--- Maximum samples kept per analyser domain (time or frequency).
---@private
local MAX_ANALYZER_SAMPLES = 64

--- Return a finite number or nil.
---@param value any Candidate numeric value.
---@return number|nil `value` when finite, nil otherwise.
---@private
local function finite(value)
  if type(value) ~= 'number' then
    return nil
  end
  if value ~= value or value == math.huge or value == -math.huge then
    return nil
  end
  return value
end

--- Return a finite number within a symmetric magnitude bound.
---@param value any Candidate numeric value.
---@param limit number Maximum absolute value.
---@return number|nil `value` when finite and within `limit`, nil otherwise.
---@private
local function bounded(value, limit)
  value = finite(value)
  if not value or math.abs(value) > limit then
    return nil
  end
  return value
end

--- Return a non-empty string truncated to a maximum length.
---@param value any Candidate string value.
---@param limit number Maximum number of characters.
---@return string|nil Truncated string, or nil for non-string/empty input.
---@private
local function string_value(value, limit)
  if type(value) ~= 'string' or value == '' then
    return nil
  end
  return value:sub(1, limit)
end

-- Converts one helper pattern event into the shared visualizer representation.
-- Unknown or malformed fields are dropped rather than guessed; scores remain
-- explicit so callers can report dropped events.
--- Normalize one raw helper event into the shared visual representation.
--
-- Drops unknown or malformed fields rather than guessing and derives `end` from
-- `begin + duration`. Optional note, root, degree, label, tag and source-range
-- data are normalized under explicit caps. A string `root` is resolved to a
-- frequency through the coordinate note helpers.
---@param raw table|nil Raw event from the helper.
---@return table|nil Normalized event, or nil.
---@return string|nil Error reason: `invalid_event` or `invalid_time`.
---@see strdl.visualization.core.events.normalize_batch
function M.normalize(raw)
  if type(raw) ~= 'table' then
    return nil, 'invalid_event'
  end
  local begin = bounded(raw.begin, MAX_ABS_TIME)
  local duration = bounded(raw.duration, MAX_ABS_TIME)
  if not begin or not duration or duration < 0 then
    return nil, 'invalid_time'
  end
  local event = {
    begin = begin,
    ['end'] = begin + duration,
    duration = duration,
    onset = bounded(raw.onset, MAX_ABS_TIME) or begin,
    value = string_value(raw.value, 128) or 'x',
    note = bounded(raw.note, MAX_ABS_TIME),
    velocity = bounded(raw.velocity, 1),
    gain = bounded(raw.gain, 1),
    freq = bounded(raw.freq, MAX_ABS_TIME),
    label = string_value(raw.label, 64),
    active_label = string_value(raw.activeLabel, 64),
    color = string_value(raw.color, 64),
    s = string_value(raw.s, 64),
    fill = string_value(raw.fill, 64),
    x = bounded(raw.x, MAX_ABS_TIME),
    y = bounded(raw.y, MAX_ABS_TIME),
    w = bounded(raw.w, MAX_ABS_TIME),
    h = bounded(raw.h, MAX_ABS_TIME),
    r = bounded(raw.r, MAX_ABS_TIME),
    angle = bounded(raw.angle, MAX_ABS_TIME),
    active = type(raw.active) == 'boolean' and raw.active or nil,
  }
  if bounded(raw.edo, 1e4) then
    event.edo = math.max(1, math.floor(bounded(raw.edo, 1e4)))
  end
  local root = bounded(raw.root, MAX_ABS_TIME)
  if not root and type(raw.root) == 'string' then
    local midi = coordinates.note_to_midi(raw.root)
    root = midi and coordinates.midi_to_freq(midi) or nil
  end
  if root and root > 0 then
    event.root = root
  end
  if type(raw.degreeIndexes) == 'table' then
    event.degree_indexes = {}
    for index, value in ipairs(raw.degreeIndexes) do
      if index > 64 then
        break
      end
      local degree = bounded(value, 1e4)
      if degree then
        event.degree_indexes[#event.degree_indexes + 1] = math.floor(degree)
      end
    end
  end
  if type(raw.intLabels) == 'table' then
    event.int_labels = {}
    for index, label in ipairs(raw.intLabels) do
      if index > 64 then
        break
      end
      local value = string_value(label, 32)
      if value then
        event.int_labels[#event.int_labels + 1] = value
      end
    end
  end
  if type(raw.source_range) == 'table' then
    local start = bounded(raw.source_range.start, MAX_ABS_TIME)
    local stop = bounded(raw.source_range['end'], MAX_ABS_TIME)
    if start and stop and stop >= start then
      event.source_start = start
      event.source_end = stop
    end
  end
  if type(raw.voice_range) == 'table' then
    local start = bounded(raw.voice_range.start, MAX_ABS_TIME)
    local stop = bounded(raw.voice_range['end'], MAX_ABS_TIME)
    if start and stop and stop >= start then
      event.voice_start = start
      event.voice_end = stop
    end
  end
  if type(raw.tags) == 'table' then
    for index, tag in ipairs(raw.tags) do
      if index > MAX_TAGS then
        break
      end
      local name = string_value(tag, 64)
      if name then
        event.tags = event.tags or {}
        event.tags[#event.tags + 1] = name
      end
    end
  end
  return event
end

--- Normalize a bounded array of analyser samples.
--
-- Keeps at most `MAX_ANALYZER_SAMPLES` finite values within magnitude 1e4 and
-- returns nil when nothing usable remains.
---@param raw any Candidate array of numeric samples.
---@return number[]|nil Normalized samples, or nil.
---@private
local function sample_array(raw)
  if type(raw) ~= 'table' then
    return nil
  end
  local out = {}
  for index, value in ipairs(raw) do
    if index > MAX_ANALYZER_SAMPLES then
      break
    end
    local sample = bounded(value, 1e4)
    if sample then
      out[#out + 1] = sample
    end
  end
  return #out > 0 and out or nil
end

-- Real analyser samples from the helper, kept separate from pattern events.
--- Normalize real analyser samples from the helper.
--
-- Keeps analyser data separate from pattern events. Returns nil when neither
-- the `time` nor the `frequency` array contains usable samples.
---@param raw table|nil Raw analyser data with `time` and `frequency` arrays.
---@return table|nil Table with optional `time` and `frequency` sample arrays, or nil.
function M.normalize_analyzer(raw)
  if type(raw) ~= 'table' then
    return nil
  end
  local out = {
    time = sample_array(raw.time),
    frequency = sample_array(raw.frequency),
  }
  if not out.time and not out.frequency then
    return nil
  end
  return out
end

--- Normalize a raw helper event batch with explicit drop accounting.
--
-- Bounds cycle, time and phase, normalizes analyser data and ingests at most
-- `MAX_EVENTS` events. Additional or malformed events increment `dropped`.
-- Always returns an `events` array so callers can render an empty frame.
---@param raw table|nil Raw batch with `events`, `cycle`, `time`, `phase` and `analyzer`.
---@return table Result with `events`, `dropped`, `cycle`, `time`, `phase` and `analyzer`.
---@see strdl.visualization.core.events.normalize
function M.normalize_batch(raw)
  local out = { events = {}, dropped = 0, cycle = nil, time = nil, phase = nil,
    playing = nil, analyzer = nil }
  if type(raw) ~= 'table' then
    return out
  end
  out.cycle = bounded(raw.cycle, MAX_ABS_TIME)
  out.time = bounded(raw.time, MAX_ABS_TIME)
  out.phase = bounded(raw.phase, MAX_ABS_TIME)
  if type(raw.playing) == 'boolean' then out.playing = raw.playing end
  out.analyzer = M.normalize_analyzer(raw.analyzer)
  local events = type(raw.events) == 'table' and raw.events or {}
  for index, item in ipairs(events) do
    if #out.events >= MAX_EVENTS then
      out.dropped = out.dropped + 1
    else
      local event = M.normalize(item)
      if event then
        out.events[#out.events + 1] = event
      else
        out.dropped = out.dropped + 1
      end
    end
    if index >= MAX_EVENTS * 2 then
      break
    end
  end
  return out
end

--- Report whether an event is active at a given time.
--
-- An explicit boolean `active` field wins. Otherwise the event is active when
-- `time` lies in the half-open interval `[begin, end)`. Non-table events or a
-- non-numeric time return false.
---@param event table|nil Normalized event.
---@param time number|nil Absolute time.
---@return boolean True when the event is active.
function M.is_active(event, time)
  if type(event) ~= 'table' then
    return false
  end
  if type(event.active) == 'boolean' then
    return event.active
  end
  if type(time) ~= 'number' then
    return false
  end
  return event.begin <= time and time < event['end']
end

--- Report whether an event intersects a time range.
--
-- Uses inclusive overlap on closed intervals: `end >= from` and `begin <= to`.
---@param event table|nil Normalized event.
---@param from number Range start time.
---@param to number Range end time.
---@return boolean True when the event overlaps `[from, to]`.
function M.within(event, from, to)
  if type(event) ~= 'table' or type(from) ~= 'number' or type(to) ~= 'number' then
    return false
  end
  return event['end'] >= from and event.begin <= to
end

--- Select events that intersect a time range.
---@param events table[]|nil List of normalized events.
---@param from number Range start time.
---@param to number Range end time.
---@return table[] Events within the range, in input order.
---@see strdl.visualization.core.events.within
function M.filter(events, from, to)
  local out = {}
  for _, event in ipairs(events or {}) do
    if M.within(event, from, to) then
      out[#out + 1] = event
    end
  end
  return out
end

--- Exported per-batch event cap used by callers that size their own buffers.
M.MAX_EVENTS = MAX_EVENTS

return M
