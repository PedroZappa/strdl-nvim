#!/usr/bin/env node
// Opt-in real bar check for two inline _spectrum() widgets. Never called by
// tests/run.sh. It grants session audio consent locally, starts the two
// self-contained synth lines in tests/fixtures/inline/widgets/widget-spectrum-live.strudel,
// and requires both frames to visibly change over time and differ from each
// other. No visible window, network, composition data or telemetry.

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
const FIXTURE = path.resolve(HERE, '../fixtures/inline/widgets/widget-spectrum-live.strudel');
const WAIT_MS = 8000;
const SAMPLE_MS = 3000;

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_SPECTRUM_BARS !== '1') {
  skip('real spectrum bars check disabled; set STRDL_REAL_SPECTRUM_BARS=1');
}
const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
for (const relative of ['public/vendor/@strudel/web.js', 'public/vendor/@strudel/repl.js']) {
  if (!fs.existsSync(path.join(HELPER_DIR, relative))) {
    skip(`bundled local Strudel asset is missing: ${relative}`);
  }
}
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

const frames = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;

function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') {
    const params = envelope.params || {};
    // The helper rewrites one local PNG path per widget, so snapshot the bytes
    // as the event arrives instead of hashing the final frame later.
    try {
      params.__hash = crypto.createHash('sha256').update(fs.readFileSync(params.path)).digest('hex').slice(0, 12);
    } catch {
      params.__hash = '';
    }
    frames.push(params);
  }
  if (envelope.event === 'eval_error') evalErrors.push(String(envelope.params?.code || 'eval_error'));
}

const engineFactory = async (resolved, { session }) => {
  let detach = null;
  const hidden = await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detach = await attachPageEvents(page, emit, session);
    },
  });
  const real = createEngine(hidden.page, { session });
  return {
    ...real,
    async close() {
      if (detach) await detach();
      await real.close();
      await hidden.close();
    },
  };
};

function dispatch(method, params = {}) {
  return dispatcher.dispatch(request(nextId++, method, params));
}

function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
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

function hashesByKey() {
  const byKey = new Map();
  for (const frame of frames) {
    if (frame.widget_type !== '_spectrum' || frame.source !== 'canvas') continue;
    if (!byKey.has(frame.widget_key)) byKey.set(frame.widget_key, new Set());
    byKey.get(frame.widget_key).add(frame.__hash);
  }
  return byKey;
}

async function main() {
  dispatcher = createDispatcher({ emit, chromium, engineFactory });
  console.log('INFO: local hidden engine; session audio consent granted for this run only');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 12,
  }), 'start_visual');
  const granted = expectOk(await dispatch('consent', { autoplay: true }), 'consent');
  if (granted.granted !== true) throw new Error('audio consent was not granted');
  const code = fs.readFileSync(FIXTURE, 'utf8');
  expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: true, should_hush: false, session: 'default',
    },
  }), 'evaluate');

  await waitFor(() => hashesByKey().size >= 2, 'two keyed spectrum frames', WAIT_MS);
  await new Promise((resolve) => setTimeout(resolve, SAMPLE_MS));
  const byKey = hashesByKey();
  if (byKey.size !== 2) throw new Error(`expected two spectrum keys, got ${byKey.size}`);
  const summary = {};
  const all = [...byKey.values()];
  const shared = new Set([...all[0]].filter((value) => all.slice(1).every((set) => set.has(value))));
  for (const [key, hashes] of byKey) {
    if (hashes.size < 2) {
      throw new Error(`${key}: frame never changed; analyser id or audio consent is wrong`);
    }
    // The fixture has explicit rests: each widget must return to the shared
    // empty baseline during silence and produce at least one frame unique to its
    // own signal while its note sounds.
    if (![...hashes].some((value) => shared.has(value))) {
      throw new Error(`${key}: never returned to the empty baseline during rests`);
    }
    if (![...hashes].some((value) => !shared.has(value))) {
      throw new Error(`${key}: no bar frame unique to this widget; spectra share an analyser`);
    }
    summary[key] = hashes.size;
  }
  if (evalErrors.length > 0) throw new Error(`eval_error: ${evalErrors[0]}`);
  console.log(`PASS: two spectra animate independently (${JSON.stringify(summary)} unique frames)`);
}

try {
  await main();
} catch (error) {
  console.log(`FAIL: ${error.message}`);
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
