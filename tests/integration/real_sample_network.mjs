#!/usr/bin/env node
/**
 * Opt-in real hidden-engine check for the network sample-map gate (R-124).
 *
 * Launches the hidden Chromium twice against the bundled local page: once with
 * the default ADR-0031 maps enabled and once with `sample_maps: false`. Asserts
 * the page's registered URL count and the non-modal `sample_maps_network`
 * startup log. Never part of `make check`, `make verify` or CI; no install,
 * visible window or telemetry is involved. Sample files themselves are not
 * fetched by this check.
 *
 * @module tests.integration.real-sample-network
 */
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
 * Print a SKIP notice and exit cleanly when an opt-in gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Never returns; exits with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_SAMPLE_NETWORK !== '1') {
  skip('real sample-network check disabled; set STRDL_REAL_SAMPLE_NETWORK=1');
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
 * Run one hidden-browser mode and count registered sample map URLs.
 *
 * @param {boolean} offline - True to pass `sample_maps: false` at connect.
 * @param {Array<Record<string, unknown>>} emitted - Envelopes collected from the helper.
 * @returns {Promise<{urls: number, pageUrl: string}>} Registered URL count and page URL.
 */
async function probe(offline, emitted) {
  /** @type {any} */
  let page = null;
  const dispatcher = createDispatcher(/** @type {object} */ ({
    chromium: chromium || undefined,
    emit: (/** @type {Record<string, unknown>} */ envelope) => emitted.push(envelope),
    browserFactory: async (/** @type {Record<string, any>} */ resolved) => createBrowser({
      ...resolved,
      chromium: chromium || undefined,
      onPage: async (/** @type {any} */ opened) => {
        page = opened;
        if (typeof resolved.onPage === 'function') await resolved.onPage(opened);
      },
    }),
  }));
  try {
    await dispatcher.dispatch(request(1, 'hello', {}));
    await dispatcher.dispatch(request(2, 'connect', {
      provider: 'headless',
      engine: offline ? { sample_maps: false } : {},
    }));
    const state = /** @type {{ok?: boolean}} */ (await dispatcher.dispatch(request(3, 'status', {})));
    if (!state.ok) throw new Error('status failed');
    const count = await page.evaluate(() =>
      /** @type {{__strdlSampleMaps?: {urls?: string[]}}} */ (globalThis)
        .__strdlSampleMaps?.urls?.length ?? -1);
    const pageUrl = page.url();
    await dispatcher.dispatch(request(4, 'quit', {}));
    return { urls: count, pageUrl };
  } finally {
    await dispatcher.close();
  }
}

/**
 * Run both hidden-engine modes and validate the notice and URL counts.
 *
 * @returns {Promise<void>} Resolves when both modes pass.
 * @throws {Error} When counts, URL flag or startup notice are unexpected.
 */
async function main() {
  console.log(`INFO: real network sample-map gate check (Node ${process.versions.node})`);
  /** @type {Array<Record<string, unknown>>} */
  const emitted = [];
  const online = await probe(false, emitted);
  if (online.urls !== 7) throw new Error(`expected 7 default sample maps, got ${online.urls}`);
  const offline = await probe(true, []);
  if (offline.urls !== 0) throw new Error(`expected 0 offline sample maps, got ${offline.urls}`);
  if (!offline.pageUrl.includes('sample_maps=0')) {
    throw new Error('offline page URL did not carry sample_maps=0');
  }
  const notice = emitted.find((entry) => entry.event === 'log'
    && /** @type {Record<string, unknown>} */ (entry.params || {}).data
    && /** @type {Record<string, any>} */ (entry.params).data.code === 'sample_maps_network');
  if (!notice) throw new Error('no non-modal sample_maps_network notice emitted');
  console.log('PASS: network sample maps default on with notice, offline flag disables fetches');
}

main().catch((error) => {
  console.error(`FAIL: ${error instanceof Error ? error.message : String(error)}`);
  process.exitCode = 1;
});
