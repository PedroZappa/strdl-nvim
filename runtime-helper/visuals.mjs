/**
 * Visual stream validation, normalisation and scheduling for the helper.
 *
 * Image frames (draw, hydra) and native pattern batches are validated against
 * strict bounds before being emitted as protocol events. createVisualController()
 * owns the stream lifecycle: start/stop/visibility, timer-driven capture and
 * coalesced flush, pause/resume on transport changes, and PNG snapshots. All
 * supplied clocks and timers are injectable for deterministic tests. The
 * module also validates capture results and PNG structure without rendering.
 *
 * @module strdl-helper/visuals
 */

/**
 * Normalised image frame emitted as a `visual_frame` event.
 *
 * @typedef {object} VisualFrame
 * @property {string} stream_id - Owning stream identifier.
 * @property {string} source - `draw` or `hydra`.
 * @property {string} view - View name used for the capture.
 * @property {string} window - Canonical visual window URI.
 * @property {number} seq - Monotonic per-stream sequence number.
 * @property {number} ts_ms - Capture timestamp in milliseconds.
 * @property {number} width - Pixel width.
 * @property {number} height - Pixel height.
 * @property {number} bytes - Decoded PNG byte length.
 * @property {string} data - Base64-encoded PNG payload.
 * @property {string} encoding - Payload encoding label.
 * @property {string} mime - Payload media type.
 */

/**
 * Effective visual configuration held by a controller.
 *
 * @typedef {object} VisualConfig
 * @property {number} fps - Capture rate per stream.
 * @property {number} max_frame_bytes - Maximum decoded PNG size.
 * @property {string} layout - Preferred window layout.
 * @property {boolean} pause_when_hidden - Pause hidden streams when true.
 * @property {Record<string, {max_width?: number, max_height?: number}>} sources
 *   - Per-source size caps.
 * @property {Record<string, unknown>} accessible - Accessibility settings.
 */

/**
 * Mutable state of one visual stream.
 *
 * @typedef {object} StreamState
 * @property {string} stream_id - Unique stream identifier.
 * @property {string} source - Visual source key.
 * @property {string} view - Selected view name.
 * @property {string} window - Canonical visual window URI.
 * @property {number} fps - Capture rate for this stream.
 * @property {string} state - `running`, `paused` or `stopped`.
 * @property {boolean} visible - Whether the stream is visible.
 * @property {number} seq - Monotonic capture sequence.
 * @property {number} cycle - Last emitted cycle number.
 * @property {number} next_at - Timestamp of the next allowed capture.
 * @property {unknown} capture_timer - Pending capture timer handle.
 * @property {unknown} flush_timer - Pending flush timer handle.
 * @property {{name: string, params: object}|null} pending - Event awaiting flush.
 * @property {VisualFrame|null} latest_frame - Last captured image frame.
 * @property {PatternBatch|null} latest_batch - Last captured native batch.
 * @property {boolean} resume_on_connect - Resume after a transport reconnect.
 * @property {boolean} resume_visible - Visibility to restore on resume.
 */

/**
 * Controller options and injectable test seams.
 *
 * @typedef {object} VisualControllerOptions
 * @property {Callable} [emit] - Sink receiving protocol envelopes.
 * @property {string} [session] - Session identifier for log events.
 * @property {() => number} [now] - Clock returning milliseconds.
 * @property {Callable} [scheduler] - Timer scheduler.
 * @property {Callable} [cancel] - Timer canceller.
 * @property {Callable} [captureFrame] - Hook producing raw image frames.
 * @property {Callable} [patternSource] - Hook producing raw pattern batches.
 * @property {Callable} [onWarning] - Callback receiving warning descriptors.
 */

/**
 * Normalised native pattern batch emitted as a `pattern_events` event.
 *
 * @typedef {object} PatternBatch
 * @property {string} stream_id - Owning stream identifier.
 * @property {string} source - Always `native`.
 * @property {string} view - Native view name.
 * @property {string} window - Canonical visual window URI.
 * @property {number} seq - Monotonic per-stream sequence number.
 * @property {number} cycle - Current cycle number.
 * @property {object[]} events - Validated pattern events.
 * @property {boolean} [playing] - Whether the set is still playing.
 */

import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { ProtocolError, event } from './protocol.mjs';
import { emitLog } from './events.mjs';

/**
 * Visual sources accepted by start_visual and other visual requests.
 */
const SOURCES = new Set(['draw', 'hydra', 'native']);

/**
 * Sources that produce PNG frame data rather than pattern batches.
 */
const IMAGE_SOURCES = new Set(['draw', 'hydra']);

/**
 * Layout modes accepted by configure().
 */
const LAYOUTS = new Set(['float', 'split', 'buffer', 'focus']);

/**
 * Valid views for the draw source.
 */
const DRAW_VIEWS = new Set([
  'pianoroll', 'punchcard', 'wordfall', 'spiral', 'pitchwheel', 'scope',
]);

/**
 * Valid views for the hydra source.
 */
const HYDRA_VIEWS = new Set(['hydra']);

/**
 * Valid views for the native source.
 */
const NATIVE_VIEWS = new Set([
  'steps', 'pianoroll', 'spiral', 'punchcard', 'pitchwheel', 'spectrum',
]);

/**
 * Source-to-view lookup used by view validation.
 */
/** @type {Record<string, Set<string>>} */
const VIEWS = { draw: DRAW_VIEWS, hydra: HYDRA_VIEWS, native: NATIVE_VIEWS };

/**
 * Canonical window URI for each visual source.
 *
 * Callers may omit a window; any explicit value must match the source's URI.
 */
/** @type {Readonly<Record<string, string>>} */
export const VISUAL_WINDOWS = Object.freeze({
  draw: 'strdl://visual/draw',
  hydra: 'strdl://visual/hydra',
  native: 'strdl://visual/native',
});

/**
 * Default view selected per source when the request omits one.
 */
/** @type {Readonly<Record<string, string>>} */
const DEFAULT_VIEWS = Object.freeze({ draw: 'pianoroll', hydra: 'hydra', native: 'steps' });

/**
 * Default visual configuration used by controllers and capability reports.
 */
const DEFAULT_CONFIG = Object.freeze({
  fps: 12,
  max_frame_bytes: 1048576,
  layout: 'float',
  pause_when_hidden: true,
});

/**
 * Default upper bound on events in a single native pattern batch.
 */
const DEFAULT_MAX_EVENTS = 512;

/**
 * PNG file signature used to reject non-PNG frame payloads.
 */
const PNG_SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

/**
 * Precomputed CRC-32 lookup table for PNG chunk validation.
 */
const CRC_TABLE = Array.from({ length: 256 }, (_, n) => {
  let crc = n;
  for (let bit = 0; bit < 8; bit += 1) {
    crc = (crc & 1) ? (0xedb88320 ^ (crc >>> 1)) >>> 0 : (crc >>> 1) >>> 0;
  }
  return crc;
});

/**
 * Compute the CRC-32 of a byte buffer using CRC_TABLE.
 *
 * @param {Buffer} value - Bytes to checksum.
 * @returns {number} Unsigned 32-bit CRC value.
 * @private
 * @see isPng
 */
function crc32(value) {
  let crc = 0xffffffff;
  for (const byte of value) {
    crc = (CRC_TABLE[(crc ^ byte) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

/**
 * Validate PNG structure, chunk CRCs and optional exact dimensions.
 *
 * Checks the signature, requires exactly one valid IHDR, at least one IDAT and
 * a terminal zero-length IEND, verifies every chunk CRC, and permits PLTE only
 * with a valid palette length. IHDR must declare supported bit depths and
 * colour types with no interlace/filter/compression anomalies.
 *
 * @param {Buffer} value - Candidate PNG bytes.
 * @param {number} [expectedWidth] - Required pixel width, when specified.
 * @param {number} [expectedHeight] - Required pixel height, when specified.
 * @returns {boolean} True only for a structurally valid PNG matching any
 *   supplied dimensions.
 * @private
 */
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
      /** @type {Record<number, number[]>} */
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

/**
 * Test whether a value is a non-null, non-array object.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True for objects and class instances, false for null,
 *   arrays and primitives.
 * @private
 */
function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Construct a non-retryable invalid-parameters protocol error.
 *
 * @param {string} message - Human-readable explanation.
 * @returns {ProtocolError} Error ready to be thrown by the caller.
 * @private
 */
function invalid(message) {
  return new ProtocolError('invalid_params', message, false);
}

/**
 * Construct a non-retryable error for an unsupported visual view.
 *
 * @param {string} source - Visual source named in the message.
 * @param {unknown} view - Rejected view value.
 * @returns {ProtocolError} Error with code `invalid_view`.
 * @private
 */
function invalidView(source, view) {
  return new ProtocolError('invalid_view', `Unsupported ${source} visual view: ${String(view)}.`, false);
}

/**
 * Test whether a view is valid for a source.
 *
 * @param {string} source - Visual source key in VIEWS.
 * @param {unknown} view - Candidate view name.
 * @returns {boolean} True when `view` is a string member of the source's set.
 * @private
 */
function isView(source, view) {
  return typeof view === 'string' && (VIEWS[source]?.has(view) ?? false);
}

/**
 * Test whether a value is an integer greater than zero.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True for positive integers.
 * @private
 */
function isPositiveInt(value) {
  return typeof value === 'number' && Number.isInteger(value) && value > 0;
}

/**
 * Test whether a value is an integer of zero or greater.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True for non-negative integers.
 * @private
 */
function isNonNegativeInt(value) {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0;
}

/**
 * Test whether a value is a finite numeric primitive.
 *
 * @param {unknown} value - Value to inspect.
 * @returns {boolean} True only for finite numbers; NaN and Infinity are false.
 * @private
 */
function isFiniteNumber(value) {
  return typeof value === 'number' && Number.isFinite(value);
}

/**
 * Validate a visual window URI against the source's canonical value.
 *
 * An omitted value resolves to the canonical URI; any explicit value must match
 * it exactly, otherwise a non-retryable `invalid_params` error is raised.
 *
 * @param {string} source - Visual source key in VISUAL_WINDOWS.
 * @param {string|undefined} supplied - Caller-supplied window, if any.
 * @returns {string} The validated window URI.
 * @throws {ProtocolError} With `invalid_params` when the window does not match.
 * @private
 */
function requireWindow(source, supplied) {
  const expected = VISUAL_WINDOWS[source];
  const value = supplied ?? expected;
  if (value !== expected) {
    throw invalid(`${source} visual window must be ${expected}.`);
  }
  return value;
}

/**
 * Decode and validate the PNG payload of a raw visual frame.
 *
 * Accepts base64 in `data` or `data_url` (with a data-URL prefix), validates
 * optional encoding/mime/byte-count declarations, enforces max_frame_bytes,
 * and confirms the decoded bytes are a structurally valid PNG with the exact
 * declared dimensions. Oversize data raises a retryable `frame_oversize` error;
 * other violations raise `invalid_params`.
 *
 * @param {Record<string, unknown>} raw - Raw frame payload from the page.
 * @param {number} max_frame_bytes - Maximum decoded byte length.
 * @param {number} width - Expected pixel width.
 * @param {number} height - Expected pixel height.
 * @returns {{data: string, bytes: number}} Original base64 text and decoded
 *   byte length.
 * @throws {ProtocolError} For malformed, oversize or non-PNG payloads.
 * @private
 */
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

/**
 * Validate and normalise one raw image frame.
 *
 * Resolves source, stream id, sequence, timestamp, dimensions, view and window
 * from the payload with options as fallbacks. The source must be draw or
 * hydra; all identifiers and counters are range-checked and the PNG payload is
 * decoded and verified. The result is a stable object safe to emit as an event.
 *
 * @param {Record<string, unknown>} raw - Raw frame payload supplied by the page.
 * @param {Record<string, unknown>} [options={}] - Fallbacks for fields absent
 *   from `raw`.
 * @returns {VisualFrame} Normalised frame payload.
 * @throws {ProtocolError} For invalid source, identifiers, counters, view,
 *   window, dimensions or PNG data.
 */
export function normalizeFrame(raw, options = {}) {
  const source = raw?.source ?? options.source;
  if (typeof source !== 'string' || !IMAGE_SOURCES.has(source)) {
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

  const view = /** @type {string} */ (raw?.view ?? options.view ?? DEFAULT_VIEWS[source]);
  if (!isView(source, view)) {
    throw invalidView(source, view);
  }
  const window = requireWindow(source,
    /** @type {string|undefined} */ (raw?.window ?? options.window));
  const { data, bytes } = decodePng(raw, /** @type {number} */ (max_frame_bytes),
    /** @type {number} */ (width), /** @type {number} */ (height));

  return {
    stream_id,
    source,
    view,
    window,
    seq: /** @type {number} */ (seq),
    ts_ms: /** @type {number} */ (ts_ms),
    encoding: 'base64-png',
    mime: 'image/png',
    width: /** @type {number} */ (width),
    height: /** @type {number} */ (height),
    bytes,
    data,
  };
}

/**
 * Validate and normalise the events and cycle metadata of a pattern batch.
 *
 * Enforces a maximum event count and per-field bounds for onset, duration,
 * absolute boundaries, value, note, velocity, label, text and numeric fields.
 * Optional fields are omitted rather than emitted as null in the result.
 * Negative onsets and boundaries are valid because the page queries a
 * `[-2, +2]` cycle window.
 *
 * @param {Record<string, unknown>} raw - Raw payload containing an `events`
 *   array.
 * @param {Record<string, unknown>} [options={}] - Overrides, including
 *   `max_events`.
 * @returns {Record<string, unknown>} `{ cycle, events, [time], [phase],
 *   [playing] }` normalised payload.
 * @throws {ProtocolError} When the batch or any event field is invalid.
 */
export function normalizePatternPayload(raw, options = {}) {
  if (!isObject(raw) || !Array.isArray(raw.events)) {
    throw invalid('Pattern batch requires an events array.');
  }
  const max_events = /** @type {number} */ (options.max_events ?? DEFAULT_MAX_EVENTS);
  if (!isPositiveInt(max_events) || raw.events.length > max_events) {
    throw invalid(`Pattern batch may contain at most ${max_events} events.`);
  }

  const events = raw.events.map((entry, index) => {
    if (!isObject(entry)) {
      throw invalid(`Pattern event ${index} must be an object.`);
    }
    const item = /** @type {Record<string, unknown>} */ (entry);
    const { onset, duration } = item;
    // With a [-2, +2] query window, onset is relative to the current cycle and
    // may be negative for haps already sounding before this batch.
    if (typeof onset !== 'number' || !isFiniteNumber(onset) || onset < -4 || onset > 4
      || typeof duration !== 'number' || !isFiniteNumber(duration) || duration < 0) {
      throw invalid(`Pattern event ${index} requires bounded onset and non-negative duration.`);
    }
    const begin = item.begin ?? null;
    const end = item.end ?? null;
    // The [-2, +2] query window yields haps with negative absolute boundaries
    // for patterns already sounding before the current cycle.
    if (begin !== null && (typeof begin !== 'number' || !isFiniteNumber(begin)
      || begin < -4 || begin > 1e4)) {
      throw invalid(`Pattern event ${index} has an invalid absolute begin.`);
    }
    if (end !== null && (typeof end !== 'number' || !isFiniteNumber(end)
      || end < -4 || end > 1e4)) {
      throw invalid(`Pattern event ${index} has an invalid absolute end.`);
    }
    const value = item.value ?? null;
    const note = item.note ?? null;
    const velocity = item.velocity ?? null;
    const label = item.label ?? null;
    if (value !== null && typeof value !== 'string' && !isFiniteNumber(value)) {
      throw invalid(`Pattern event ${index} has an invalid value.`);
    }
    if (note !== null && !Number.isInteger(note)) {
      throw invalid(`Pattern event ${index} has an invalid note.`);
    }
    if (velocity !== null && (typeof velocity !== 'number' || !isFiniteNumber(velocity)
      || velocity < 0 || velocity > 1)) {
      throw invalid(`Pattern event ${index} has an invalid velocity.`);
    }
    if (label !== null && typeof label !== 'string') {
      throw invalid(`Pattern event ${index} has an invalid label.`);
    }
    /** @type {Record<string, unknown>} */
    const event = { onset, duration, value, note, velocity, label };
    if (begin !== null) {
      event.begin = begin;
    }
    if (end !== null) {
      event.end = end;
    }
    for (const field of ['color', 's', 'activeLabel']) {
      const text = item[field] ?? null;
      if (text === null) {
        continue;
      }
      if (typeof text !== 'string' || text.length === 0 || text.length > 64) {
        throw invalid(`Pattern event ${index} has an invalid ${field}.`);
      }
      event[field] = text;
    }
    for (const field of ['gain', 'freq']) {
      const number = item[field] ?? null;
      if (number === null) {
        continue;
      }
      if (typeof number !== 'number' || !isFiniteNumber(number) || number < 0 || number > 1e6) {
        throw invalid(`Pattern event ${index} has an invalid ${field}.`);
      }
      event[field] = number;
    }
    if (item.active !== undefined && typeof item.active !== 'boolean') {
      throw invalid(`Pattern event ${index} has an invalid active flag.`);
    }
    if (item.active !== undefined) {
      event.active = item.active;
    }
    if (item.source_range !== undefined && item.source_range !== null) {
      const range = /** @type {Record<string, unknown>} */ (item.source_range);
      if (!isObject(range) || typeof range.start !== 'number' || typeof range.end !== 'number'
        || !isFiniteNumber(range.start) || !isFiniteNumber(range.end)
        || range.start < 0 || range.end < range.start) {
        throw invalid(`Pattern event ${index} has an invalid source_range.`);
      }
      event.source_range = { start: range.start, end: range.end };
    }
    if (item.voice_range !== undefined && item.voice_range !== null) {
      const range = /** @type {Record<string, unknown>} */ (item.voice_range);
      if (!isObject(range) || typeof range.start !== 'number' || typeof range.end !== 'number'
        || !isFiniteNumber(range.start) || !isFiniteNumber(range.end)
        || range.start < 0 || range.end < range.start) {
        throw invalid(`Pattern event ${index} has an invalid voice_range.`);
      }
      event.voice_range = { start: range.start, end: range.end };
    }
    if (item.tags !== undefined && item.tags !== null) {
      const tags = item.tags;
      if (!Array.isArray(tags) || tags.length > 8
        || tags.some(
          /** @param {unknown} tag - Candidate tag string. */
          (tag) => typeof tag !== 'string' || tag.length === 0 || tag.length > 64,
        )) {
        throw invalid(`Pattern event ${index} has invalid tags.`);
      }
      event.tags = tags.slice();
    }
    return event;
  });

  const cycle = raw.cycle ?? 0;
  if (typeof cycle !== 'number' || !isFiniteNumber(cycle) || cycle < 0) {
    throw invalid('Pattern cycle must be a non-negative number.');
  }
  const time = raw.time ?? null;
  if (time !== null && (typeof time !== 'number' || !isFiniteNumber(time) || time < 0)) {
    throw invalid('Pattern time must be a non-negative number.');
  }
  const phase = raw.phase ?? null;
  if (phase !== null && (typeof phase !== 'number' || !isFiniteNumber(phase)
    || phase < 0 || phase > 1)) {
    throw invalid('Pattern phase must be a number between 0 and 1.');
  }
  const playing = raw.playing ?? null;
  if (playing !== null && typeof playing !== 'boolean') {
    throw invalid('Pattern playing must be a boolean.');
  }
  /** @type {Record<string, unknown>} */
  const result = { cycle, events };
  if (playing !== null) {
    result.playing = playing;
  }
  if (time !== null) {
    result.time = time;
  }
  if (phase !== null) {
    result.phase = phase;
  }
  return result;
}

/**
 * Maximum number of samples retained in each analyzer series.
 */
const MAX_ANALYZER_SAMPLES = 64;

/**
 * Validate and copy optional time and frequency analyzer samples.
 *
 * An absent payload maps to undefined. Present arrays are limited to
 * MAX_ANALYZER_SAMPLES entries with values in -1000..1000; at least one series
 * must remain or the payload is rejected.
 *
 * @param {unknown} raw - Raw analyzer object, or null/undefined.
 * @returns {object|undefined} Copied `{ time, frequency }` series, or undefined.
 * @throws {ProtocolError} When the payload is not an object, has invalid
 *   samples, or is empty.
 * @private
 */
function normalizeAnalyzer(raw) {
  if (raw === undefined || raw === null) {
    return undefined;
  }
  if (!isObject(raw)) {
    throw invalid('Analyzer payload must be an object.');
  }
  /** @type {Record<string, unknown>} */
  const result = {};
  const series = /** @type {Record<string, unknown>} */ (raw);
  for (const kind of ['time', 'frequency']) {
    const values = series[kind];
    if (values === undefined) {
      continue;
    }
    if (!Array.isArray(values) || values.length > MAX_ANALYZER_SAMPLES
      || values.some((value) => typeof value !== 'number' || !isFiniteNumber(value)
        || value < -1e3 || value > 1e3)) {
      throw invalid(`Analyzer ${kind} samples are invalid.`);
    }
    result[kind] = values.slice();
  }
  if (Object.keys(result).length === 0) {
    throw invalid('Analyzer payload is empty.');
  }
  return result;
}

/**
 * Validate and normalise one native pattern batch.
 *
 * Requires source `native`, a stream id, a non-negative integer sequence and a
 * valid native view, then delegates event validation to normalizePatternPayload()
 * and analyzer validation to normalizeAnalyzer(). Optional time, phase and
 * analyzer fields are attached only when present.
 *
 * @param {Record<string, unknown>} raw - Raw batch payload supplied by the page.
 * @param {Record<string, unknown>} [options={}] - Fallbacks for fields absent
 *   from `raw`.
 * @returns {PatternBatch} Normalised batch safe to emit as an event.
 * @throws {ProtocolError} For an invalid source, stream, sequence, view,
 *   window, event payload or analyzer payload.
 */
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
  const window = requireWindow(source,
    /** @type {string|undefined} */ (raw?.window ?? options.window));
  const { cycle, events, time, phase } = normalizePatternPayload(raw, options);

  /** @type {Record<string, unknown>} */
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
  if (typeof raw?.playing === 'boolean') {
    batch.playing = raw.playing;
  }
  const analyzer = normalizeAnalyzer(raw.analyzer);
  if (analyzer !== undefined) {
    batch.analyzer = analyzer;
  }
  return /** @type {PatternBatch} */ (/** @type {unknown} */ (batch));
}

/**
 * Normalise the result of a captureFrame() call.
 *
 * A null/undefined result is preserved so "no frame yet" is distinguishable
 * from an error. Any other value must be an object with a non-empty `data_url`
 * and positive integer dimensions; extra fields are discarded.
 *
 * @param {unknown} raw - Raw result from the page's captureFrame method.
 * @returns {{data_url: string, width: number, height: number}|null} Normalised
 *   capture result, or null when the page produced no data.
 * @throws {ProtocolError} With `invalid_params` for a malformed non-null result.
 */
export function normalizeCaptureResult(raw) {
  if (raw === null || raw === undefined) {
    return null;
  }
  if (!isObject(raw)) {
    throw invalid('captureFrame must return null or a data_url result.');
  }
  const payload = /** @type {Record<string, unknown>} */ (raw);
  if (typeof payload.data_url !== 'string' || payload.data_url.length === 0) {
    throw invalid('captureFrame must return null or a data_url result.');
  }
  if (!isPositiveInt(payload.width) || !isPositiveInt(payload.height)) {
    throw invalid('captureFrame result requires positive integer width and height.');
  }
  return {
    data_url: payload.data_url,
    width: /** @type {number} */ (payload.width),
    height: /** @type {number} */ (payload.height),
  };
}

/**
 * Report the static visual capability set.
 *
 * Returns copies of the supported sources, their canonical window URIs and the
 * default configuration. No controller state is consulted or mutated.
 *
 * @returns {object} `{ sources, windows, applied }` capability snapshot.
 */
export function visualCapabilities() {
  return {
    sources: [...SOURCES],
    windows: { ...VISUAL_WINDOWS },
    applied: { ...DEFAULT_CONFIG },
  };
}

/**
 * Create a visual stream controller for one session.
 *
 * The controller owns independent per-source streams with timer-driven capture
 * and coalesced event emission. Clocks, timers, capture/pattern hooks and a
 * warning callback are injectable for tests. Streams can be paused by the
 * transport and resumed with their previous visibility. All emitted events and
 * status updates flow through the supplied `emit` sink; PNG snapshots are the
 * only filesystem writes.
 *
 * @param {VisualControllerOptions} [options={}] - Controller options and test
 *   seams: `now` is the clock, `scheduler`/`cancel` drive timers, hooks produce
 *   raw frames and batches, and `onWarning` receives warning descriptors.
 * @returns {object} Controller with configure, start, stop, visibility, status,
 *   getConfig, pause, resume, pushFrame, pushPattern, snapshot and close.
 */
export function createVisualController(options = {}) {
  /**
   * Envelope sink, defaulting to a no-op when none is supplied.
   */
  const emit = typeof options.emit === 'function' ? options.emit : () => {};

  /**
   * Session identifier attached to emitted log events.
   */
  const session = options.session ?? 'default';

  /**
   * Clock used for capture timing, defaulting to Date.now.
   */
  const now = typeof options.now === 'function' ? options.now : Date.now;

  /**
   * Timer scheduler, defaulting to setTimeout.
   */
  const scheduler = typeof options.scheduler === 'function' ? options.scheduler : setTimeout;

  /**
   * Timer canceller matching the scheduler, defaulting to clearTimeout.
   */
  const cancelTimer = typeof options.cancel === 'function' ? options.cancel : clearTimeout;

  /**
   * Hook producing raw image frames; returns null by default.
   */
  const captureHook = typeof options.captureFrame === 'function' ? options.captureFrame : async () => null;

  /**
   * Hook producing raw pattern batches; returns null by default.
   */
  const patternHook = typeof options.patternSource === 'function' ? options.patternSource : async () => null;

  /**
   * Optional warning callback; warnings fall back to log events when absent.
   */
  const onWarning = typeof options.onWarning === 'function' ? options.onWarning : null;

  // Upstream Hydra renders a 1280x720 canvas, which exceeds the 1024px
  // visual_image bound. Bound it by default so `:StrdlVisual hydra
  // background` works without an explicit configure_visual call; clients may
  // still override these caps through configure_visual.
  /** @type {VisualConfig} */
  let config = {
    ...DEFAULT_CONFIG,
    sources: { hydra: { max_width: 960, max_height: 540 } },
    accessible: {},
  };
  /** @type {Map<string, StreamState>} */
  const streams = new Map();
  /** @type {Map<string, number>} */
  const counters = new Map();
  let closed = false;
  let paused_by_transport = false;

  /**
   * Report a warning through the callback or a session log event.
   *
   * @param {string} code - Machine-readable warning code.
   * @param {string} message - Human-readable explanation.
   * @returns {void} No value; the warning is delivered as a side effect.
   * @private
   */
  function warn(code, message) {
    const data = { code, message };
    if (onWarning) {
      onWarning(data);
    } else {
      emitLog(emit, session, 'warn', message, { code });
    }
  }

  /**
   * Build a serialisable snapshot of all active streams.
   *
   * @returns {object} `{ streams }` with one descriptor per stream.
   */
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

  /**
   * Emit the current stream status as a `visual_status` event.
   *
   * @returns {void} No value; the event is emitted as a side effect.
   * @private
   */
  function emitStatus() {
    emit(event('visual_status', status()));
  }

  /**
   * Emit a `visual_visibility` event for one stream.
   *
   * @param {StreamState} stream - Stream whose source and window are reported.
   * @param {boolean} visible - New visibility value.
   * @returns {void} No value; the event is emitted as a side effect.
   * @private
   */
  function emitVisibility(stream, visible) {
    emit(event('visual_visibility', { source: stream.source, visible, window: stream.window }));
  }

  /**
   * Return a copy of the effective visual configuration.
   *
   * @returns {object} Configuration including sources and accessible settings.
   */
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

  /**
   * Cancel both timers and drop any pending event for a stream.
   *
   * @param {StreamState} stream - Stream to quiesce.
   * @returns {void} No value; timers and pending state are mutated.
   * @private
   */
  function resetTimers(stream) {
    cancelCapture(stream);
    cancelFlush(stream);
    stream.pending = null;
  }

  /**
   * Cancel a stream's pending capture timer, if any.
   *
   * @param {StreamState} stream - Stream whose capture_timer is cleared.
   * @returns {void} No value; timer state is mutated.
   * @private
   */
  function cancelCapture(stream) {
    if (stream.capture_timer !== null && stream.capture_timer !== undefined) {
      const timer = stream.capture_timer;
      stream.capture_timer = null;
      cancelTimer(timer);
    }
  }

  /**
   * Cancel a stream's pending flush timer, if any.
   *
   * @param {StreamState} stream - Stream whose flush_timer is cleared.
   * @returns {void} No value; timer state is mutated.
   * @private
   */
  function cancelFlush(stream) {
    if (stream.flush_timer !== null && stream.flush_timer !== undefined) {
      const timer = stream.flush_timer;
      stream.flush_timer = null;
      cancelTimer(timer);
    }
  }

  /**
   * Decide whether a stream may currently capture and emit.
   *
   * A stream qualifies only while the controller is open, the transport is not
   * paused, its state is `running`, and it is visible or hidden captures are
   * allowed.
   *
   * @param {StreamState} stream - Stream to test.
   * @returns {boolean} True when capture is permitted.
   * @private
   */
  function canCapture(stream) {
    return !closed
      && !paused_by_transport
      && stream.state === 'running'
      && (stream.visible || !config.pause_when_hidden);
  }

  /**
   * Schedule the next capture tick for a stream.
   *
   * Does nothing when the stream cannot capture; otherwise any existing capture
   * timer is cancelled and a new one is armed after a non-negative delay.
   *
   * @param {StreamState} stream - Stream to schedule.
   * @param {number} delay - Milliseconds to wait before the tick.
   * @returns {void} No value; timer state is mutated.
   * @private
   */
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

  /**
   * Schedule a zero-delay flush of a stream's pending event.
   *
   * Ignored when closed or when a flush is already queued, so multiple ingests
   * within one tick collapse into a single emission.
   *
   * @param {StreamState} stream - Stream whose pending event is flushed.
   * @returns {void} No value; timer state is mutated.
   * @private
   */
  function scheduleFlush(stream) {
    if (closed || (stream.flush_timer !== null && stream.flush_timer !== undefined)) {
      return;
    }
    stream.flush_timer = scheduler(() => {
      stream.flush_timer = null;
      flush(stream);
    }, 0);
  }

  /**
   * Emit a stream's pending event if capture is still allowed.
   *
   * Clears the pending slot before emitting, so a failed sink does not leave a
   * duplicate queued. Stale events are dropped rather than emitted.
   *
   * @param {StreamState} stream - Stream whose pending event is flushed.
   * @returns {void} No value; the event is emitted as a side effect.
   * @private
   */
  function flush(stream) {
    const item = stream.pending;
    stream.pending = null;
    if (!item || !canCapture(stream)) {
      return;
    }
    emit(event(item.name, item.params));
  }

  /**
   * Build the options passed to a capture or pattern hook.
   *
   * Combines stream identity and view with global frame limits and optional
   * per-source max_width/max_height settings.
   *
   * @param {StreamState} stream - Stream whose options are built.
   * @returns {object} Hook options including source, view, window, fps and size
   *   caps.
   * @private
   */
  function captureOptions(stream) {
    const sourceConfig = config.sources[stream.source] ?? {};
    const max_width = sourceConfig.max_width;
    const max_height = sourceConfig.max_height;
    return {
      source: stream.source,
      view: stream.view,
      window: stream.window,
      fps: stream.fps,
      max_frame_bytes: config.max_frame_bytes,
      max_width: typeof max_width === 'number' && Number.isFinite(max_width) ? max_width : null,
      max_height: typeof max_height === 'number' && Number.isFinite(max_height) ? max_height : null,
    };
  }

  /**
   * Validate and stage one raw batch or frame for emission.
   *
   * Increments the stream sequence, normalises the payload according to source
   * and stores the result as pending. Normalisation failures are converted to
   * warnings and never throw; a successful ingest schedules a flush.
   *
   * @param {StreamState} stream - Target stream.
   * @param {unknown} raw - Raw payload from the capture or pattern hook.
   * @returns {void} No value; stream state and timers are mutated.
   * @private
   */
  function ingest(stream, raw) {
    stream.seq += 1;
    try {
      if (stream.source === 'native') {
        const params = normalizePatternBatch(/** @type {Record<string, unknown>} */ (raw), {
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
        const params = normalizeFrame(/** @type {Record<string, unknown>} */ (raw), {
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
        const detail = error instanceof Error ? error.message : String(error);
        warn('capture_failed', detail);
      }
      return;
    }
    scheduleFlush(stream);
  }

  /**
   * Run one scheduled capture, then arm the next one.
   *
   * Respects the stream's target frame interval using the injected clock,
   * invokes the appropriate hook, ingests its result when still allowed, and
   * converts hook failures to warnings. The next tick is always scheduled while
   * capture remains possible.
   *
   * @param {StreamState} stream - Stream to capture from.
   * @returns {Promise<void>} Resolves after ingestion and rescheduling.
   * @private
   */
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
      const detail = error instanceof Error ? error.message : String(error);
      warn('capture_failed', detail);
    }
    scheduleCapture(stream, stream.next_at - now());
  }

  /**
   * Stop a stream, cancel its timers and remove it from the registry.
   *
   * @param {StreamState} stream - Stream to destroy.
   * @returns {void} No value; stream state and registry are mutated.
   * @private
   */
  function destroyStream(stream) {
    resetTimers(stream);
    stream.state = 'stopped';
    streams.delete(stream.stream_id);
  }

  /**
   * Apply visual configuration changes and emit an updated status.
   *
   * Only present fields are changed; each is validated before mutation. A new
   * fps resets every active stream's timing immediately. No streams are
   * started or stopped here.
   *
   * @param {Record<string, unknown>} params - Configuration fields: fps, max_frame_bytes,
   *   layout, pause_when_hidden, sources and accessible.
   * @returns {object} `{ applied }` echoing only the fields that changed.
   * @throws {ProtocolError} With `invalid_params` for any malformed field.
   */
  function configure(params) {
    /** @type {Record<string, unknown>} */
    const applied = {};
    if (params.fps !== undefined) {
      if (!isPositiveInt(params.fps)) {
        throw invalid('fps must be a positive integer.');
      }
      config.fps = /** @type {number} */ (params.fps);
      applied.fps = config.fps;
    }
    if (params.max_frame_bytes !== undefined) {
      if (!isPositiveInt(params.max_frame_bytes)) {
        throw invalid('max_frame_bytes must be a positive integer.');
      }
      config.max_frame_bytes = /** @type {number} */ (params.max_frame_bytes);
      applied.max_frame_bytes = config.max_frame_bytes;
    }
    if (params.layout !== undefined) {
      if (typeof params.layout !== 'string' || !LAYOUTS.has(params.layout)) {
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
      config.sources = /** @type {VisualConfig['sources']} */ ({ ...params.sources });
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

  /**
   * Start a visual stream or reuse an equivalent running one.
   *
   * Existing streams for the same source are destroyed before a new one is
   * created, unless an identical view/window/fps stream can be reused. A
   * monotonic per-source ordinal forms the stream id. Visibility and status
   * events are emitted and capture starts immediately.
   *
   * @param {Record<string, unknown>} params - Request parameters containing `source` and
   *   optional view, window and fps.
   * @returns {object} `{ stream_id, window }` for the active stream.
   * @throws {ProtocolError} For an unsupported source, view, window or fps.
   */
  function start(params) {
    const { source } = params;
    if (typeof source !== 'string' || !SOURCES.has(source)) {
      throw invalid('start_visual requires source draw, hydra, or native.');
    }
    const view = typeof params.view === 'string' && params.view.length > 0
      ? params.view
      : DEFAULT_VIEWS[source];
    if (!isView(source, view)) {
      throw invalidView(source, view);
    }
    const window = requireWindow(source, /** @type {string|undefined} */ (params.window));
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
    /** @type {StreamState} */
    const stream = {
      stream_id: `${source}-${ordinal}`,
      source,
      view,
      window,
      fps: /** @type {number} */ (fps),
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

  /**
   * Stop streams selected by stream id or source.
   *
   * At least one selector is required. Matching streams are destroyed; a
   * single visibility event per affected source and a status update are emitted
   * only when something was stopped.
   *
   * @param {Record<string, unknown>} params - Parameters with `stream_id` and/or `source`.
   * @returns {object} `{ stopped, [stream_id] }` describing what was removed.
   * @throws {ProtocolError} With `invalid_params` when no selector is given or
   *   the source is unsupported.
   */
  function stop(params) {
    const has_stream_id = typeof params.stream_id === 'string' && params.stream_id.length > 0;
    const has_source = params.source !== undefined;
    if (!has_stream_id && !has_source) {
      throw invalid('stop_visual requires stream_id or source.');
    }
    if (has_source && (typeof params.source !== 'string' || !SOURCES.has(params.source))) {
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
    /** @type {{stopped: boolean, stream_id?: string}} */
    const result = { stopped: matches.length > 0 };
    if (matches.length === 1) {
      result.stream_id = matches[0].stream_id;
    }
    return result;
  }

  /**
   * Set visibility for all streams of a source.
   *
   * Hiding a running stream pauses it when pause_when_hidden is enabled;
   * showing a paused stream resumes it unless the transport itself is paused.
   * Visibility and status events are emitted regardless of matches.
   *
   * @param {Record<string, unknown>} params - Parameters with `source`, boolean `visible` and
   *   optional window.
   * @returns {object} `{ visible }` echoing the applied value.
   * @throws {ProtocolError} For an unsupported source, non-boolean visible or
   *   a mismatched window.
   */
  function visibility(params) {
    const { source, visible } = params;
    if (typeof source !== 'string' || !SOURCES.has(source)) {
      throw invalid('visual.visibility requires source draw, hydra, or native.');
    }
    if (typeof visible !== 'boolean') {
      throw invalid('visual.visibility requires a boolean visible.');
    }
    const window = requireWindow(source, /** @type {string|undefined} */ (params.window));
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

  /**
   * Pause all running streams because the transport was disconnected.
   *
   * Records each stream's previous visibility for a later resume, clears its
   * timers and emits visibility/status events. Idempotent when already paused.
   *
   * @returns {void} No value; stream state is mutated as a side effect.
   */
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

  /**
   * Resume streams previously paused by the transport.
   *
   * Restores each stream's prior visibility, resets its timing and restarts
   * capture. Streams paused by visibility settings are not affected.
   *
   * @returns {void} No value; stream state is mutated as a side effect.
   */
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

  /**
   * Ingest a raw image frame into an active draw or hydra stream.
   *
   * @param {string} stream_id - Identifier of the target stream.
   * @param {unknown} raw - Raw frame payload.
   * @returns {object} `{ seq }` with the stream's post-ingest sequence number.
   * @throws {ProtocolError} With `invalid_params` when the stream is missing or
   *   is not an image source.
   */
  function pushFrame(stream_id, raw) {
    const stream = streams.get(stream_id);
    if (!stream || stream.source === 'native') {
      throw invalid('pushFrame requires an active draw or hydra stream_id.');
    }
    ingest(stream, raw);
    return { seq: stream.seq };
  }

  /**
   * Ingest a raw pattern batch into an active native stream.
   *
   * @param {string} stream_id - Identifier of the target stream.
   * @param {unknown} raw - Raw pattern payload.
   * @returns {object} `{ seq }` with the stream's post-ingest sequence number.
   * @throws {ProtocolError} With `invalid_params` when the stream is missing or
   *   is not native.
   */
  function pushPattern(stream_id, raw) {
    const stream = streams.get(stream_id);
    if (!stream || stream.source !== 'native') {
      throw invalid('pushPattern requires an active native stream_id.');
    }
    ingest(stream, raw);
    return { seq: stream.seq };
  }

  /**
   * Persist the most recent PNG frame for a source to disk.
   *
   * With no explicit source, the stream with the highest captured frame
   * sequence among draw and hydra is chosen. The latest frame must match the
   * requested canonical window and pass PNG validation. The file is written to
   * `params.path` or a default under `.strdl/export`, creating parent
   * directories as needed.
   *
   * @param {Record<string, unknown>} params - Parameters with optional `source`, `window` and
   *   `path`.
   * @returns {Promise<object>} `{ path, bytes }` for the written PNG.
   * @throws {ProtocolError} With `snapshot_unavailable` when no suitable frame
   *   exists, `invalid_params` for bad input or invalid PNG data.
   */
  async function snapshot(params) {
    if (!isObject(params)) {
      throw invalid('visual.snapshot params must be an object.');
    }
    let source = /** @type {string|undefined} */ (params.source);
    if (source === undefined) {
      const candidates = [...streams.values()]
        .filter((stream) => IMAGE_SOURCES.has(stream.source) && stream.latest_frame !== null)
        .sort((left, right) => (right.latest_frame?.seq ?? 0) - (left.latest_frame?.seq ?? 0));
      source = candidates[0]?.source;
    }
    if (!IMAGE_SOURCES.has(source)) {
      throw new ProtocolError(
        'snapshot_unavailable',
        'visual.snapshot requires an active draw or hydra frame.',
        false,
      );
    }
    const window = requireWindow(source, /** @type {string|undefined} */ (params.window));
    const candidates = [...streams.values()]
      .filter((stream) => stream.source === source && stream.latest_frame !== null)
      .sort((left, right) => (right.latest_frame?.seq ?? 0) - (left.latest_frame?.seq ?? 0));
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
    const targetPath = params.path;
    const target = typeof targetPath === 'string' && targetPath.length > 0
      ? targetPath
      : path.join(process.cwd(), '.strdl', 'export', `${source}.png`);
    const resolved = path.resolve(target);
    await mkdir(path.dirname(resolved), { recursive: true });
    await writeFile(resolved, png);
    return { path: resolved, bytes: png.length };
  }

  /**
   * Permanently stop all streams and emit a final status.
   *
   * Idempotent: subsequent calls have no effect. After close(), capture and
   * emission are disabled for this controller.
   *
   * @returns {void} No value; controller state is mutated as a side effect.
   */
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
