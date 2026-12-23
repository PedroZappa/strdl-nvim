#!/usr/bin/env node
/**
 * Opt-in real hidden-engine check for underscoreless full-window draw methods.
 *
 * Evaluates all nine pinned full-window canvas methods plus the global
 * `pianoroll(expr)` form, verifies each emits bounded 960x540 PNG frames with
 * `presentation = 'background'`, checks the hidden page's full-window status,
 * and confirms stop/hush silence afterwards. Never gated by `make check`,
 * `make verify` or CI; local page only, no visible window or telemetry.
 *
 * @module tests.integration.real-full-window
 */
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');

/**
 * Print a SKIP notice and exit cleanly when an opt-in gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Never returns; exits with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_FULL_WINDOW !== '1') {
  skip('real full-window check disabled; set STRDL_REAL_FULL_WINDOW=1');
}

const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}

/**
 * Locate an executable on PATH without installing anything.
 *
 * @param {string} name - Executable name.
 * @returns {string|null} Absolute path, or null when absent.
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

/** Full-window method cases: source code and expected `widget_type`. */
/** @type {Array<[string, string]>} */
const CASES = [
  ['note("c4 e4 g4").pianoroll({ cycles: 2 })', 'pianoroll'],
  ['note("c4 e4").punchcard()', 'punchcard'],
  ['note("c4 e4").wordfall()', 'wordfall'],
  ['note("c4 e4").spiral()', 'spiral'],
  ['note("c4 e4").pitchwheel()', 'pitchwheel'],
  ['note("c4 e4").scope()', 'scope'],
  ['note("c4 e4").fscope()', 'fscope'],
  ['note("c4 e4").spectrum()', 'spectrum'],
  ['note("c4 e4").animate({ smear: 0.5 })', 'animate'],
  ['pianoroll(note("c4 e4"))', 'pianoroll'],
];

/**
 * Run all full-window cases against the real hidden engine and assert cleanup.
 *
 * @returns {Promise<void>} Resolves when every case passes.
 * @throws {Error} When a frame, status or teardown assertion fails.
 */
async function main() {
  /** @type {Array<Record<string, any>>} */
  const frames = [];
  /** @type {string[]} */
  const errors = [];
  /** @type {any} */
  let page = null;
  const dispatcher = createDispatcher(/** @type {object} */ ({
    chromium: chromium || undefined,
    emit: (/** @type {Record<string, any>} */ envelope) => {
      if (envelope.event === 'visual_image' && envelope.params?.presentation === 'background') {
        frames.push(/** @type {Record<string, any>} */ (envelope.params));
      }
      if (envelope.event === 'eval_error') {
        errors.push(`eval:${String(envelope.params?.message ?? 'eval_error')}`);
      }
      if (envelope.event === 'log' && envelope.params?.data?.code === 'full_window_paint_error') {
        errors.push(`paint:${String(envelope.params.data.message)}`);
      }
    },
    browserFactory: async (/** @type {Record<string, any>} */ resolved) => createBrowser({
      ...resolved,
      chromium: chromium || undefined,
      onPage: async (/** @type {any} */ opened) => {
        page = opened;
        if (typeof resolved.onPage === 'function') await resolved.onPage(opened);
      },
    }),
  }));
  let id = 1;
  /**
   * Send one versioned helper request.
   *
   * @param {string} method - Protocol method name.
   * @param {object} [params] - JSON-serialisable params.
   * @returns {Promise<object>} Response envelope.
   */
  const call = (method, params = {}) =>
    dispatcher.dispatch(request(id++, method, params));

  try {
    console.log(`INFO: real full-window check (Node ${process.versions.node})`);
    await call('hello', {});
    await call('connect', { provider: 'headless' });
    const audioState = await page.evaluate(() =>
      /** @type {{strudelMirror?: {audioState: () => string}}} */ (window)
        .strudelMirror?.audioState());
    if (audioState !== 'suspended') {
      throw new Error(`unexpected pre-consent AudioContext state: ${String(audioState)}`);
    }
    console.log(`INFO: pre-consent hidden page AudioContext state=${String(audioState)}`);
    await call('start_visual', {
      source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
    });
    for (const [code, expected] of CASES) {
      const before = frames.length;
      const response = /** @type {{ok?: boolean, error?: {message?: string}}} */ (
        await call('evaluate', {
          code,
          meta: {
            bufnr: 1, scope: 'buffer', autostart: false, should_hush: false,
            fragment_context: 'buffer', session: 'default',
          },
        })
      );
      if (!response.ok) {
        throw new Error(`${code}: ${response.error?.message || 'evaluation failed'}`);
      }
      await new Promise((resolve) => setTimeout(resolve, 450));
      const added = frames.slice(before);
      const latest = added[added.length - 1];
      if (!latest || latest.widget_type !== expected
        || latest.widget_key !== `${expected}:background`
        || latest.width !== 960 || latest.height !== 540
        || latest.presentation !== 'background'
        || !fs.existsSync(latest.path)
        || fs.readFileSync(latest.path).subarray(0, 8).toString('hex') !== '89504e470d0a1a0a') {
        throw new Error(`${code}: missing or invalid background PNG frame`);
      }
      const status = await page.evaluate(() =>
        /** @type {{strudelMirror?: {fullWindowStatus: () => {methods: string[], width: number, height: number}}}} */ (window)
          .strudelMirror?.fullWindowStatus());
      if (!status.methods.includes(expected) || status.width !== 960 || status.height !== 540) {
        throw new Error(`${code}: unexpected full-window status ${JSON.stringify(status)}`);
      }
      console.log(`INFO: ${expected} frames=${added.length} 960x540 key=${latest.widget_key}`);
    }
    const beforeStop = frames.length;
    await call('stop_visual', {});
    await call('stop', {});
    await new Promise((resolve) => setTimeout(resolve, 500));
    if (frames.length !== beforeStop) {
      throw new Error('full-window frames continued after stop');
    }
    if (errors.length > 0) {
      throw new Error(`hidden-page errors: ${errors.join('; ')}`);
    }
    console.log('PASS: all underscoreless full-window methods emit bounded background PNGs and clean up');
  } finally {
    await dispatcher.close();
  }
}

main().catch((error) => {
  console.error(`FAIL: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
});
