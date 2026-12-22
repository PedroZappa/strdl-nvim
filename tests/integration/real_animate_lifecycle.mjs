#!/usr/bin/env node
/**
 * Opt-in real lifecycle check for the inline `_animate` widget.
 *
 * Drives the hidden helper frame clock and requires changing canvas frames over
 * a bounded window, one shared frame key for multiple markers, and no frames
 * after the visual stream is stopped or the helper quits. No audio consent,
 * visible window, network or telemetry is involved. Pixel variation is asserted
 * from hashes captured at emission time, because the local PNG path is reused
 * for successive frames (ADR-0038 amendment, 2026-12-22).
 *
 * @module tests.integration.real-animate-lifecycle
 */

import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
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

const TIMEOUT_MS = 8000;
const QUIET_MS = 400;

/**
 * Skip the opt-in check with a successful exit when prerequisites are absent.
 *
 * @param {string} reason - Human-readable skip reason.
 * @returns {never} Exits the process with status zero.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_ANIMATE !== '1' && process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real animate lifecycle disabled; set STRDL_REAL_ANIMATE=1');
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
].filter((relative) => !fs.existsSync(path.join(HELPER_DIR, relative)));
if (missingAssets.length > 0) {
  skip(`bundled local Strudel assets are missing: ${missingAssets.join(', ')}`);
}

/**
 * Find an executable on PATH.
 *
 * @param {string} name - Executable basename.
 * @returns {string|null} Absolute path, or null when missing.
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
 * Wait for a predicate with a bounded deadline.
 *
 * @param {Callable} predicate - Read-only condition to poll.
 * @param {string} label - Description used in timeout errors.
 * @param {number} timeoutMs - Deadline in milliseconds.
 * @returns {Promise<void>} Resolves when the predicate holds.
 */
function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    /**
     * Poll the predicate once.
     * @returns {void} Nothing; resolves or rejects the outer wait.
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
 * Sleep for a fixed bounded interval.
 *
 * @param {number} ms - Milliseconds to wait.
 * @returns {Promise<void>} Resolves after the interval.
 */
function pause(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Validate an `strdl/1` response and return its result.
 *
 * @param {Envelope|null|undefined} response - Raw dispatcher response.
 * @param {string} method - Method name used in errors.
 * @returns {Result} Result payload.
 * @throws {Error} On a bad envelope or failed request.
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

/** @type {VisualFrame[]} */ const images = [];
/** @type {Record<string, unknown>[]} */ const batches = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect animate frames and evaluation errors from helper events.
 *
 * @param {Envelope} envelope - Event envelope from the helper.
 * @returns {void}
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') {
    const params = /** @type {VisualFrame} */ (envelope.params);
    // The local PNG path is reused for successive frames, so hash the bytes at
    // emission time instead of reading the final file contents for every event.
    if (typeof params.path === 'string' && fs.existsSync(params.path)) {
      params.__hash = crypto.createHash('sha256').update(fs.readFileSync(params.path))
        .digest('hex').slice(0, 12);
    }
    images.push(params);
  }
  if (envelope.event === 'pattern_events') {
    batches.push(/** @type {Record<string, unknown>} */ (envelope.params || {}));
  }
  if (envelope.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).code || 'eval_error'));
  }
}

/**
 * Build a real hidden browser engine with event subscription.
 *
 * @param {object} resolved - Browser resolution from the dispatcher.
 * @param {{session?: string}} options.session - Session id in the session object.
 * @returns {Promise<object>} Engine with clean teardown.
 */
const engineFactory = async (resolved, { session }) => {
  /** @type {Callable|null} */ let detach = null;
  const hidden = /** @type {BrowserHandle} */ (await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detach = await attachPageEvents(page, emit, session);
    },
  }));
  const real = /** @type {EngineHandle} */ (createEngine(hidden.page, { session }));
  return {
    ...real,
    async close() {
      if (detach) await detach();
      await real.close();
      await hidden.close();
    },
  };
};

/**
 * Dispatch one helper request.
 *
 * @param {string} method - Helper method name.
 * @param {object} [params] - Request parameters.
 * @returns {Promise<Envelope>} Response envelope.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Hash the PNG behind one emitted frame.
 *
 * @param {VisualFrame} frame - `visual_image` parameters.
 * @returns {string} Short SHA-256 prefix.
 */
function frameHash(frame) {
  if (typeof frame.__hash === 'string') {
    return frame.__hash;
  }
  if (typeof frame.path !== 'string' || !fs.existsSync(frame.path)) {
    throw new Error('animate frame has no readable PNG path');
  }
  const png = fs.readFileSync(frame.path);
  if (png.length < 64) {
    throw new Error('animate frame PNG is empty');
  }
  return crypto.createHash('sha256').update(png).digest('hex').slice(0, 12);
}

/**
 * Evaluate a Strudel source string with session consent already granted.
 *
 * @param {string} code - Source to evaluate in the hidden engine.
 * @param {string} label - Description used in errors.
 * @returns {Promise<void>} Rejects when evaluation fails.
 */
async function evaluate(code, label) {
  const result = expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), `evaluate ${label}`);
  if (result.ok !== true) {
    throw new Error(`${label}: evaluation reported failure`);
  }
}

/**
 * Run the real animate lifecycle sequence.
 *
 * @returns {Promise<void>} Rejects on the first failed assertion.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: real _animate lifecycle check (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  const started = expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');
  if (typeof started.stream_id !== 'string') {
    throw new Error('start_visual did not return a stream id');
  }

  /**
   * Select captured frames from an `_animate` session.
   * @returns {VisualFrame[]} Captured animate frames.
   */
  const animateFrames = () => images.filter((frame) => frame.widget_type === '_animate');
  await evaluate('note("c4 e4 g4").s("sawtooth")._animate({ smear: 0.5 })', 'single animate');
  await waitFor(() => animateFrames().length >= 3, 'three _animate frames', TIMEOUT_MS);
  const single = animateFrames();
  if (single.some((frame) => frame.widget_key !== '_animate:0')) {
    throw new Error('a single call produced a non-shared animate key');
  }
  if (single.some((frame) => !(frame.width > 0 && frame.height > 0))) {
    throw new Error('an animate frame has no canvas dimensions');
  }
  const distinct = new Set(single.map(frameHash));
  console.log(`INFO: ${single.length} frames, ${distinct.size} distinct hashes`);
  if (distinct.size < 2) {
    throw new Error('animate frames did not change over the bounded window');
  }
  console.log('PASS: frames change over time with one _animate:0 key');

  const beforeMultiple = animateFrames().length;
  await evaluate([
    'note("c4 e4")._animate({ smear: 0 })',
    'note("g4 b4")._animate({ smear: 1 })',
  ].join('\n'), 'two animate calls');
  await waitFor(() => animateFrames().length - beforeMultiple >= 3,
    'frames for two animate markers', TIMEOUT_MS);
  const keys = new Set(animateFrames().slice(beforeMultiple).map((frame) => frame.widget_key));
  if (keys.size !== 1 || !keys.has('_animate:0')) {
    throw new Error(`multiple markers produced keys ${[...keys].join(', ')}`);
  }
  console.log('PASS: multiple markers share one _animate:0 frame key');

  expectOk(await dispatch('stop_visual', { stream_id: started.stream_id }), 'stop_visual');
  const afterStop = images.length;
  await pause(QUIET_MS);
  if (images.length !== afterStop) {
    throw new Error('frames continued after stop_visual');
  }
  console.log('PASS: no animate frames after stop_visual');

  expectOk(await dispatch('quit', {}), 'quit');
  const afterQuit = images.length;
  await pause(QUIET_MS);
  if (images.length !== afterQuit) {
    throw new Error('frames continued after quit');
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error: ${evalErrors[0]}`);
  }
  console.log('PASS: no animate frames after quit');
}

try {
  await main();
} catch (error) {
  console.log(`FAIL: ${/** @type {{message?: string}} */ (error).message}`);
  process.exitCode = 1;
} finally {
  if (dispatcher) {
    await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
  }
}
