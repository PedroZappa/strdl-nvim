#!/usr/bin/env node
/**
 * Real-engine animated-bar check for two inline `_spectrum()` widgets.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_SPECTRUM_BARS=1`. It drives
 * a real hidden/headless Chromium engine and is NEVER part of `make check` or
 * `make verify`. Audio starts here, so explicit session consent is granted
 * locally via `consent { autoplay: true }` for this run only. No visible
 * window, network fetch, telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_spectrum_bars
 */
// Opt-in real bar check for two inline _spectrum() widgets. Never called by
// tests/run.sh. It grants session audio consent locally, starts the two
// self-contained synth lines in tests/fixtures/inline/widgets/widget-spectrum-live.strudel,
// and requires both frames to visibly change over time and differ from each
// other. No visible window, network, composition data or telemetry.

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

/**
 * Absolute path to the two-spectrum fixture driven with audio during this check.
 */
const FIXTURE = path.resolve(HERE, '../fixtures/inline/widgets/widget-spectrum-live.strudel');

/**
 * Upper bound in milliseconds for the first keyed frames to appear.
 */
const WAIT_MS = 8000;

/**
 * Duration in milliseconds of the animation sampling window.
 */
const SAMPLE_MS = 3000;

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
if (process.env.STRDL_REAL_SPECTRUM_BARS !== '1') {
  skip('real spectrum bars check disabled; set STRDL_REAL_SPECTRUM_BARS=1');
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
 * Hash-snapshotted visual frames and eval-error codes collected from the helper.
 */
/** @type {VisualFrame[]} */ const frames = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Snapshot each inline visual image together with a short content hash.
 *
 * The helper rewrites one local PNG path per widget, so the bytes are hashed as
 * the event arrives rather than after the run. A failed read yields an empty
 * hash that later assertions treat as a missing frame. `eval_error` codes are
 * collected separately; other events are ignored.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; `frames` and `evalErrors` are mutated.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') {
    const params = /** @type {VisualFrame} */ (envelope.params || {});
    // The helper rewrites one local PNG path per widget, so snapshot the bytes
    // as the event arrives instead of hashing the final frame later.
    try {
      params.__hash = crypto.createHash('sha256').update(fs.readFileSync(params.path)).digest('hex').slice(0, 12);
    } catch {
      params.__hash = '';
    }
    frames.push(params);
  }
  if (envelope.event === 'eval_error') evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).code || 'eval_error'));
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
 * Group captured spectrum-frame hashes by widget key.
 *
 * Only canvas `_spectrum` frames are considered. Each key maps to a Set of
 * short content hashes, so repeated frames with identical pixels collapse while
 * real animation produces several hashes per widget.
 *
 * @returns {Map<string, Set<string>>} Hash sets keyed by widget identifier.
 */
function hashesByKey() {
  const byKey = new Map();
  for (const frame of frames) {
    if (frame.widget_type !== '_spectrum' || frame.source !== 'canvas') continue;
    if (!byKey.has(frame.widget_key)) byKey.set(frame.widget_key, new Set());
    byKey.get(frame.widget_key).add(frame.__hash);
  }
  return byKey;
}

/**
 * Run the animated-bar sequence for the two inline spectrum widgets.
 *
 * Grants session audio consent, evaluates the fixture with autostart, samples
 * keyed spectrum frames over time and requires each widget to animate, return
 * to a shared empty baseline during rests and produce a signal-unique frame.
 *
 * @returns {Promise<void>} Resolves after the sampling assertions pass.
 * @throws {Error} When consent is refused, fewer than two keys appear or a
 *   widget's frames never change.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log('INFO: local hidden engine; session audio consent granted for this run only');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 12,
  }), 'start_visual');
  const granted = expectOk(await dispatch('consent', { autoplay: true }), 'consent');
  if (granted.granted !== true) throw new Error('audio consent was not granted');
  const code = fs.readFileSync(FIXTURE, 'utf8');
  expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: true, should_hush: false, session: 'default',
    },
  }), 'evaluate');

  await waitFor(() => hashesByKey().size >= 2, 'two keyed spectrum frames', WAIT_MS);
  await new Promise((resolve) => setTimeout(resolve, SAMPLE_MS));
  const byKey = hashesByKey();
  if (byKey.size !== 2) throw new Error(`expected two spectrum keys, got ${byKey.size}`);
/** @type {Record<string, number>} */ const summary = {};
  const all = [...byKey.values()];
  const shared = new Set([...all[0]].filter((value) => all.slice(1).every((set) => set.has(value))));
  for (const [key, hashes] of byKey) {
    if (hashes.size < 2) {
      throw new Error(`${key}: frame never changed; analyser id or audio consent is wrong`);
    }
    // The fixture has explicit rests: each widget must return to the shared
    // empty baseline during silence and produce at least one frame unique to its
    // own signal while its note sounds.
    if (![...hashes].some((value) => shared.has(value))) {
      throw new Error(`${key}: never returned to the empty baseline during rests`);
    }
    if (![...hashes].some((value) => !shared.has(value))) {
      throw new Error(`${key}: no bar frame unique to this widget; spectra share an analyser`);
    }
    summary[key] = hashes.size;
  }
  if (evalErrors.length > 0) throw new Error(`eval_error: ${evalErrors[0]}`);
  console.log(`PASS: two spectra animate independently (${JSON.stringify(summary)} unique frames)`);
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
  }
}
