#!/usr/bin/env node
/**
 * Systematic real-engine matrix for `_spectrum()` painter settings.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_SPECTRUM=1`. It evaluates
 * each case in a real hidden/headless Chromium engine and is NEVER part of
 * `make check` or `make verify`. Cases use refresh-only, no-autostart haps, so
 * audio consent is intentionally not granted; a silent analyser still proves
 * colour and position options are forwarded. No visible window, network
 * fetch, telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_spectrum_matrix
 */
// Opt-in systematic _spectrum() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _spectrum frame. No audio consent, visible window, network or telemetry: a
// silent analyser yields a baseline whose colour still proves option forwarding.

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
 * Upper bound in milliseconds for each case's canvas frames to appear.
 */
const TIMEOUT_MS = 8000;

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
if (process.env.STRDL_REAL_SPECTRUM !== '1') {
  skip('real spectrum matrix disabled; set STRDL_REAL_SPECTRUM=1');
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
 * Base pattern every spectrum case wraps with a widget call.
 */
const PATTERN = 'note("c4 e4 g4 b4").s("sawtooth")';
/**
 * Build a spectrum call from a settings literal for the base pattern.
 *
 * @param {string} settings - Argument text inserted into the `_spectrum()` call.
 * @returns {string} Strudel source for one matrix case.
 */
const spectrum = (settings) => `${PATTERN}._spectrum(${settings})`;
/**
 * Ordered spectrum settings cases exercised by the matrix loop.
 *
 * Each entry supplies an id, Strudel source and optional expectations such as
 * `frames` or `scopeFrames`. The baseline case must come first because later
 * hashes compare against it.
 */
const CASES = [
  { id: 'baseline', code: spectrum('') },
  { id: 'color-red', code: spectrum('{ color: "#ff0000" }') },
  { id: 'color-green', code: spectrum('{ color: "#00ff00" }') },
  { id: 'min-max', code: spectrum('{ min: -60, max: -20 }') },
  { id: 'scale', code: spectrum('{ scale: 0.9 }') },
  { id: 'pos', code: spectrum('{ pos: 0.2 }') },
  { id: 'lean', code: spectrum('{ lean: 0 }') },
  { id: 'thickness-noop', code: spectrum('{ thickness: 6 }') },
  { id: 'speed-noop', code: spectrum('{ speed: 5 }') },
  { id: 'smear-noop', code: spectrum('{ smear: 0.8 }') },
  {
    id: 'style-combo',
    code: spectrum('{ color: "#ffdd00", min: -70, max: -10, scale: 0.8, pos: 0.3, lean: 0.9 }'),
  },
  {
    id: 'two-spectra',
    code: `${PATTERN}._spectrum({ color: "#ff0000" })\n${PATTERN}._spectrum({ color: "#0000ff" })`,
    frames: 2,
  },
  {
    id: 'spectrum-scope',
    code: `${PATTERN}._spectrum({ color: "#00ff00" })\n${PATTERN}._scope({ color: "#ff0000" })`,
    scopeFrames: 1,
  },
  {
    id: 'many-options',
    code: spectrum('{ color: "#ffdd00", min: -90, max: -10, scale: 0.8, pos: 0.3, lean: 0.9, thickness: 12, speed: 9, smear: 0.75 }'),
  },
  { id: 'invalid-values', code: spectrum('{ scale: -1, pos: 5, lean: 9 }') },
];

/**
 * Case ids whose settings must visibly change the captured frame.
 *
 * With a silent analyser only colour and position settings can change the PNG;
 * the remaining cases must stay hash-identical to the baseline.
 */
// Without audio the analyser is silent, so only the baseline stroke colour and
// position can change the PNG. Bar geometry settings are proven by the pure
// helper specs; the no-op cases must stay hash-identical to the baseline here.
const CHANGED = new Set([
  'color-red', 'color-green', 'pos', 'style-combo', 'spectrum-scope', 'many-options',
]);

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
 * Visual-image params and eval-error codes collected from the helper.
 */
/** @type {VisualFrame[]} */ const images = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect visual-image params and eval-error codes from helper events.
 *
 * Appends `visual_image` params to `images` and `eval_error` codes to
 * `evalErrors`; other event types are ignored. Later steps read the PNG paths,
 * widget keys and dimensions recorded here.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; collectors are mutated in place.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') images.push(/** @type {VisualFrame} */ (envelope.params || {}));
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
 * Run every spectrum settings case through the real hidden engine.
 *
 * Evaluates each case, waits for the expected spectrum and scope canvas frames,
 * deduplicates by widget key, hashes the PNGs and compares colour-sensitive
 * cases against the silent baseline. Also validates 200x200 and 500x60 sizes.
 *
 * @returns {Promise<void>} Resolves once all cases have been rendered.
 * @throws {Error} When a case fails or its frames do not match expectations.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: systematic spectrum settings matrix (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');

  let baselineHash = null;
  for (const testCase of CASES) {
    const before = images.length;
    const expected = testCase.frames || 1;
    const expectedScope = testCase.scopeFrames || 0;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    /**
     * Select canvas frames emitted since this case started.
     *
     * @returns {VisualFrame[]} Visual-image params captured after `before`.
     */
    const fresh = () => images.slice(before).filter((image) => image.source === 'canvas');
    /**
     * Count distinct widget keys among the current fresh frames.
     *
     * @returns {number} Number of unique widget keys observed so far.
     */
    const uniqueKeys = () => new Set(fresh().map((image) => image.widget_key)).size;
    await waitFor(() => uniqueKeys() >= expected + expectedScope,
      `canvas frame(s) for ${testCase.id}`, TIMEOUT_MS);
    /**
     * Deduplicate fresh canvas frames of one widget type by widget key.
     *
     * @param {string} type - Widget type to keep, such as `_spectrum`.
     * @returns {VisualFrame[]} First frame per distinct widget key, in arrival order.
     */
    const firstByType = (type) => {
      const seen = new Set();
      const found = [];
      for (const image of fresh()) {
        if (image.widget_type !== type || seen.has(image.widget_key)) continue;
        seen.add(image.widget_key);
        found.push(image);
      }
      return found;
    };
    const frames = firstByType('_spectrum');
    const scopeFrames = firstByType('_scope');
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} spectrum frame(s), got ${frames.length}`);
    }
    if (scopeFrames.length !== expectedScope) {
      throw new Error(`${testCase.id}: expected ${expectedScope} scope frame(s), got ${scopeFrames.length}`);
    }
    const keys = new Set([...frames, ...scopeFrames].map((frame) => frame.widget_key));
    if (keys.size !== expected + expectedScope) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...keys].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      if (frame.width !== 200 || frame.height !== 200) {
        throw new Error(`${testCase.id}: unexpected frame size ${frame.width}x${frame.height}`);
      }
    }
    for (const frame of scopeFrames) {
      if (frame.width !== 500 || frame.height !== 60) {
        throw new Error(`${testCase.id}: unexpected scope size ${frame.width}x${frame.height}`);
      }
    }
    if (testCase.id === 'baseline') {
      baselineHash = hashes[0];
    } else if (CHANGED.has(testCase.id) && hashes[0] === baselineHash) {
      throw new Error(`${testCase.id}: colour setting produced the baseline frame`);
    } else if (!CHANGED.has(testCase.id) && testCase.id !== 'two-spectra'
      && hashes[0] !== baselineHash) {
      throw new Error(`${testCase.id}: a silent no-op setting changed the baseline frame`);
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${frames.length} frame(s), ${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} spectrum settings cases rendered`);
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
