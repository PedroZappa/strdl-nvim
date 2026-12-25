/**
 * Request dispatcher and stdio transport for the hidden Node helper.
 *
 * createDispatcher() owns the full session lifecycle: handshake, consent,
 * connect/disconnect, evaluation coalescing, transport control, visuals,
 * export, OSC and MIDI. All requests arrive as `strdl/1` envelopes on stdin and
 * all responses and events are written to stdout. Stateful collaborators are
 * created lazily and torn down on close. The module is also executable: when
 * invoked as the main module it starts the stdio loop.
 *
 * @module strdl-helper/index
 */

/**
 * Normalised runtime IO configuration.
 *
 * @typedef {object} NormalizedIo
 * @property {{dir: string, wav: boolean, png: boolean, events: boolean}} export
 * @property {{enable: boolean, host: string, port: number}} osc
 * @property {{enable: boolean}} midi
 */

/**
 * Request envelope routed through the dispatcher.
 *
 * @typedef {object} RequestEnvelope
 * @property {number} id - Request identifier.
 * @property {string} method - Method name.
 * @property {Record<string, unknown>} [params] - Method parameters.
 */

/**
 * Queued or active evaluation entry.
 *
 * @typedef {object} EvalEntry
 * @property {RequestEnvelope} request - Request awaiting a response.
 * @property {Callable} resolve - Settles the caller's promise.
 * @property {boolean} stale - Whether a newer request superseded this entry.
 */

/**
 * Browser handle owned by a connected dispatcher.
 *
 * @typedef {object} SessionPage
 * @property {Callable} evaluate - Evaluate a function in page context.
 * @property {Callable} [on] - Register a page event listener.
 * @property {Callable} [off] - Remove a page event listener.
 * @property {Callable} [exposeFunction] - Bind a function into the page.
 * @property {Callable} [addInitScript] - Install a page init script.
 * @property {Callable} [removeExposedFunction] - Remove a page binding.
 */

/**
 * Browser handle owned by a connected dispatcher.
 *
 * @typedef {object} SessionBrowser
 * @property {SessionPage} page - Navigated hidden page.
 * @property {() => Promise<string>} [version] - Chromium version probe.
 * @property {Callable} close - Close the browser.
 */

/**
 * Engine handle used by the dispatcher.
 *
 * @typedef {object} SessionEngine
 * @property {(code: string, meta: object) => Promise<object>} evaluate -
 *   Evaluate source text.
 * @property {(id: string, value: number) => Promise<object>} [setSlider] -
 *   Update a live slider value.
 * @property {() => Promise<object>} [getAudioDevices] - Enumerate hidden audio
 *   output devices after capture consent.
 * @property {(source: string, view: string, options: object) => Promise<object|null>}
 *   [captureFrame] - Capture a visual frame.
 * @property {(source: string, view: string, options: object) => Promise<object|null>}
 *   [patternEvents] - Read native events.
 * @property {(options: object) => Promise<object>} [configureAudio] - Apply
 *   audio knobs.
 * @property {(options: object) => Promise<object>} [configureMidi] - Apply MIDI
 *   knobs.
 * @property {(options?: object) => Promise<object>} [initAudio] - Initialise
 *   audio after consent.
 * @property {(payload: object) => Promise<object>} [playAudioPreview] - Play a
 *   bounded WAV preview after consent.
 * @property {() => Promise<object>} attach - Re-enable the transport.
 * @property {() => void} [detach] - Detach the transport.
 * @property {() => Promise<object>} [close] - Mark the transport closed.
 * @property {() => Promise<unknown>} [status] - Read-only engine status.
 * @property {() => Promise<unknown>} logs - Read log entries.
 * @property {() => Promise<object>} stop - Stop the pattern.
 * @property {() => Promise<object>} pause - Pause the pattern.
 * @property {() => Promise<object>} hush - Silence patterns.
 * @property {(bpm: number) => Promise<object>} tempo - Set the tempo.
 * @property {(state: boolean) => Promise<object>} mute - Set mute state.
 */

/**
 * Visual controller surface used by the dispatcher.
 *
 * @typedef {object} SessionVisual
 * @property {(params: object) => object} configure - Apply visual
 *   configuration.
 * @property {(params: object) => object} start - Start a visual stream.
 * @property {(params: object) => object} stop - Stop a visual stream.
 * @property {(params: object) => object} visibility - Apply stream visibility.
 * @property {() => object} status - Read visual status.
 * @property {(params: object) => Promise<object>} snapshot - Write a PNG
 *   snapshot.
 * @property {() => void} resume - Resume streams after connect.
 * @property {() => void} pause - Pause streams after disconnect.
 * @property {() => void} close - Release visual resources.
 * @property {() => object} getConfig - Read applied configuration.
 */

/**
 * Export controller surface used by the dispatcher.
 *
 * @typedef {object} SessionExporter
 * @property {(params: object, context: object) => Promise<object>} wav - Render
 *   and write WAV audio.
 * @property {(params: object, context: object) => Promise<object>} png - Write a
 *   PNG snapshot.
 * @property {(params: object) => Promise<object>} events - Write the JSONL event
 *   log.
 */

/**
 * OSC controller surface used by the dispatcher.
 *
 * @typedef {object} SessionOsc
 * @property {(params: object) => object} configure - Apply OSC settings.
 * @property {() => void} close - Close the peer.
 */

/**
 * MIDI controller surface used by the dispatcher.
 *
 * @typedef {object} SessionMidi
 * @property {(params: object) => object} configure - Apply MIDI settings.
 * @property {() => void} close - Close the peer.
 */

/**
 * Audio gate snapshot reported in status and hello results.
 *
 * @typedef {object} AudioGate
 * @property {Record<string, unknown>} applied - Knobs applied this request.
 * @property {string[]} ignored - Knobs skipped for version reasons.
 */

/**
 * Options accepted by createDispatcher().
 *
 * @typedef {object} DispatcherOptions
 * @property {string} [session] - Session identifier.
 * @property {Callable} [emit] - Envelope sink; defaults to a no-op.
 * @property {unknown} [io] - Initial IO configuration.
 * @property {{record: Callable, write: Callable, size: number}} [eventLog] -
 *   Shared event log to reuse.
 * @property {unknown} [event_log_max_entries] - Event-log capacity.
 * @property {Callable} [engineFactory] - Test seam for engine creation.
 * @property {Callable} [browserFactory] - Test seam for browser creation.
 * @property {Callable} [oscPeerFactory] - Test seam for OSC peers.
 * @property {{connect: Callable}} [oscPeer] - Prebuilt OSC peer.
 * @property {{configure?: Callable, close?: Callable}} [midiPeer] - Prebuilt
 *   MIDI peer.
 * @property {Record<string, unknown>} [strudelPackages] - Version overrides.
 * @property {Callable} [chromiumVersionResolver] - Version resolver override.
 * @property {string} [visual_image_dir] - Test seam for the bridged PNG path.
 */

/**
 * Public handle returned by createDispatcher().
 *
 * @typedef {object} DispatcherHandle
 * @property {(message: Record<string, unknown>) => Promise<object>} dispatch -
 *   Route one request envelope.
 * @property {() => Promise<void>} close - Tear down all owned resources.
 * @property {string} state - Current lifecycle state.
 * @property {string} consent - Current autoplay consent status.
 * @property {object} metrics - Advisory metrics snapshot.
 */

/**
 * Request parameters carrying an engine knob table.
 *
 * @typedef {object} EngineParams
 * @property {Record<string, unknown>} [engine] - Lua-named audio knobs.
 */

import readline from 'node:readline';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import {
  VERSION,
  ProtocolError,
  assertVersion,
  decode,
  errorInfo,
  event,
  failure,
  isRequest,
  serialize,
  success,
} from './protocol.mjs';
import { createBrowser, resolveChromiumVersion } from './browser.mjs';
import { createEngine } from './engine.mjs';
import { attachPageEvents, emitLog } from './events.mjs';
import { createVisualController, visualCapabilities } from './visuals.mjs';
import { emitVisualImage } from './visual_image.mjs';
import { createMetrics } from './metrics.mjs';
import { createEventLog, createExporter, resolveExportPath } from './export.mjs';
import { createOscController, oscWebSocketUrl } from './osc.mjs';
import { createMidiController } from './midi.mjs';

/**
 * Absolute directory of this module, used to read bundled package metadata.
 */
const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));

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
 * Normalize read-only clock and pattern fields from the hidden page.
 *
 * Unknown or unavailable values become null rather than zero or false, so a
 * client can distinguish "not running" from "not reported". A missing engine
 * yields the same all-null shape. No transport control is performed here.
 *
 * @param {unknown} raw - Raw mirror status payload.
 * @returns {{cps: number|null, time: number|null, started: boolean|null,
 *   pattern: boolean|null}} Bounded introspection fields.
 */
export function normalizeClock(raw) {
  const record = /** @type {Record<string, unknown>} */ (/** @type {unknown} */ (raw));
  const source = isObject(record) && isObject(record.clock)
    ? /** @type {Record<string, unknown>} */ (record.clock)
    : {};
  /**
   * Keep a finite positive number, or null when unavailable.
   *
   * @param {unknown} value - Candidate value.
   * @returns {number|null} The bounded value or null.
   * @private
   */
  const positive = (value) => typeof value === 'number' && Number.isFinite(value)
    && value > 0 ? value : null;
  /**
   * Keep a finite non-negative number, or null when unavailable.
   *
   * @param {unknown} value - Candidate value.
   * @returns {number|null} The bounded value or null.
   * @private
   */
  const nonnegative = (value) => typeof value === 'number' && Number.isFinite(value)
    && value >= 0 ? value : null;
  return {
    cps: positive(source.cps),
    time: nonnegative(source.time),
    started: typeof source.started === 'boolean' ? source.started : null,
    pattern: typeof source.pattern === 'boolean' ? source.pattern : null,
  };
}

/**
 * Static capability set reported during the hello handshake.
 *
 * Visual sources and layouts are always advertised; OSC, MIDI and export are
 * refined at hello time from the effective IO configuration.
 */
const CAPABILITIES = Object.freeze({
  visual_sources: ['draw', 'hydra', 'native'],
  layouts: ['float', 'split', 'buffer', 'focus'],
  osc: false,
  midi: false,
  export: [],
});

/**
 * Export kinds considered when reporting effective capabilities.
 */
const EXPORT_KINDS = ['wav', 'png', 'events'];

/**
 * Mapping from Lua-facing audio option names to Strudel Web camelCase keys.
 *
 * Only these keys are forwarded; anything else in the request is ignored.
 */
const AUDIO_KNOBS = Object.freeze({
  max_polyphony: 'maxPolyphony',
  multi_channel_orbits: 'multiChannelOrbits',
  audio_device_name: 'audioDeviceName',
  disable_worklets: 'disableWorklets',
});

/**
 * Minimum `@strudel/web` version required for the audio knobs in AUDIO_KNOBS.
 */
const AUDIO_KNOB_MIN_WEB_VERSION = '1.3.0';

/**
 * Canonical IO defaults used as the base for every normalisation pass.
 *
 * All outputs are disabled by default; OSC uses loopback port 8080 and exports
 * are confined to `.strdl/export`.
 */
/** Maximum accepted length of one stdio protocol line (8 MiB). */
const MAX_STDIO_LINE_BYTES = 8 * 1024 * 1024;

const DEFAULT_IO = Object.freeze({
  export: Object.freeze({
    dir: '.strdl/export',
    wav: false,
    png: false,
    events: false,
  }),
  osc: Object.freeze({ enable: false, host: '127.0.0.1', port: 8080 }),
  midi: Object.freeze({ enable: false }),
});

/**
 * Return a boolean value unchanged, or a fallback for any other type.
 *
 * @param {unknown} value - Candidate boolean.
 * @param {boolean} fallback - Value used when `value` is not a boolean.
 * @returns {boolean} Effective boolean.
 * @private
 */
function booleanOr(value, fallback) {
  return typeof value === 'boolean' ? value : fallback;
}

/**
 * Normalise user IO configuration against a base configuration.
 *
 * Unknown or non-object sections fall back to the base. An explicitly supplied
 * OSC host must be a non-empty string and port an integer in 1..65535;
 * otherwise a non-retryable `invalid_params` ProtocolError is raised. Booleans
 * are accepted only as literal booleans. The result is a fresh object and does
 * not mutate either input.
 *
 * @param {unknown} candidate - Raw IO configuration from a request.
 * @param {NormalizedIo} [base=DEFAULT_IO] - Baseline for missing or invalid
 *   fields.
 * @returns {NormalizedIo} Normalised `{ export, osc, midi }` configuration.
 * @throws {ProtocolError} With `invalid_params` for an invalid OSC host or port.
 * @see DEFAULT_IO
 */
function normalizeIo(candidate, base = DEFAULT_IO) {
  const source = isObject(candidate)
    ? /** @type {Record<string, unknown>} */ (candidate) : {};
  const exportConfig = isObject(source.export)
    ? /** @type {Record<string, unknown>} */ (source.export) : {};
  const oscConfig = isObject(source.osc)
    ? /** @type {Record<string, unknown>} */ (source.osc) : {};
  const midiConfig = isObject(source.midi)
    ? /** @type {Record<string, unknown>} */ (source.midi) : {};

  const port = oscConfig.port;
  if (port !== undefined
    && (typeof port !== 'number' || !Number.isInteger(port) || port < 1 || port > 65535)) {
    throw new ProtocolError('invalid_params', 'io.osc.port must be an integer between 1 and 65535.', false);
  }
  if (oscConfig.host !== undefined) {
    try {
      oscWebSocketUrl(oscConfig.host, typeof port === 'number' ? port : 8080);
    } catch {
      throw new ProtocolError('invalid_params', 'io.osc.host must be a bare hostname or IP address.', false);
    }
  }

  return {
    export: {
      dir: typeof exportConfig.dir === 'string' && exportConfig.dir.length > 0
        ? exportConfig.dir
        : base.export.dir,
      wav: booleanOr(exportConfig.wav, base.export.wav),
      png: booleanOr(exportConfig.png, base.export.png),
      events: booleanOr(exportConfig.events, base.export.events),
    },
    osc: {
      enable: booleanOr(oscConfig.enable, base.osc.enable),
      host: typeof oscConfig.host === 'string' && oscConfig.host.length > 0
        ? oscConfig.host
        : base.osc.host,
      port: typeof port === 'number' && Number.isInteger(port) ? port : base.osc.port,
    },
    midi: {
      enable: booleanOr(midiConfig.enable, base.midi.enable),
    },
  };
}

/**
 * Read the first available package version from a list of metadata paths.
 *
 * Paths are resolved relative to HELPER_ROOT and tried in order; a missing
 * file, invalid JSON or a non-string `version` simply advances to the next
 * location. This supports both vendored and installed package layouts.
 *
 * @param {string|string[]} relativePaths - Candidate package.json paths.
 * @returns {Promise<string>} First string version found, or `'unavailable'`.
 * @private
 */
async function packageVersion(relativePaths) {
  const paths = Array.isArray(relativePaths) ? relativePaths : [relativePaths];
  for (const relativePath of paths) {
    try {
      const file = path.join(HELPER_ROOT, relativePath);
      const data = JSON.parse(await readFile(file, 'utf8'));
      if (typeof data.version === 'string') {
        return data.version;
      }
    } catch {
      // Try the next metadata location.
    }
  }
  return 'unavailable';
}

/**
 * Extract a numeric major/minor/patch triple from a version string.
 *
 * Accepts an optional leading `v`-free semantic version prefix and ignores any
 * suffix after the third component. Non-strings and non-matching values produce
 * `null`.
 *
 * @param {unknown} value - Candidate version string.
 * @returns {number[]|null} Three numeric components, or `null` if unparsable.
 * @private
 */
function parseVersion(value) {
  const match = typeof value === 'string' ? /^(\d+)\.(\d+)\.(\d+)/.exec(value) : null;
  return match ? match.slice(1).map(Number) : null;
}

/**
 * Compare a version string against a minimum semantic version.
 *
 * Missing or unparsable values on either side compare as false, so an unknown
 * Strudel version never unlocks version-gated features.
 *
 * @param {unknown} value - Version to test.
 * @param {string} minimum - Inclusive lower bound.
 * @returns {boolean} True only when both parse and `value` is at least
 *   `minimum`.
 * @see parseVersion
 * @private
 */
function versionAtLeast(value, minimum) {
  const actual = parseVersion(value);
  const required = parseVersion(minimum);
  if (!actual || !required) {
    return false;
  }
  for (let index = 0; index < required.length; index += 1) {
    if (actual[index] !== required[index]) {
      return actual[index] > required[index];
    }
  }
  return true;
}

/**
 * Create the stateful request dispatcher for one helper process.
 *
 * The dispatcher starts with no engine and no completed handshake. It owns
 * metrics, IO configuration, an event log, and lazily created visual, export,
 * OSC and MIDI controllers. Control requests are serialised through a promise
 * chain; evaluation requests are coalesced so only the newest in-flight
 * request produces a result. Visual frames are timed through metrics and all
 * emitted envelopes pass through the event log before reaching the sink.
 *
 * @param {DispatcherOptions} [options={}] - Dispatcher configuration and test
 *   seams: `emit` sinks envelopes, `io` seeds configuration, `eventLog` shares a
 *   history, factories replace real collaborators, and package/version seams
 *   override detection.
 * @returns {DispatcherHandle} Handle with `dispatch()`, `close()`, and `state`,
 *   `consent` and `metrics` getters.
 */
export function createDispatcher(options = {}) {
  const session = options.session || 'default';
  const metrics = createMetrics();
  let io = normalizeIo(options.io);
  const eventLog = options.eventLog || createEventLog({ max_entries: options.event_log_max_entries });
  const rawEmit = options.emit || (() => {});
  /**
   * Record an envelope in the event log and forward it to the raw sink.
   *
   * Visual frame events are additionally timed and recorded in metrics; the
   * timing is finalised even when the sink throws, which then propagates. A
   * started Hydra stream also produces a bounded local-path `visual_image`
   * event for each frame. Bridge failures are logged and never suppress the
   * original frame.
   *
   * @param {object} envelope - Protocol envelope to deliver.
   * @returns {void} No value.
   * @private
   */
  const emit = (envelope) => {
    const record = /** @type {Record<string, unknown>} */ (/** @type {unknown} */ (envelope));
    eventLog.record(record);
    const frameEvent = record && typeof record.event === 'string'
      && (record.event === 'visual_frame' || record.event === 'frame');
    const started = frameEvent ? metrics.now() : 0;
    try {
      rawEmit(envelope);
    } finally {
      if (frameEvent) {
        metrics.recordEvent('dispatched', /** @type {string} */ (record.event), metrics.now() - started);
      }
    }
    const params = /** @type {Record<string, unknown>} */ (record.params || {});
    if (record.event === 'visual_frame' && params.source === 'hydra') {
      try {
        emitVisualImage(emit, params, { session, dir: options.visual_image_dir });
      } catch (error) {
        const detail = error instanceof Error ? error.message : String(error);
        emitLog(emit, session, 'warn', `Hydra visual_image bridge failed: ${detail}`,
          { code: 'visual_image_bridge_failed' });
      }
    }
  };

  let state = 'absent';
  let connectedState = 'disconnected';
  let helloDone = false;
  let consentGranted = false;
  /** Explicit per-session permission for hidden-page getUserMedia audio capture. */
  let captureConsentGranted = false;
  /** @type {SessionBrowser|null} */
  let browser = null;
  /** @type {SessionPage|null} */
  let page = null;
  /** @type {SessionEngine|null} */
  let engine = null;
  /** @type {Callable|null} */
  let detachPageEvents = null;
  /** @type {Promise<object>} */
  let controlChain = /** @type {Promise<object>} */ (/** @type {unknown} */ (Promise.resolve()));
  /** @type {EvalEntry|null} */
  let evaluating = null;
  /** @type {EvalEntry|null} */
  let pendingEval = null;
  /** @type {SessionVisual|null} */
  let visual = null;
  /** @type {SessionExporter|null} */
  let exporter = null;
  /** @type {SessionOsc|null} */
  let osc = null;
  /** @type {SessionMidi|null} */
  let midi = null;
  /** @type {Record<string, unknown>} */
  let audioConfig = {};
  /** @type {AudioGate} */
  let audioGate = { applied: {}, ignored: [] };
  /** @type {Record<string, string>} */
  let reportedStrudelPackages = {};
  let cancelEpoch = 0;

  /**
   * Emit a session-scoped log event through the shared log helper.
   *
   * @param {string} level - Severity label.
   * @param {string} message - Human-readable text.
   * @param {unknown} [data=null] - Optional structured detail.
   * @returns {void} No value.
   * @private
   */
  const log = (level, message, data = null) => emitLog(emit, session, level, message, data);

  /**
   * Lazily create the visual controller, wiring it to the current engine.
   *
   * Capture and pattern hooks resolve the engine at call time so a later
   * reconnect is observed without recreating the controller. Capture warnings
   * are recorded in frame metrics and emitted as log events.
   *
   * @returns {SessionVisual} The shared visual controller.
   * @see createVisualController
   * @private
   */
  function requireVisual() {
    if (visual) {
      return visual;
    }
    visual = /** @type {SessionVisual} */ (/** @type {unknown} */ (createVisualController({
      emit,
      session,
      /**
       * @param {string} source - Visual source name.
       * @param {string} view - Requested view name.
       * @param {object} visualOptions - Capture size caps.
       * @returns {Promise<unknown>} Raw capture result from the engine.
       */
      captureFrame: async (source, view, visualOptions) => {
        const activeEngine = requireEngine();
        if (typeof activeEngine.captureFrame !== 'function') {
          throw new ProtocolError('method_not_found', 'Engine does not implement captureFrame.', false);
        }
        return activeEngine.captureFrame(source, view, visualOptions);
      },
      /**
       * @param {string} source - Visual source name.
       * @param {string} view - Requested view name.
       * @param {object} visualOptions - Capture size caps.
       * @returns {Promise<unknown>} Raw event batch from the engine.
       */
      patternSource: async (source, view, visualOptions) => {
        const activeEngine = requireEngine();
        if (typeof activeEngine.patternEvents !== 'function') {
          throw new ProtocolError('method_not_found', 'Engine does not implement patternEvents.', false);
        }
        return activeEngine.patternEvents(source, view, visualOptions);
      },
      /**
       * @param {{code: string, message: string}} data - Capture warning.
       * @returns {void} No value; the warning is recorded and logged.
       */
      onWarning: (data) => {
        metrics.recordFrame(data.code === 'frame_oversize' ? 'oversize' : 'invalid', 0);
        log('warn', data.message, { code: data.code });
      },
    })));
    return visual;
  }

  /**
   * Lazily create the export controller from the current IO configuration.
   *
   * @returns {SessionExporter} The shared exporter, rebuilt by applyIo() when IO
   *   changes.
   * @private
   */
  function requireExporter() {
    if (!exporter) {
      exporter = /** @type {SessionExporter} */ (/** @type {unknown} */ (
        createExporter({ io, eventLog })));
    }
    return exporter;
  }

  /**
   * Lazily create the OSC controller with the configured peer seam.
   *
   * @returns {SessionOsc} The shared OSC controller.
   * @private
   */
  function requireOsc() {
    if (!osc) {
      osc = /** @type {SessionOsc} */ (/** @type {unknown} */ (createOscController({
        io,
        oscPeer: options.oscPeer,
        oscPeerFactory: options.oscPeerFactory,
        /** @param {string} message @returns {void} */
        onPeerError: (message) =>
          emitLog(emit, session, 'warn', message, { code: 'osc_connection_failed' }),
      })));
    }
    return osc;
  }

  /**
   * Lazily create the MIDI controller bound to the current engine.
   *
   * @returns {SessionMidi} The shared MIDI controller.
   * @private
   */
  function requireMidi() {
    if (!midi) {
      midi = /** @type {SessionMidi} */ (/** @type {unknown} */ (
        createMidiController({ io, midiPeer: options.midiPeer, engine: engine || undefined })));
    }
    return midi;
  }

  /**
   * Apply a new IO configuration when the request supplies one.
   *
   * Existing OSC and MIDI peers are closed and reset, the exporter is discarded
   * so it picks up the new settings, and other state is left untouched. A
   * request without an `io` object is a no-op. Invalid OSC values still raise
   * through normalizeIo().
   *
   * @param {{io?: unknown}} [params={}] - Request parameters possibly
   *   containing `io`.
   * @returns {void} No value; IO state is mutated as a side effect.
   * @throws {ProtocolError} With `invalid_params` for an invalid OSC host/port.
   * @private
   */
  function applyIo(params = {}) {
    if (!isObject(params.io)) {
      return;
    }
    const next = normalizeIo(params.io, io);
    if (osc) {
      osc.close();
      osc = null;
    }
    if (midi) {
      midi.close();
      midi = null;
    }
    exporter = null;
    io = next;
  }

  /**
   * Validate and translate Lua-facing audio knobs for the loaded Strudel.
   *
   * Each AUDIO_KNOBS entry is validated only when `@strudel/web` is new enough;
   * otherwise its name is recorded as ignored. `max_polyphony` must be a
   * positive integer, boolean knobs must be booleans, and the device name must
   * be `false` or a non-empty string. Unsupported versions do not validate
   * values. No audio is started here.
   *
   * @param {EngineParams} [params={}] - Request parameters containing an
   *   `engine` object with Lua-named knobs.
   * @returns {{applied: Record<string, unknown>, ignored: string[]}} CamelCase knobs ready to
   *   send and names skipped for version reasons.
   * @throws {ProtocolError} With `invalid_params` when a supported knob is
   *   malformed.
   * @private
   */
  function normalizeAudio(params = {}) {
    const requested = isObject(params.engine)
      ? /** @type {Record<string, unknown>} */ (params.engine) : {};
    const supported = versionAtLeast(
      reportedStrudelPackages['@strudel/web'],
      AUDIO_KNOB_MIN_WEB_VERSION,
    );
    /** @type {Record<string, unknown>} */
    const applied = {};
    /** @type {string[]} */
    const ignored = [];

    for (const [luaName, camelName] of Object.entries(AUDIO_KNOBS)) {
      const value = requested[luaName];
      if (value === undefined) {
        continue;
      }
      if (!supported) {
        ignored.push(luaName);
        continue;
      }
      if (camelName === 'maxPolyphony'
        && (typeof value !== 'number' || !Number.isInteger(value) || value < 1)) {
        throw new ProtocolError('invalid_params', 'engine.max_polyphony must be a positive integer.', false);
      }
      if ((camelName === 'multiChannelOrbits' || camelName === 'disableWorklets')
        && typeof value !== 'boolean') {
        throw new ProtocolError('invalid_params', `engine.${luaName} must be a boolean.`, false);
      }
      if (camelName === 'audioDeviceName'
        && value !== false
        && (typeof value !== 'string' || value.length === 0)) {
        throw new ProtocolError('invalid_params', 'engine.audio_device_name must be false or a non-empty string.', false);
      }
      applied[camelName] = value;
    }

    return { applied, ignored };
  }

  /**
   * Merge or replace stored audio configuration and record gate decisions.
   *
   * Ignored knobs raise a warning log event carrying the detected Strudel Web
   * version. The returned gate snapshot describes only the latest request;
   * `audioConfig` accumulates across calls unless `replace` is set.
   *
   * @param {EngineParams} [params={}] - Request parameters containing audio
   *   knobs.
   * @param {boolean} [replace=false] - Replace rather than merge the stored
   *   configuration.
   * @returns {AudioGate} Latest audio gate snapshot.
   * @throws {ProtocolError} With `invalid_params` when a supported knob is
   *   malformed.
   * @private
   */
  function recordAudioConfig(params = {}, replace = false) {
    const normalized = normalizeAudio(params);
    audioConfig = replace ? normalized.applied : { ...audioConfig, ...normalized.applied };
    audioGate = { applied: { ...normalized.applied }, ignored: [...normalized.ignored] };
    if (normalized.ignored.length > 0) {
      log('warn', 'audio knobs ignored for an unsupported Strudel version', {
        code: 'audio_knobs_ignored',
        strudel_web_version: reportedStrudelPackages['@strudel/web'] || 'unavailable',
        knobs: normalized.ignored,
      });
    }
    return audioGate;
  }

  /**
   * Determine the Strudel package versions reported at hello time.
   *
   * An explicit `options.strudelPackages` map wins and is shallow-copied;
   * otherwise packageVersion() probes vendored then installed metadata for
   * `@strudel/web`, `@strudel/repl` and `@strudel/draw`. These versions gate
   * audio knobs and appear in the hello result.
   *
   * @returns {Promise<Record<string, string>>} Map of package names to version
   *   strings.
   * @private
   */
  async function resolveStrudelPackages() {
    if (isObject(options.strudelPackages)) {
      return /** @type {Record<string, string>} */ ({ ...options.strudelPackages });
    }
    return {
      '@strudel/web': await packageVersion([
        'public/vendor/@strudel/web/package.json',
        'node_modules/@strudel/web/package.json',
      ]),
      '@strudel/repl': await packageVersion([
        'public/vendor/@strudel/repl/package.json',
        'node_modules/@strudel/repl/package.json',
      ]),
      '@strudel/draw': await packageVersion([
        'public/vendor/@strudel/draw/package.json',
        'node_modules/@strudel/draw/package.json',
      ]),
    };
  }

  /**
   * Compute the enabled subset of IO capabilities from current config.
   *
   * @returns {object} `{ export: string[], osc: boolean, midi: boolean }`
   *   reflecting only explicitly enabled features.
   * @private
   */
  function ioCapabilities() {
    const exportConfig = /** @type {Record<string, unknown>} */ (io.export);
    const oscConfig = io.osc;
    const midiConfig = io.midi;
    return {
      export: EXPORT_KINDS.filter((kind) => exportConfig[kind] === true),
      osc: oscConfig.enable === true,
      midi: midiConfig.enable === true,
    };
  }

  /**
   * Update the dispatcher's state and emit a `status` event.
   *
   * The provider is always `headless` and the event carries the session and
   * any extra fields supplied by the caller.
   *
   * @param {string} nextState - New state value to store and report.
   * @param {object} [extra={}] - Additional event fields.
   * @returns {void} No value; state and emitted event are side effects.
   * @private
   */
  function emitStatus(nextState, extra = {}) {
    state = nextState;
    emit(event('status', { state, provider: 'headless', session, ...extra }));
  }

  /**
   * Build the option object passed to engine and browser factories.
   *
   * Dispatcher-level options are overlaid with the request's `engine` object,
   * then a copy of the current audio configuration is attached. Existing
   * options are not mutated.
   *
   * @param {EngineParams} [params={}] - Request parameters containing `engine`.
   * @returns {Record<string, unknown>} Resolved factory options.
   * @private
   */
  function engineOptions(params = {}) {
    const requested = isObject(params.engine)
      ? /** @type {Record<string, unknown>} */ (params.engine) : {};
    return { ...options, ...requested, audio: { ...audioConfig } };
  }

  /**
   * Perform the hello handshake and build its result payload.
   *
   * Applies IO, resolves Strudel package versions, records audio configuration
   * in replace mode, and resolves a Chromium version from the live browser, an
   * injected resolver, or binary probing. The result reports helper and
   * protocol versions, capabilities and the current audio gate.
   *
   * @param {{io?: unknown, engine?: Record<string, unknown>}} [params={}] -
   *   Hello request parameters.
   * @returns {Promise<object>} Handshake result describing versions,
   *   capabilities and audio gating.
   * @throws {ProtocolError} With `invalid_params` when supplied IO is invalid.
   * @private
   */
  async function helloResult(params = {}) {
    applyIo(params);
    reportedStrudelPackages = await resolveStrudelPackages();
    recordAudioConfig(params, true);
    const resolved = engineOptions(params);
    const resolver = resolved.chromiumVersionResolver || options.chromiumVersionResolver;
    let chromiumVersion = 'unknown';
    if (browser && typeof browser.version === 'function') {
      chromiumVersion = await browser.version();
    } else if (typeof resolver === 'function') {
      chromiumVersion = await resolver(resolved);
    } else {
      chromiumVersion = await resolveChromiumVersion(resolved);
    }

    return {
      helper_version: await packageVersion('package.json'),
      protocol_version: VERSION,
      strudel_packages: { ...reportedStrudelPackages },
      chromium_version: chromiumVersion,
      capabilities: { ...CAPABILITIES, visual: visualCapabilities(), ...ioCapabilities() },
      audio: { ...audioGate },
    };
  }

  /**
   * Attach page event bridges and retain the detach function for teardown.
   *
   * @param {{on?: Callable, off?: Callable, exposeFunction?: Callable,
   *   addInitScript?: Callable, removeExposedFunction?: Callable}} page -
   *   Playwright page to observe.
   * @returns {Promise<void>} Resolves once listeners and bindings are ready.
   * @private
   */
  async function attachPage(page) {
    detachPageEvents = await attachPageEvents(page, emit, session);
  }

  /**
   * Return the existing engine or create browser, page and engine lazily.
   *
   * An injected `engineFactory` bypasses browser creation entirely; otherwise a
   * browser (or injected `browserFactory`) is launched with attachPage as an
   * `onPage` hook, page events are attached if the factory did not do so, and a
   * createEngine() handle is produced. Audio configuration is applied after a
   * factory-supplied engine is created.
   *
   * @param {EngineParams} [params={}] - Connect parameters used to resolve
   *   options.
   * @returns {Promise<SessionEngine>} The active engine handle.
   * @throws {ProtocolError} If browser or engine creation fails.
   * @private
   */
  async function ensureEngine(params = {}) {
    if (engine) {
      return engine;
    }

    const resolved = engineOptions(params);
    if (options.engineFactory) {
      engine = /** @type {SessionEngine} */ (/** @type {unknown} */ (
        await options.engineFactory(resolved, { session })));
      await applyAudioConfig();
      return engine;
    }

    browser = /** @type {SessionBrowser} */ (/** @type {unknown} */ (await (options.browserFactory
      ? options.browserFactory({ ...resolved, onPage: attachPage })
      : createBrowser({ ...resolved, onPage: attachPage }))));
    page = browser.page;
    if (!detachPageEvents) {
      await attachPage(page);
    }
    engine = /** @type {SessionEngine} */ (/** @type {unknown} */ (
      createEngine(page, { session })));
    return engine;
  }

  /**
   * Enforce that the hello handshake completed before any other request.
   *
   * @returns {void} Resolves when the handshake is done.
   * @throws {ProtocolError} With non-retryable `hello_required` otherwise.
   * @private
   */
  function requireHello() {
    if (!helloDone) {
      throw new ProtocolError('hello_required', 'The first request must be hello.', false);
    }
  }

  /**
   * Return the active engine, or fail with a retryable connection error.
   *
   * @returns {SessionEngine} The active engine handle.
   * @throws {ProtocolError} With retryable `engine_not_connected` when no
   *   engine exists yet.
   * @private
   */
  function requireEngine() {
    if (!engine) {
      throw new ProtocolError('engine_not_connected', 'Connect to the hidden engine first.', true);
    }
    return engine;
  }

  /**
   * Push accumulated audio configuration to the engine, if supported.
   *
   * No-op when there is no engine, no configuration, or no configureAudio()
   * method. Does not start audio.
   *
   * @returns {Promise<void>} Resolves after configuration is applied or skipped.
   * @private
   */
  async function applyAudioConfig() {
    const effective = { ...audioConfig };
    if (!captureConsentGranted || typeof effective.audioDeviceName !== 'string'
      || effective.audioDeviceName.length === 0) {
      effective.audioDeviceName = undefined;
    }
    if (engine && Object.keys(audioConfig).length > 0 && typeof engine.configureAudio === 'function') {
      await engine.configureAudio(effective);
    }
  }

  /**
   * Invalidate in-flight evaluations and immediately settle any pending one.
   *
   * Control operations that change transport state call this so a stale
   * evaluation cannot land after a stop, disconnect or quit.
   *
   * @returns {void} No value; the cancellation epoch is mutated as a side effect.
   * @private
   */
  function bumpCancelEpoch() {
    cancelEpoch += 1;
    cancelPendingEvaluate();
  }

  /**
   * Build the canonical no-op result for a cancelled or superseded evaluation.
   *
   * @returns {object} Result marked `ok: true` and `skipped: true` with reason
   *   `control_cancelled` and zero latency.
   * @private
   */
  function skippedEvaluateResult() {
    return {
      ok: true,
      eval_error: null,
      latency_ms: 0,
      skipped: true,
      reason: 'control_cancelled',
    };
  }

  /**
   * Dispatch a non-evaluation request and return its result payload.
   *
   * The hello method is the only one allowed before the handshake. Consent,
   * connect, disconnect, transport control, status, logs, visual, export, OSC
   * and MIDI methods are handled here; `evaluate` is explicitly rejected so it
   * cannot bypass the coalescing path. Unknown methods raise `method_not_found`.
   * Transport-changing operations bump the cancellation epoch and emit status
   * events as side effects.
   *
   * @param {RequestEnvelope} request - Validated request envelope; `method`
   *   selects the branch and `params` holds its parameters.
   * @returns {Promise<object>} Result payload to place in a success envelope.
   * @throws {ProtocolError} For handshake, validation, consent, method and
   *   transport errors raised by the selected branch.
   * @private
   */
  async function handle(request) {
    const method = request.method;
    const params = isRequest(request) && request.params && typeof request.params === 'object'
      ? /** @type {Record<string, unknown>} */ (request.params)
      : /** @type {Record<string, unknown>} */ ({});

    if (method === 'hello') {
      const result = await helloResult(params);
      helloDone = true;
      connectedState = 'ready';
      emitStatus('ready', { handshake: true });
      return result;
    }

    requireHello();

    if (method === 'consent') {
      consentGranted = params.autoplay === true;
      if (consentGranted && engine && typeof engine.initAudio === 'function') {
        try {
          await engine.initAudio();
        } catch (error) {
          const message = error instanceof Error ? error.message : String(error);
          log('warn', 'audio_init_failed', { message });
        }
      }
      emitStatus(state, { consent: consentGranted ? 'granted' : 'not granted' });
      return { granted: consentGranted, scope: 'session' };
    }

    if (method === 'connect') {
      applyIo(params);
      recordAudioConfig(params);
      const activeEngine = await ensureEngine(params);
      await applyAudioConfig();
      if (typeof activeEngine.attach === 'function') {
        await activeEngine.attach();
      }
      if (visual) {
        visual.resume();
      }
      connectedState = 'ready';
      emitStatus('ready');
      return { state: 'ready', provider: 'headless', engine: 'hidden' };
    }

    if (method === 'disconnect') {
      bumpCancelEpoch();
      if (visual) {
        visual.pause();
      }
      if (engine && typeof engine.detach === 'function') {
        engine.detach();
      }
      connectedState = 'disconnected';
      emitStatus('disconnected');
      return { state: 'disconnected' };
    }

    if (method === 'evaluate') {
      throw new ProtocolError('internal_error', 'evaluate is handled by the coalescing path.', false);
    }

    if (method === 'status') {
      let rawStatus = null;
      if (engine && typeof engine.status === 'function') {
        try {
          rawStatus = await engine.status();
        } catch (error) {
          rawStatus = null;
          log('warn', 'engine status probe failed', {
            code: 'status_probe_failed',
            message: error instanceof Error ? error.message : String(error),
          });
        }
      }
      return {
        state,
        provider: 'headless',
        session,
        engine: engine ? 'hidden' : 'absent',
        consent: consentGranted ? 'granted' : 'not granted',
        audio_capture: captureConsentGranted ? 'granted' : 'not granted',
        clock: normalizeClock(rawStatus),
        visual: {
          streams: visual
            ? /** @type {{streams: unknown[]}} */ (visual.status()).streams : [],
          applied: visual ? visual.getConfig()
            : /** @type {{applied: object}} */ (visualCapabilities()).applied,
        },
        audio: { ...audioConfig },
        io: { ...ioCapabilities() },
      };
    }

    if (method === 'logs') {
      const entries = await requireEngine().logs();
      return { entries: Array.isArray(entries) ? entries : [] };
    }

    if (method === 'stop' || method === 'pause' || method === 'hush') {
      bumpCancelEpoch();
      const control = /** @type {Record<string, Callable>} */ (
        /** @type {unknown} */ (requireEngine()));
      await control[method]();
      return {};
    }

    if (method === 'tempo') {
      const bpm = params.bpm;
      if (typeof bpm !== 'number' || !Number.isFinite(bpm) || bpm <= 0) {
        throw new ProtocolError('invalid_params', 'tempo requires a positive bpm.', false);
      }
      await requireEngine().tempo(bpm);
      return {};
    }

    if (method === 'mute') {
      if (typeof params.state !== 'boolean') {
        throw new ProtocolError('invalid_params', 'mute requires a boolean state.', false);
      }
      await requireEngine().mute(params.state);
      return {};
    }

    if (method === 'audio.capture_consent') {
      requireHello();
      if (typeof params.grant !== 'boolean') {
        throw new ProtocolError('invalid_params',
          'audio.capture_consent requires a boolean grant.', false);
      }
      captureConsentGranted = params.grant;
      await applyAudioConfig();
      emitStatus(state, { audio_capture: captureConsentGranted ? 'granted' : 'not granted' });
      return { granted: captureConsentGranted, scope: 'session' };
    }

    if (method === 'audio.devices') {
      requireHello();
      if (!captureConsentGranted) {
        throw new ProtocolError('audio_capture_consent_required',
          'Explicit capture consent is required before enumerating hidden audio devices.', true);
      }
      const active = /** @type {SessionEngine} */ (requireEngine());
      if (typeof active.getAudioDevices !== 'function') {
        throw new ProtocolError('provider_method_unavailable',
          'The active engine does not support audio.devices.', false);
      }
      const result = /** @type {{ok?: boolean, devices?: unknown[], code?: string, message?: string}} */ (
        /** @type {unknown} */ (await active.getAudioDevices()));
      if (!result || result.ok !== true) {
        throw new ProtocolError(result?.code || 'audio_devices_failed',
          result?.message || 'Hidden audio device enumeration failed.', false);
      }
      return { devices: Array.isArray(result.devices) ? result.devices : [] };
    }

    if (method === 'slider.set') {
      requireHello();
      const id = params.id;
      const value = params.value;
      if (typeof id !== 'string' || !/^slider_buf_\d{1,9}$/.test(id)) {
        throw new ProtocolError('invalid_params', 'slider.set requires a valid slider id.', false);
      }
      if (typeof value !== 'number' || !Number.isFinite(value)) {
        throw new ProtocolError('invalid_params', 'slider.set requires a finite numeric value.', false);
      }
      const engine = requireEngine();
      if (typeof engine.setSlider !== 'function') {
        throw new ProtocolError('provider_method_unavailable',
          'The active engine does not support slider.set.', false);
      }
      const result = /** @type {{ok?: boolean}} */ (
        /** @type {unknown} */ (await engine.setSlider(id, value)));
      if (!result || result.ok !== true) {
        throw new ProtocolError('slider_not_found',
          `slider ${id} is not registered in the active pattern.`, false);
      }
      return { ok: true, id, value };
    }

    if (method === 'quit') {
      bumpCancelEpoch();
      await closeInternal();
      return { state: 'absent' };
    }

    if (method === 'configure_visual') {
      return requireVisual().configure(params);
    }

    if (method === 'start_visual') {
      return requireVisual().start(params);
    }

    if (method === 'stop_visual') {
      return requireVisual().stop(params);
    }

    if (method === 'visual.visibility' || method === 'visual_visibility') {
      return requireVisual().visibility(params);
    }

    if (method === 'visual_status') {
      return requireVisual().status();
    }

    if (method === 'visual.snapshot') {
      // Reuse export.png's enable gate and symlink-aware path confinement;
      // visual.snapshot writes a file and must obey the same boundary.
      return requireExporter().png(params, { visual: requireVisual() });
    }

    if (method === 'export.wav') {
      return requireExporter().wav(params, {
        engine,
        session,
        audio: audioConfig,
        consent: consentGranted,
      });
    }

    if (method === 'export.png') {
      return requireExporter().png(params, { visual: requireVisual() });
    }

    if (method === 'export.events') {
      return requireExporter().events(params);
    }

    if (method === 'audio.preview') {
      if (!consentGranted) {
        throw new ProtocolError(
          'autoplay_consent_required',
          'Explicit autoplay consent is required to preview audio.',
          true,
        );
      }
      const target = resolveExportPath(
        /** @type {string|undefined} */ (params.path), 'pattern.wav', io.export.dir);
      if (!target.toLowerCase().endsWith('.wav')) {
        throw new ProtocolError('invalid_params', 'audio.preview requires a .wav file.', false);
      }
      const engine = requireEngine();
      if (typeof engine.playAudioPreview !== 'function') {
        throw new ProtocolError('method_not_found', 'The engine does not implement playAudioPreview.', false);
      }
      const bytes = await readFile(target);
      if (bytes.length > 16 * 1024 * 1024 || bytes.length < 44
        || bytes.subarray(0, 4).toString('ascii') !== 'RIFF'
        || bytes.subarray(8, 12).toString('ascii') !== 'WAVE') {
        throw new ProtocolError('invalid_export', 'audio.preview requires a bounded valid WAV file.', false);
      }
      const result = await engine.playAudioPreview({
        data: bytes.toString('base64'), mime: 'audio/wav',
      });
      return { path: target, bytes: bytes.length, ...(result || {}) };
    }

    if (method === 'osc.configure') {
      return requireOsc().configure(params);
    }

    if (method === 'midi.configure') {
      return requireMidi().configure(params);
    }

    throw new ProtocolError('method_not_found', `Unknown method: ${method}`, false);
  }

  /**
   * Execute one evaluation request with consent and cancellation checks.
   *
   * Requires string code and an explicit integer `meta.bufnr`. Autostart is
   * refused without a prior consent grant. A yielded tick after recording the
   * trigger lets control operations cancel before the mirror is invoked; the
   * cancellation epoch is checked again after evaluation and on failure.
   * Outcomes are recorded in metrics and status events are emitted around the
   * call. Mirror evaluation errors become retryable-safe `eval_error` events.
   *
   * @param {RequestEnvelope} request - Evaluation request envelope; `params`
   *   must contain string `code` and optional `meta` with an integer `bufnr`
   *   and optional `autostart`.
   * @returns {Promise<object>} `{ ok, eval_error, latency_ms, skipped }` result;
   *   `skipped` is true for cancelled requests.
   * @throws {ProtocolError} With `hello_required`, `invalid_params`,
   *   `autoplay_consent_required`, `engine_not_connected` or `eval_error`.
   * @private
   */
  async function handleEvaluate(request) {
    requireHello();
    const params = request.params && typeof request.params === 'object' ? request.params : {};
    const meta = isObject(params.meta)
      ? /** @type {Record<string, unknown>} */ (params.meta) : {};

    if (typeof params.code !== 'string') {
      throw new ProtocolError('invalid_params', 'evaluate requires string code.', false);
    }
    if (!Number.isInteger(meta.bufnr)) {
      throw new ProtocolError('invalid_params', 'evaluate requires an explicit meta.bufnr.', false);
    }
    if (typeof meta.autostart !== 'boolean') {
      throw new ProtocolError('invalid_params', 'evaluate requires an explicit boolean meta.autostart.', false);
    }
    if (meta.autostart === true && !consentGranted) {
      throw new ProtocolError(
        'autoplay_consent_required',
        'Explicit autoplay consent is required before a user gesture.',
        true,
      );
    }

    const activeEngine = requireEngine();
    const epoch = cancelEpoch;
    metrics.recordEvalTrigger();
    await new Promise((resolve) => setImmediate(resolve));
    if (epoch !== cancelEpoch) {
      metrics.recordEval(0, 'cancelled');
      return skippedEvaluateResult();
    }

    const startedAt = metrics.now();
    emitStatus('evaluating');
    try {
      const result = /** @type {{latency_ms?: unknown}|null|undefined} */ (
        await activeEngine.evaluate(params.code, meta));
      const duration = metrics.now() - startedAt;
      if (epoch !== cancelEpoch) {
        metrics.recordEval(duration, 'cancelled');
        emitStatus(connectedState);
        return skippedEvaluateResult();
      }
      metrics.recordEval(duration, 'completed');
      emitStatus(connectedState);
      return {
        ok: true,
        eval_error: null,
        latency_ms: typeof result?.latency_ms === 'number' && Number.isFinite(result.latency_ms)
          ? result.latency_ms : 0,
        skipped: false,
      };
    } catch (error) {
      const duration = metrics.now() - startedAt;
      if (epoch !== cancelEpoch) {
        metrics.recordEval(duration, 'cancelled');
        emitStatus(connectedState);
        return skippedEvaluateResult();
      }
      metrics.recordEval(duration, 'failed');
      emitStatus(connectedState);
      const preflightCodes = new Set([
        'hello_required',
        'invalid_params',
        'autoplay_consent_required',
        'engine_not_connected',
      ]);
      const preflight = error instanceof ProtocolError && preflightCodes.has(error.code);
      if (error instanceof ProtocolError && error.code === 'eval_error') {
        emit(event('eval_error', { message: error.message, code: error.code, session }));
        throw error;
      }
      if (!preflight) {
        const message = error instanceof Error ? error.message : String(error);
        emit(event('eval_error', { message, code: 'eval_error', session }));
        throw new ProtocolError('eval_error', message, false);
      }
      throw error;
    }
  }

  /**
   * Emit and return a success envelope for a request id.
   *
   * @param {number} id - Identifier of the request being answered.
   * @param {object} result - Result payload.
   * @returns {object} The emitted success envelope.
   * @private
   */
  function emitResponse(id, result) {
    emit(success(id, result));
    return success(id, result);
  }

  /**
   * Settle the single queued evaluation with a skipped result.
   *
   * Clears the pending slot, emits and resolves the corresponding response, and
   * records cancellation metrics. Safe to call when nothing is pending.
   *
   * @returns {void} No value; pending evaluation state is mutated.
   * @private
   */
  function cancelPendingEvaluate() {
    if (!pendingEval) {
      return;
    }
    const entry = pendingEval;
    pendingEval = null;
    const response = emitResponse(entry.request.id, skippedEvaluateResult());
    entry.resolve(response);
    metrics.recordEvalTrigger();
    metrics.recordEval(0, 'cancelled');
  }

  /**
   * Build a failure envelope from any thrown value.
   *
   * Uses errorInfo() to recover a stable code, message and retryable hint, so
   * non-ProtocolError values also produce a well-formed failure.
   *
   * @param {number} id - Identifier of the request being answered.
   * @param {unknown} error - Caught error or other value.
   * @returns {object} Failure envelope.
   * @private
   */
  function makeFailure(id, error) {
    const info = errorInfo(error);
    return failure(id, info.code, info.message, info.retryable);
  }

  /**
   * Build and emit a failure envelope for a request id.
   *
   * @param {number} id - Identifier of the request being answered.
   * @param {unknown} error - Caught error or other value.
   * @returns {object} The emitted failure envelope.
   * @private
   */
  function emitFailure(id, error) {
    const response = makeFailure(id, error);
    emit(response);
    return response;
  }

  /**
   * Run one control request through handle() and emit its response.
   *
   * Both success and failure paths record an executed control metric; failures
   * are converted to envelopes rather than rethrown, so the promise always
   * resolves.
   *
   * @param {RequestEnvelope} request - Validated request envelope.
   * @returns {Promise<object>} Success or failure envelope.
   * @private
   */
  async function run(request) {
    try {
      const result = await handle(request);
      metrics.recordControl('executed', request.method);
      return emitResponse(request.id, result);
    } catch (error) {
      metrics.recordControl('executed', request.method);
      return emitFailure(request.id, error);
    }
  }

  /**
   * Execute an evaluation and convert its outcome to an envelope.
   *
   * Unlike run(), this does not emit the envelope; the coalescing layer decides
   * whether the result is still current before delivery. Transforming errors
   * here also keeps stale evaluations from raising unhandled rejections.
   *
   * @param {RequestEnvelope} request - Evaluation request envelope.
   * @returns {Promise<object>} Success or failure envelope.
   * @private
   */
  async function executeEvaluate(request) {
    try {
      return success(request.id, await handleEvaluate(request));
    } catch (error) {
      return makeFailure(request.id, error);
    }
  }

  /**
   * Mark an evaluation entry stale and settle it as superseded.
   *
   * Emits a retryable `eval_superseded` failure, resolves the entry's promise,
   * and records a superseded metric. Already-stale or missing entries are
   * ignored, so multiple coalescing passes cannot double-settle a request.
   *
   * @param {EvalEntry|null} entry - Evaluation entry to supersede.
   * @returns {void} No value; the entry is mutated as a side effect.
   * @private
   */
  function supersedeEvaluate(entry) {
    if (!entry || entry.stale) {
      return;
    }
    entry.stale = true;
    metrics.recordEval(0, 'superseded');
    const response = emitFailure(
      entry.request.id,
      new ProtocolError('eval_superseded', 'A newer evaluation superseded this request.', true),
    );
    entry.resolve(response);
  }

  /**
   * Begin an evaluation and return a promise for its eventual response.
   *
   * Creates a resolve handle and entry, records it as the active evaluation,
   * and launches executeEvaluate(). When it settles, a fresh response is
   * emitted only if the entry is not stale; the single pending request is then
   * started, if any. The active slot is cleared regardless of outcome.
   *
   * @param {RequestEnvelope} request - Evaluation request envelope.
   * @returns {Promise<object>} Promise resolving to the final envelope.
   * @private
   */
  function startEvaluate(request) {
    let resolveRequest = /** @type {Callable} */ (() => {});
    const promise = new Promise((resolve) => {
      resolveRequest = resolve;
    });
    /** @type {EvalEntry} */
    const entry = { request, resolve: resolveRequest, stale: false };
    evaluating = entry;

    executeEvaluate(request).then((response) => {
      if (!entry.stale) {
        emit(response);
        entry.resolve(response);
      }
      if (evaluating === entry) {
        evaluating = null;
      }
      if (pendingEval) {
        const next = pendingEval;
        pendingEval = null;
        coalesceEvaluate(next.request).then(next.resolve);
      }
    });
    return promise;
  }

  /**
   * Coalesce evaluations so only the newest request produces a result.
   *
   * With no active evaluation, starts one immediately. Otherwise the pending
   * request (if any) and the active evaluation are both superseded, and the new
   * request takes the pending slot, replacing any earlier queued request.
   *
   * @param {RequestEnvelope} request - Evaluation request envelope.
   * @returns {Promise<object>} Promise resolving to the eventual response.
   * @see startEvaluate
   * @private
   */
  function coalesceEvaluate(request) {
    if (!evaluating) {
      return startEvaluate(request);
    }

    supersedeEvaluate(pendingEval);
    pendingEval = null;
    supersedeEvaluate(evaluating);
    return new Promise((resolve) => {
      /** @type {EvalEntry} */
      pendingEval = { request, resolve, stale: false };
    });
  }

  /**
   * Validate and route one decoded request message.
   *
   * Version mismatches and malformed envelopes are turned into failure responses
   * without throwing. Evaluation requests go through the coalescing path; all
   * other methods are queued on a serial promise chain so state changes happen
   * in arrival order, regardless of individual completion time.
   *
   * @param {Record<string, unknown>} message - Decoded request message.
   * @returns {Promise<object>} Response envelope for this request.
   * @private
   */
  function dispatch(message) {
    let request;
    try {
      request = /** @type {RequestEnvelope} */ (assertVersion(message));
    } catch (error) {
      const id = /** @type {number} */ (message?.id ?? 0);
      return Promise.resolve(emitFailure(id, error));
    }

    metrics.recordEvent('received', request.method);
    if (request.method === 'evaluate') {
      return coalesceEvaluate(request);
    }

    metrics.recordControl('queued', request.method);
    /**
     * Continue the control chain with the prepared request.
     * @returns {Promise<object>} Result of running the request.
     */
    const next = () => run(request);
    controlChain = controlChain.then(next, next);
    return controlChain;
  }

  /**
   * Tear down all owned resources and reset session state.
   *
   * Closes visual, OSC, MIDI, page-event bridges, engine and browser handles in
   * order, tolerating missing optional methods. Afterwards the dispatcher is
   * back to `absent` / `disconnected` with no handshake, consent or engine.
   * Safe to call repeatedly.
   *
   * @returns {Promise<void>} Resolves once teardown completes.
   * @private
   */
  async function closeInternal() {
    if (visual) {
      await visual.close();
      visual = null;
    }
    if (osc) {
      osc.close();
      osc = null;
    }
    if (midi) {
      midi.close();
      midi = null;
    }
    if (detachPageEvents) {
      await detachPageEvents();
      detachPageEvents = null;
    }
    if (engine && typeof engine.close === 'function') {
      await engine.close();
    }
    if (browser && typeof browser.close === 'function') {
      await browser.close();
    }
    engine = null;
    page = null;
    browser = null;
    helloDone = false;
    consentGranted = false;
    captureConsentGranted = false;
    state = 'absent';
    connectedState = 'disconnected';
  }

  return {
    dispatch,
    /**
     * Tear down the dispatcher and all resources it created.
     *
     * @returns {Promise<void>} Resolves after closeInternal() completes.
     */
    async close() {
      await closeInternal();
    },
    /**
     * Current lifecycle state (`absent`, `ready`, `evaluating`, etc.).
     *
     * @returns {string} Current state value.
     */
    get state() {
      return state;
    },
    /**
     * Current autoplay consent status for this session.
     *
     * @returns {string} `'granted'` or `'not granted'`.
     */
    get consent() {
      return consentGranted ? 'granted' : 'not granted';
    },
    /**
     * Advisory, non-telemetry metrics snapshot.
     *
     * @returns {object} Snapshot produced by createMetrics().
     */
    get metrics() {
      return metrics.snapshot();
    },
  };
}

/**
 * Decode and route one newline-delimited stdin line.
 *
 * Malformed JSON is reported as a warning log rather than thrown; non-request
 * envelopes are ignored with a warning. Valid requests are handed to the
 * dispatcher, which emits the response through its own sink. This function is
 * exported primarily for deterministic tests of the stdio framing path.
 *
 * @param {string} line - One JSON line without its trailing newline.
 * @param {object} dispatcher - Dispatcher exposing `dispatch()`.
 * @param {Callable} [emit=()=>{}] - Warning/log sink for framing failures.
 * @returns {Promise<void>} Resolves once the request has been dispatched or
 *   the line has been rejected.
 * @see startStdio
 */
export async function handleLine(line, dispatcher, emit = () => {}) {
  if (typeof line === 'string' && line.length > MAX_STDIO_LINE_BYTES) {
    emitLog(emit, 'default', 'warn', 'dropped oversized helper stdin line',
      { code: 'line_too_large', bytes: line.length });
    return;
  }
  let message;
  try {
    message = decode(line);
  } catch (error) {
    const info = /** @type {{message?: string, code?: string}} */ (error);
    emitLog(emit, 'default', 'warn', info?.message ?? String(error), { code: info?.code });
    return;
  }

  if (!isRequest(message)) {
    emitLog(emit, 'default', 'warn', 'ignored non-request envelope');
    return;
  }

  const handle = /** @type {DispatcherHandle} */ (/** @type {unknown} */ (dispatcher));
  await handle.dispatch(/** @type {Record<string, unknown>} */ (/** @type {unknown} */ (message)));
}

/**
 * Start the newline-delimited JSON stdio loop and return its dispatcher.
 *
 * Reads stdin line by line, routes each through handleLine(), and writes
 * responses to stdout via serialize() unless an `emit` sink is supplied.
 * Per-line rejections are logged rather than terminating the process. When
 * stdin closes, the dispatcher is closed and the process exits with status 0.
 * Calling this module as the main entry point triggers this function.
 *
 * @param {{emit?: Callable}} [options={}] - Options forwarded to
 *   createDispatcher(); `emit` overrides the stdout envelope sink.
 * @returns {object} The dispatcher driving the loop.
 * @throws {Error} If readline cannot attach to stdin.
 * @see handleLine
 */
export function startStdio(options = {}) {
  const emit = options.emit || ((envelope) => {
    process.stdout.write(serialize(envelope));
  });
  const dispatcher = createDispatcher({ ...options, emit });
  const input = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });

  input.on('line', (line) => {
    handleLine(line, dispatcher, emit).catch((error) => {
      emitLog(emit, 'default', 'error', error?.message ?? String(error));
    });
  });

  input.on('close', () => {
    dispatcher.close()
      .catch((error) => {
        emitLog(emit, 'default', 'warn',
          `helper teardown failed: ${error instanceof Error ? error.message : String(error)}`,
          { code: 'helper_teardown_failed' });
      })
      .finally(() => process.exit(0));
  });

  return dispatcher;
}

const entry = process.argv[1] ? pathToFileURL(process.argv[1]).href : '';
if (entry === import.meta.url) {
  startStdio();
}
