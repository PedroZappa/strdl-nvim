#!/usr/bin/env node
/**
 * Real local WAV export check against the hidden Strudel engine.
 *
 * OPT-IN, gated by `STRDL_REAL_EXPORT_WAV=1`. It launches a real hidden Chromium
 * engine with bundled local assets, evaluates a short pattern without audio
 * autostart, then asks the helper to render a WAV into a temporary directory and
 * verifies the file header and size. It is NEVER part of `make check` or `make
 * verify`: no install, network fetch, visible window or telemetry is involved.
 *
 * @module tests.integration.real_export_wav
 */
import fs from 'node:fs';
import os from 'node:os';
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
 * Print a SKIP notice and exit successfully when an opt-in gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_EXPORT_WAV !== '1') {
  skip('real WAV export check disabled; set STRDL_REAL_EXPORT_WAV=1');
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
 * Render and validate a real local WAV export, then tear down the helper.
 *
 * @returns {Promise<void>} Resolves after the helper is closed and the temp
 *   directory is removed.
 * @throws {Error} When handshake, evaluation, export or WAV validation fails.
 */
async function main() {
  const exportDir = fs.mkdtempSync(path.join(os.tmpdir(), 'strdl-wav-'));
  const target = path.join(exportDir, 'pattern.wav');
  try {
    dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({
      emit,
      chromium,
      io: { export: { dir: exportDir, wav: true } },
    })));
    console.log(`INFO: real WAV export check (Node ${process.versions.node})`);
    console.log('INFO: local page only; no audio autostart, network fetch or telemetry');

    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const evaluated = expectOk(await dispatch('evaluate', {
      code: 'note("c4 e4 g4 e4").gain(0.2)',
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: false, session: 'default',
      },
    }), 'evaluate');
    if (evaluated.ok !== true || evalErrors.length > 0) {
      throw new Error(`pattern evaluation failed: ${evalErrors.join(', ') || 'unknown error'}`);
    }

    /** @type {Record<string, number>} */
    const render = {};
    for (const [env, key] of [
      ['STRDL_EXPORT_CPS', 'cps'],
      ['STRDL_EXPORT_BEGIN', 'begin'],
      ['STRDL_EXPORT_END', 'end'],
      ['STRDL_EXPORT_SAMPLE_RATE', 'sample_rate'],
    ]) {
      const raw = process.env[env];
      if (raw === undefined) continue;
      const value = Number(raw);
      if (!Number.isFinite(value)) throw new Error(`${env} must be a finite number`);
      render[key] = value;
    }
    if (Object.keys(render).length > 0) {
      console.log(`INFO: bounded render: ${JSON.stringify(render)}`);
    }
    const exported = /** @type {{path: string, bytes: number}} */ (expectOk(await dispatch('export.wav', {
      path: target,
      session: 'default',
      ...render,
    }), 'export.wav'));
    if (exported.path !== target || !Number.isInteger(exported.bytes) || exported.bytes <= 44) {
      throw new Error(`unexpected WAV export result: ${JSON.stringify(exported)}`);
    }
    const bytes = fs.readFileSync(target);
    if (bytes.subarray(0, 4).toString('ascii') !== 'RIFF'
      || bytes.subarray(8, 12).toString('ascii') !== 'WAVE') {
      throw new Error('exported file is not a RIFF/WAVE payload');
    }
    if (bytes.length !== exported.bytes) {
      throw new Error(`exported byte count differs: ${bytes.length} vs ${exported.bytes}`);
    }
    console.log(`INFO: wav_path=${target} bytes=${bytes.length}`);
    // A second export in the same session must also reset a closed context
    // before vendored renderPatternAudio closes it (R-133).
    const repeatTarget = path.join(exportDir, 'repeat.wav');
    const repeated = /** @type {{path: string, bytes: number}} */ (expectOk(
      await dispatch('export.wav', { path: repeatTarget, session: 'default', ...render }),
      'export.wav',
    ));
    const repeatBytes = fs.readFileSync(repeatTarget);
    if (repeated.path !== repeatTarget || repeated.bytes !== repeatBytes.length
      || repeatBytes.subarray(0, 4).toString('ascii') !== 'RIFF'
      || repeatBytes.subarray(8, 12).toString('ascii') !== 'WAVE') {
      throw new Error('repeat WAV export did not produce a valid RIFF/WAVE file');
    }
    console.log(`INFO: repeat wav_path=${repeatTarget} bytes=${repeatBytes.length}`);
    expectOk(await dispatch('quit', {}), 'quit');
    await /** @type {DispatcherHandle} */ (dispatcher).close();
    console.log('PASS: real local WAV export produced a valid RIFF/WAVE file');
  } finally {
    if (dispatcher) {
      await /** @type {DispatcherHandle} */ (dispatcher).close().catch(() => {});
    }
    fs.rmSync(exportDir, { recursive: true, force: true });
  }
}

main().catch((error) => {
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
