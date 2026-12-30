#!/usr/bin/env node
/**
 * Real hidden-engine verification of the song-structure scaffold.
 *
 * OPT-IN check gated by `STRDL_REAL_ENGINE=1`. It evaluates the committed
 * scaffold fixture in a real headless Chromium engine with `autostart: false`,
 * so no audio consent is granted. It proves the template is valid Strudel at
 * the pinned packages and produces pattern events; no visible window, network,
 * telemetry or composition data leaves the machine. It is never part of
 * `make check`, `make verify` or CI.
 *
 * @module tests/integration.real_scaffold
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
const FIXTURE = path.resolve(HERE, '../fixtures/scaffold/basic.strudel');
const LAYERS_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/layers.strudel');
const ADVANCED_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/advanced.strudel');
const ARC_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/arc-build.strudel');
const FIXTURE_DIR = path.resolve(HERE, '../fixtures/scaffold');
const ENSEMBLE_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/ensemble.strudel');
const HARMONY_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/harmony.strudel');
const HARMONY_FULL_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/harmony-full.strudel');
const MOTIF_FIXTURE = path.resolve(HERE, '../fixtures/scaffold/motif-progressive.strudel');

/**
 * Decoded helper envelope used by this check.
 *
 * @typedef {object} Envelope
 * @property {string} [event] - Event name for event envelopes.
 * @property {boolean} [ok] - Success flag for response envelopes.
 * @property {object} [error] - Error descriptor on failure.
 * @property {Record<string, unknown>} [result] - Result payload on success.
 * @property {Record<string, unknown>} [params] - Event parameters.
 */

/** @typedef {Record<string, unknown>} Result */

/**
 * Print a SKIP notice and exit successfully when the opt-in gate is absent.
 *
 * A missing browser, dependency or fixture must never fail a normal test run.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; terminates the process.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real scaffold verification is disabled; set STRDL_REAL_ENGINE=1');
}
const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
if (!fs.existsSync(FIXTURE) || !fs.existsSync(LAYERS_FIXTURE)
  || !fs.existsSync(ADVANCED_FIXTURE) || !fs.existsSync(ARC_FIXTURE)
  || !fs.existsSync(ENSEMBLE_FIXTURE) || !fs.existsSync(HARMONY_FIXTURE)
  || !fs.existsSync(HARMONY_FULL_FIXTURE)
  || !fs.existsSync(MOTIF_FIXTURE)) {
  skip('a scaffold fixture is missing');
}
/** @type {Array<[string, string]>} */
const STYLE_FIXTURES = fs.readdirSync(FIXTURE_DIR)
  .filter((name) => /^style-[\w-]+\.strudel$/.test(name))
  .sort()
  .map((name) => [name.replace(/^style-|\.strudel$/g, ''),
    path.join(FIXTURE_DIR, name)]);
if (STYLE_FIXTURES.length < 7) {
  skip('style scaffold fixtures are missing');
}

/**
 * Locate an executable on PATH.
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

/** @type {Result[]} */
const batches = [];
/** @type {string[]} */
const evalErrors = [];

/**
 * Collect pattern batches and evaluation errors from helper events.
 *
 * @param {Envelope} envelope - Event envelope.
 * @returns {void} No return value; the collectors are mutated in place.
 */
function emit(envelope) {
  if (envelope?.event === 'pattern_events') {
    batches.push(/** @type {Result} */ (envelope.params || {}));
  } else if (envelope?.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code || 'eval_error'));
  }
}

/**
 * Build an engine whose close() also detaches page event listeners.
 *
 * @param {object} resolved - Resolved helper options forwarded to createBrowser().
 * @param {{session?: string}} options.session - Session id in the session object.
 * @returns {Promise<object>} Engine whose close() tears down all resources.
 */
const engineFactory = async (resolved, { session }) => {
  /** @type {Callable|null} */
  let detachPageEvents = null;
  const hidden = await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detachPageEvents = await attachPageEvents(page, emit, session);
    },
  });
  const real = createEngine(hidden.page, { session });
  return {
    ...real,
    async close() {
      if (detachPageEvents) await detachPageEvents();
      await real.close();
      await hidden.close();
    },
  };
};

const dispatcher = createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory }));
let nextId = 0;

/**
 * Send a protocol request with a monotonically increasing id.
 *
 * @param {string} method - Helper method name.
 * @param {object} params - Method parameters.
 * @returns {Promise<Envelope|undefined>} Decoded response envelope.
 */
function dispatch(method, params) {
  return dispatcher.dispatch(request(++nextId, method, params));
}

/**
 * Unwrap a successful helper response or throw with its error detail.
 *
 * @param {Envelope|undefined} response - Decoded helper response.
 * @param {string} label - Method name used in the error message.
 * @returns {Result} Response result, or an empty object when absent.
 * @throws {Error} When the response is not ok.
 */
function expectOk(response, label) {
  if (!response?.ok) {
    throw new Error(`${label}: ${JSON.stringify(response?.error)}`);
  }
  return /** @type {Result} */ (response.result || {});
}

/**
 * Poll a predicate until it succeeds or the deadline expires.
 *
 * @param {Callable} predicate - Condition checked on each poll.
 * @param {string} label - Description used in a timeout error.
 * @param {number} [timeoutMs=10000] - Deadline in milliseconds.
 * @returns {Promise<void>} Resolves when the predicate becomes true.
 * @throws {Error} If the predicate is still false at the deadline.
 */
function waitFor(predicate, label, timeoutMs = 10000) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    /**
     * Poll once and reschedule until the promise settles.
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
 * Evaluate the scaffold fixture in the hidden engine and check its events.
 *
 * @returns {Promise<void>} Resolves after the helper has been closed.
 * @throws {Error} When evaluation fails, emits an error or yields no events.
 */
async function main() {
  console.log(`INFO: real scaffold verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');

  const started = expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');
  for (const [label, fixture] of [
    ['default', FIXTURE], ['all layers', LAYERS_FIXTURE],
    ['advanced motifs', ADVANCED_FIXTURE],
    ['build arc', ARC_FIXTURE],
    ['ensemble density', ENSEMBLE_FIXTURE],
    ['harmony layer', HARMONY_FIXTURE],
    ['all five layers', HARMONY_FULL_FIXTURE],
    ['progressive motifs', MOTIF_FIXTURE],
    ...STYLE_FIXTURES.map(([name, file]) => [`${name} style`, file]),
  ]) {
    batches.length = 0;
    evalErrors.length = 0;
    const code = fs.readFileSync(fixture, 'utf8');
    expectOk(await dispatch('evaluate', {
      code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), 'evaluate');
    await waitFor(() => batches.some((batch) => Array.isArray(batch.events)
      && batch.events.length > 0), `pattern events from the ${label} scaffold`);
    if (evalErrors.length > 0) {
      throw new Error(`${label} eval_error emitted: ${evalErrors.join(', ')}`);
    }
    const events = batches.flatMap((batch) => /** @type {object[]} */ (batch.events || []));
    console.log(`PASS: ${label} scaffold evaluated with ${events.length} `
      + 'pattern events and no eval_error');
  }

  if (typeof started.stream_id === 'string') {
    expectOk(await dispatch('stop_visual', { stream_id: started.stream_id }), 'stop_visual');
  }
  expectOk(await dispatch('quit', {}), 'quit');
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
    process.exit(1);
  });
