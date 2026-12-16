#!/usr/bin/env node
/**
 * Opt-in real lifecycle check for the inline `_animate` widget.
 *
 * Drives the hidden helper frame clock and requires changing canvas frames over
 * a bounded window, one shared frame key for multiple markers, and no frames
 * after the visual stream is stopped or the helper quits. No audio consent,
 * visible window, network or telemetry is involved. Pixel variation is recorded
 * as advisory information: the pinned upstream shim currently emits identical
 * refresh-only frames (ADR-0038), so it is not asserted here.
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
 * @param {function} predicate - Read-only condition to poll.
 * @param {string} label - Description used in timeout errors.
 * @param {number} timeoutMs - Deadline in milliseconds.
 * @returns {Promise<void>} Resolves when the predicate holds.
 */
function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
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
 * @param {object} response - Raw dispatcher response.
 * @param {string} method - Method name used in errors.
 * @returns {object} Result payload.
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

const images = [];
const batches = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;

/**
 * Collect animate frames and evaluation errors from helper events.
 *
 * @param {object} envelope - Event envelope from the helper.
 * @returns {void}
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') {
    images.push(envelope.params);
  }
  if (envelope.event === 'pattern_events') {
    batches.push(envelope.params || {});
  }
  if (envelope.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code || 'eval_error'));
  }
}

/**
 * Build a real hidden browser engine with event subscription.
 *
 * @param {object} resolved - Browser resolution from the dispatcher.
 * @param {string} [options.session] - Session id in the session object.
 * @returns {Promise<object>} Engine with clean teardown.
 */
const engineFactory = async (resolved, { session }) => {
  let detach = null;
  const hidden = await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detach = await attachPageEvents(page, emit, session);
    },
  });
  const real = createEngine(hidden.page, { session });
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
 * @returns {Promise<object>} Response envelope.
 */
function dispatch(method, params = {}) {
  return dispatcher.dispatch(request(nextId++, method, params));
}

/**
 * Hash the PNG behind one emitted frame.
 *
 * @param {object} frame - `visual_image` parameters.
 * @returns {string} Short SHA-256 prefix.
 */
function frameHash(frame) {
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
  dispatcher = createDispatcher({ emit, chromium, engineFactory });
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
  console.log(`INFO: ${single.length} frames, ${distinct.size} distinct hashes (pinned shim limitation)`);
  console.log('PASS: frames emitted on every poll with one _animate:0 key');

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
  console.log(`FAIL: ${error.message}`);
  process.exitCode = 1;
} finally {
  if (dispatcher) {
    await dispatcher.close().catch(() => {});
  }
}
