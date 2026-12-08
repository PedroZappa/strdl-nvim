import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { ProtocolError, event } from './protocol.mjs';
import { emitLog } from './events.mjs';

const SOURCES = new Set(['draw', 'hydra', 'native']);
const IMAGE_SOURCES = new Set(['draw', 'hydra']);
const LAYOUTS = new Set(['float', 'split', 'buffer', 'focus']);
const DRAW_VIEWS = new Set([
  'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope',
]);
const HYDRA_VIEWS = new Set(['hydra']);
const NATIVE_VIEWS = new Set([
  'steps', 'pianoroll', 'spiral', 'punchcard', 'pitchwheel', 'spectrum',
]);
const VIEWS = { draw: DRAW_VIEWS, hydra: HYDRA_VIEWS, native: NATIVE_VIEWS };

export const VISUAL_WINDOWS = Object.freeze({
  draw: 'strdl://visual/draw',
  hydra: 'strdl://visual/hydra',
  native: 'strdl://visual/native',
});

const DEFAULT_VIEWS = Object.freeze({ draw: 'pianoroll', hydra: 'hydra', native: 'steps' });
const DEFAULT_CONFIG = Object.freeze({
  fps: 12,
  max_frame_bytes: 1048576,
  layout: 'float',
  pause_when_hidden: true,
});
const DEFAULT_MAX_EVENTS = 512;
const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let crc = n;
  for (let bit = 0; bit < 8; bit += 1) {
    crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : (crc >>> 1) >>> 0;
  }
  return crc;
});

function crc32(value) {
  let crc = 0xffffffff;
  for (const byte of value) {
    crc = (CRC_TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function isPng(value, expectedWidth, expectedHeight) {
  if (!Buffer.isBuffer(value) || value.length < PNG_SIGNATURE.length
    || !value.subarray(0, PNG_SIGNATURE.length).equals(PNG_SIGNATURE)) {
    return false;
  }
  let offset = PNG_SIGNATURE.length;
  let haveIhdr = false;
  let haveIdat = false;
  while (offset < value.length) {
    if (offset + 8 > value.length) {
      return false;
    }
    const length = value.readUInt32BE(offset);
    const type = value.toString('ascii', offset + 4, offset + 8);
    const dataStart = offset + 8;
    const nextOffset = dataStart + length + 4;
    if (length > 0x7fffffff || nextOffset > value.length || !/^[A-Za-z]{4}$/.test(type)) {
      return false;
    }
    const data = value.subarray(dataStart, dataStart + length);
    const chunkForCrc = Buffer.concat([Buffer.from(type, 'ascii'), data]);
    if (crc32(chunkForCrc) !== value.readUInt32BE(dataStart + length)) {
      return false;
    }
    if (!haveIhdr) {
      if (type !== 'IHDR' || length !== 13) {
        return false;
      }
      const width = data.readUInt32BE(0);
      const height = data.readUInt32BE(4);
      const bitDepth = data[8];
      const colorType = data[9];
      const validDepths = {
        0: [1, 2, 4, 8, 16], 2: [8, 16], 3: [1, 2, 4, 8], 4: [8, 16], 6: [8, 16],
      };
      if (width <= 0 || height <= 0 || width > 0x7fffffff || height > 0x7fffffff
        || !(validDepths[colorType] ?? []).includes(bitDepth)
        || data[10] !== 0 || data[11] !== 0 || data[12] !== 0
        || (expectedWidth !== undefined && width !== expectedWidth)
        || (expectedHeight !== undefined && height !== expectedHeight)) {
        return false;
      }
      haveIhdr = true;
    } else if (type === 'IDAT') {
      haveIdat = true;
    } else if (type === 'IEND') {
      return length === 0 && haveIdat && nextOffset === value.length;
    } else if (type === 'PLTE' && (length === 0 || length % 3 !== 0 || length > 768)) {
      return false;
    }
    offset = nextOffset;
  }
  return false;
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function invalid(message) {
  return new ProtocolError('invalid_params', message, false);
}

function invalidView(source, view) {
  return new ProtocolError('invalid_view', `Unsupported ${source} visual view: ${String(view)}.`, false);
}

function isView(source, view) {
  return typeof view === 'string' && (VIEWS[source]?.has(view) ?? false);
}

function isPositiveInt(value) {
  return Number.isInteger(value) && value > 0;
}

function isNonNegativeInt(value) {
  return Number.isInteger(value) && value >= 0;
}

function isFiniteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

function requireWindow(source, supplied) {
  const expected = VISUAL_WINDOWS[source];
  const value = supplied ?? expected;
  if (value !== expected) {
    throw invalid(`${source} visual window must be ${expected}.`);
  }
  return value;
}

function decodePng(raw, max_frame_bytes, width, height) {
  if (!isObject(raw)) {
    throw invalid('Frame payload must be an object.');
  }
  if (raw.encoding !== undefined && raw.encoding !== 'base64-png') {
    throw invalid('Frame encoding must be base64-png.');
  }
  if (raw.mime !== undefined && raw.mime !== 'image/png') {
    throw invalid('Frame mime must be image/png.');
  }

  let value = typeof raw.data === 'string' ? raw.data : (typeof raw.data_url === 'string' ? raw.data_url : null);
  if (value === null) {
    throw invalid('Frame requires base64 PNG data.');
  }
  const dataUrl = /^data:image\/png;base64,(.*)$/i.exec(value);
  if (dataUrl) {
    value = dataUrl[1];
  }
  if (value.length === 0 || value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) {
    throw invalid('Frame data must be a non-empty base64 PNG string.');
  }

  const decoded = Buffer.from(value, 'base64');
  if (raw.bytes !== undefined && (!Number.isInteger(raw.bytes) || raw.bytes !== decoded.length)) {
    throw invalid('Frame bytes must match the decoded byte length.');
  }
  if (decoded.length > max_frame_bytes) {
    throw new ProtocolError('frame_oversize', 'Frame exceeded max_frame_bytes.', true);
  }
  if (!isPng(decoded, width, height)) {
    throw invalid('Frame data is not a valid PNG.');
  }
  return { data: value, bytes: decoded.length };
}

export function normalizeFrame(raw, options = {}) {
  const source = raw?.source ?? options.source;
  if (!IMAGE_SOURCES.has(source)) {
    throw invalid('Frame source must be draw or hydra.');
  }
  const stream_id = raw?.stream_id ?? options.stream_id;
  if (typeof stream_id !== 'string' || stream_id.length === 0) {
    throw invalid('Frame requires a stream_id.');
  }
  const seq = raw?.seq ?? options.seq;
  const ts_ms = raw?.ts_ms ?? options.ts_ms;
  if (!isNonNegativeInt(seq) || !isNonNegativeInt(ts_ms)) {
    throw invalid('Frame requires integer seq and ts_ms.');
  }
  const width = raw?.width ?? options.width;
  const height = raw?.height ?? options.height;
  if (!isPositiveInt(width) || !isPositiveInt(height)) {
    throw invalid('Frame requires positive integer width and height.');
  }
  const max_frame_bytes = options.max_frame_bytes ?? DEFAULT_CONFIG.max_frame_bytes;
  if (!isPositiveInt(max_frame_bytes)) {
    throw invalid('max_frame_bytes must be a positive integer.');
  }

  const view = raw?.view ?? options.view ?? DEFAULT_VIEWS[source];
  if (!isView(source, view)) {
    throw invalidView(source, view);
  }
  const window = requireWindow(source, raw?.window ?? options.window);
  const { data, bytes } = decodePng(raw, max_frame_bytes, width, height);

  return {
    stream_id,
    source,
    view,
    window,
    seq,
    ts_ms,
    encoding: 'base64-png',
    mime: 'image/png',
    width,
    height,
    bytes,
    data,
  };
}

export function normalizePatternPayload(raw, options = {}) {
  if (!isObject(raw) || !Array.isArray(raw.events)) {
    throw invalid('Pattern batch requires an events array.');
  }
  const max_events = options.max_events ?? DEFAULT_MAX_EVENTS;
  if (!isPositiveInt(max_events) || raw.events.length > max_events) {
    throw invalid(`Pattern batch may contain at most ${max_events} events.`);
  }

  const events = raw.events.map((entry, index) => {
    if (!isObject(entry)) {
      throw invalid(`Pattern event ${index} must be an object.`);
    }
    const { onset, duration } = entry;
    // With a [-2, +2] query window, onset is relative to the current cycle and
    // may be negative for haps already sounding before this batch.
    if (!isFiniteNumber(onset) || onset < -4 || onset > 4
      || !isFiniteNumber(duration) || duration < 0) {
      throw invalid(`Pattern event ${index} requires bounded onset and non-negative duration.`);
    }
    const begin = entry.begin ?? null;
    const end = entry.end ?? null;
    // The [-2, +2] query window yields haps with negative absolute boundaries
    // for patterns already sounding before the current cycle.
    if (begin !== null && (!isFiniteNumber(begin) || begin < -4 || begin > 1e4)) {
      throw invalid(`Pattern event ${index} has an invalid absolute begin.`);
    }
    if (end !== null && (!isFiniteNumber(end) || end < -4 || end > 1e4)) {
      throw invalid(`Pattern event ${index} has an invalid absolute end.`);
    }
    const value = entry.value ?? null;
    const note = entry.note ?? null;
    const velocity = entry.velocity ?? null;
    const label = entry.label ?? null;
    if (value !== null && typeof value !== 'string' && !isFiniteNumber(value)) {
      throw invalid(`Pattern event ${index} has an invalid value.`);
    }
    if (note !== null && !Number.isInteger(note)) {
      throw invalid(`Pattern event ${index} has an invalid note.`);
    }
    if (velocity !== null && (!isFiniteNumber(velocity) || velocity < 0 || velocity > 1)) {
      throw invalid(`Pattern event ${index} has an invalid velocity.`);
    }
    if (label !== null && typeof label !== 'string') {
      throw invalid(`Pattern event ${index} has an invalid label.`);
    }
    const event = { onset, duration, value, note, velocity, label };
    if (begin !== null) {
      event.begin = begin;
    }
    if (end !== null) {
      event.end = end;
    }
    for (const field of ['color', 's', 'activeLabel']) {
      const text = entry[field] ?? null;
      if (text === null) {
        continue;
      }
      if (typeof text !== 'string' || text.length === 0 || text.length > 64) {
        throw invalid(`Pattern event ${index} has an invalid ${field}.`);
      }
      event[field] = text;
    }
    for (const field of ['gain', 'freq']) {
      const number = entry[field] ?? null;
      if (number === null) {
        continue;
      }
      if (!isFiniteNumber(number) || number < 0 || number > 1e6) {
        throw invalid(`Pattern event ${index} has an invalid ${field}.`);
      }
      event[field] = number;
    }
    if (entry.active !== undefined && typeof entry.active !== 'boolean') {
      throw invalid(`Pattern event ${index} has an invalid active flag.`);
    }
    if (entry.active !== undefined) {
      event.active = entry.active;
    }
    if (entry.source_range !== undefined && entry.source_range !== null) {
      const range = entry.source_range;
      if (!isObject(range) || !isFiniteNumber(range.start) || !isFiniteNumber(range.end)
        || range.start < 0 || range.end < range.start) {
        throw invalid(`Pattern event ${index} has an invalid source_range.`);
      }
      event.source_range = { start: range.start, end: range.end };
    }
    if (entry.tags !== undefined && entry.tags !== null) {
      if (!Array.isArray(entry.tags) || entry.tags.length > 8
        || entry.tags.some((tag) => typeof tag !== 'string' || tag.length === 0 || tag.length > 64)) {
        throw invalid(`Pattern event ${index} has invalid tags.`);
      }
      event.tags = entry.tags.slice();
    }
    return event;
  });

  const cycle = raw.cycle ?? 0;
  if (!isFiniteNumber(cycle) || cycle < 0) {
    throw invalid('Pattern cycle must be a non-negative number.');
  }
  const time = raw.time ?? null;
  if (time !== null && (!isFiniteNumber(time) || time < 0)) {
    throw invalid('Pattern time must be a non-negative number.');
  }
  const phase = raw.phase ?? null;
  if (phase !== null && (!isFiniteNumber(phase) || phase < 0 || phase > 1)) {
    throw invalid('Pattern phase must be a number between 0 and 1.');
  }
  const result = { cycle, events };
  if (time !== null) {
    result.time = time;
  }
  if (phase !== null) {
    result.phase = phase;
  }
  return result;
}

const MAX_ANALYZER_SAMPLES = 64;

function normalizeAnalyzer(raw) {
  if (raw === undefined || raw === null) {
    return undefined;
  }
  if (!isObject(raw)) {
    throw invalid('Analyzer payload must be an object.');
  }
  const result = {};
  for (const kind of ['time', 'frequency']) {
    const values = raw[kind];
    if (values === undefined) {
      continue;
    }
    if (!Array.isArray(values) || values.length > MAX_ANALYZER_SAMPLES
      || values.some((value) => !isFiniteNumber(value) || value < -1e3 || value > 1e3)) {
      throw invalid(`Analyzer ${kind} samples are invalid.`);
    }
    result[kind] = values.slice();
  }
  if (Object.keys(result).length === 0) {
    throw invalid('Analyzer payload is empty.');
  }
  return result;
}

export function normalizePatternBatch(raw, options = {}) {
  const source = raw?.source ?? options.source ?? 'native';
  if (source !== 'native') {
    throw invalid('Pattern source must be native.');
  }
  const stream_id = raw?.stream_id ?? options.stream_id;
  if (typeof stream_id !== 'string' || stream_id.length === 0) {
    throw invalid('Pattern batch requires a stream_id.');
  }
  const seq = raw?.seq ?? options.seq;
  if (!isNonNegativeInt(seq)) {
    throw invalid('Pattern batch requires an integer seq.');
  }
  const view = raw?.view ?? options.view ?? DEFAULT_VIEWS.native;
  if (typeof view !== 'string' || !NATIVE_VIEWS.has(view)) {
    throw invalid('Pattern view must be steps, pianoroll, or spiral.');
  }
  const window = requireWindow(source, raw?.window ?? options.window);
  const { cycle, events, time, phase } = normalizePatternPayload(raw, options);

  const batch = {
    stream_id,
    source: 'native',
    view,
    window,
    seq,
    cycle,
    events,
  };
  if (time !== undefined) {
    batch.time = time;
  }
  if (phase !== undefined) {
    batch.phase = phase;
  }
  const analyzer = normalizeAnalyzer(raw.analyzer);
  if (analyzer !== undefined) {
    batch.analyzer = analyzer;
  }
  return batch;
}

export function normalizeCaptureResult(raw) {
  if (raw === null || raw === undefined) {
    return null;
  }
  if (!isObject(raw) || typeof raw.data_url !== 'string' || raw.data_url.length === 0) {
    throw invalid('captureFrame must return null or a data_url result.');
  }
  if (!isPositiveInt(raw.width) || !isPositiveInt(raw.height)) {
    throw invalid('captureFrame result requires positive integer width and height.');
  }
  return { data_url: raw.data_url, width: raw.width, height: raw.height };
}

export function visualCapabilities() {
  return {
    sources: [...SOURCES],
    windows: { ...VISUAL_WINDOWS },
    applied: { ...DEFAULT_CONFIG },
  };
}

export function createVisualController(options = {}) {
  const emit = typeof options.emit === 'function' ? options.emit : () => {};
  const session = options.session ?? 'default';
  const now = typeof options.now === 'function' ? options.now : Date.now;
  const scheduler = typeof options.scheduler === 'function' ? options.scheduler : setTimeout;
  const cancelTimer = typeof options.cancel === 'function' ? options.cancel : clearTimeout;
  const captureHook = typeof options.captureFrame === 'function' ? options.captureFrame : async () => null;
  const patternHook = typeof options.patternSource === 'function' ? options.patternSource : async () => null;
  const onWarning = typeof options.onWarning === 'function' ? options.onWarning : null;

  let config = { ...DEFAULT_CONFIG, sources: {}, accessible: {} };
  const streams = new Map();
  const counters = new Map();
  let closed = false;
  let paused_by_transport = false;

  function warn(code, message) {
    const data = { code, message };
    if (onWarning) {
      onWarning(data);
    } else {
      emitLog(emit, session, 'warn', message, { code });
    }
  }

  function status() {
    return {
      streams: [...streams.values()].map((stream) => ({
        stream_id: stream.stream_id,
        source: stream.source,
        view: stream.view,
        window: stream.window,
        state: stream.state,
        fps: stream.fps,
        visible: stream.visible,
      })),
    };
  }

  function emitStatus() {
    emit(event('visual_status', status()));
  }

  function emitVisibility(stream, visible) {
    emit(event('visual_visibility', { source: stream.source, visible, window: stream.window }));
  }

  function getConfig() {
    return {
      fps: config.fps,
      max_frame_bytes: config.max_frame_bytes,
      layout: config.layout,
      pause_when_hidden: config.pause_when_hidden,
      sources: { ...config.sources },
      accessible: { ...config.accessible },
    };
  }

  function resetTimers(stream) {
    cancelCapture(stream);
    cancelFlush(stream);
    stream.pending = null;
  }

  function cancelCapture(stream) {
    if (stream.capture_timer !== null && stream.capture_timer !== undefined) {
      const timer = stream.capture_timer;
      stream.capture_timer = null;
      cancelTimer(timer);
    }
  }

  function cancelFlush(stream) {
    if (stream.flush_timer !== null && stream.flush_timer !== undefined) {
      const timer = stream.flush_timer;
      stream.flush_timer = null;
      cancelTimer(timer);
    }
  }

  function canCapture(stream) {
    return !closed
      && !paused_by_transport
      && stream.state === 'running'
      && (stream.visible || !config.pause_when_hidden);
  }

  function scheduleCapture(stream, delay) {
    if (!canCapture(stream)) {
      return;
    }
    cancelCapture(stream);
    stream.capture_timer = scheduler(() => {
      stream.capture_timer = null;
      void captureTick(stream);
    }, Math.max(0, delay));
  }

  function scheduleFlush(stream) {
    if (closed || (stream.flush_timer !== null && stream.flush_timer !== undefined)) {
      return;
    }
    stream.flush_timer = scheduler(() => {
      stream.flush_timer = null;
      flush(stream);
    }, 0);
  }

  function flush(stream) {
    const item = stream.pending;
    stream.pending = null;
    if (!item || !canCapture(stream)) {
      return;
    }
    emit(event(item.name, item.params));
  }

  function captureOptions(stream) {
    const sourceConfig = config.sources?.[stream.source] ?? {};
    return {
      source: stream.source,
      view: stream.view,
      window: stream.window,
      fps: stream.fps,
      max_frame_bytes: config.max_frame_bytes,
      max_width: Number.isFinite(sourceConfig.max_width) ? sourceConfig.max_width : null,
      max_height: Number.isFinite(sourceConfig.max_height) ? sourceConfig.max_height : null,
    };
  }

  function ingest(stream, raw) {
    stream.seq += 1;
    try {
      if (stream.source === 'native') {
        const params = normalizePatternBatch(raw, {
          stream_id: stream.stream_id,
          source: 'native',
          view: stream.view,
          window: stream.window,
          seq: stream.seq,
          cycle: stream.cycle + 1,
        });
        stream.cycle = params.cycle;
        stream.latest_batch = params;
        stream.pending = { name: 'pattern_events', params };
      } else {
        const params = normalizeFrame(raw, {
          stream_id: stream.stream_id,
          source: stream.source,
          view: stream.view,
          window: stream.window,
          seq: stream.seq,
          ts_ms: now(),
          max_frame_bytes: config.max_frame_bytes,
        });
        stream.latest_frame = params;
        stream.pending = { name: 'visual_frame', params };
      }
    } catch (error) {
      if (error instanceof ProtocolError && error.code === 'frame_oversize') {
        warn('frame_oversize', error.message);
      } else if (error instanceof ProtocolError && error.code === 'invalid_params') {
        warn(stream.source === 'native' ? 'pattern_invalid' : 'frame_invalid', error.message);
      } else if (error instanceof ProtocolError && error.code === 'invalid_view') {
        warn('invalid_view', error.message);
      } else {
        warn('capture_failed', error?.message ?? String(error));
      }
      return;
    }
    scheduleFlush(stream);
  }

  async function captureTick(stream) {
    if (!canCapture(stream)) {
      return;
    }
    const current = now();
    if (current < stream.next_at) {
      scheduleCapture(stream, stream.next_at - current);
      return;
    }
    stream.next_at = current + 1000 / stream.fps;
    try {
      const hook = stream.source === 'native' ? patternHook : captureHook;
      const raw = await hook(stream.source, stream.view, captureOptions(stream));
      if (raw && canCapture(stream)) {
        ingest(stream, raw);
      }
    } catch (error) {
      warn('capture_failed', error?.message ?? String(error));
    }
    scheduleCapture(stream, stream.next_at - now());
  }

  function destroyStream(stream) {
    resetTimers(stream);
    stream.state = 'stopped';
    streams.delete(stream.stream_id);
  }

  function configure(params) {
    const applied = {};
    if (params.fps !== undefined) {
      if (!isPositiveInt(params.fps)) {
        throw invalid('fps must be a positive integer.');
      }
      config.fps = params.fps;
      applied.fps = config.fps;
    }
    if (params.max_frame_bytes !== undefined) {
      if (!isPositiveInt(params.max_frame_bytes)) {
        throw invalid('max_frame_bytes must be a positive integer.');
      }
      config.max_frame_bytes = params.max_frame_bytes;
      applied.max_frame_bytes = config.max_frame_bytes;
    }
    if (params.layout !== undefined) {
      if (!LAYOUTS.has(params.layout)) {
        throw invalid('layout must be float, split, buffer, or focus.');
      }
      config.layout = params.layout;
      applied.layout = config.layout;
    }
    if (params.pause_when_hidden !== undefined) {
      if (typeof params.pause_when_hidden !== 'boolean') {
        throw invalid('pause_when_hidden must be a boolean.');
      }
      config.pause_when_hidden = params.pause_when_hidden;
      applied.pause_when_hidden = config.pause_when_hidden;
    }
    if (params.sources !== undefined) {
      if (!isObject(params.sources)) {
        throw invalid('sources must be an object.');
      }
      config.sources = { ...params.sources };
      applied.sources = { ...config.sources };
    }
    if (params.accessible !== undefined) {
      if (!isObject(params.accessible)) {
        throw invalid('accessible must be an object.');
      }
      config.accessible = { ...params.accessible };
      applied.accessible = { ...config.accessible };
    }
    if (applied.fps !== undefined) {
      for (const stream of streams.values()) {
        stream.fps = config.fps;
        stream.next_at = now();
      }
    }
    emitStatus();
    return { applied };
  }

  function start(params) {
    const { source } = params;
    if (!SOURCES.has(source)) {
      throw invalid('start_visual requires source draw, hydra, or native.');
    }
    const view = typeof params.view === 'string' && params.view.length > 0
      ? params.view
      : DEFAULT_VIEWS[source];
    if (!isView(source, view)) {
      throw invalidView(source, view);
    }
    const window = requireWindow(source, params.window);
    const fps = params.fps === undefined ? config.fps : params.fps;
    if (!isPositiveInt(fps)) {
      throw invalid('fps must be a positive integer.');
    }
    const existing = [...streams.values()].filter((stream) => stream.source === source);
    const reusable = existing.find((stream) => (
      stream.view === view && stream.window === window && stream.fps === fps
    ));
    if (reusable) {
      return { stream_id: reusable.stream_id, window };
    }
    for (const stream of existing) {
      destroyStream(stream);
    }
    const ordinal = (counters.get(source) ?? 0) + 1;
    counters.set(source, ordinal);
    const stream = {
      stream_id: `${source}-${ordinal}`,
      source,
      view,
      window,
      fps,
      state: 'running',
      visible: true,
      seq: 0,
      cycle: 0,
      next_at: now(),
      capture_timer: null,
      flush_timer: null,
      pending: null,
      latest_frame: null,
      latest_batch: null,
      resume_on_connect: false,
      resume_visible: true,
    };
    streams.set(stream.stream_id, stream);
    emitVisibility(stream, true);
    emitStatus();
    scheduleCapture(stream, 0);
    return { stream_id: stream.stream_id, window };
  }

  function stop(params) {
    const has_stream_id = typeof params.stream_id === 'string' && params.stream_id.length > 0;
    const has_source = params.source !== undefined;
    if (!has_stream_id && !has_source) {
      throw invalid('stop_visual requires stream_id or source.');
    }
    if (has_source && !SOURCES.has(params.source)) {
      throw invalid('stop_visual source must be draw, hydra, or native.');
    }
    const matches = [...streams.values()].filter((stream) => (
      has_stream_id ? stream.stream_id === params.stream_id : stream.source === params.source
    ));
    for (const stream of matches) {
      destroyStream(stream);
    }
    if (matches.length > 0) {
      const sources = new Set(matches.map((stream) => stream.source));
      for (const source of sources) {
        emit(event('visual_visibility', { source, visible: false, window: VISUAL_WINDOWS[source] }));
      }
      emitStatus();
    }
    const result = { stopped: matches.length > 0 };
    if (matches.length === 1) {
      result.stream_id = matches[0].stream_id;
    }
    return result;
  }

  function visibility(params) {
    const { source, visible } = params;
    if (!SOURCES.has(source)) {
      throw invalid('visual.visibility requires source draw, hydra, or native.');
    }
    if (typeof visible !== 'boolean') {
      throw invalid('visual.visibility requires a boolean visible.');
    }
    const window = requireWindow(source, params.window);
    const matches = [...streams.values()].filter((stream) => stream.source === source);
    for (const stream of matches) {
      stream.visible = visible;
      if (!visible && config.pause_when_hidden && stream.state === 'running') {
        stream.state = 'paused';
        resetTimers(stream);
      } else if (visible && stream.state === 'paused' && !paused_by_transport) {
        stream.state = 'running';
        stream.next_at = now();
        scheduleCapture(stream, 0);
      } else if (visible && stream.state === 'running') {
        scheduleCapture(stream, 0);
      }
    }
    emit(event('visual_visibility', { source, visible, window }));
    emitStatus();
    return { visible };
  }

  function pause() {
    paused_by_transport = true;
    for (const stream of streams.values()) {
      if (stream.state !== 'running') {
        continue;
      }
      stream.resume_on_connect = true;
      stream.resume_visible = stream.visible;
      stream.state = 'paused';
      stream.visible = false;
      resetTimers(stream);
      emitVisibility(stream, false);
    }
    emitStatus();
  }

  function resume() {
    paused_by_transport = false;
    for (const stream of streams.values()) {
      if (!stream.resume_on_connect) {
        continue;
      }
      stream.resume_on_connect = false;
      stream.state = 'running';
      stream.visible = stream.resume_visible;
      stream.next_at = now();
      emitVisibility(stream, stream.visible);
      scheduleCapture(stream, 0);
    }
    emitStatus();
  }

  function pushFrame(stream_id, raw) {
    const stream = streams.get(stream_id);
    if (!stream || stream.source === 'native') {
      throw invalid('pushFrame requires an active draw or hydra stream_id.');
    }
    ingest(stream, raw);
    return { seq: stream.seq };
  }

  function pushPattern(stream_id, raw) {
    const stream = streams.get(stream_id);
    if (!stream || stream.source !== 'native') {
      throw invalid('pushPattern requires an active native stream_id.');
    }
    ingest(stream, raw);
    return { seq: stream.seq };
  }

  async function snapshot(params) {
    if (!isObject(params)) {
      throw invalid('visual.snapshot params must be an object.');
    }
    let source = params.source;
    if (source === undefined) {
      const candidates = [...streams.values()]
        .filter((stream) => IMAGE_SOURCES.has(stream.source) && stream.latest_frame !== null)
        .sort((left, right) => right.latest_frame.seq - left.latest_frame.seq);
      source = candidates[0]?.source;
    }
    if (!IMAGE_SOURCES.has(source)) {
      throw new ProtocolError(
        'snapshot_unavailable',
        'visual.snapshot requires an active draw or hydra frame.',
        false,
      );
    }
    const window = requireWindow(source, params.window);
    const candidates = [...streams.values()]
      .filter((stream) => stream.source === source && stream.latest_frame !== null)
      .sort((left, right) => right.latest_frame.seq - left.latest_frame.seq);
    const latest = candidates[0]?.latest_frame;
    if (!latest || latest.window !== window) {
      throw new ProtocolError(
        'snapshot_unavailable',
        `No captured PNG frame is available for ${source}.`,
        false,
      );
    }
    const png = Buffer.from(latest.data, 'base64');
    if (!isPng(png, latest.width, latest.height)) {
      throw invalid('The captured frame is not a valid PNG.');
    }
    const target = typeof params.path === 'string' && params.path.length > 0
      ? params.path
      : path.join(process.cwd(), '.strdl', 'export', `${source}.png`);
    const resolved = path.resolve(target);
    await mkdir(path.dirname(resolved), { recursive: true });
    await writeFile(resolved, png);
    return { path: resolved, bytes: png.length };
  }

  function close() {
    if (closed) {
      return;
    }
    closed = true;
    for (const stream of streams.values()) {
      destroyStream(stream);
    }
    emitStatus();
  }

  return {
    configure,
    start,
    stop,
    visibility,
    status,
    getConfig,
    pause,
    resume,
    pushFrame,
    pushPattern,
    snapshot,
    close,
  };
}
