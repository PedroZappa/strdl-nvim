#!/usr/bin/env node
/**
 * Real hidden-engine verification of inline Strudel widget visuals.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_ENGINE=1`. It evaluates a
 * fixture with widget calls in a real hidden/headless Chromium engine and is
 * NEVER part of `make check` or `make verify`. Evaluations use
 * `autostart: false`, so audio consent is intentionally not granted; baseline
 * scope frames must render without it. No visible window, network fetch,
 * telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_inline
 */
// Opt-in real hidden-engine inline visual verification. Never called by
// tests/run.sh or make check/verify. Evaluates a fixture with Strudel widget
// calls, starts a native visual stream, and requires real pattern events.
// No visible window, no audio consent, no composition data leaves the machine.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { attachPageEvents } from '../../runtime-helper/events.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');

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
 * Absolute path to the inline fixture with multiple graphics lines.
 */
const FIXTURE = path.resolve(HERE, '../fixtures/inline/multiple.strudel');

/**
 * Absolute path to the widget-scope fixture used for baseline checks.
 */
const SCOPE_FIXTURE = path.resolve(HERE, '../fixtures/inline/widgets/widget-scope.strudel');

/**
 * Shared event-wait timeout in milliseconds.
 */
const TIMEOUT_MS = 10000;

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
  skip('real inline verification is disabled; set STRDL_REAL_ENGINE=1');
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
if (!fs.existsSync(FIXTURE)) {
  skip('inline fixture corpus is missing');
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
 * Pattern batches, inline images and eval-error codes collected from the helper.
 */
/** @type {Record<string, unknown>[]} */ const batches = [];
/** @type {VisualFrame[]} */ const images = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect pattern batches, inline images and eval errors from helper events.
 *
 * Stores `pattern_events` params, `visual_image` params and `eval_error` codes
 * in separate module-level arrays; non-matching envelopes are ignored. Later
 * steps inspect the captured images for widget type, source and key.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; collectors are mutated in place.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') {
    return;
  }
  if (envelope.event === 'pattern_events') {
    batches.push(/** @type {Record<string, unknown>} */ (envelope.params || {}));
  } else if (envelope.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).code || 'eval_error'));
  } else if (envelope.event === 'visual_image') {
    images.push(/** @type {VisualFrame} */ (envelope.params || {}));
  }
}

/**
 * Build an engine whose close() also detaches page event listeners.
 *
 * Launches the hidden browser with the resolved helper options, attaches the
 * module's `emit` callback to each page and creates a real Strudel engine for
 * the session. Returned `close()` detaches events before closing the engine and
 * browser so no callbacks outlive the run.
 *
 * @param {object} resolved - Resolved helper options forwarded to createBrowser().
 * @param {{session?: string}} options.session - Session id in the session object.
 * @returns {Promise<object>} Engine whose close() tears down all resources.
 */
const engineFactory = async (resolved, { session }) => {
  /** @type {Callable|null} */ let detachPageEvents = null;
  const hidden = /** @type {BrowserHandle} */ (await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detachPageEvents = await attachPageEvents(page, emit, session);
    },
  }));
  const real = /** @type {EngineHandle} */ (createEngine(hidden.page, { session }));
  return {
    ...real,
    async close() {
      if (detachPageEvents) {
        await detachPageEvents();
      }
      await real.close();
      await hidden.close();
    },
  };
};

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
 * Run the inline-widget verification sequence against the hidden engine.
 *
 * Starts a native visual, evaluates the multi-line fixture, then checks
 * per-line widget keys, a baseline scope frame without consent, repeated widget
 * occurrences and real-canvas `_animate`/`_pitchwheel` images before cleanup.
 *
 * @returns {Promise<void>} Resolves after the helper has been closed.
 * @throws {Error} When an evaluation or captured image violates the contract.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: real inline visual verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');

  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready' || status.consent !== 'not granted') {
    throw new Error('unexpected initial state or consent');
  }

  const started = expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');
  const code = fs.readFileSync(FIXTURE, 'utf8');
  const evaluated = expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate');
  if (evaluated.ok !== true) {
    throw new Error('fixture evaluation did not complete');
  }

  await waitFor(() => batches.some((batch) => Array.isArray(batch.events)
    && batch.events.length > 0), 'pattern_events from inline fixture', TIMEOUT_MS);
  await waitFor(() => ['_pianoroll', '_punchcard'].every((type) => images.some(
    (image) => image.widget_type === type && image.source === 'canvas',
  )), 'one canvas frame per graphics line', TIMEOUT_MS);

  const multiFrames = images.filter((image) => image.source === 'canvas'
    && ['_pianoroll', '_punchcard'].includes(image.widget_type));
  if (multiFrames.some((image) => !/^_[\w]+:\d+$/.test(String(image.widget_key || '')))) {
    throw new Error('refresh-only eval did not capture per-line widget keys');
  }
  console.log(`PASS: ${multiFrames.length} refresh-only frames keyed per widget line`);

  const scopeCode = fs.readFileSync(SCOPE_FIXTURE, 'utf8');
  expectOk(await dispatch('evaluate', {
    code: scopeCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate scope fixture');
  await waitFor(() => images.some((image) => image.widget_type === '_scope'
    && image.source === 'canvas'), 'baseline scope frame without audio consent', TIMEOUT_MS);
  console.log('PASS: baseline scope frame without audio consent');

  const beforeRepeated = images.length;
  const repeatedCode = [
    'note("c4")._pianoroll()',
    'note("e4")._pianoroll()',
    'note("g4")._pianoroll()',
  ].join('\n');
  expectOk(await dispatch('evaluate', {
    code: repeatedCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate repeated widget');
  await waitFor(() => {
    const keys = new Set(images.slice(beforeRepeated)
      .filter((image) => image.widget_type === '_pianoroll' && image.source === 'canvas')
      .map((image) => String(image.widget_key || '')));
    return keys.size >= 3;
  }, 'three distinct frames for repeated pianoroll lines', TIMEOUT_MS);
  console.log('PASS: repeated widget lines keep distinct occurrence keys');

  const animateCode = 'note("c4 e4 g4").s("sawtooth")._animate({ smear: 0.5 })';
  const animateEval = expectOk(await dispatch('evaluate', {
    code: animateCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate animate');
  if (animateEval.ok !== true) {
    throw new Error('plugin-only _animate call prevented evaluation');
  }
  await waitFor(() => images.some((image) => image.widget_type === '_animate'
    && image.source === 'canvas'
    && typeof image.path === 'string'
    && image.width > 0 && image.height > 0), 'real-canvas _animate image', TIMEOUT_MS);

  const pitchCode = 'note("<c4 e4 g4>*2")._pitchwheel()';
  expectOk(await dispatch('evaluate', {
    code: pitchCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate pitchwheel');
  await waitFor(() => images.some((image) => image.widget_type === '_pitchwheel'
    && image.source === 'canvas'
    && typeof image.path === 'string'
    && image.width === 200 && image.height === 200), 'real-canvas _pitchwheel image', TIMEOUT_MS);
  console.log('PASS: real-canvas frames for _animate and _pitchwheel');

  // Regression: a spiral chained after another widget used to capture the
  // preceding wrapper, leaving our painter with no visible haps. Its PNG was
  // emitted but fully blank. Both call orders must produce the same non-blank
  // spiral frame.
  const spiralSizes = [];
  for (const code of [
    'note("c4 e4").gain(0.02)._spiral()._punchcard()',
    'note("c4 e4").gain(0.02)._punchcard()._spiral()',
  ]) {
    await new Promise((resolve) => setTimeout(resolve, 120));
    const before = images.length;
    expectOk(await dispatch('evaluate', {
      code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), 'evaluate spiral order');
    await waitFor(() => images.slice(before).some((image) => image.widget_type === '_spiral'
      && image.source === 'canvas' && typeof image.path === 'string'), 'spiral frame', TIMEOUT_MS);
    const spiral = /** @type {VisualFrame} */ (images.slice(before).find((image) => image.widget_type === '_spiral'));
    spiralSizes.push(fs.statSync(spiral.path).size);
  }
  if (spiralSizes[0] <= 4096 || spiralSizes[1] <= 4096) {
    throw new Error(`blank spiral frame: ${spiralSizes.join(', ')} bytes`);
  }
  if (spiralSizes[0] !== spiralSizes[1]) {
    throw new Error(`spiral call order changed the frame: ${spiralSizes.join(', ')} bytes`);
  }
  console.log('PASS: spiral frame is non-blank in both call orders');

  // Regression: a graphics call nested in stack(...) was truncated at its own
  // call site, leaving the wrapper unclosed; its capture failed and no frame
  // was emitted. Both nested calls must produce their own non-blank frame.
  await new Promise((resolve) => setTimeout(resolve, 120));
  const stackCode = 'stack(note("c4 e4").gain(0.02)._pianoroll(), note("g4 b4").gain(0.02)._punchcard())';
  const beforeStack = images.length;
  expectOk(await dispatch('evaluate', {
    code: stackCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate stack');
  await waitFor(() => ['_pianoroll', '_punchcard'].every((type) => images.slice(beforeStack)
    .some((image) => image.widget_type === type && image.source === 'canvas'
      && typeof image.path === 'string')), 'two nested stack frames', TIMEOUT_MS);
  const stackFrames = images.slice(beforeStack).filter((image) => image.source === 'canvas');
  const stackTypes = new Set(stackFrames.map((image) => image.widget_type));
  if (!stackTypes.has('_pianoroll') || !stackTypes.has('_punchcard')) {
    throw new Error(`stack capture dropped a frame: ${[...stackTypes].join(', ')}`);
  }
  for (const frame of stackFrames) {
    if (fs.statSync(frame.path).size <= 512) {
      throw new Error(`blank ${frame.widget_type} frame from stack: ${fs.statSync(frame.path).size} bytes`);
    }
  }
  console.log('PASS: both nested stack calls emit distinct non-blank frames');

  // Regression: declarations are block-scoped in the REPL, so an isolated
  // capture of `p._pianoroll()` failed with "p is not defined" and no keyed
  // frame was emitted. The buffer's declarations must travel with each capture.
  await new Promise((resolve) => setTimeout(resolve, 120));
  const varCode = 'const p = note("c4 e4").gain(0.02);\np._pianoroll()._punchcard()';
  const beforeVar = images.length;
  expectOk(await dispatch('evaluate', {
    code: varCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate variable calls');
  await waitFor(() => ['_pianoroll:0', '_punchcard:0'].every((key) => images.slice(beforeVar)
    .some((image) => image.widget_key === key && image.source === 'canvas'
      && typeof image.path === 'string')), 'two keyed variable frames', TIMEOUT_MS);
  for (const key of ['_pianoroll:0', '_punchcard:0']) {
    const frame = /** @type {VisualFrame} */ (images.slice(beforeVar).find((image) => image.widget_key === key));
    if (fs.statSync(frame.path).size <= 512) {
      throw new Error(`blank ${key} frame from variable capture: ${fs.statSync(frame.path).size} bytes`);
    }
  }
  console.log('PASS: variable-backed calls emit distinct non-blank keyed frames');

  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted: ${evalErrors.join(', ')}`);
  }
  if (typeof started.stream_id === 'string') {
    expectOk(await dispatch('stop_visual', { stream_id: started.stream_id }), 'stop_visual');
  }
  expectOk(await dispatch('quit', {}), 'quit');
  console.log(`PASS: ${batches.length} pattern batches from the real hidden engine`);
  console.log(`PASS: ${images.length} inline images, including real-canvas _animate and _pitchwheel frames`);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
    process.exit(1);
  });
