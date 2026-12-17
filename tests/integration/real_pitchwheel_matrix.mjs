#!/usr/bin/env node
/**
 * Opt-in systematic `_pitchwheel()` settings matrix.
 *
 * Each case is evaluated in the real hidden engine and must emit a canvas
 * frame. No audio consent, visible window, network or telemetry is involved:
 * the painter is driven by refresh-only haps. Invalid values must match the
 * baseline frame; valid settings must visibly change it.
 *
 * @module tests.integration.real-pitchwheel-matrix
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

/**
 * Print a skip reason and exit successfully when prerequisites are missing.
 *
 * @param {string} reason - Why the opt-in check cannot run.
 * @returns {never} Exits the process with status zero.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_PITCHWHEEL !== '1') {
  skip('real pitchwheel matrix disabled; set STRDL_REAL_PITCHWHEEL=1');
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
 * Find an executable on PATH without spawning a process.
 *
 * @param {string} name - Executable basename.
 * @returns {string|null} Absolute path, or null when not found.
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

const PATTERN = 'note("c4 e4 g4 b4")';

/**
 * Build a refresh-only source line for one pitchwheel case.
 *
 * @param {string} settings - Literal option object source, possibly empty.
 * @returns {string} Strudel source for the case.
 */
const wheel = (settings) => `${PATTERN}._pitchwheel(${settings})`;
const CASES = [
  { id: 'baseline', code: wheel('') },
  { id: 'hapcircles', code: wheel('{ hapcircles: 1 }') },
  { id: 'circle', code: wheel('{ circle: 1 }') },
  { id: 'edo', code: wheel('{ edo: 24 }') },
  { id: 'root', code: wheel('{ root: 60 }') },
  { id: 'thickness', code: wheel('{ thickness: 8 }') },
  { id: 'hap-radius', code: wheel('{ hapRadius: 12 }') },
  { id: 'mode', code: wheel('{ mode: "polygon" }') },
  { id: 'margin', code: wheel('{ margin: 30 }') },
  { id: 'combo', code: wheel('{ circle: 1, hapcircles: 1, edo: 24 }') },
  {
    id: 'all-options',
    code: wheel('{ hapcircles: 1, circle: 1, edo: 16, root: 60, thickness: 5, hapRadius: 9, mode: "polygon", margin: 12 }'),
  },
  {
    id: 'option-overload',
    code: wheel('{ edo: 24, root: 127, thickness: 32, hapRadius: 64, margin: 100, mode: "polygon" }'),
  },
  {
    id: 'invalid-values',
    code: wheel('{ hapcircles: "x", circle: "x", edo: 0, root: NaN, thickness: -3, hapRadius: null, margin: 999, mode: "wheel", id: 1 }'),
  },
  {
    id: 'two-wheels',
    code: `${wheel('{ mode: "flake" }')}\n${wheel('{ mode: "polygon", circle: 1 }')}`,
    frames: 2,
  },
  {
    id: 'mixed-widget',
    code: `${wheel('{ circle: 1 }')}\n${PATTERN}._pianoroll()`,
    wheelFrames: 1,
    rollFrames: 1,
  },
];

// `hapcircles` is forwarded but a refresh-only fixed frame has no active note
// haps to circle, so it is recorded as a no-op here. Other valid settings must
// visibly change the frame; invalid values must match the baseline exactly.
const CHANGED = new Set([
  'circle', 'edo', 'root', 'thickness', 'hap-radius', 'mode',
  'margin', 'combo', 'all-options', 'option-overload',
]);
const NO_OPS = new Set(['hapcircles']);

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
 * Validate an `strdl/1` response envelope and return its result.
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
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect emitted visual frames and evaluation errors.
 *
 * @param {Envelope} envelope - Event envelope from the hidden helper.
 * @returns {void}
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') images.push(/** @type {VisualFrame} */ (envelope.params || {}));
  if (envelope.event === 'eval_error') evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).code || 'eval_error'));
}

/**
 * Create the real hidden browser engine with event subscription.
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
 * Send one request through the dispatcher.
 *
 * @param {string} method - Helper method name.
 * @param {object} [params] - Request parameters.
 * @returns {Promise<Envelope>} Response envelope.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Run every pitchwheel case against the real hidden engine.
 *
 * @returns {Promise<void>} Rejects on the first failed case.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: systematic pitchwheel settings matrix (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');

/** @type {Record<string, string[]>} */ const seen = {};
  for (const testCase of CASES) {
    const before = images.length;
    const expectedWheel = testCase.wheelFrames || testCase.frames || 1;
    const expectedRoll = testCase.rollFrames || 0;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    /**
     * Select canvas frames captured since the checkpoint.
     * @returns {VisualFrame[]} Fresh canvas frames.
     */
    const fresh = () => images.slice(before).filter((image) => image.source === 'canvas');
    /**
     * Count distinct widget keys among fresh frames.
     * @returns {number} Number of unique keys.
     */
    const uniqueKeys = () => new Set(fresh().map((image) => image.widget_key)).size;
    await waitFor(() => uniqueKeys() >= expectedWheel + expectedRoll,
      `canvas frame(s) for ${testCase.id}`, TIMEOUT_MS);

    /**
     * Collect the first frame per key for one widget type.
     *
     * @param {string} type - `widget_type` to select.
     * @returns {VisualFrame[]} Frames for that widget type.
     */
    const framesOf = (type) => {
      const seen = new Set();
      const found = [];
      for (const image of fresh()) {
        if (image.widget_type !== type || seen.has(image.widget_key)) continue;
        seen.add(image.widget_key);
        found.push(image);
      }
      return found;
    };
    const wheels = framesOf('_pitchwheel');
    const rolls = framesOf('_pianoroll');
    if (wheels.length !== expectedWheel) {
      throw new Error(`${testCase.id}: expected ${expectedWheel} pitchwheel frame(s), got ${wheels.length}`);
    }
    if (rolls.length !== expectedRoll) {
      throw new Error(`${testCase.id}: expected ${expectedRoll} piano-roll frame(s), got ${rolls.length}`);
    }
    const keys = new Set([...wheels, ...rolls].map((frame) => frame.widget_key));
    if (keys.size !== expectedWheel + expectedRoll) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...keys].join(', ')}`);
    }

    const hashes = [];
    for (const frame of wheels) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      if (frame.width !== 200 || frame.height !== 200) {
        throw new Error(`${testCase.id}: expected 200x200, got ${frame.width}x${frame.height}`);
      }
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
    }
    seen[testCase.id] = hashes;
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${wheels.length} frame(s), ${hashes.join(', ')})`);
  }

  const baselineHash = seen.baseline[0];
  const changed = new Set(Object.entries(seen)
    .filter(([id, hashes]) => id !== 'baseline' && hashes[0] !== baselineHash)
    .map(([id]) => id));
  for (const id of CHANGED) {
    if (!changed.has(id)) {
      throw new Error(`${id}: setting produced the baseline frame`);
    }
  }
  if (changed.has('invalid-values')) {
    throw new Error('invalid-values: invalid values changed the baseline frame');
  }
  for (const id of NO_OPS) {
    if (changed.has(id)) {
      throw new Error(`${id}: expected no visible change in a refresh-only frame`);
    }
  }
  console.log(`PASS: ${changed.size} settings visibly changed the frame`);
  console.log(`PASS: ${CASES.length} pitchwheel settings cases rendered`);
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
