#!/usr/bin/env node
/**
 * Local performance baseline for the R-108 Hydra visual hop.
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_ENGINE=1`. It captures real
 * Hydra frames from the hidden page, measures generation, PNG encoding and
 * local `visual_image` transport, then feeds the saved PNGs through the shipped
 * Neovim image renderer with a fake `vim.ui.img` API in idle and active-editing
 * scenarios. Nothing is installed, no browser window is shown and no data
 * leaves the machine. This script is never called by `make check`/`verify`.
 *
 * @module tests.integration.visual_engine_baseline
 */

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';
import { pngHasVisiblePixels } from '../helper/png-pixels.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const REPO = path.resolve(HERE, '../..');
const HELPER_DIR = path.join(REPO, 'runtime-helper');
const LUA_SCRIPT = path.join(HERE, 'visual_engine_baseline.lua');

/**
 * Number of real Hydra frames captured for the baseline.
 */
const FRAME_TARGET = 24;

/**
 * Print a SKIP notice and terminate with success when a gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('visual engine baseline is disabled; set STRDL_REAL_ENGINE=1');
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

/**
 * Decoded helper envelope: request, response or event.
 *
 * @typedef {object} Envelope
 * @property {string} [version] - Protocol version on protocol messages.
 * @property {number} [id] - Request identifier.
 * @property {string} [event] - Event name on event envelopes.
 * @property {Record<string, unknown>} [params] - Parameters on events.
 * @property {boolean} [ok] - Success flag on response envelopes.
 * @property {Record<string, unknown>} [result] - Result payload on success.
 * @property {{code?: string, message?: string}} [error] - Error descriptor.
 */

/**
 * One captured frame with its arrival time and metadata.
 *
 * @typedef {object} FrameSample
 * @property {number} seq - Monotonic frame sequence.
 * @property {number} ts_ms - Helper capture timestamp.
 * @property {number} arrival - Node-side event arrival time in milliseconds.
 * @property {number} bytes - Decoded PNG size.
 * @property {number} width - Frame width in pixels.
 * @property {number} height - Frame height in pixels.
 * @property {string} path - Local PNG path for the bridged image.
 * @property {Buffer} [png] - Snapshotted PNG bytes for visual_image frames.
 */

/**
 * Neovim-side baseline result parsed from the Lua probe.
 *
 * @typedef {object} LuaBaseline
 * @property {string} schema - Result schema identifier.
 * @property {number} frames - Number of frames fed to Neovim.
 * @property {{samples: number[], ticks: number, failures: string[]}} idle -
 *   Idle-scenario render samples, timer ticks and failures.
 * @property {{samples: number[], ticks: number, failures: string[]}} editing -
 *   Active-editing-scenario measurements.
 * @property {{create: number, update: number, delete: number}} calls - Fake
 *   image placement counts.
 */

/**
 * Poll a predicate until it succeeds or the deadline expires.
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
     * @returns {void} No value; settles the outer promise instead.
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
 * @param {Envelope|null|undefined} response - Decoded response envelope.
 * @param {string} method - Method name used to prefix error messages.
 * @returns {Record<string, unknown>} The response result, or an empty object.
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
  return /** @type {Record<string, unknown>} */ (response.result || {});
}

/**
 * Compute a nearest-rank percentile over a sample list.
 *
 * @param {number[]} values - Duration samples in milliseconds.
 * @param {number} rank - Percentile in the range 0..100.
 * @returns {number} The percentile value, or 0 for an empty list.
 */
function percentile(values, rank) {
  if (values.length === 0) {
    return 0;
  }
  const sorted = values.slice().sort((a, b) => a - b);
  const index = Math.min(sorted.length - 1, Math.max(0, Math.ceil(rank / 100 * sorted.length) - 1));
  return sorted[index];
}

/** @type {FrameSample[]} */ const frames = [];
/** @type {FrameSample[]} */ const images = [];
/** @type {number[]} */ const encodeSamples = [];
/** @type {Envelope|null} */ let dispatcher = null;
/** @type {{evaluate: Callable}|null} */
let capturedPage = null;
let nextId = 1;

/**
 * Collect timed frame and image events from the helper.
 *
 * Arrival times use `performance.now()` so transport latency can be measured
 * without adding a protocol field. Other events are ignored.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No value; the collectors are mutated.
 */
function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') {
    return;
  }
  const params = /** @type {Record<string, unknown>} */ (envelope.params || {});
  if (envelope.event === 'visual_frame') {
    frames.push({
      seq: /** @type {number} */ (params.seq),
      ts_ms: /** @type {number} */ (params.ts_ms),
      arrival: performance.now(),
      bytes: /** @type {number} */ (params.bytes),
      width: /** @type {number} */ (params.width),
      height: /** @type {number} */ (params.height),
      path: '',
    });
  } else if (envelope.event === 'visual_image') {
    const filePath = /** @type {string} */ (params.path);
    // The helper unlinks replaced frames for the same stream, so snapshot the
    // PNG bytes while this emitted path still exists.
    const png = /** @type {Buffer} */ (fs.readFileSync(filePath));
    images.push({
      seq: /** @type {number} */ (params.seq),
      ts_ms: 0,
      arrival: performance.now(),
      bytes: /** @type {number} */ (params.bytes ?? 0),
      width: /** @type {number} */ (params.width),
      height: /** @type {number} */ (params.height),
      path: filePath,
      png,
    });
  }
}

/**
 * Build an engine factory that instruments page-side PNG encoding.
 *
 * Wraps `HTMLCanvasElement.toDataURL` in the hidden page so encoding time is
 * recorded per capture. The real engine and browser still own evaluation,
 * capture and cleanup; no extra process or package is introduced.
 *
 * @param {Record<string, unknown>} resolved - Resolved helper options.
 * @param {{session?: string}} options.session - Session id in the session object.
 * @returns {Promise<object>} Engine whose close() tears down page and browser.
 */
const engineFactory = async (resolved, { session }) => {
  const hidden = await createBrowser({
    ...resolved,
    chromium,
    launch_args: ['--enable-webgl', '--enable-unsafe-swiftshader'],
    onPage: async (page) => {
      capturedPage = /** @type {{evaluate: Callable}} */ (/** @type {unknown} */ (page));
      await page.addInitScript(() => {
        /** @type {Record<string, unknown>} */ (globalThis).__strdlEncodeSamples = [];
        const original = HTMLCanvasElement.prototype.toDataURL;
        HTMLCanvasElement.prototype.toDataURL = /** @type {(type?: string, quality?: number) => string} */ (
          function (type, quality) {
            const started = performance.now();
            try {
              return original.call(this, type, quality);
            } finally {
              const samples = /** @type {number[]} */ (
                /** @type {Record<string, unknown>} */ (globalThis).__strdlEncodeSamples
              );
              samples.push(performance.now() - started);
            }
          }
        );
      });
    },
  });
  const real = createEngine(hidden.page, { session });
  return {
    ...real,
    /**
     * Close the real engine and hidden browser in order.
     *
     * @returns {Promise<void>} Resolves after both resources are closed.
     */
    async close() {
      await real.close();
      await hidden.close();
    },
  };
};

/**
 * Send a protocol request with a monotonically increasing id.
 *
 * @param {string} method - Non-empty protocol method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} Response envelope from the helper.
 */
function dispatch(method, params = {}) {
  const handle = /** @type {{dispatch: Callable}} */ (/** @type {unknown} */ (dispatcher));
  return /** @type {Promise<Envelope>} */ (handle.dispatch(request(nextId++, method, params)));
}

/**
 * Run the real capture and Neovim baseline sequence.
 *
 * Evaluates an initHydra pattern with no autostart, captures real frames with
 * the opt-in bridge, computes stage latency percentiles, then invokes the
 * shipped Neovim renderer with the saved PNGs and prints an advisory table.
 *
 * @returns {Promise<void>} Resolves after all local measurements are printed.
 * @throws {Error} When capture, transport or Neovim measurement fails.
 */
async function main() {
  const dir = await fs.promises.mkdtemp(path.join(os.tmpdir(), 'strdl-visual-baseline-'));
  try {
    dispatcher = /** @type {Envelope|null} */ (/** @type {unknown} */ (createDispatcher({
      emit,
      engineFactory,
      visual_image_dir: dir,
    })));
    console.log(`INFO: visual engine baseline (Node ${process.versions.node}, local page only)`);

    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const evaluated = expectOk(await dispatch('evaluate', {
      code: [
        'await initHydra({ detectAudio: false });',
        'osc(10, 0.1, 1.2).out(o0);',
      ].join('\n'),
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
    expectOk(await dispatch('configure_visual', {
      fps: 8,
      pause_when_hidden: false,
      sources: { hydra: { enabled: true, view: 'hydra', max_width: 160, max_height: 90 } },
    }), 'configure_visual');
    const started = expectOk(await dispatch('start_visual', {
      source: 'hydra', view: 'hydra', window: 'strdl://visual/hydra', fps: 8,
    }), 'start_visual');
    if (started.stream_id !== 'hydra-1') {
      throw new Error(`unexpected Hydra stream: ${JSON.stringify(started)}`);
    }
    await waitFor(() => frames.length >= FRAME_TARGET && images.length >= FRAME_TARGET,
      `${FRAME_TARGET} real Hydra frames and local images`, 30000);
    expectOk(await dispatch('stop_visual', { source: 'hydra' }), 'stop_visual');

    const page = /** @type {NonNullable<typeof capturedPage>} */ (capturedPage);
    const measured = /** @type {number[]} */ (await page.evaluate(() => (
      /** @type {Record<string, unknown>} */ (globalThis).__strdlEncodeSamples
    )));
    for (const value of measured) {
      if (typeof value === 'number' && Number.isFinite(value) && value > 0) {
        encodeSamples.push(value);
      }
    }
    if (encodeSamples.length === 0) {
      throw new Error('no PNG encoding samples were captured');
    }
    expectOk(await dispatch('quit', {}), 'quit');
    await /** @type {{close: Callable}} */ (/** @type {unknown} */ (dispatcher)).close();

    const generation = [];
    for (let index = 1; index < frames.length; index += 1) {
      generation.push(frames[index].ts_ms - frames[index - 1].ts_ms);
    }
    const transport = [];
    const bySeq = new Map(frames.map((frame) => [frame.seq, frame]));
    for (const image of images) {
      const frame = bySeq.get(image.seq);
      if (frame) {
        transport.push(image.arrival - frame.arrival);
      }
    }

    for (const image of images.slice(0, FRAME_TARGET)) {
      const png = /** @type {Buffer} */ (image.png);
      if (!pngHasVisiblePixels(png)) {
        throw new Error('a Hydra frame was fully transparent; capture is outside its render loop');
      }
    }
    // Persist snapshotted frame bytes to stable paths: the helper unlinks
    // replaced stream frames, but the Neovim baseline reads manifest paths.
    const manifest = images.slice(0, FRAME_TARGET).map((image, index) => {
      const png = /** @type {Buffer} */ (image.png);
      const stable = path.join(dir, `baseline-${String(index + 1).padStart(3, '0')}.png`);
      fs.writeFileSync(stable, png);
      return {
        path: stable,
        seq: image.seq,
        width: image.width,
        height: image.height,
        bytes: png.length,
      };
    });
    const manifestPath = path.join(dir, 'manifest.json');
    fs.writeFileSync(manifestPath, JSON.stringify(manifest));

    const nvim = process.env.NVIM || 'nvim';
    const child = spawnSync(nvim, [
      '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE', '-l', LUA_SCRIPT,
    ], {
      cwd: REPO,
      env: { ...process.env, STRDL_ROOT: REPO, STRDL_VISUAL_MANIFEST: manifestPath },
      encoding: 'utf8',
      timeout: 60000,
    });
    if (child.status !== 0) {
      throw new Error(`Neovim baseline failed: ${child.stderr || child.stdout}`);
    }
    const line = (child.stdout || '').split('\n').find((entry) => entry.startsWith('BASELINE_RESULT '));
    if (!line) {
      throw new Error('Neovim baseline did not print a result');
    }
    const result = /** @type {LuaBaseline} */ (JSON.parse(line.slice('BASELINE_RESULT '.length)));
    const failures = [...result.idle.failures, ...result.editing.failures];
    if (failures.length > 0) {
      throw new Error(`Neovim image renders failed: ${failures.join(', ')}`);
    }

    const fmt = /** @param {number[]} samples - Samples to summarise. */
      (samples) => `median ${percentile(samples, 50).toFixed(2)} ms / p95 ${percentile(samples, 95).toFixed(2)} ms`;
    console.log(`INFO: frames=${frames.length} images=${images.length} canvas=${frames[0].width}x${frames[0].height}`);
    console.log(`INFO: frame generation interval: ${fmt(generation)}`);
    console.log(`INFO: PNG encoding (page): ${fmt(encodeSamples)}`);
    console.log(`INFO: frame-to-image transport: ${fmt(transport)}`);
    console.log(`INFO: Neovim image update, idle: ${fmt(result.idle.samples)}; timer ticks=${result.idle.ticks}`);
    console.log(`INFO: Neovim image update, editing: ${fmt(result.editing.samples)}; timer ticks=${result.editing.ticks}`);
    console.log(`INFO: fake image calls: create=${result.calls.create} update=${result.calls.update} delete=${result.calls.delete}`);
    console.log('PASS: local visual engine baseline recorded; advisory only, no budget gate');
  } finally {
    await fs.promises.rm(dir, { recursive: true, force: true });
  }
}

main().catch(async (error) => {
  if (dispatcher) {
    const handle = /** @type {{close: () => Promise<void>}} */ (/** @type {unknown} */ (dispatcher));
    await handle.close().catch(() => {});
  }
  console.error(`FAIL: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
});
