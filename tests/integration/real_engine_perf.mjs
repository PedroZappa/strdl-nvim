#!/usr/bin/env node
/**
 * Real-engine frame-burst and heavy-evaluation performance verification.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_ENGINE=1`. It drives the
 * helper in-process against a real hidden/headless Chromium engine and is
 * NEVER part of `make check` or `make verify`. Evaluations use
 * `autostart: false`, so no audio consent is granted; metrics are read
 * directly from the dispatcher because no protocol method exposes them.
 * No visible window, network fetch, telemetry or composition data leaves the
 * machine.
 *
 * @module tests/integration.real_engine_perf
 */
// Opt-in real hidden-engine performance verification. This script is never
// called by tests/run.sh or make check/verify. It drives the helper in-process
// so advisory metrics can be read without adding a protocol method.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');


/**
 * Parameters carried by a `visual_frame` event.
 *
 * @typedef {object} DrawFrameParams
 * @property {string} data - Base64-encoded PNG payload.
 * @property {string} stream_id - Visual stream identifier.
 * @property {string} source - Visual source, such as `draw`.
 * @property {string} [view] - Visual view name.
 * @property {string} [window] - Visual URI of the stream.
 * @property {number} seq - Monotonic frame sequence number.
 * @property {number} width - Frame width in pixels.
 * @property {number} height - Frame height in pixels.
 * @property {number} bytes - Declared PNG byte count.
 */

/**
 * Draw-frame metadata captured from a `visual_frame` event.
 *
 * @typedef {object} DrawFrame
 * @property {string} stream_id - Visual stream identifier.
 * @property {string} source - Visual source, such as `draw`.
 * @property {string} [view] - Visual view name.
 * @property {string} [window] - Visual URI of the stream.
 * @property {number} seq - Monotonic frame sequence number.
 * @property {number} width - Frame width in pixels.
 * @property {number} height - Frame height in pixels.
 * @property {number} bytes - Measured PNG byte count.
 * @property {number} declared_bytes - Byte count declared by the helper.
 * @property {string} png_signature - First eight PNG bytes as hex.
 */

/**
 * Decoded helper envelope: request, response or event.
 *
 * @typedef {object} Envelope
 * @property {string} [version] - Protocol version on protocol messages.
 * @property {number} [id] - Request identifier.
 * @property {string} [method] - Request method name.
 * @property {string} [event] - Event name on event envelopes.
 * @property {object} [params] - Parameters carried by the envelope.
 * @property {boolean} [ok] - Success flag on response envelopes.
 * @property {Record<string, unknown>} [result] - Result payload on success.
 * @property {{code?: string, message?: string}} [error] - Error descriptor on failure.
 */

/** @typedef {Record<string, unknown>} Result */

/**
 * Advisory metrics snapshot exposed by the dispatcher.
 *
 * @typedef {object} MetricsSnapshot
 * @property {string} schema - Metrics schema identifier.
 * @property {boolean} advisory - True when metrics are advisory only.
 * @property {boolean} telemetry - Always false; no telemetry is collected.
 * @property {Record<string, Record<string, number>>} counters - Counter groups.
 * @property {Record<string, number>} samples - Capped sample counts.
 */

/**
 * Dispatcher handle returned by the helper.
 *
 * @typedef {object} DispatcherHandle
 * @property {(envelope: Envelope) => Promise<Envelope>} dispatch - Send one envelope.
 * @property {() => Promise<void>} close - Tear down the helper.
 * @property {string} [state] - Lifecycle state at read time.
 * @property {string} [consent] - Autoplay consent status at read time.
 * @property {MetricsSnapshot} metrics - Advisory metrics snapshot.
 */

/**
 * Visual image parameters emitted with a `visual_image` event.
 *
 * @typedef {object} VisualFrame
 * @property {string} path - Local PNG path for the captured frame.
 * @property {string} widget_type - Widget that produced the frame.
 * @property {string} widget_key - Key shared by frames of one widget call.
 * @property {string} source - Frame source, such as `canvas`.
 * @property {number} width - Rendered width in pixels.
 * @property {number} height - Rendered height in pixels.
 * @property {string} [__hash] - Short content hash attached by the test.
 * @property {string} [view] - Visual view name.
 * @property {string} [window] - Visual URI of the stream.
 */

/**
 * Hidden browser handle returned by createBrowser().
 *
 * @typedef {object} BrowserHandle
 * @property {object} page - Playwright page hosting Strudel.
 * @property {() => Promise<void>} close - Close the browser and its resources.
 */

/**
 * Strudel engine handle returned by createEngine().
 *
 * @typedef {object} EngineHandle
 * @property {(code: string, meta: Record<string, unknown>) => Promise<Result>} evaluate - Evaluate source.
 * @property {() => Promise<void>} close - Close the engine.
 */

/**
 * Number of real draw frames collected before the burst is considered complete.
 */
const FRAME_TARGET = 140;

/**
 * Pattern term counts used to escalate evaluation cost during the perf run.
 */
const EVAL_TERM_COUNTS = [32, 64, 96];

/**
 * Print a SKIP notice and terminate with success when a gate is unavailable.
 *
 * Opt-in checks must never fail a normal test run: when a required environment
 * variable, dependency, asset or browser is missing, the script exits with
 * status 0 after reporting why. Called during module setup, before any engine
 * is launched.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real engine performance verification is disabled; set STRDL_REAL_ENGINE=1');
}

const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}

const missingAssets = [
  'public/vendor/@strudel/web.js',
  'public/vendor/@strudel/repl.js',
  'public/vendor/@strudel/draw.js',
].filter((relative) => !fs.existsSync(path.join(HELPER_DIR, relative)));
if (missingAssets.length > 0) {
  skip(`bundled local Strudel assets are missing: ${missingAssets.join(', ')}`);
}

/**
 * Locate an executable on PATH.
 *
 * Splits PATH on the platform delimiter, skips empty entries and returns the
 * first candidate for which accessSync reports X_OK. Nothing is installed; a
 * missing binary yields null so the caller can skip the opt-in check.
 *
 * @param {string} name - Executable file name to look for.
 * @returns {string|null} Absolute path to the first executable, or null.
 */
function executableOnPath(name) {
  for (const directory of (process.env.PATH || '').split(path.delimiter)) {
    if (!directory) continue;
    const candidate = path.join(directory, name);
    try {
      fs.accessSync(candidate, fs.constants.X_OK);
      return candidate;
    } catch {
      // Keep looking.
    }
  }
  return null;
}

const chromium = process.env.CHROMIUM_PATH
  || ['chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable']
    .map(executableOnPath)
    .find(Boolean);
if (!chromium) {
  skip('no headless Chromium executable found; set CHROMIUM_PATH to a local browser');
}

/**
 * Compute a nearest-rank percentile of a sample set.
 *
 * Sorts a copy of the values ascending and picks the element at
 * `ceil(fraction * length) - 1`, clamped to the array bounds. An empty sample
 * yields 0. The caller's array is not mutated.
 *
 * @param {number[]} values - Sample values to rank.
 * @param {number} fraction - Rank fraction in the interval 0..1.
 * @returns {number} Selected sample value, or 0 for an empty sample.
 */
function percentile(values, fraction) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((left, right) => left - right);
  const index = Math.min(sorted.length - 1, Math.max(0, Math.ceil(fraction * sorted.length) - 1));
  return sorted[index];
}

/**
 * Poll a predicate until it succeeds or the timeout expires.
 *
 * The predicate is evaluated immediately and then on a short timer. On success
 * the promise resolves with no value; if the deadline passes it rejects with an
 * Error naming `label`. This waits for asynchronous helper events without
 * adding a protocol method.
 *
 * @param {Callable} predicate - Condition checked on each poll.
 * @param {string} label - Description used in the timeout error message.
 * @param {number} timeoutMs - Deadline in milliseconds from the first check.
 * @returns {Promise<void>} Resolves when the predicate becomes true.
 * @throws {Error} If the predicate is still false at the deadline.
 */
function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    /**
     * Poll once and reschedule until success or the deadline expires.
     *
     * @returns {void} No return value; settles the outer promise instead.
     */
    const check = () => {
      if (predicate()) {
        resolve();
        return;
      }
      if (Date.now() >= deadline) {
        reject(new Error(`timed out waiting for ${label}`));
        return;
      }
      setTimeout(check, 25);
    };
    check();
  });
}

/**
 * Build a stack pattern with a requested number of low-gain voices.
 *
 * Voice names cycle through bd/sd/hh/cp and each note is attenuated, so the
 * pattern grows evaluation cost without starting audible output.
 *
 * @param {number} terms - Number of voices to place in the stack.
 * @returns {string} Strudel source for the heavy pattern.
 */
function heavyCode(terms) {
  const names = ['bd', 'sd', 'hh', 'cp'];
  const voices = Array.from({ length: terms }, (_, index) => (
    `note("${names[index % names.length]}").gain(0.001)`
  ));
  return `stack(${voices.join(',')})`;
}

/**
 * Validate a helper response envelope and unwrap its result.
 *
 * Rejects envelopes that are missing or carry a version other than
 * `strdl/1`, then rejects any `ok: false` response by formatting its error code
 * and message. On success returns `result`, or an empty object when absent.
 *
 * @param {Envelope|null|undefined} response - Decoded response envelope from the helper.
 * @param {string} method - Method name used to prefix error messages.
 * @returns {Result} The response `result`, or an empty object when absent.
 * @throws {Error} On an unexpected version or an unsuccessful response.
 */
function expectOk(response, method) {
  if (!response || response.version !== 'strdl/1') {
    throw new Error(`${method}: unexpected envelope version`);
  }
  if (!response.ok) {
    const error = response.error || {};
    throw new Error(`${method}: ${error.code || 'unknown_error'}: ${error.message || 'no message'}`);
  }
  return response.result || {};
}

/**
 * Assert that advisory helper metrics keep their bounded, local contract.
 *
 * Checks the metrics schema, advisory/telemetry flags, the presence and finite
 * non-negative values of all counter groups and the 128-sample caps. Also
 * requires that enough frames and evaluations were counted and that event
 * samples reached the cap.
 *
 * @param {MetricsSnapshot} metrics - Dispatcher metrics snapshot to validate.
 * @param {number} frameCount - Number of visual frames observed by this run.
 * @param {number} evalCount - Number of evaluations sent by this run.
 * @returns {void} No return value; throws on the first violation.
 * @throws {Error} When any schema, bound or counter expectation fails.
 */
function assertBoundedMetrics(metrics, frameCount, evalCount) {
  if (metrics.schema !== 'strdl/metrics/1') {
    throw new Error(`metrics schema mismatch: ${metrics.schema}`);
  }
  if (metrics.advisory !== true || metrics.telemetry !== false) {
    throw new Error('metrics advisory/telemetry contract mismatch');
  }
  for (const group of ['eval', 'frame', 'events', 'controls']) {
    const counter = metrics.counters?.[group];
    if (!counter || typeof counter !== 'object') {
      throw new Error(`missing metrics counter group: ${group}`);
    }
    for (const value of Object.values(counter)) {
      if (!Number.isFinite(value) || value < 0) {
        throw new Error(`invalid ${group} counter value: ${value}`);
      }
    }
  }
  for (const group of ['eval', 'frame', 'events']) {
    const count = metrics.samples?.[group];
    if (!Number.isInteger(count) || count < 0 || count > 128) {
      throw new Error(`unbounded ${group} samples: ${count}`);
    }
  }
  if (metrics.counters.events.dispatched < frameCount) {
    throw new Error('visual_frame emissions were not counted by helper metrics');
  }
  if (metrics.counters.eval.completed < evalCount) {
    throw new Error('heavy evaluations were not counted by helper metrics');
  }
  if (metrics.samples.events !== 128) {
    throw new Error(`expected event samples to cap at 128, got ${metrics.samples.events}`);
  }
}

/**
 * Generic events, draw-frame metadata and eval-error messages from the helper.
 */
const events = [];
/** @type {DrawFrame[]} */ const frames = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect draw-frame metadata, eval errors and other helper events.
 *
 * Decodes base64 `visual_frame` payloads to capture byte counts and PNG
 * signature plus stream metadata. `eval_error` messages go to a dedicated
 * array; all remaining events are reduced to `{ event, state }` entries.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; module collectors are mutated in place.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_frame') {
    const params = /** @type {DrawFrameParams} */ (envelope.params || {});
    const decoded = Buffer.from(typeof params.data === 'string' ? params.data : '', 'base64');
    frames.push({
      stream_id: params.stream_id,
      source: params.source,
      seq: params.seq,
      width: params.width,
      height: params.height,
      bytes: decoded.length,
      declared_bytes: params.bytes,
      png_signature: decoded.subarray(0, 8).toString('hex'),
    });
    return;
  }
  if (envelope.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).message || 'eval_error'));
    return;
  }
  events.push({ event: envelope.event, state: /** @type {Record<string, unknown>} */ (envelope.params || {}).state });
}

/**
 * Send a protocol request with a monotonically increasing id.
 *
 * Wraps `request()` and the dispatcher so each verification step uses a unique
 * identifier and a `strdl/1` envelope. Requires `dispatcher` to have been
 * created by main() before the first call.
 *
 * @param {string} method - Non-empty protocol method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} Response envelope from the helper.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Run the real frame-burst and heavy-evaluation performance sequence.
 *
 * Starts a draw visual, escalates evaluation cost across EVAL_TERM_COUNTS,
 * collects FRAME_TARGET frames, checks strict sequence and PNG validity, stops
 * the visual and asserts bounded advisory metrics before quitting.
 *
 * @returns {Promise<void>} Resolves after the helper has been closed.
 * @throws {Error} When frame, latency or metric assertions fail.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium })));
  console.log(`INFO: real engine performance verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio autostart, network fetch, or telemetry');

  const hello = expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  expectOk(await dispatch('configure_visual', {
    fps: 20,
    pause_when_hidden: false,
    sources: {
      draw: { enabled: true, view: 'pianoroll', max_width: 160, max_height: 90 },
    },
  }), 'configure_visual');
  const started = expectOk(await dispatch('start_visual', {
    source: 'draw',
    view: 'pianoroll',
    window: 'strdl://visual/draw',
    fps: 20,
  }), 'start_visual');

  await waitFor(() => frames.length > 0, 'the first real draw frame', 30000);
  const framesBeforeEval = frames.length;

  const evalLatencies = [];
  const observedLatencies = [];
  for (const terms of EVAL_TERM_COUNTS) {
    const startedAt = Date.now();
    const evaluated = expectOk(await dispatch('evaluate', {
      code: heavyCode(terms),
      meta: {
        bufnr: 1,
        scope: 'buffer',
        autostart: false,
        should_hush: true,
        fragment_context: 'definitions',
        session: 'default',
      },
    }), 'evaluate');
    if (evaluated.ok !== true) {
      throw new Error(`evaluate did not report ok for ${terms} terms`);
    }
    observedLatencies.push(Date.now() - startedAt);
    evalLatencies.push(Number(evaluated.latency_ms) || 0);
  }
  if (evalErrors.length > 0) {
    throw new Error(`helper emitted eval_error: ${evalErrors.join(', ')}`);
  }
  // Draw frames are produced by the polling stream, not synchronously by the
  // evaluation burst, so wait briefly for at least one fresh frame.
  await waitFor(() => frames.length > framesBeforeEval,
    'a draw frame after the evaluation burst', 30000);

  await waitFor(() => frames.length >= FRAME_TARGET, `${FRAME_TARGET} real draw frames`, 90000);
  const streamId = started.stream_id;
  let previousSeq = 0;
  for (const frame of frames) {
    if (frame.stream_id !== streamId || frame.source !== 'draw') {
      throw new Error('unexpected visual_frame stream metadata');
    }
    if (!Number.isInteger(frame.seq) || frame.seq <= previousSeq) {
      throw new Error('visual_frame sequence is not strictly increasing');
    }
    previousSeq = frame.seq;
    if (frame.png_signature !== '89504e470d0a1a0a') {
      throw new Error('visual_frame payload is not a PNG');
    }
    if (frame.bytes !== frame.declared_bytes || frame.bytes <= 0) {
      throw new Error('visual_frame byte count does not match payload');
    }
  }

  const stopped = expectOk(await dispatch('stop_visual', { source: 'draw' }), 'stop_visual');
  if (stopped.stopped !== true) {
    throw new Error('draw visual did not stop');
  }

  const metrics = /** @type {DispatcherHandle} */ (dispatcher).metrics;
  assertBoundedMetrics(metrics, frames.length, EVAL_TERM_COUNTS.length);

  const byteCounts = frames.map((frame) => frame.bytes);
  const canvas = `${frames[0].width}x${frames[0].height}`;
  console.log(`INFO: handshake protocol=${hello.protocol_version} chromium=${hello.chromium_version}`);
  console.log(`INFO: frame_burst frames=${frames.length} seq=${frames[0].seq}..${frames[frames.length - 1].seq} canvas=${canvas} bytes_median=${percentile(byteCounts, 0.5)}`);
  console.log(`INFO: heavy_eval count=${EVAL_TERM_COUNTS.length} max_terms=${Math.max(...EVAL_TERM_COUNTS)} observed_ms_median=${percentile(observedLatencies, 0.5)} latency_ms_median=${percentile(evalLatencies, 0.5)}`);
  console.log(`INFO: helper_metrics events_dispatched=${metrics.counters.events.dispatched} eval_completed=${metrics.counters.eval.completed} samples.events=${metrics.samples.events} samples.eval=${metrics.samples.eval} telemetry=${metrics.telemetry}`);

  expectOk(await dispatch('quit', {}), 'quit');
  await /** @type {DispatcherHandle} */ (dispatcher).close();
  console.log('PASS: real frame burst, heavy evaluation, and bounded helper metrics verified');
}

main().catch(async (error) => {
  if (dispatcher) {
    await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
  }
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
