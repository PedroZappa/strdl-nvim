#!/usr/bin/env node
/**
 * Systematic real-engine matrix for `_punchcard()` painter settings.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_PUNCHCARD=1`. It evaluates
 * each case in a real hidden/headless Chromium engine and is NEVER part of
 * `make check` or `make verify`. Cases use refresh-only, no-autostart haps, so
 * audio consent is intentionally not granted and a silent baseline still
 * proves option forwarding. No visible window, network fetch, telemetry or
 * composition data leaves the machine.
 *
 * @module tests/integration.real_punchcard_matrix
 */
// Opt-in systematic _punchcard() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _punchcard frame. No audio consent, visible window, network or telemetry.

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
if (process.env.STRDL_REAL_PUNCHCARD !== '1') {
  skip('real punchcard matrix disabled; set STRDL_REAL_PUNCHCARD=1');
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
 * Base pattern every punchcard case wraps with a widget call.
 */
const PATTERN = 'note("c4 e4 g4 b4").gain(0.02)';
/**
 * Build a punchcard call from a settings literal for the base pattern.
 *
 * @param {string} settings - Argument text inserted into the `_punchcard()` call.
 * @returns {string} Strudel source for one matrix case.
 */
const card = (settings) => `${PATTERN}._punchcard(${settings})`;
/**
 * Ordered punchcard settings cases exercised by the matrix loop.
 *
 * Each entry supplies an id, Strudel source and optional expectations such as
 * `frames` or `sameAsBaseline`. The baseline case must come first because later
 * hashes compare against it.
 */
const CASES = [
  { id: 'baseline', code: card('') },

  // One non-default value per documented painter setting.
  { id: 'fold-0', code: card('{ fold: 0, minMidi: 36, maxMidi: 72 }') },
  { id: 'vertical', code: card('{ vertical: 1 }') },
  { id: 'labels', code: card('{ labels: 1 }') },
  { id: 'flip-time', code: card('{ flipTime: 1 }') },
  { id: 'flip-values', code: card('{ flipValues: 1 }') },
  { id: 'active-color', code: card('{ active: "#ff0000" }') },
  { id: 'inactive-color', code: card('{ inactive: "#0000ff" }') },
  { id: 'background-color', code: card('{ background: "#102030" }') },
  { id: 'playhead-color', code: card('{ playheadColor: "yellow" }') },
  { id: 'fill-0', code: card('{ fill: 0, stroke: "white" }') },
  { id: 'fill-active', code: card('{ fillActive: true }') },
  { id: 'stroke-inactive', code: card('{ strokeActive: false }') },
  { id: 'hide-inactive', code: card('{ hideInactive: 1 }') },
  { id: 'colorize-inactive', code: card('{ colorizeInactive: 0 }'), sameAsBaseline: true },
  { id: 'hide-negative', code: card('{ hideNegative: true }') },
  { id: 'smear-half', code: card('{ smear: 0.5 }'), sameAsBaseline: true },
  { id: 'font-family', code: card('{ fontFamily: "monospace" }'), sameAsBaseline: true },

  // Deliberate no-ops in this wrapper: the painter derives cycles/playhead from
  // the fixed timeframe and captures haps carry no REPL tag. Both must still
  // render the same frame as baseline rather than dropping every note.
  { id: 'cycles-noop', code: card('{ cycles: 8 }'), sameAsBaseline: true },
  { id: 'playhead-noop', code: card('{ playhead: 0 }'), sameAsBaseline: true },
  { id: 'id-noop', code: card('{ id: 2 }'), sameAsBaseline: true },

  // Boundaries and interactions.
  { id: 'min-midi', code: card('{ fold: 0, minMidi: 40 }') },
  { id: 'max-midi', code: card('{ fold: 0, maxMidi: 70 }') },
  { id: 'timeframe-deprecated', code: card('{ timeframe: 2 }') },
  { id: 'labels-vertical', code: card('{ labels: true, vertical: true }') },
  { id: 'flip-hide-negative', code: card('{ flipTime: 1, flipValues: 1, hideNegative: true }') },
  {
    id: 'many-options',
    code: card('{ active: "#ffdd00", inactive: "#4444ff", background: "#001122", playheadColor: "white", fold: 2, vertical: true, labels: true, fill: 1, fillActive: true, strokeActive: false, stroke: "white", hideInactive: 0, colorizeInactive: 1, fontFamily: "monospace", minMidi: 30, maxMidi: 80, autorange: 1, smear: 0.25 }'),
  },
  {
    id: 'two-cards',
    code: `${PATTERN}._punchcard({ labels: 1 })\n${PATTERN}._punchcard({ vertical: 1 })`,
    frames: 2,
  },
];

/**
 * Case ids whose settings must visibly change the captured frame.
 *
 * Cases marked `sameAsBaseline` are wrapper no-ops or cannot change a silent
 * frame and must stay hash-identical to the baseline.
 */
// Settings that must visibly change a static frame. Cases marked sameAsBaseline
// are either wrapper no-ops (cycles/playhead/id) or settings that cannot change
// a silent, label-free frame (colorizeInactive, smear, fontFamily); they must
// still match baseline exactly. hideNegative now filters negative onsets and
// is expected to change the frame.
const CHANGED = new Set([
  'fold-0', 'vertical', 'labels', 'flip-time', 'flip-values',
  'active-color', 'inactive-color', 'background-color', 'playhead-color',
  'fill-0', 'fill-active', 'stroke-inactive', 'hide-inactive',
  'min-midi', 'max-midi', 'timeframe-deprecated', 'labels-vertical',
  'hide-negative', 'flip-hide-negative', 'many-options',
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
 * Run every punchcard settings case through the real hidden engine.
 *
 * Evaluates each case, waits for the expected number of distinct canvas frames,
 * hashes their PNGs and compares them with the baseline according to the case
 * descriptor. Also checks widget-key uniqueness and frame dimensions.
 *
 * @returns {Promise<void>} Resolves once all cases have been rendered.
 * @throws {Error} When a case fails or its frames do not match expectations.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: systematic punchcard settings matrix (Node ${process.versions.node})`);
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
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    /**
     * Select punchcard canvas frames emitted since this case started.
     *
     * @returns {VisualFrame[]} Visual-image params captured after `before`.
     */
    const fresh = () => images.slice(before).filter((image) => image.widget_type === '_punchcard'
      && image.source === 'canvas');
    await waitFor(() => new Set(fresh().map((image) => image.widget_key)).size >= expected,
      `canvas frame(s) for ${testCase.id}`, TIMEOUT_MS);
    const seen = new Set();
    const frames = [];
    for (const frame of fresh()) {
      if (seen.has(frame.widget_key)) continue;
      seen.add(frame.widget_key);
      frames.push(frame);
    }
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} frame(s), got ${frames.length}`);
    }
    if (expected > 1 && seen.size !== expected) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...seen].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      for (const key of ['width', 'height']) {
        const dimension = /** @type {Record<string, number>} */ (/** @type {unknown} */ (frame))[key];
        if (!Number.isInteger(dimension) || dimension < 1 || dimension > 1024) {
          throw new Error(`${testCase.id}: invalid ${key} ${dimension}`);
        }
      }
    }
    if (testCase.id === 'baseline') {
      baselineHash = hashes[0];
    } else if (testCase.sameAsBaseline) {
      if (hashes[0] !== baselineHash) {
        throw new Error(`${testCase.id}: no-op setting changed the frame`);
      }
    } else if (CHANGED.has(testCase.id) && hashes[0] === baselineHash) {
      throw new Error(`${testCase.id}: setting produced the baseline frame; options were ignored`);
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} punchcard settings cases rendered`);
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
