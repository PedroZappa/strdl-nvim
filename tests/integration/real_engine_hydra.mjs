#!/usr/bin/env node
/**
 * Real Hydra frame-capture verification against the hidden engine.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_ENGINE=1`. It launches a real
 * hidden/headless Chromium engine with local Hydra assets and is NEVER part of
 * `make check` or `make verify`. Evaluation uses `autostart: false`, so no
 * audio consent is granted. All capture stays local: no visible window,
 * network fetch, telemetry or composition data leaves the machine.
 *
 * @module tests/integration.real_engine_hydra
 */
// Opt-in real Hydra capture verification. This script is never called by
// tests/run.sh or make check/verify. It drives the hidden local engine only.

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';
import { pngHasVisiblePixels } from '../helper/png-pixels.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');


/**
 * Parameters carried by a `visual_frame` event.
 *
 * @typedef {object} DrawFrameParams
 * @property {string} data - Base64-encoded PNG payload.
 * @property {string} stream_id - Visual stream identifier.
 * @property {string} source - Visual source, such as `draw`.
 * @property {string} [view] - Visual view name.
 * @property {string} [window] - Visual URI of the stream.
 * @property {number} seq - Monotonic frame sequence number.
 * @property {number} width - Frame width in pixels.
 * @property {number} height - Frame height in pixels.
 * @property {number} bytes - Declared PNG byte count.
 */

/**
 * Draw-frame metadata captured from a `visual_frame` event.
 *
 * @typedef {object} DrawFrame
 * @property {string} stream_id - Visual stream identifier.
 * @property {string} source - Visual source, such as `draw`.
 * @property {string} [view] - Visual view name.
 * @property {string} [window] - Visual URI of the stream.
 * @property {number} seq - Monotonic frame sequence number.
 * @property {number} width - Frame width in pixels.
 * @property {number} height - Frame height in pixels.
 * @property {number} bytes - Measured PNG byte count.
 * @property {number} declared_bytes - Byte count declared by the helper.
 * @property {string} png_signature - First eight PNG bytes as hex.
 */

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
 * @property {string} source - Frame source, such as `canvas` or `hydra`.
 * @property {number} [seq] - Monotonic frame sequence number.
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
  skip('real Hydra verification is disabled; set STRDL_REAL_ENGINE=1');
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
  'public/vendor/@strudel/hydra.js',
  'public/vendor/@strudel/hydra/dist/index.mjs',
  'public/vendor/hydra-synth/dist/hydra-synth.js',
].filter((relative) => !fs.existsSync(path.join(HELPER_DIR, relative)));
if (missingAssets.length > 0) {
  skip(`local Hydra assets are missing: ${missingAssets.join(', ')}`);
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
 * Local directory for bridged PNG frames and their manifest.
 *
 * The wizard can supply a directory to replay real frames in a terminal;
 * otherwise a private temp directory is used and removed after the check.
 */
const frameDir = process.env.STRDL_HYDRA_FRAME_DIR
  || fs.mkdtempSync(path.join(os.tmpdir(), 'strdl-hydra-check-'));
const ownFrameDir = process.env.STRDL_HYDRA_FRAME_DIR ? false : true;
fs.mkdirSync(frameDir, { recursive: true });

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
      setTimeout(check, 50);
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
 * Captured Hydra frame metadata and eval-error messages.
 */
/** @type {DrawFrame[]} */ const frames = [];
/** @type {VisualFrame[]} */ const visualImages = [];
/** @type {string[]} */ const evalErrors = [];
/** @type {DispatcherHandle|null} */ let dispatcher = null;
let nextId = 1;

/**
 * Collect Hydra frame metadata and eval-error messages from helper events.
 *
 * Decodes base64 `visual_frame` data only to measure its byte length and PNG
 * signature, then records stream/view/window metadata for the assertions.
 * Bridged `visual_image` params and `eval_error` messages are stored in their
 * own collectors; other events are ignored.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; the collectors are mutated.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_frame') {
    const params = /** @type {DrawFrameParams} */ (envelope.params || {});
    const decoded = Buffer.from(typeof params.data === 'string' ? params.data : '', 'base64');
    frames.push({
      stream_id: params.stream_id,
      source: params.source,
      view: params.view,
      window: params.window,
      seq: params.seq,
      width: params.width,
      height: params.height,
      bytes: decoded.length,
      declared_bytes: params.bytes,
      png_signature: decoded.subarray(0, 8).toString('hex'),
    });
    return;
  }
  if (envelope.event === 'visual_image') {
    visualImages.push(/** @type {VisualFrame} */ (envelope.params || {}));
    return;
  }
  if (envelope.event === 'eval_error') {
    evalErrors.push(String(/** @type {Record<string, unknown>} */ (envelope.params || {}).message || 'eval_error'));
  }
}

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
 * Run the real Hydra capture sequence against the hidden engine.
 *
 * Handshakes, connects, evaluates an initHydra pattern with no autostart,
 * starts the Hydra visual stream, waits for a real PNG frame and its bridged
 * bounded `visual_image`, validates both, then stops the stream and quits.
 *
 * @returns {Promise<void>} Resolves after the helper has been closed.
 * @throws {Error} When evaluation, stream metadata or frame validation fails.
 */
async function main() {
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({
    emit,
    chromium,
    launch_args: ['--enable-webgl', '--enable-unsafe-swiftshader'],
    visual_image_dir: frameDir ?? undefined,
  })));
  console.log(`INFO: real Hydra capture verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio autostart, network fetch, or telemetry');

  const hello = expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');

  const code = [
    'await initHydra({ detectAudio: false });',
    'osc(10, 0.1, 1.2).out(o0);',
    'note("bd sd").gain(0.001)',
  ].join('\n');
  const evaluated = expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1,
      scope: 'buffer',
      autostart: false,
      should_hush: false,
      fragment_context: 'definitions',
      session: 'default',
    },
  }), 'evaluate');
  if (evaluated.ok !== true) {
    throw new Error(`Hydra evaluation did not succeed: ${evaluated.eval_error ?? 'unknown error'}`);
  }
  if (evalErrors.length > 0) {
    throw new Error(`helper emitted eval_error: ${evalErrors.join(', ')}`);
  }

  expectOk(await dispatch('configure_visual', {
    fps: 4,
    pause_when_hidden: false,
    sources: {
      hydra: { enabled: true, view: 'hydra', max_width: 160, max_height: 90 },
    },
  }), 'configure_visual');
  const started = expectOk(await dispatch('start_visual', {
    source: 'hydra',
    view: 'hydra',
    window: 'strdl://visual/hydra',
    fps: 4,
  }), 'start_visual');
  if (started.stream_id !== 'hydra-1') {
    throw new Error(`unexpected Hydra stream: ${JSON.stringify(started)}`);
  }

  await waitFor(() => frames.length > 0, 'a real Hydra visual_frame', 30000);
  const frame = frames[0];
  if (frame.stream_id !== started.stream_id || frame.source !== 'hydra'
    || frame.view !== 'hydra' || frame.window !== 'strdl://visual/hydra') {
    throw new Error(`unexpected Hydra frame metadata: ${JSON.stringify(frame)}`);
  }
  if (!Number.isInteger(frame.seq) || frame.seq < 1) {
    throw new Error(`invalid Hydra frame sequence: ${frame.seq}`);
  }
  if (!Number.isInteger(frame.width) || frame.width <= 0
    || !Number.isInteger(frame.height) || frame.height <= 0) {
    throw new Error(`invalid Hydra frame dimensions: ${frame.width}x${frame.height}`);
  }
  if (frame.png_signature !== '89504e470d0a1a0a') {
    throw new Error('Hydra frame payload is not a PNG');
  }
  if (frame.bytes !== frame.declared_bytes || frame.bytes <= 0) {
    throw new Error('Hydra frame byte count does not match payload');
  }
  console.log(`INFO: handshake protocol=${hello.protocol_version} chromium=${hello.chromium_version}`);
  console.log(`INFO: hydra_frame seq=${frame.seq} canvas=${frame.width}x${frame.height} bytes=${frame.bytes}`);

  await waitFor(() => visualImages.length >= 3, 'three local Hydra visual_image frames', 10000);
  // Only the latest frame path for a stream is retained (bounded temp cleanup),
  // so validate the newest emitted frame rather than an earlier replaced one.
  const image = visualImages[visualImages.length - 1];
  if (image.source !== 'hydra' || image.widget_type !== 'hydra'
    || image.widget_key !== 'hydra:0' || image.view !== 'hydra'
    || image.window !== 'strdl://visual/hydra') {
    throw new Error(`unexpected Hydra visual_image metadata: ${JSON.stringify(image)}`);
  }
  if (typeof image.path !== 'string' || image.path.length === 0) {
    throw new Error('Hydra visual_image has no local PNG path');
  }
  if ('data' in image) {
    throw new Error('Hydra visual_image carried base64 payload bytes');
  }
  const matching = frames.find((item) => item.seq === image.seq) || frames[frames.length - 1];
  const saved = fs.readFileSync(image.path);
  if (saved.length === 0 || saved.length > matching.bytes) {
    throw new Error(`unexpected Hydra visual_image size: ${saved.length} bytes`);
  }
  if (saved.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a') {
    throw new Error('Hydra visual_image path is not a PNG');
  }
  if (!pngHasVisiblePixels(saved)) {
    throw new Error('Hydra frame is fully transparent; WebGL capture is outside its render loop');
  }
  console.log(`INFO: visual_image seq=${image.seq} local_png=${saved.length} bytes (visible pixels)`);
  const manifest = visualImages
    .filter((item) => fs.existsSync(item.path))
    .map((item) => ({
      path: item.path,
      seq: item.seq,
      width: item.width,
      height: item.height,
      bytes: fs.statSync(item.path).size,
    }));
  const manifestPath = path.join(frameDir, 'manifest.json');
  fs.writeFileSync(manifestPath, JSON.stringify(manifest));
  console.log(`INFO: frame manifest written: ${manifest.length} local PNG(s)`);

  const nvim = process.env.NVIM || 'nvim';
  const child = spawnSync(nvim, [
    '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE',
    '-l', path.join(HERE, 'hydra_visual_inline.lua'),
  ], {
    cwd: path.resolve(HERE, '../..'),
    env: {
      ...process.env,
      STRDL_ROOT: path.resolve(HERE, '../..'),
      STRDL_HYDRA_MANIFEST: manifestPath,
    },
    encoding: 'utf8',
    timeout: 60000,
  });
  if (child.status !== 0) {
    throw new Error(`Neovim inline check failed: ${child.stderr || child.stdout}`);
  }
  const inlineLine = (child.stdout || '').split('\n')
    .find((entry) => entry.startsWith('HYDRA_INLINE_RESULT '));
  if (!inlineLine) {
    throw new Error('Neovim inline check did not print a result');
  }
  const inline = JSON.parse(inlineLine.slice('HYDRA_INLINE_RESULT '.length));
  if (inline.renders < 1 || inline.last_seq !== manifest[manifest.length - 1].seq) {
    throw new Error(`real Hydra frame did not reach the Neovim inline path: ${JSON.stringify(inline)}`);
  }
  console.log(`INFO: Neovim inline path rendered ${inline.renders} real Hydra frame(s), seq=${inline.last_seq}`);
  if (ownFrameDir) {
    fs.rmSync(frameDir, { recursive: true, force: true });
  }

  const stopped = expectOk(await dispatch('stop_visual', { source: 'hydra' }), 'stop_visual');
  if (stopped.stopped !== true) {
    throw new Error('Hydra visual did not stop');
  }
  expectOk(await dispatch('quit', {}), 'quit');
  await /** @type {DispatcherHandle} */ (dispatcher).close();
  console.log('PASS: real local Hydra frame bridged to a bounded visual_image without network access');
}

main().catch(async (error) => {
  if (dispatcher) {
    await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
  }
  if (ownFrameDir) {
    fs.rmSync(frameDir, { recursive: true, force: true });
  }
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
