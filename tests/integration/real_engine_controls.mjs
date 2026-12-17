#!/usr/bin/env node
/**
 * Real-engine evaluation, cancellation and panic-control verification.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_ENGINE=1`. It drives a real
 * hidden/headless Chromium engine with local Strudel assets and is NEVER part
 * of `make check` or `make verify`. Evaluations use `autostart: false`, so no
 * audio consent is granted; a delayed in-flight evaluation is stopped and the
 * mute/stop/hush control sequence is verified. No visible window, network
 * fetch, telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_engine_controls
 */
// Opt-in real hidden-engine evaluation and control verification. This script
// is never called by tests/run.sh or make check/verify. It drives the real
// helper browser and Strudel mirror; evaluate is wrapped with a short local
// delay so client-visible cancellation can be observed deterministically.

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
 * Artificial delay before each real evaluation so cancellation is observable.
 */
const EVAL_DELAY_MS = 250;

/**
 * Upper bound in milliseconds for waiting on status transitions.
 */
const STATUS_TIMEOUT_MS = 10000;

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
  skip('real engine control verification is disabled; set STRDL_REAL_ENGINE=1');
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
 * Build evaluate params with no autostart and explicit buffer metadata.
 *
 * Every verification evaluation uses the same default session and buffer, a
 * real scope and `should_hush: true`, so audio never starts and results are
 * comparable across cases.
 *
 * @param {string} code - Strudel source to evaluate.
 * @param {string} scope - Scope forwarded to the helper as the evaluation scope.
 * @returns {{code: string, meta: object}} Evaluate request parameters.
 */
function evaluateParams(code, scope) {
  return {
    code,
    meta: {
      bufnr: 1,
      scope,
      autostart: false,
      should_hush: true,
      fragment_context: 'buffer',
      session: 'default',
    },
  };
}

/**
 * Event names, status states and eval-error codes collected from the helper.
 */
/** @type {string[]} */ const emitted = [];
/** @type {string[]} */ const statuses = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;
let delayedEvalCalls = 0;

/**
 * Count how many status events reported a given state.
 *
 * Used to detect a fresh `evaluating` transition instead of relying on the
 * first evaluation's status, which has already been consumed by the handshake.
 *
 * @param {string} state - Status state to count in the captured events.
 * @returns {number} Number of matching status events so far.
 */
function countStatus(state) {
  return statuses.filter((entry) => entry === state).length;
}

/**
 * Collect status states, eval-error codes and event names from helper events.
 *
 * Records `status` states and `eval_error` codes in dedicated arrays and every
 * event name in `emitted`; non-event envelopes are ignored. Used as the
 * dispatcher's event callback before assertions read the collectors.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; module-level collectors are mutated in place.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') {
    return;
  }
  if (envelope.event === 'status') {
    statuses.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).state ?? 'unknown'));
  } else if (envelope.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).code ?? 'eval_error'));
  }
  emitted.push(envelope.event);
}

/**
 * Build an engine whose evaluate is delayed and whose close detaches events.
 *
 * Launches the hidden browser, attaches `emit` to each page and creates a real
 * engine for the session. `evaluate()` waits briefly before delegating so a
 * `stop` request can cancel a visibly in-flight evaluation; `close()` detaches
 * event listeners before closing the engine and browser.
 *
 * @param {object} resolved - Resolved helper options forwarded to createBrowser().
 * @param {{session?: string}} options.session - Session id in the session object.
 * @returns {Promise<object>} Engine with delayed evaluate and full teardown.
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
    /**
     * Evaluate one source after a deliberate delay.
     *
     * @param {string} code - Strudel source to evaluate.
     * @param {Record<string, unknown>} meta - Evaluation metadata.
     * @returns {Promise<Result>} Evaluation result from the engine.
     */
    async evaluate(code, meta) {
      delayedEvalCalls += 1;
      await new Promise((resolve) => setTimeout(resolve, EVAL_DELAY_MS));
      return real.evaluate(code, meta);
    },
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
 * Run the real-engine evaluation, cancellation and control sequence.
 *
 * Creates the dispatcher, checks handshake state and consent, evaluates two
 * patterns, cancels the delayed in-flight one with `stop`, exercises the
 * mute/stop/hush sequence and validates helper metrics before quitting.
 *
 * @returns {Promise<void>} Resolves after the helper has been closed.
 * @throws {Error} When a status, evaluation, control or metric assertion fails.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: real engine control verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio autostart, visible window, network, or telemetry');

  const hello = expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');

  const initialStatus = expectOk(await dispatch('status', {}), 'status');
  if (initialStatus.state !== 'ready' || initialStatus.engine !== 'hidden') {
    throw new Error(`unexpected initial state: ${initialStatus.state}/${initialStatus.engine}`);
  }
  if (initialStatus.consent !== 'not granted') {
    throw new Error('audio consent must remain not granted');
  }

  const first = expectOk(await dispatch('evaluate',
    evaluateParams('note("c4").gain(0.001)', 'buffer')), 'evaluate');
  if (first.ok !== true || first.skipped !== false) {
    throw new Error('the no-autostart real evaluation did not complete');
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during regular evaluation: ${evalErrors.join(', ')}`);
  }

  // The first evaluation already emitted `evaluating`; require a new one and
  // confirm the delayed engine wrapper was entered before stopping.
  const evaluatingBefore = countStatus('evaluating');
  const delayedBefore = delayedEvalCalls;
  const inFlight = dispatch('evaluate',
    evaluateParams('note("e5").gain(0.001)', 'buffer'));
  await waitFor(() => countStatus('evaluating') > evaluatingBefore
    && delayedEvalCalls > delayedBefore, 'second in-flight evaluation', STATUS_TIMEOUT_MS);
  expectOk(await dispatch('stop', {}), 'stop');
  const cancelled = expectOk(await inFlight, 'in-flight evaluate');
  if (cancelled.ok !== true || cancelled.skipped !== true
    || cancelled.reason !== 'control_cancelled') {
    throw new Error('stop did not suppress the in-flight evaluation result');
  }
  if (statuses[statuses.length - 1] !== 'ready') {
    throw new Error('helper did not return to ready after cancellation');
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during cancellation: ${evalErrors.join(', ')}`);
  }

  for (const [method, params] of /** @type {Array<[string, Record<string, unknown>]>} */ ([
    ['mute', { state: true }],
    ['stop', {}],
    ['hush', {}],
    ['mute', { state: false }],
  ])) {
    expectOk(await dispatch(method, params), method);
  }

  const finalStatus = expectOk(await dispatch('status', {}), 'status');
  if (finalStatus.state !== 'ready') {
    throw new Error(`state changed after panic control sequence: ${finalStatus.state}`);
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during controls: ${evalErrors.join(', ')}`);
  }

  const metrics = /** @type {DispatcherHandle} */ (dispatcher).metrics;
  if (metrics.counters.eval.completed < 1) {
    throw new Error('regular evaluation was not counted as completed');
  }
  if (metrics.counters.eval.cancelled < 1) {
    throw new Error('stop cancellation was not counted by helper metrics');
  }
  if (metrics.counters.controls.priority < 3) {
    throw new Error('priority controls were not counted by helper metrics');
  }

  console.log(`INFO: handshake protocol=${hello.protocol_version} chromium=${hello.chromium_version}`);
  console.log(`INFO: evaluation completed=1 delayed_ms=${EVAL_DELAY_MS} delayed_calls=${delayedEvalCalls} cancelled=1 reason=control_cancelled`);
  console.log(`INFO: panic sequence mute,stop,hush completed; priority_controls=${metrics.counters.controls.priority} eval_cancelled=${metrics.counters.eval.cancelled}`);
  console.log(`INFO: event_count=${emitted.length} eval_errors=${evalErrors.length} telemetry=${metrics.telemetry}`);

  expectOk(await dispatch('quit', {}), 'quit');
  await /** @type {DispatcherHandle} */ (dispatcher).close();
  console.log('PASS: real evaluation, stop cancellation, and panic control sequence verified');
}

main().catch(async (error) => {
  if (dispatcher) {
    await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
  }
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
