#!/usr/bin/env node
/**
 * Real-engine `print()` / `_print()` log bridge check (R-132, ADR-0074).
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_PRINT_BRIDGE=1`. It drives a
 * real hidden/headless Chromium engine and is NEVER part of `make check` or
 * `make verify`. Audio consent is granted locally via `consent { autoplay: true }`
 * for this run only so `print()`'s `onTrigger` path fires. No visible window,
 * network fetch, telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_print_bridge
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
 * Print a SKIP notice and terminate with success when a gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_PRINT_BRIDGE !== '1') {
  skip('real print bridge check disabled; set STRDL_REAL_PRINT_BRIDGE=1');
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

/** @type {Array<{message: string, data: Record<string, unknown>}>} */
const printLogs = [];
/** @type {DispatcherHandle|null} */
let dispatcher = null;
let nextId = 1;

/**
 * Collect structured `strdl_print` log envelopes.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; `printLogs` is mutated.
 */
function emit(envelope) {
  if (envelope?.event !== 'log') return;
  const params = /** @type {Record<string, unknown>} */ (envelope.params || {});
  const message = typeof params.message === 'string' ? params.message : '';
  const data = params.data && typeof params.data === 'object'
    ? /** @type {Record<string, unknown>} */ (params.data) : {};
  if (data.code === 'strdl_print') printLogs.push({ message, data });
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
 * Run the real print bridge sequence.
 *
 * @returns {Promise<void>} Resolves after both `print()` and `_print()` lines
 *   are observed with the `strdl_print` log code.
 * @throws {Error} When consent, evaluation or either print path fails.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({
    emit, chromium, engineFactory,
  })));
  console.log('INFO: local hidden engine; session audio consent granted for this run only');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const granted = expectOk(await dispatch('consent', { autoplay: true }), 'consent');
  if (granted.granted !== true) throw new Error('audio consent was not granted');
  expectOk(await dispatch('evaluate', {
    code: 'note("d4").print()\nnote("c4 e4")._print({ round: 2 })',
    meta: {
      bufnr: 1, scope: 'buffer', autostart: true, should_hush: false, session: 'default',
    },
  }), 'evaluate');

  await waitFor(() => printLogs.some((entry) =>
    entry.message.startsWith('[print(line:')), 'print() log line', 8000);
  await waitFor(() => printLogs.some((entry) =>
    typeof entry.data.widget_key === 'string' && entry.data.widget_key.startsWith('print:')),
  '_print() log line', 8000);
  const plain = printLogs.find((entry) => entry.message.startsWith('[print(line:'));
  const widget = printLogs.find((entry) =>
    typeof entry.data.widget_key === 'string' && entry.data.widget_key.startsWith('print:'));
  if (!plain || !widget || plain.message.includes('%c')) {
    throw new Error('print() output was not normalized into a tagged log line');
  }
  console.log(`PASS: print() and _print() reached :StrdlLogs (${printLogs.length} strdl_print lines)`);
}

try {
  await main();
} catch (error) {
  console.log(`FAIL: ${/** @type {{message?: string}} */ (error).message}`);
  process.exitCode = 1;
} finally {
  if (dispatcher) {
    try {
      expectOk(await dispatch('quit', {}), 'quit');
    } catch {
      // Best-effort cleanup.
    }
    await /** @type {DispatcherHandle} */ (dispatcher).close();
  }
}
