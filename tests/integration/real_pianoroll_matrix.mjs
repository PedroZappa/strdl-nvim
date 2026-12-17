#!/usr/bin/env node
/**
 * Systematic real-engine matrix for `_pianoroll()` painter settings.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_PIANOROLL=1`. It evaluates
 * each case in a real hidden/headless Chromium engine and is NEVER part of
 * `make check` or `make verify`. Cases use refresh-only, no-autostart haps, so
 * audio consent is intentionally not granted and a silent baseline still
 * proves option forwarding. No visible window, network fetch, telemetry or
 * composition data leaves the machine.
 *
 * @module tests/integration.real_pianoroll_matrix
 */
// Opt-in systematic _pianoroll() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _pianoroll frame. No audio consent, visible window, network or telemetry.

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
 * Upper bound in milliseconds for each case's canvas frame to appear.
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
if (process.env.STRDL_REAL_PIANOROLL !== '1') {
  skip('real pianoroll matrix disabled; set STRDL_REAL_PIANOROLL=1');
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
 * Base pattern every pianoroll case wraps with a widget call.
 */
const PATTERN = 'note("c4 e4 g4 b4")';
/**
 * Build one pianoroll matrix case from an id and a settings literal.
 *
 * @param {string} id - Stable case id used for logging and hash comparison.
 * @param {string} settings - Argument text inserted into the `_pianoroll()` call.
 * @returns {{id: string, code: string, sameAs?: string}} Case descriptor for the matrix loop.
 */
const option = (id, settings) => ({ id, code: `${PATTERN}._pianoroll(${settings})` });

/**
 * Ordered pianoroll settings cases exercised by the matrix loop.
 *
 * Each entry supplies an id, Strudel source and optional expectations such as
 * `sameAs`. The baseline case must come first because later hashes compare
 * against it.
 */
// Authoritative option set: runtime-helper/public/vendor/@strudel/draw/dist/index.mjs
// (pianoroll wrapper + ee painter). ctx is a canvas object and cannot be
// expressed in a .strudel call; timeframe is deprecated but still parsed.
const CASES = [
  option('baseline', ''),

  // One non-default value per option.
  option('cycles-1', '{ cycles: 1 }'),
  option('playhead-0', '{ playhead: 0 }'),
  option('overscan-2', '{ overscan: 2 }'),
  option('hide-negative', '{ hideNegative: true }'),
  option('id-2', '{ id: 2 }'),
  option('flip-time', '{ flipTime: 1 }'),
  option('flip-values', '{ flipValues: 1 }'),
  option('inactive-color', '{ inactive: "#ff0000" }'),
  option('active-color', '{ active: "#00ff00" }'),
  option('background-color', '{ background: "#102030" }'),
  option('playhead-color', '{ playheadColor: "blue" }'),
  option('smear-half', '{ smear: 0.5 }'),
  option('min-midi', '{ minMidi: 40 }'),
  option('max-midi', '{ maxMidi: 70 }'),
  option('autorange', '{ autorange: 1 }'),
  option('timeframe-deprecated', '{ timeframe: 2 }'),
  option('fold-2', '{ fold: 2 }'),
  option('vertical', '{ vertical: true }'),
  option('labels', '{ labels: true }'),
  option('fill-0', '{ fill: 0 }'),
  option('fill-active', '{ fillActive: true }'),
  option('stroke-inactive', '{ strokeActive: false }'),
  option('stroke-color', '{ stroke: "yellow" }'),
  option('hide-inactive', '{ hideInactive: 1 }'),
  option('colorize-inactive', '{ colorizeInactive: 0 }'),
  option('font-family', '{ fontFamily: "monospace" }'),

  // Boundaries and extreme values.
  option('cycles-0', '{ cycles: 0 }'),
  option('cycles-8', '{ cycles: 8 }'),
  option('playhead-1', '{ playhead: 1 }'),
  option('min-max-inverted', '{ minMidi: 100, maxMidi: 20 }'),
  option('fold-0', '{ fold: 0 }'),
  option('smear-full', '{ smear: 1 }'),
  option('autorange-with-range', '{ autorange: 1, minMidi: 40, maxMidi: 70 }'),

  // Interactions between settings.
  option('vertical-labels-fill', '{ vertical: true, labels: true, fillActive: true }'),
  option('flip-hide-negative', '{ flipTime: 1, flipValues: 1, hideNegative: true }'),
  option('early-playhead-overscan', '{ cycles: 1, playhead: 0, overscan: 1 }'),
  option('outline-only', '{ fill: 0, strokeActive: false }'),
  option('hidden-inactive', '{ hideInactive: 1, colorizeInactive: 0 }'),
  option('fold-zero-labels', '{ fold: 0, labels: true }'),

  // Quoted commas/parentheses are covered by the Lua parser spec; Strudel's
  // own object parser rejects them, so they are not valid evaluation cases.
  {
    id: 'many-options',
    code: `${PATTERN}._pianoroll({ cycles: 2, playhead: 0.25, overscan: 1, `
      + `hideNegative: true, flipTime: 1, flipValues: 1, inactive: "#4444ff", `
      + `active: "#ffdd00", background: "#001122", playheadColor: "white", `
      + `smear: 0.25, minMidi: 30, maxMidi: 80, autorange: 1, fold: 2, `
      + `vertical: true, labels: true, fill: 1, fillActive: true, `
      + `strokeActive: false, stroke: "white", hideInactive: 0, `
      + `colorizeInactive: 1, fontFamily: "monospace" })`,
  },
  {
    // The LSP formatter turns the same call into a chained multi-line block.
    // Logical statement/call scanning must preserve every option and produce
    // the identical frame rather than an eval error or a default frame.
    id: 'formatted-many',
    sameAs: 'many-options',
    code: `${PATTERN}
  ._pianoroll(
    {
      cycles: 2,
      playhead: 0.25,
      overscan: 1,
      hideNegative: true,
      flipTime: 1,
      flipValues: 1,
      inactive: "#4444ff",
      active: "#ffdd00",
      background: "#001122",
      playheadColor: "white",
      smear: 0.25,
      minMidi: 30,
      maxMidi: 80,
      autorange: 1,
      fold: 2,
      vertical: true,
      labels: true,
      fill: 1,
      fillActive: true,
      strokeActive: false,
      stroke: "white",
      hideInactive: 0,
      colorizeInactive: 1,
      fontFamily: "monospace",
    },
  )`,
  },
];

/**
 * Case ids whose settings must visibly change the captured frame.
 *
 * Cases outside this set are expected to stay hash-identical to the baseline
 * in this no-audio, fixed-time capture, but must still emit a valid PNG.
 */
// Settings that must visibly change the frame under this no-audio, fixed-time
// capture. The rest are intentionally no-ops in a single static frame (smear,
// overscan, ranges already containing the notes, labels-dependent font, etc.).
// hideNegative is applied by the hidden page: the raw painter ignores it, so
// dropping negative-onset haps must change the captured frame.
const CHANGED = new Set([
  // `id` is intentionally not forwarded to the raw painter: captured haps
  // carry no matching tag, so it would filter out every note.
  'cycles-1', 'playhead-0', 'hide-negative', 'flip-time', 'flip-values',
  'inactive-color', 'active-color', 'background-color', 'playhead-color',
  'timeframe-deprecated', 'vertical', 'labels', 'fill-0', 'stroke-inactive',
  'stroke-color', 'hide-inactive', 'cycles-0', 'cycles-8', 'playhead-1',
  'fold-0', 'vertical-labels-fill', 'flip-hide-negative',
  'early-playhead-overscan', 'outline-only', 'hidden-inactive',
  'fold-zero-labels', 'many-options',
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
 * Run every pianoroll settings case through the real hidden engine.
 *
 * Evaluates each case, waits for its canvas frame, hashes the PNG and compares
 * it with the baseline or an earlier case as the descriptor requires. Also
 * validates frame dimensions and the absence of eval errors.
 *
 * @returns {Promise<void>} Resolves once all cases have been rendered.
 * @throws {Error} When a case fails, emits no frame or hashes unexpectedly.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({ emit, chromium, engineFactory })));
  console.log(`INFO: systematic pianoroll settings matrix (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');

  let baselineHash = null;
  const hashesById = new Map();
  for (const testCase of CASES) {
    const before = images.length;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    await waitFor(() => images.slice(before).some((image) => image.widget_type === '_pianoroll'
      && image.source === 'canvas'), `canvas frame for ${testCase.id}`, TIMEOUT_MS);
    const frame = /** @type {VisualFrame} */ (images.slice(before).find((image) => image.widget_type === '_pianoroll'
      && image.source === 'canvas'));
    if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
    const png = fs.readFileSync(frame.path);
    const bytes = png.length;
    const hash = crypto.createHash('sha256').update(png).digest('hex').slice(0, 12);
    if (bytes < 64) throw new Error(`${testCase.id}: empty PNG frame`);
    hashesById.set(testCase.id, hash);
    if (testCase.sameAs && hashesById.get(testCase.sameAs) !== hash) {
      throw new Error(`${testCase.id}: expected the same frame as ${testCase.sameAs}`);
    }
    if (testCase.id === 'baseline') {
      baselineHash = hash;
    } else if (CHANGED.has(testCase.id) && hash === baselineHash) {
      throw new Error(`${testCase.id}: setting produced the baseline frame; options were ignored`);
    }
    if (CHANGED.has(testCase.id) && !baselineHash) {
      throw new Error(`${testCase.id}: changed case ran before baseline`);
    }
    for (const key of ['width', 'height']) {
      const dimension = /** @type {Record<string, number>} */ (/** @type {unknown} */ (frame))[key];
      if (!Number.isInteger(dimension) || dimension < 1 || dimension > 1024) {
        throw new Error(`${testCase.id}: invalid ${key} ${dimension}`);
      }
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${bytes} bytes, ${frame.width}x${frame.height}, ${hash})`);
  }

  console.log(`PASS: ${CASES.length} pianoroll settings cases rendered`);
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
