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

/**
 * Primitive-only event-log entry persisted as one JSONL line.
 *
 * @typedef {Record<string, string|number|boolean|null>} LogEntry
 */

/**
 * Options accepted by createEventLog().
 *
 * @typedef {object} EventLogOptions
 * @property {unknown} [max_entries] - Positive integer capacity, default 500.
 */

/**
 * Bounded event history shared with the exporter.
 *
 * @typedef {object} EventLogger
 * @property {Callable} record - Append one protocol envelope.
 * @property {Callable} write - Persist the history to a file.
 * @property {number} size - Number of entries currently retained.
 */

/**
 * Export feature flags and base directory from runtime IO configuration.
 *
 * @typedef {Record<string, unknown>} ExportConfig
 */

/**
 * Engine surface needed for WAV export.
 *
 * @typedef {object} ExportEngine
 * @property {Callable} renderPatternAudio - Render WAV bytes in the page.
 * @property {Callable} [initAudio] - Restore audio after a render.
 */

/**
 * Visual controller surface needed for PNG export.
 *
 * @typedef {object} ExportVisual
 * @property {Callable} snapshot - Write and describe a PNG snapshot.
 */

/**
 * Options accepted by createExporter().
 *
 * @typedef {object} ExportControllerOptions
 * @property {{export?: ExportConfig}} [io] - Runtime IO configuration.
 * @property {EventLogger} [eventLog] - Existing event log to share.
 * @property {unknown} [max_entries] - Capacity used when creating a log.
 */

/**
 * Parameters accepted by wav().
 *
 * @typedef {object} WavExportParams
 * @property {string} [path] - Optional destination path.
 * @property {unknown} [session] - Session identifier.
 * @property {unknown} [cps] - Cycles per second.
 * @property {unknown} [begin] - Start time in cycles.
 * @property {unknown} [end] - End time in cycles.
 * @property {unknown} [sample_rate] - Render sample rate.
 */

/**
 * Collaborators supplied to wav().
 *
 * @typedef {object} WavContext
 * @property {ExportEngine} [engine] - Engine used to render audio.
 * @property {string} [session] - Fallback session identifier.
 * @property {object} [audio] - Audio configuration forwarded to the engine.
 * @property {boolean} [consent] - Whether per-session audio consent was granted.
 */

/**
 * Parameters accepted by png().
 *
 * @typedef {object} PngExportParams
 * @property {string} [path] - Optional destination path.
 * @property {unknown} [source] - Visual source name.
 * @property {unknown} [window] - Visual window descriptor.
 */

/**
 * Collaborators supplied to png().
 *
 * @typedef {object} PngContext
 * @property {ExportVisual} [visual] - Visual controller taking the snapshot.
 */

import { lstatSync, readlinkSync, realpathSync } from 'node:fs';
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
 * @param {unknown} value - Value to inspect.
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
 * Symlinks are followed even when their target does not exist, so dangling
 * symlinks cannot bypass containment. A path with no existing ancestor is
 * returned unchanged. Errors other than ENOENT are propagated rather than
 * treated as a missing path.
 *
 * @param {string} target - Absolute path to resolve.
 * @returns {string} Absolute path with symlinks resolved.
 * @throws {ProtocolError} If a symlink chain exceeds the resolution limit.
 * @private
 */
function realpathWithMissing(target) {
  const absolute = path.resolve(target);
  const missing = [];
  let current = absolute;
  let links = 0;
  for (;;) {
    try {
      const real = realpathSync(current);
      return path.resolve(real, ...missing.reverse());
    } catch (error) {
      const code = /** @type {{code?: string}} */ (error).code;
      if (code !== 'ENOENT') {
        throw error;
      }
    }
    try {
      const stats = lstatSync(current);
      if (stats.isSymbolicLink()) {
        links += 1;
        if (links > 40) {
          throw invalid('Too many symlinks in export path.', 'path_outside_export_dir');
        }
        current = path.resolve(path.dirname(current), readlinkSync(current));
        continue;
      }
    } catch (statError) {
      const code = /** @type {{code?: string}} */ (statError).code;
      if (code !== 'ENOENT') {
        throw statError;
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
 * Resolve and confine a path under an export root.
 *
 * Applies lexical containment plus `realpathWithMissing` symlink checks so a
 * dangling symlink cannot escape the configured directory.
 *
 * @param {string|undefined} candidate - Caller-supplied path.
 * @param {string} defaultName - Filename used when `candidate` is undefined.
 * @param {string} baseDir - Configured export root directory.
 * @returns {string} Absolute, confined target path.
 * @throws {ProtocolError} For an invalid path or a path escaping the root.
 */
export function resolveExportPath(candidate, defaultName, baseDir) {
  if (candidate !== undefined && (typeof candidate !== 'string' || candidate.length === 0)) {
    throw invalid('Export path must be a non-empty string.');
  }
  const base = path.resolve(baseDir);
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
 * @param {unknown} value - Candidate field value.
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
 * @param {EventLogOptions} [options={}] - Configuration; `max_entries` is a
 *   positive integer capacity and falls back to 500 when invalid.
 * @returns {EventLogger} Handle with `record()`, `write()` and a `size` getter.
 * @see createExporter
 */
export function createEventLog(options = {}) {
  const requested = options.max_entries;
  const maxEntries = typeof requested === 'number' && Number.isInteger(requested) && requested > 0
    ? requested : 500;
  /** @type {LogEntry[]} */
  const entries = [];

  /**
   * Append one protocol event to the in-memory history.
   *
   * Ignores non-object envelopes and envelopes without a string `event` name;
   * all other inputs produce an entry. Oldest entries are trimmed to maintain
   * the configured capacity.
   *
   * @param {Record<string, unknown>} envelope - Decoded protocol event envelope.
   * @returns {void} No value; history is mutated as a side effect.
   * @private
   */
  function record(envelope) {
    if (!isObject(envelope) || typeof envelope.event !== 'string') {
      return;
    }
    const params = isObject(envelope.params)
      ? /** @type {Record<string, unknown>} */ (envelope.params) : {};
    /** @type {LogEntry} */
    const entry = { code: envelope.event, ts_ms: Date.now() };
    for (const field of SAFE_EVENT_FIELDS) {
      const value = field === 'session'
        ? envelope[field] ?? params[field]
        : params[field];
      if (isPrimitive(value)) {
        entry[field] = /** @type {string|number|boolean|null} */ (value);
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
 * @param {unknown} raw - Audio payload returned by the engine.
 * @returns {Buffer} Audio bytes.
 * @throws {ProtocolError} With `invalid_export` when the payload is unsupported.
 * @private
 */
function bytesFrom(raw) {
  if (Buffer.isBuffer(raw)) {
    return raw;
  }
  if (raw instanceof Uint8Array) {
    return Buffer.from(raw);
  }
  if (raw instanceof ArrayBuffer) {
    return Buffer.from(raw);
  }
  if (isObject(raw)) {
    const payload = /** @type {{data?: unknown, encoding?: unknown}} */ (raw);
    if (typeof payload.data === 'string' && payload.encoding === 'base64') {
      return Buffer.from(payload.data, 'base64');
    }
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
 * @param {ExportControllerOptions} [options={}] - Controller options: `io`
 *   holds export flags, `eventLog` shares an existing history, and `max_entries`
 *   configures a newly created log.
 * @returns {object} Controller with `wav()`, `png()`, `events()`, `enabled()`,
 *   and an `eventLog` getter.
 * @see createEventLog
 */
export function createExporter(options = {}) {
  const io = options.io;
  const exportConfig = io && isObject(io.export)
    ? /** @type {ExportConfig} */ (io.export) : {};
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
    return resolveExportPath(candidate, defaultName, root());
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
   * @param {WavExportParams} params - Export parameters including an optional
   *   `path`, session, cps, begin, end and sample_rate.
   * @param {WavContext} [context={}] - Collaborators supplied by the dispatcher:
   *   `engine` renders audio, `session` is the fallback identifier, `audio`
   *   configures rendering, and `consent` gates post-render audio resume.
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
      cps: typeof params.cps === 'number' && Number.isFinite(params.cps) && params.cps > 0
        ? params.cps : undefined,
      begin: typeof params.begin === 'number' && Number.isFinite(params.begin) ? params.begin : undefined,
      end: typeof params.end === 'number' && Number.isFinite(params.end) ? params.end : undefined,
      sample_rate: typeof params.sample_rate === 'number' && Number.isInteger(params.sample_rate)
        ? params.sample_rate : undefined,
    });
    const bytes = bytesFrom(raw);
    assertWav(bytes);
    await mkdir(path.dirname(target), { recursive: true });
    await writeFile(target, bytes);

    let audioReinitialized = false;
    // Offline rendering needs no AudioContext resume; only restore audio when
    // the session already has an explicit autoplay grant.
    if (context.consent === true && typeof engine.initAudio === 'function') {
      try {
        await engine.initAudio(context.audio || {});
        audioReinitialized = true;
      } catch (error) {
        const detail = error instanceof Error ? error.message : String(error);
        throw new ProtocolError(
          'audio_reinit_failed',
          `Audio could not be reinitialized after export: ${detail}`,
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
   * @param {PngExportParams} params - Export parameters including an optional
   *   `path`, `source` (default `visual`) and `window`.
   * @param {PngContext} [context={}] - Collaborators supplied by the dispatcher;
   *   `visual` is the controller exposing snapshot().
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
    const result = /** @type {{path?: unknown, bytes?: unknown}|null|undefined} */ (
      await visual.snapshot({
        path: target,
        source: params.source,
        window: params.window,
      }));
    if (!result || result.path !== target || typeof result.bytes !== 'number'
      || !Number.isInteger(result.bytes)) {
      throw invalid('The visual controller did not produce a PNG snapshot.', 'invalid_export');
    }
    return { path: result.path, bytes: result.bytes };
  }

  /**
   * Persist the bounded event history as a JSONL file.
   *
   * @param {{path?: string}} params - Export parameters with an optional `path`.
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
