#!/usr/bin/env node
/**
 * Real-engine controlled benchmark for multi-painter full-window compositing.
 *
 * OPT-IN advisory benchmark, gated by `STRDL_REAL_COMPOSITE_PERF=1`. Drives a
 * three-painter `composite:background` frame sequence in the hidden Chromium
 * page and reports bounded `strudelMirror.compositeMetrics()` samples. Never
 * part of `make check`, `make verify` or CI.
 *
 * @module tests/integration.real_composite_perf
 */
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
const COMPOSITE_CODE = 'note("c4 e4").pianoroll().spiral().punchcard()';
const TARGET_FRAMES = 60;

/**
 * Decoded helper envelope.
 *
 * @typedef {object} Envelope
 * @property {string} [version] - Protocol version.
 * @property {number} [id] - Request identifier.
 * @property {string} [method] - Request method name.
 * @property {boolean} [ok] - Success flag on responses.
 * @property {string} [event] - Event name on event envelopes.
 * @property {object} [params] - Event payload.
 * @property {object} [result] - Response result payload.
 * @property {{code?: string, message?: string}} [error] - Error descriptor.
 */

/**
 * Dispatcher handle returned by the helper.
 *
 * @typedef {object} DispatcherHandle
 * @property {(envelope: Envelope) => Promise<Envelope>} dispatch - Send one envelope.
 * @property {() => Promise<void>} close - Tear down the helper.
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
 * @property {(code: string, meta: Record<string, unknown>) => Promise<object>} evaluate - Evaluate source.
 * @property {() => Promise<void>} close - Close the engine.
 */

/**
 * Bounded composite paint time metrics reported by the hidden page.
 *
 * @typedef {object} CompositeMetrics
 * @property {number} count - Bounded sample count.
 * @property {number} median_ms - Median composite paint time.
 * @property {number} p95_ms - 95th percentile composite paint time.
 * @property {number} max_ms - Maximum composite paint time.
 */

/**
 * Print a SKIP notice and terminate with success when a gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_COMPOSITE_PERF !== '1') {
  skip('real composite benchmark disabled; set STRDL_REAL_COMPOSITE_PERF=1');
}
const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
for (const relative of ['public/vendor/@strudel/web.js', 'public/vendor/@strudel/repl.js']) {
  if (!fs.existsSync(path.join(HELPER_DIR, relative))) {
    skip(`bundled local Strudel asset is missing: ${relative}`);
  }
}

/**
 * Locate an executable on PATH.
 *
 * @param {string} name - Executable file name.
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
 * Validate a helper response envelope and unwrap its result.
 *
 * @param {Envelope|null|undefined} response - Decoded response envelope.
 * @param {string} method - Method name for error messages.
 * @returns {Record<string, unknown>} The response result, or an empty object.
 * @throws {Error} On an unexpected version or unsuccessful response.
 */
function expectOk(response, method) {
  if (!response || response.version !== 'strdl/1') {
    throw new Error(`${method}: unexpected envelope version`);
  }
  if (!response.ok) {
    const error = response.error || {};
    throw new Error(`${method}: ${error.code || 'unknown_error'}: ${error.message || 'no message'}`);
  }
  return /** @type {Record<string, unknown>} */ (response.result || {});
}

/** @type {DispatcherHandle|null} */
let dispatcher = null;
/** @type {{evaluate: Callable}|null} */
let hiddenPage = null;
let compositeFrames = 0;
let nextId = 1;

/**
 * Count composite background frames emitted by the helper.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; `compositeFrames` is mutated.
 */
function emit(envelope) {
  if (envelope?.event !== 'visual_image') return;
  const params = /** @type {Record<string, unknown>} */ (envelope.params || {});
  if (params.widget_type === 'composite' && params.presentation === 'background') {
    compositeFrames += 1;
  }
}

/**
 * Build an engine whose close() also detaches page event listeners.
 *
 * @param {object} resolved - Resolved helper options forwarded to createBrowser().
 * @param {{session?: string}} options.session - Session id.
 * @returns {Promise<object>} Engine whose close() tears down all resources.
 */
const engineFactory = async (resolved, { session }) => {
  /** @type {Callable|null} */
  let detach = null;
  const hidden = /** @type {BrowserHandle} */ (await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detach = await attachPageEvents(page, emit, session);
    },
  }));
  hiddenPage = /** @type {{evaluate: Callable}} */ (/** @type {unknown} */ (hidden.page));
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
 * Send a protocol request with a monotonically increasing id.
 *
 * @param {string} method - Non-empty protocol method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} Response envelope from the helper.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Poll a predicate until it succeeds or the timeout expires.
 *
 * @param {Callable} predicate - Condition checked on each poll.
 * @param {string} label - Description used in the timeout error.
 * @param {number} timeoutMs - Deadline in milliseconds.
 * @returns {Promise<void>} Resolves when the predicate becomes true.
 * @throws {Error} If the predicate is still false at the deadline.
 */
function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    /**
     * Poll once and reschedule until success or deadline.
     *
     * @returns {void} No return value; settles the outer promise instead.
     */
    const check = () => {
      if (predicate()) { resolve(); return; }
      if (Date.now() >= deadline) { reject(new Error(`timed out waiting for ${label}`)); return; }
      setTimeout(check, 25);
    };
    check();
  });
}

/**
 * Run the three-painter composite benchmark sequence.
 *
 * @returns {Promise<void>} Resolves after bounded composite paint metrics and
 *   background frames are reported.
 * @throws {Error} When evaluation, frames or metrics are missing.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({
    emit, chromium, engineFactory,
  })));
  console.log('INFO: local hidden engine; advisory composite benchmark (not a CI gate)');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 12,
  }), 'start_visual');
  const response = await dispatch('evaluate', {
    code: COMPOSITE_CODE,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: false,
      fragment_context: 'buffer', session: 'default',
    },
  });
  if (!response.ok) throw new Error(`evaluate: ${response.error?.message || 'failed'}`);
  await waitFor(() => compositeFrames >= TARGET_FRAMES,
    `${TARGET_FRAMES} composite background frames`, 15000);
  const metrics = /** @type {CompositeMetrics} */ (
    /** @type {unknown} */ (await /** @type {{evaluate: Callable}} */ (
      /** @type {unknown} */ (hiddenPage)).evaluate(() =>
      /** @type {{strudelMirror?: {compositeMetrics: () => CompositeMetrics}}} */ (window)
        .strudelMirror?.compositeMetrics())));
  if (!metrics || metrics.count < 10) {
    throw new Error('missing bounded composite paint metrics');
  }
  console.log(`INFO: composite frames=${compositeFrames} samples=${metrics.count} `
    + `median=${metrics.median_ms.toFixed(2)}ms p95=${metrics.p95_ms.toFixed(2)}ms `
    + `max=${metrics.max_ms.toFixed(2)}ms`);
  console.log('PASS: multi-painter composite frames and bounded paint metrics verified');
}

try {
  await main();
} catch (error) {
  console.log(`FAIL: ${/** @type {{message?: string}} */ (error).message}`);
  process.exitCode = 1;
} finally {
  if (dispatcher) {
    try { expectOk(await dispatch('quit', {}), 'quit'); } catch { /* cleanup */ }
    await /** @type {DispatcherHandle} */ (dispatcher).close();
  }
}
