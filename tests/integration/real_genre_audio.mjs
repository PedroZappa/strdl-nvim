#!/usr/bin/env node
/**
 * Opt-in real-engine audio measurement for dense GM genre stacks.
 *
 * Launches hidden Chromium with explicit session consent, taps the live
 * destination with an in-page ScriptProcessorNode, and reports sample peak,
 * RMS, approximate K-weighted LUFS and clipped samples for three dense GM
 * cases against a `mixer = 'off'` baseline. Thresholds (peak < -1 dBFS, zero
 * clipped samples) are advisory warnings, never a `make verify` gate. No
 * install, visible window, telemetry or persisted consent.
 *
 * @module tests.integration.real-genre-audio
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');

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
 * Measured audio statistics from the in-page tap.
 *
 * @typedef {object} AudioStats
 * @property {number} peak - Maximum absolute sample value.
 * @property {number} rms - Root-mean-square sample value.
 * @property {number} clipped - Samples with |x| >= 1.
 * @property {number} samples - Total channel samples observed.
 * @property {number} lufs_approx - Approximate K-weighted integrated loudness.
 */

/**
 * One measured case report.
 *
 * @typedef {object} CaseReport
 * @property {string} label - Case name.
 * @property {AudioStats|null} baseline - Dry baseline measurements.
 * @property {AudioStats|null} studio - Studio-bus measurements.
 * @property {number} peak_dbfs - Peak level in dBFS from the studio case.
 * @property {number} rms_dbfs - RMS level in dBFS from the studio case.
 * @property {number} lufs_approx - Approximate K-weighted integrated loudness.
 * @property {boolean} over_budget - True when peak > -1 dBFS or clipped > 0.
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

if (process.env.STRDL_REAL_GENRE_AUDIO !== '1') {
  skip('real genre audio measurement disabled; set STRDL_REAL_GENRE_AUDIO=1');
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

/**
 * Install an in-page destination tap before any audio node connects.
 *
 * Uses a silent ScriptProcessorNode so no audio is doubled, and approximate
 * BS.1770 48 kHz K-weighting biquads for the advisory LUFS estimate.
 *
 * @returns {void} Patches `AudioNode.prototype.connect` in the page.
 */
function install_audio_tap() {
  /** @type {any} */
  const win = window;
  const original = AudioNode.prototype.connect;
  /**
   * Intercept connections to the audio destination once.
   *
   * @param {any} destination - Target node or AudioParam.
   * @param {...any} rest - Remaining native connect arguments.
   * @returns {any} The native connect return value.
   */
  AudioNode.prototype.connect = function(destination, ...rest) {
    const ctx = /** @type {any} */ (this.context);
    if (destination === ctx.destination && !ctx.__strdlTap) {
      const processor = ctx.createScriptProcessor(2048, 2, 2);
      const silent = ctx.createGain();
      silent.gain.value = 0;
      /** @type {Record<number, {z1: number[], z2: number[]}>} */
      const state = {};
      const tap = {
        peak: 0, sumSq: 0, clipped: 0, samples: 0,
        kWeightedSq: 0, kWeightedCount: 0,
        reset() {
          tap.peak = 0;
          tap.sumSq = 0;
          tap.clipped = 0;
          tap.samples = 0;
          tap.kWeightedSq = 0;
          tap.kWeightedCount = 0;
          for (const key of Object.keys(state)) delete state[Number(key)];
        },
        snapshot() {
          return {
            peak: tap.peak,
            rms: tap.samples > 0 ? Math.sqrt(tap.sumSq / tap.samples) : 0,
            clipped: tap.clipped,
            samples: tap.samples,
            lufs_approx: tap.kWeightedCount > 0
              ? -0.691 + 10 * Math.log10(tap.kWeightedSq / tap.kWeightedCount)
              : -Infinity,
          };
        },
      };
      /**
       * Process one BS.1770 biquad stage.
       *
       * @param {number} x - Input sample.
       * @param {number} b0 - Feed-forward coefficient 0.
       * @param {number} b1 - Feed-forward coefficient 1.
       * @param {number} b2 - Feed-forward coefficient 2.
       * @param {number} a1 - Feedback coefficient 1.
       * @param {number} a2 - Feedback coefficient 2.
       * @param {number[]} z - Persistent state pair.
       * @returns {number} Filtered sample.
       */
      const biquad = (x, b0, b1, b2, a1, a2, z) => {
        const y = b0 * x + z[0];
        z[0] = b1 * x - a1 * y + z[1];
        z[1] = b2 * x - a2 * y;
        return y;
      };
      /**
       * Accumulate sample and K-weighted levels from one audio block.
       *
       * @param {any} event - Audio processing event with inputBuffer.
       * @returns {void} Mutates tap counters in place.
       */
      processor.onaudioprocess = (event) => {
        const input = event.inputBuffer;
        for (let ch = 0; ch < input.numberOfChannels; ch += 1) {
          const data = input.getChannelData(ch);
          if (!state[ch]) state[ch] = { z1: [0, 0], z2: [0, 0] };
          const s1 = state[ch].z1;
          const s2 = state[ch].z2;
          for (let i = 0; i < data.length; i += 1) {
            const x = data[i];
            const abs = Math.abs(x);
            if (abs > tap.peak) tap.peak = abs;
            tap.sumSq += x * x;
            tap.samples += 1;
            if (abs >= 1) tap.clipped += 1;
            const w1 = biquad(x, 1.53512485958697, -2.69169618940638,
              1.19839281085285, -1.69065929318241, 0.73248077421585, s1);
            const w2 = biquad(w1, 1.0, -2.0, 1.0,
              -1.99004745483398, 0.99007225036621, s2);
            tap.kWeightedSq += w2 * w2;
            tap.kWeightedCount += 1;
          }
        }
      };
      /** @type {any} */ (original).call(this, processor);
      /** @type {any} */ (original).call(processor, silent);
      /** @type {any} */ (original).call(silent, destination);
      ctx.__strdlTap = tap;
      win.__strdlTap = tap;
      return destination;
    }
    return original.call(this, destination, ...rest);
  };
}

/** @type {DispatcherHandle|null} */
let dispatcher = null;
let nextId = 1;
/** @type {string[]} */
const evalErrors = [];
/** @type {string[]} */
const missingSounds = [];
/** @type {string[]} */
const recentLogs = [];

/**
 * Collect eval errors and missing-sound log lines.
 *
 * @param {Envelope} envelope - Event envelope.
 * @returns {void} Mutates collectors in place.
 */
function emit(envelope) {
  if (envelope?.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code || 'eval_error'));
  } else if (envelope?.event === 'log') {
    const message = String(envelope.params?.message || '');
    recentLogs.push(message);
    if (/sound .*not found/i.test(message)) missingSounds.push(message);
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
 * Wait a fixed duration.
 *
 * @param {number} ms - Milliseconds.
 * @returns {Promise<void>} Resolves after the wait.
 */
function sleep(ms) {
  return new Promise((done) => setTimeout(done, ms));
}

/**
 * Three dense GM cases: dry and with the `studio` bus chain appended.
 */
const CASES = [
  {
    label: 'funk_soul-dense',
    code: [
      'setcpm(112/4)',
      'const SCALE = "c:minor"',
      'const lead = n("<0 3 5 7>").scale(SCALE).sound("gm_electric_piano_1")',
      'const counter = n("<0 2 4 6>").scale(SCALE).sound("gm_tenor_sax").gain(0.35)',
      'const bass = n("<0 ~ 4 ~>").scale(SCALE).transpose(-12).sound("gm_synth_bass_1").gain(0.8)',
      'const chords = chord("<Cm7 Abmaj7 Ebmaj7 Bb7>").voicing().sound("gm_electric_piano_1").gain(0.2)',
      'stack(lead, counter, bass, chords)',
    ].join('\n'),
  },
  {
    label: 'cinematic_epic-dense',
    code: [
      'setcpm(88/4)',
      'const SCALE = "c:minor"',
      'const intro = n("<0 0 4 2>").scale(SCALE).sound("gm_cello")',
      'const chorus = n("<4 5 7 9>").scale(SCALE).sound("gm_brass_section").gain(0.6)',
      'const chords = chord("<Cm Ab Eb Bb>").voicing().sound("gm_string_ensemble_1").gain(0.2)',
      'const bass = n("<0 ~ 0 ~>").scale(SCALE).transpose(-12).sound("gm_acoustic_bass").gain(0.8)',
      'stack(intro, chorus, chords, bass)',
    ].join('\n'),
  },
];

const STUDIO_SUFFIX = '.delay(0.5).delayfeedback(0.4).room(0.5).roomsize(4)';
const MEASURE_MS = 2000;
const AUDIO_READY_MS = 15000;

/**
 * Read the current in-page audio tap snapshot and reset its counters.
 *
 * @param {any} page - Playwright page handle.
 * @returns {Promise<AudioStats|null>} Snapshot, or null when no audio tapped.
 */
async function read_tap(page) {
  return /** @type {Promise<AudioStats|null>} */ (
    page.evaluate(() => {
      /** @type {any} */
      const win = window;
      if (!win.__strdlTap) return null;
      const stats = win.__strdlTap.snapshot();
      win.__strdlTap.reset();
      return stats;
    }));
}

/**
 * Run one code variant in the shared engine and capture its level.
 *
 * Detach/reattach between variants resets transport while keeping the
 * already-loaded GM soundfont caches warm across measurements.
 *
 * @param {any} page - Playwright page handle.
 * @param {string} code - Strudel source.
 * @returns {Promise<AudioStats|null>} Measured statistics.
 */
async function measure(page, code) {
  evalErrors.length = 0;
  expectOk(await dispatch('disconnect', {}), 'disconnect');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  await read_tap(page);
  expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: true, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate');
  // First-use GM soundfont fetches can delay the first audible hap; wait for
  // real samples before opening the measurement window.
  const readyDeadline = Date.now() + AUDIO_READY_MS;
  let ready = false;
  while (Date.now() < readyDeadline) {
    const probe = await read_tap(page);
    if (probe && probe.samples > 0) {
      ready = true;
      break;
    }
    await sleep(200);
  }
  if (!ready) {
    return null;
  }
  await sleep(MEASURE_MS);
  const stats = await read_tap(page);
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted: ${evalErrors.join(', ')}`);
  }
  return stats;
}

/**
 * Run one isolated child measurement per case and aggregate the reports.
 *
 * Separate processes avoid Strudel transport state leaking between dense
 * cases while keeping both dry and studio variants warm within one process.
 *
 * @returns {void} Nothing; prints and optionally writes the combined report.
 * @throws {Error} When a child measurement fails.
 */
function run_multi() {
  const work = fs.mkdtempSync(path.join(os.tmpdir(), 'strdl-genre-audio-'));
  /** @type {Array<Record<string, any>>} */
  const cases = [];
  try {
    for (const testCase of CASES) {
      const out = path.join(work, `${testCase.label}.json`);
      const result = spawnSync(process.execPath, [
        fileURLToPath(import.meta.url), '--only', testCase.label, '--child',
        '--out', out,
      ], { env: process.env, encoding: 'utf8' });
      if (result.error || result.status !== 0) {
        throw new Error(`${testCase.label} child failed: `
          + (result.error ? result.error.message : (result.stderr || '').trim()));
      }
      const report = JSON.parse(fs.readFileSync(out, 'utf8'));
      for (const entry of report.cases || []) {
        cases.push(entry);
        console.log(`${entry.over_budget ? 'WARN' : 'PASS'}: ${entry.label} `
          + `peak=${entry.peak_dbfs.toFixed(2)} dBFS `
          + `rms=${entry.rms_dbfs.toFixed(2)} dBFS `
          + `lufs≈${Number.isFinite(entry.lufs_approx) ? entry.lufs_approx.toFixed(2) : 'n/a'} `
          + `clipped=${entry.studio ? entry.studio.clipped : 'n/a'}`);
      }
    }
    const output = {
      version: 'strdl/real-genre-audio/1',
      window_ms: MEASURE_MS,
      notes: 'Approximate K-weighted LUFS (BS.1770 48 kHz coefficients); '
        + 'uncalibrated advisory measurement, not a compliance claim. '
        + 'Threshold: peak < -1 dBFS and zero clipped samples.',
      cases,
    };
    const outAt = process.argv.indexOf('--out');
    if (outAt !== -1 && process.argv[outAt + 1]) {
      fs.writeFileSync(process.argv[outAt + 1], `${JSON.stringify(output, null, 2)}\n`);
    }
  } finally {
    fs.rmSync(work, { recursive: true, force: true });
  }
}

/**
 * Measure all cases and print a structured advisory report.
 *
 * @returns {Promise<void>} Resolves after the session is closed.
 */
async function main() {
  if (!process.argv.includes('--only') && !process.argv.includes('--child')) {
    run_multi();
    return;
  }
  /** @type {object|null} */
  let capturedPage = null;
  dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(
    /** @type {object} */ ({
      emit,
      chromium,
      /** @param {any} opts */
      browserFactory: async (opts) => {
        const handle = await createBrowser({
          ...opts,
          onPage: async (navigated) => {
            await navigated.addInitScript(install_audio_tap);
            if (typeof opts.onPage === 'function') await opts.onPage(navigated);
          },
        });
        capturedPage = handle.page;
        return handle;
      },
    })));
  const reports = [];
  try {
    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const page = capturedPage;
    if (!page) throw new Error('hidden page was not created');
    const granted = expectOk(await dispatch('consent', { autoplay: true }), 'consent');
    if (granted.granted !== true || granted.scope !== 'session') {
      throw new Error('audio consent was not granted for the session');
    }
    const onlyAt = process.argv.indexOf('--only');
    const only = onlyAt !== -1 ? process.argv[onlyAt + 1] : null;
    for (const testCase of CASES.filter((item) => !only || item.label.includes(only))) {
      const baseline = await measure(page, testCase.code);
      const studio = await measure(page, `${testCase.code}\n${STUDIO_SUFFIX}`);
      const peak = studio && studio.peak > 0 ? studio.peak : 0;
      const rms = studio ? studio.rms : 0;
      const peakDbfs = peak > 0 ? 20 * Math.log10(peak) : -Infinity;
      const rmsDbfs = rms > 0 ? 20 * Math.log10(rms) : -Infinity;
      /** @type {CaseReport} */
      const report = {
        label: testCase.label,
        baseline,
        studio,
        peak_dbfs: peakDbfs,
        rms_dbfs: rmsDbfs,
        lufs_approx: studio ? studio.lufs_approx : -Infinity,
        over_budget: !studio || peakDbfs > -1 || studio.clipped > 0,
      };
      reports.push(report);
      console.log(`${report.over_budget ? 'WARN' : 'PASS'}: ${testCase.label} `
        + `peak=${peakDbfs.toFixed(2)} dBFS rms=${rmsDbfs.toFixed(2)} dBFS `
        + `lufs≈${Number.isFinite(report.lufs_approx) ? report.lufs_approx.toFixed(2) : 'n/a'} `
        + `clipped=${studio ? studio.clipped : 'n/a'}`);
      if (!studio || studio.samples === 0) {
        console.log(`INFO: baseline=${baseline ? baseline.samples : 'none'} `
          + `studio=${studio ? studio.samples : 'none'} for ${testCase.label}; logs: `
          + recentLogs.slice(-8).join(' | '));
      }
      recentLogs.length = 0;
    }
    expectOk(await dispatch('quit', {}), 'quit');
    const output = {
      version: 'strdl/real-genre-audio/1',
      window_ms: MEASURE_MS,
      notes: 'Approximate K-weighted LUFS (BS.1770 48 kHz coefficients); '
        + 'uncalibrated advisory measurement, not a compliance claim. '
        + 'Threshold: peak < -1 dBFS and zero clipped samples.',
      missing_sound_warnings: missingSounds.length,
      cases: reports,
    };
    const out = process.argv.indexOf('--out');
    if (out !== -1 && process.argv[out + 1]) {
      fs.writeFileSync(process.argv[out + 1], `${JSON.stringify(output, null, 2)}\n`);
    }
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
