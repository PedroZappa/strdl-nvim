#!/usr/bin/env node
// Opt-in systematic _scope() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _scope frame. No audio consent, visible window, network or telemetry: a
// silent analyser yields a baseline whose style still proves option forwarding.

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
const TIMEOUT_MS = 8000;

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_SCOPE !== '1') {
  skip('real scope matrix disabled; set STRDL_REAL_SCOPE=1');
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

const PATTERN = 'note("c4 e4 g4 b4").gain(0.02)';
const scope = (settings) => `${PATTERN}._scope(${settings})`;
const CASES = [
  { id: 'baseline', code: scope('') },
  { id: 'color-red', code: scope('{ color: "#ff0000" }') },
  { id: 'color-green', code: scope('{ color: "#00ff00" }') },
  { id: 'thickness-6', code: scope('{ thickness: 6 }') },
  { id: 'pos-0.2', code: scope('{ pos: 0.2 }') },
  { id: 'scale-0.9', code: scope('{ scale: 0.9 }') },
  { id: 'trigger-0.2', code: scope('{ trigger: 0.2 }') },
  { id: 'align-false', code: scope('{ align: false }') },
  { id: 'smear-half', code: scope('{ smear: 0.5 }') },
  {
    id: 'style-combo',
    code: scope('{ color: "#ffdd00", thickness: 5, pos: 0.3, scale: 0.8 }'),
  },
  {
    id: 'two-scopes',
    code: `${PATTERN}._scope({ color: "#ff0000" })\n${PATTERN}._scope({ color: "#0000ff" })`,
    frames: 2,
  },
  {
    id: 'scope-spectrum',
    code: `${PATTERN}._scope({ color: "#ff0000" })\n${PATTERN}._spectrum({ color: "#00ff00" })`,
    spectrumFrames: 1,
  },
  {
    id: 'many-options',
    code: scope('{ color: "#ffdd00", thickness: 4, scale: 0.5, pos: 0.4, trigger: 0.2, align: true, smear: 0.25 }'),
  },
];

// Without audio the analyser is silent, so only settings that alter the
// baseline stroke or position can change the PNG. The rest are still required
// to emit a valid frame but are intentionally hash-identical here.
const CHANGED = new Set([
  'color-red', 'color-green', 'thickness-6', 'pos-0.2',
  'style-combo', 'many-options',
]);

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

const images = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;

function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_image') images.push(envelope.params || {});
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

async function main() {
  dispatcher = createDispatcher({ emit, chromium, engineFactory });
  console.log(`INFO: systematic scope settings matrix (Node ${process.versions.node})`);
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
    const expectedSpectrum = testCase.spectrumFrames || 0;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    // The helper emits at fps, so one widget can produce several frames while
    // we wait. Deduplicate by widget key before checking the frame set.
    const fresh = () => images.slice(before).filter((image) => image.source === 'canvas');
    const uniqueKeys = () => new Set(fresh().map((image) => image.widget_key)).size;
    await waitFor(() => uniqueKeys() >= expected + expectedSpectrum,
      `canvas frame(s) for ${testCase.id}`, TIMEOUT_MS);
    const firstByType = (type) => {
      const seen = new Set();
      const found = [];
      for (const image of fresh()) {
        if (image.widget_type !== type || seen.has(image.widget_key)) continue;
        seen.add(image.widget_key);
        found.push(image);
      }
      return found;
    };
    const frames = firstByType('_scope');
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} scope frame(s), got ${frames.length}`);
    }
    const spectrumFrames = firstByType('_spectrum');
    if (spectrumFrames.length !== expectedSpectrum) {
      throw new Error(`${testCase.id}: expected ${expectedSpectrum} spectrum frame(s), got ${spectrumFrames.length}`);
    }
    const keys = new Set([...frames, ...spectrumFrames].map((frame) => frame.widget_key));
    if (keys.size !== expected + expectedSpectrum) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...keys].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      for (const key of ['width', 'height']) {
        if (frame[key] !== (key === 'width' ? 500 : 60)) {
          throw new Error(`${testCase.id}: unexpected ${key} ${frame[key]}`);
        }
      }
    }
    if (testCase.id === 'baseline') {
      baselineHash = hashes[0];
    } else if (CHANGED.has(testCase.id) && hashes[0] === baselineHash) {
      throw new Error(`${testCase.id}: setting produced the baseline frame; options were ignored`);
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${frames.length} frame(s), ${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} scope settings cases rendered`);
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
