#!/usr/bin/env node
/**
 * Real-engine audio-consent check for a short audible set.
 *
 * OPT-IN, gated by `STRDL_REAL_AUDIO=1`. It launches a real hidden Chromium
 * engine with bundled local assets, grants session consent explicitly with
 * `consent { autoplay: true }`, then starts a short audible pattern with
 * autostart and confirms the helper accepted it without an eval error. Audible
 * output cannot be proven by the script: the operator must listen during the
 * sample window and record the verdict in `TEST_PLAN.md`. This check is NEVER
 * part of `make check` or `make verify`; no install, network fetch, visible
 * window, telemetry or persisted consent is involved.
 *
 * @module tests.integration.real_audio_consent
 */
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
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
 * Duration in milliseconds of the operator's listening window.
 */
const LISTEN_MS = 3000;

/**
 * Print a SKIP notice and exit successfully when an opt-in gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_AUDIO !== '1') {
  skip('real audio-consent check disabled; set STRDL_REAL_AUDIO=1');
}

const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
const missingAssets = ['public/vendor/@strudel/web.js', 'public/vendor/@strudel/repl.js']
  .filter((relative) => !fs.existsSync(path.join(HELPER_DIR, relative)));
if (missingAssets.length > 0) {
  skip(`bundled local Strudel assets are missing: ${missingAssets.join(', ')}`);
}

/**
 * Locate an executable on PATH without installing anything.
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

/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;
/** @type {string[]} */ const evalErrors = [];

/**
 * Collect helper evaluation errors from emitted event envelopes.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} Mutates `evalErrors` only.
 */
function emit(envelope) {
  if (envelope?.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).message || 'eval_error'));
  }
}

/**
 * Unwrap a successful `strdl/1` response envelope.
 *
 * @param {Envelope|null|undefined} response - Decoded response envelope from the helper.
 * @param {string} method - Method name used in error messages.
 * @returns {Result} The response `result`, or an empty object.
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
 * Send one versioned protocol request with a unique id.
 *
 * @param {string} method - Non-empty protocol method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} Response envelope from the helper.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Wait for the operator listening window.
 *
 * @param {number} ms - Milliseconds to wait.
 * @returns {Promise<void>} Resolves after the wait.
 */
function listen(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

/**
 * Grant session consent, start a short audible set and stop it cleanly.
 *
 * @returns {Promise<void>} Resolves after the helper is closed.
 * @throws {Error} When consent, evaluation or teardown fails.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium })));
  try {
    console.log(`INFO: real audio-consent check (Node ${process.versions.node})`);
    console.log('INFO: session consent is granted for this run only and never persisted');
    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const granted = expectOk(await dispatch('consent', { autoplay: true }), 'consent');
    if (granted.granted !== true || granted.scope !== 'session') {
      throw new Error(`audio consent was not granted for the session: ${JSON.stringify(granted)}`);
    }
    const evaluated = expectOk(await dispatch('evaluate', {
      code: 'note("c5 e5 g5 c6").gain(0.15).slow(2)',
      meta: {
        bufnr: 1, scope: 'buffer', autostart: true, should_hush: false, session: 'default',
      },
    }), 'evaluate');
    if (evaluated.ok !== true || evalErrors.length > 0) {
      throw new Error(`audible set did not start: ${evalErrors.join(', ') || 'unknown error'}`);
    }
    console.log(`INFO: listening window ${LISTEN_MS}ms; operator must confirm audible output`);
    await listen(LISTEN_MS);
    expectOk(await dispatch('stop', {}), 'stop');
    expectOk(await dispatch('quit', {}), 'quit');
    await /** @type {DispatcherHandle} */ (dispatcher).close();
    console.log('PASS: consent granted and audible set started without an eval error');
    console.log('NOTE: audibility is an operator verdict; this script cannot hear output');
  } finally {
    if (dispatcher) {
      await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
    }
  }
}

main().catch((error) => {
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
