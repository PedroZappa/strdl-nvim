#!/usr/bin/env node
/**
 * Opt-in real-engine evaluation of every generated instrument preset.
 *
 * Evaluates the 23 Lua-generated fixture buffers (5 bundled anchors + 18 Wave 1
 * genre presets) in a real hidden Chromium engine with `autostart: false`,
 * asserting pattern events and zero `eval_error`. Also records `sound ... not
 * found` console lines as advisory warnings (GM soundfonts are fetched only
 * when a note sounds, so no audio or consent is involved). Never part of
 * `make check`, `make verify` or CI.
 *
 * @module tests.integration.real-genre-presets
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');
const FIXTURE_DIR = path.resolve(HERE, '../fixtures/genre-presets');

/**
 * One helper envelope.
 *
 * @typedef {object} Envelope
 * @property {string} [version] - Protocol version.
 * @property {string} [event] - Event name.
 * @property {boolean} [ok] - Success flag.
 * @property {Record<string, any>} [error] - Error descriptor.
 * @property {Record<string, any>} [result] - Response result.
 * @property {Record<string, any>} [params] - Event parameters.
 */

/**
 * Dispatcher handle from the helper.
 *
 * @typedef {object} DispatcherHandle
 * @property {(envelope: Envelope) => Promise<Envelope>} dispatch - Send one envelope.
 * @property {() => Promise<void>} close - Tear down the helper.
 */

/**
 * Print a SKIP notice and exit cleanly when the opt-in gate is unavailable.
 *
 * @param {string} reason - Human-readable reason.
 * @returns {never} Exits with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_GENRE_PRESETS !== '1') {
  skip('real genre-preset check disabled; set STRDL_REAL_GENRE_PRESETS=1');
}
const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
const fixtureFiles = fs.existsSync(FIXTURE_DIR)
  ? fs.readdirSync(FIXTURE_DIR).filter((name) => name.endsWith('.strudel')).sort()
  : [];
if (fixtureFiles.length < 23) {
  skip('genre preset fixtures are missing; run node scripts/build-genre-fixtures.mjs');
}

/**
 * Locate an executable on PATH.
 *
 * @param {string} name - Executable file name.
 * @returns {string|null} Absolute path or null.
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

/** @type {DispatcherHandle|null} */
let dispatcher = null;
let nextId = 1;
/** @type {Array<Record<string, any>>} */
const batches = [];
/** @type {string[]} */
const evalErrors = [];
/** @type {string[]} */
const missingSounds = [];

/**
 * Collect pattern batches, eval errors and missing-sound log lines.
 *
 * @param {Envelope} envelope - Event envelope from the helper.
 * @returns {void} Mutates collectors in place.
 */
function emit(envelope) {
  if (envelope?.event === 'pattern_events') {
    batches.push(envelope.params || {});
  } else if (envelope?.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code || 'eval_error'));
  } else if (envelope?.event === 'log') {
    const message = String(envelope.params?.message || '');
    if (/sound .*not found/i.test(message)) {
      missingSounds.push(message);
    }
  }
}

/**
 * Unwrap a successful `strdl/1` response.
 *
 * @param {Envelope|null|undefined} response - Response envelope.
 * @param {string} method - Method name for diagnostics.
 * @returns {Record<string, any>} Response result.
 * @throws {Error} On protocol or response failure.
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
 * Send one versioned protocol request.
 *
 * @param {string} method - Request method.
 * @param {object} [params={}] - Request parameters.
 * @returns {Promise<Envelope>} Response envelope.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher)
    .dispatch(request(nextId++, method, params));
}

/**
 * Wait until a condition holds or the timeout elapses.
 *
 * @param {function(): boolean} predicate - Condition to check.
 * @param {string} label - Description for timeout diagnostics.
 * @param {number} [timeoutMs=8000] - Maximum wait.
 * @returns {Promise<void>} Resolves when satisfied.
 * @throws {Error} When the condition never holds.
 */
async function waitFor(predicate, label, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (predicate()) return;
    await new Promise((done) => setTimeout(done, 40));
  }
  throw new Error(`timed out waiting for ${label}`);
}

/**
 * Evaluate every generated preset fixture and report structured results.
 *
 * @returns {Promise<void>} Resolves after the helper is closed.
 * @throws {Error} When a preset emits an eval_error or no pattern events.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(
    /** @type {object} */ ({ emit, chromium })));
  const results = [];
  try {
    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const started = expectOk(await dispatch('start_visual', {
      source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
    }), 'start_visual');
    for (const file of fixtureFiles) {
      batches.length = 0;
      evalErrors.length = 0;
      const label = file.replace(/\.strudel$/, '');
      const code = fs.readFileSync(path.join(FIXTURE_DIR, file), 'utf8');
      expectOk(await dispatch('evaluate', {
        code,
        meta: {
          bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
          fragment_context: 'buffer', session: 'default',
        },
      }), 'evaluate');
      await waitFor(() => batches.some((batch) => Array.isArray(batch.events)
        && batch.events.length > 0), `pattern events from ${label}`);
      if (evalErrors.length > 0) {
        throw new Error(`${label} eval_error emitted: ${evalErrors.join(', ')}`);
      }
      const events = batches.flatMap((batch) => /** @type {object[]} */ (batch.events || []));
      results.push({ preset: label, events: events.length, eval_errors: 0 });
      console.log(`PASS: ${label} evaluated with ${events.length} pattern events`);
    }
    if (typeof started.stream_id === 'string') {
      expectOk(await dispatch('stop_visual', { stream_id: started.stream_id }), 'stop_visual');
    }
    expectOk(await dispatch('quit', {}), 'quit');
    const report = {
      version: 'strdl/genre-presets-probe/1',
      evaluated: results.length,
      missing_sound_warnings: missingSounds.length,
      results,
    };
    const out = process.argv.indexOf('--out');
    if (out !== -1 && process.argv[out + 1]) {
      fs.writeFileSync(process.argv[out + 1], `${JSON.stringify(report, null, 2)}\n`);
    }
    console.log(`SUMMARY: ${results.length} presets, 0 eval_error, `
      + `${missingSounds.length} missing-sound log lines`);
  } finally {
    await /** @type {DispatcherHandle} */ (dispatcher).close();
  }
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
    process.exit(1);
  });
