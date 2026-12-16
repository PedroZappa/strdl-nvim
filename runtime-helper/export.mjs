/**
 * Opt-in WAV, PNG and JSONL export facilities for the runtime helper.
 *
 * Exports are gated by `runtime.io.export.*` flags. createExporter() renders
 * audio through an engine handle and writes files under a configured export
 * directory, rejecting any resolved path outside it. createEventLog() keeps a
 * bounded, primitive-only event history shared with the exporter. All writes
 * create parent directories as needed; no export runs unless explicitly
 * enabled.
 *
 * @module strdl-helper/export
 */

import { realpathSync } from 'node:fs';
import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { ProtocolError } from './protocol.mjs';

/**
 * Export kinds recognised and individually gated by configuration.
 */
const KINDS = ['wav', 'png', 'events'];

/**
 * Allow-listed envelope fields copied into persisted event-log entries.
 *
 * Only primitive values are retained, so credentials or nested payloads never
 * reach the exported JSONL file.
 */
const SAFE_EVENT_FIELDS = [
  'session',
  'level',
  'state',
  'reason',
  'provider',
  'seq',
  'count',
  'dropped',
  'source',
  'view',
  'window',
  'latency_ms',
  'kind',
];

/**
 * Test whether a value is a non-null, non-array object.
 *
 * @param {*} value - Value to inspect.
 * @returns {boolean} True for objects and class instances, false for null,
 *   arrays and primitives.
 * @private
 */
function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Resolve symlinks in the deepest existing ancestor of an absolute path.
 *
 * Missing trailing components are reattached to the real path of the nearest
 * existing ancestor, so containment can be checked before the file exists.
 * A path with no existing ancestor is returned unchanged. Errors other than
 * ENOENT are propagated rather than treated as a missing path.
 *
 * @param {string} target - Absolute path to resolve.
 * @returns {string} Absolute path with existing symlinks resolved.
 * @private
 */
function realpathWithMissing(target) {
  const absolute = path.resolve(target);
  const missing = [];
  let current = absolute;
  for (;;) {
    try {
      const real = realpathSync(current);
      return path.resolve(real, ...missing.reverse());
    } catch (error) {
      if (error.code !== 'ENOENT') {
        throw error;
      }
    }
    const parent = path.dirname(current);
    if (parent === current) {
      return absolute;
    }
    missing.push(path.basename(current));
    current = parent;
  }
}

/**
 * Construct a non-retryable protocol error for invalid export input.
 *
 * @param {string} message - Human-readable explanation.
 * @param {string} [code='invalid_params'] - Machine-readable error code.
 * @returns {ProtocolError} Error ready to be thrown by the caller.
 * @private
 */
function invalid(message, code = 'invalid_params') {
  return new ProtocolError(code, message, false);
}

/**
 * Test whether a value is safe to persist in an event-log entry.
 *
 * @param {*} value - Candidate field value.
 * @returns {boolean} True for null, string, number and boolean values.
 * @private
 */
function isPrimitive(value) {
  return value === null || ['string', 'number', 'boolean'].includes(typeof value);
}

/**
 * Create a bounded, append-only event history for export.
 *
 * Each recorded entry keeps only primitive values from SAFE_EVENT_FIELDS,
 * sourcing `session` from either the envelope root or its params. When the
 * configured capacity is exceeded, the oldest entries are discarded. Nothing
 * is written to disk until write() is called.
 *
 * @param {object} [options={}] - Configuration.
 * @param {number} [options.max_entries=500] - Positive integer capacity; any
 *   other value falls back to 500.
 * @returns {object} Handle with `record()`, `write()` and a `size` getter.
 * @see createExporter
 */
export function createEventLog(options = {}) {
  const requested = options.max_entries;
  const maxEntries = Number.isInteger(requested) && requested > 0 ? requested : 500;
  const entries = [];

  /**
   * Append one protocol event to the in-memory history.
   *
   * Ignores non-object envelopes and envelopes without a string `event` name;
   * all other inputs produce an entry. Oldest entries are trimmed to maintain
   * the configured capacity.
   *
   * @param {object} envelope - Decoded protocol event envelope.
   * @returns {void} No value; history is mutated as a side effect.
   * @private
   */
  function record(envelope) {
    if (!isObject(envelope) || typeof envelope.event !== 'string') {
      return;
    }
    const params = isObject(envelope.params) ? envelope.params : {};
    const entry = { code: envelope.event, ts_ms: Date.now() };
    for (const field of SAFE_EVENT_FIELDS) {
      const value = field === 'session'
        ? envelope[field] ?? params[field]
        : params[field];
      if (isPrimitive(value)) {
        entry[field] = value;
      }
    }
    entries.push(entry);
    if (entries.length > maxEntries) {
      entries.splice(0, entries.length - maxEntries);
    }
  }

  /**
   * Persist the current history as newline-delimited JSON.
   *
   * Creates the target directory recursively and writes an empty file when no
   * entries exist. Does not clear the in-memory history.
   *
   * @param {string} target - Destination file path.
   * @returns {Promise<number>} Number of entries written.
   * @throws {Error} If directory creation or file writing fails.
   * @private
   */
  async function write(target) {
    const body = entries.map((entry) => JSON.stringify(entry)).join('\n');
    await mkdir(path.dirname(target), { recursive: true });
    await writeFile(target, body.length > 0 ? `${body}\n` : '');
    return entries.length;
  }

  return {
    record,
    write,
    /**
     * Number of entries currently retained in the history.
     *
     * @returns {number} Current entry count, never greater than max_entries.
     */
    get size() {
      return entries.length;
    },
  };
}

/**
 * Coerce an engine audio payload into a Node Buffer.
 *
 * Accepts a Buffer, Uint8Array, ArrayBuffer or `{ data, encoding: 'base64' }`.
 * Any other value is rejected with a non-retryable `invalid_export` error.
 *
 * @param {*} raw - Audio payload returned by the engine.
 * @returns {Buffer} Audio bytes.
 * @throws {ProtocolError} With `invalid_export` when the payload is unsupported.
 * @private
 */
function bytesFrom(raw) {
  if (Buffer.isBuffer(raw)) {
    return raw;
  }
  if (raw instanceof Uint8Array || raw instanceof ArrayBuffer) {
    return Buffer.from(raw);
  }
  if (isObject(raw) && typeof raw.data === 'string' && raw.encoding === 'base64') {
    return Buffer.from(raw.data, 'base64');
  }
  throw invalid('The engine did not return audio bytes.', 'invalid_export');
}

/**
 * Validate that a byte buffer has a minimal RIFF/WAVE header.
 *
 * Checks for at least 44 bytes and the `RIFF` / `WAVE` markers at the expected
 * offsets. This is a shape check, not a decode of the WAV body.
 *
 * @param {Buffer} bytes - Candidate audio bytes.
 * @returns {void} Resolves when the header is acceptable.
 * @throws {ProtocolError} With `invalid_export` when the buffer is not a WAV.
 * @private
 */
function assertWav(bytes) {
  if (bytes.length < 44
    || bytes.subarray(0, 4).toString('latin1') !== 'RIFF'
    || bytes.subarray(8, 12).toString('latin1') !== 'WAVE') {
    throw invalid('The rendered audio is not a valid WAV file.', 'invalid_export');
  }
}

/**
 * Create the export controller for one dispatcher.
 *
 * Reads `io.export` flags to decide which kinds are available and reuses a
 * supplied event log or creates one from the same options. Each operation
 * re-checks its enable flag, resolves and confines its target path, and may
 * perform filesystem writes. WAV export additionally re-initialises engine
 * audio afterwards, reporting that outcome in the result.
 *
 * @param {object} [options={}] - Controller options.
 * @param {object} [options.io] - Runtime IO configuration containing `export`.
 * @param {object} [options.eventLog] - Existing event log to share; otherwise
 *   createEventLog() is used.
 * @returns {object} Controller with `wav()`, `png()`, `events()`, `enabled()`,
 *   and an `eventLog` getter.
 * @see createEventLog
 */
export function createExporter(options = {}) {
  const io = isObject(options.io) ? options.io : {};
  const exportConfig = isObject(io.export) ? io.export : {};
  const eventLog = options.eventLog || createEventLog(options);

  /**
   * Report whether a recognised export kind is enabled by configuration.
   *
   * @param {string} kind - One of KINDS.
   * @returns {boolean} True only when the kind is known and explicitly `true`.
   * @private
   */
  function enabled(kind) {
    return KINDS.includes(kind) && exportConfig[kind] === true;
  }

  /**
   * Resolve the configured export directory to an absolute path.
   *
   * Falls back to `.strdl/export` when no non-empty string is configured.
   *
   * @returns {string} Absolute base directory for all export targets.
   * @private
   */
  function root() {
    const configured = typeof exportConfig.dir === 'string' && exportConfig.dir.length > 0
      ? exportConfig.dir
      : '.strdl/export';
    return path.resolve(configured);
  }

  /**
   * Resolve an export target and confine it to the export directory.
   *
   * An absent caller path uses `defaultName` under root(); any other non-string
   * or empty value is rejected. The resolved path must be the export root or a
   * descendant of it, both lexically and after resolving symlinks in the
   * nearest existing ancestor, otherwise `path_outside_export_dir` is raised.
   *
   * @param {string|undefined} candidate - Caller-supplied path.
   * @param {string} defaultName - Filename used when `candidate` is undefined.
   * @returns {string} Absolute, confined target path.
   * @throws {ProtocolError} For an invalid path or a path escaping the root.
   * @private
   */
  function resolvePath(candidate, defaultName) {
    if (candidate !== undefined && (typeof candidate !== 'string' || candidate.length === 0)) {
      throw invalid('Export path must be a non-empty string.');
    }
    const base = root();
    const target = path.resolve(candidate || path.join(base, defaultName));
    if (target !== base && !target.startsWith(`${base}${path.sep}`)) {
      throw invalid('Export path escaped runtime.io.export.dir.', 'path_outside_export_dir');
    }
    const realBase = realpathWithMissing(base);
    const realTarget = realpathWithMissing(target);
    if (realTarget !== realBase && !realTarget.startsWith(`${realBase}${path.sep}`)) {
      throw invalid('Export path escaped runtime.io.export.dir through a symlink.', 'path_outside_export_dir');
    }
    return target;
  }

  /**
   * Enforce that an export kind is recognised and enabled before writing.
   *
   * @param {string} kind - One of KINDS.
   * @returns {void} Resolves when the kind may proceed.
   * @throws {ProtocolError} With `invalid_params` for an unknown kind, or
   *   `io_disabled` when the kind is configured off.
   * @private
   */
  function requireEnabled(kind) {
    if (!KINDS.includes(kind)) {
      throw invalid(`Unknown export kind: ${kind}`);
    }
    if (!enabled(kind)) {
      throw invalid(`${kind} export is disabled by runtime.io.export.${kind}.`, 'io_disabled');
    }
  }

  /**
   * Render and persist the current pattern as a WAV file.
   *
   * Requires an engine exposing renderPatternAudio(); the renderer receives a
   * sanitised subset of params. The resulting bytes are checked for a WAV
   * header and written to a confined path. Afterwards, engine.initAudio() is
   * re-invoked to restore audio, and a failure there is reported as a retryable
   * `audio_reinit_failed` error after the file has already been written.
   *
   * @param {object} params - Export parameters including an optional `path`,
   *   session, cps, begin, end and sample_rate.
   * @param {object} [context={}] - Collaborators supplied by the dispatcher.
   * @param {object} [context.engine] - Engine with renderPatternAudio() and an
   *   optional initAudio().
   * @param {string} [context.session] - Fallback session identifier.
   * @param {object} [context.audio] - Audio configuration for rendering and
   *   reinitialisation.
   * @returns {Promise<object>} `{ path, bytes, audio_reinitialized }`.
   * @throws {ProtocolError} If disabled, the path escapes the root, the engine
   *   is unsupported, the payload is invalid, or audio reinit fails.
   */
  async function wav(params, context = {}) {
    requireEnabled('wav');
    const target = resolvePath(params.path, 'pattern.wav');
    const engine = context.engine;
    if (!engine || typeof engine.renderPatternAudio !== 'function') {
      throw new ProtocolError('method_not_found', 'The engine does not implement renderPatternAudio.', false);
    }

    const raw = await engine.renderPatternAudio({
      session: params.session || context.session,
      audio: context.audio || {},
      cps: Number.isFinite(params.cps) && params.cps > 0 ? params.cps : undefined,
      begin: Number.isFinite(params.begin) ? params.begin : undefined,
      end: Number.isFinite(params.end) ? params.end : undefined,
      sample_rate: Number.isInteger(params.sample_rate) ? params.sample_rate : undefined,
    });
    const bytes = bytesFrom(raw);
    assertWav(bytes);
    await mkdir(path.dirname(target), { recursive: true });
    await writeFile(target, bytes);

    let audioReinitialized = false;
    if (typeof engine.initAudio === 'function') {
      try {
        await engine.initAudio(context.audio || {});
        audioReinitialized = true;
      } catch (error) {
        throw new ProtocolError(
          'audio_reinit_failed',
          `Audio could not be reinitialized after export: ${error.message}`,
          true,
        );
      }
    }

    return { path: target, bytes: bytes.length, audio_reinitialized: audioReinitialized };
  }

  /**
   * Persist a visual snapshot as a PNG file.
   *
   * Delegates capture to a visual controller's snapshot() method and verifies
   * that it confirms the exact resolved target and an integer byte count.
   * No pixels are produced here; the controller writes the file.
   *
   * @param {object} params - Export parameters including an optional `path`,
   *   `source` (default `visual`) and `window`.
   * @param {object} [context={}] - Collaborators supplied by the dispatcher.
   * @param {object} [context.visual] - Visual controller exposing snapshot().
   * @returns {Promise<object>} `{ path, bytes }` echoed from the controller.
   * @throws {ProtocolError} If disabled, the path escapes the root, the
   *   controller is unsupported, or the snapshot result is invalid.
   */
  async function png(params, context = {}) {
    requireEnabled('png');
    const source = typeof params.source === 'string' && params.source.length > 0 ? params.source : 'visual';
    const target = resolvePath(params.path, `${source}.png`);
    const visual = context.visual;
    if (!visual || typeof visual.snapshot !== 'function') {
      throw new ProtocolError('method_not_found', 'The visual controller does not implement snapshot.', false);
    }
    const result = await visual.snapshot({
      path: target,
      source: params.source,
      window: params.window,
    });
    if (!result || result.path !== target || !Number.isInteger(result.bytes)) {
      throw invalid('The visual controller did not produce a PNG snapshot.', 'invalid_export');
    }
    return { path: result.path, bytes: result.bytes };
  }

  /**
   * Persist the bounded event history as a JSONL file.
   *
   * @param {object} params - Export parameters with an optional `path`.
   * @returns {Promise<object>} `{ path, count }` with the number of entries
   *   written.
   * @throws {ProtocolError} If disabled or the path escapes the export root.
   */
  async function events(params) {
    requireEnabled('events');
    const target = resolvePath(params.path, 'events.jsonl');
    const count = await eventLog.write(target);
    return { path: target, count };
  }

  return {
    wav,
    png,
    events,
    enabled,
    /**
     * The event log shared with the dispatcher or created for this controller.
     *
     * @returns {object} Shared event-log handle.
     */
    get eventLog() {
      return eventLog;
    },
  };
}
