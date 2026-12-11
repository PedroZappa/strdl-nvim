#!/usr/bin/env node
// Opt-in systematic _spectrum() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _spectrum frame. No audio consent, visible window, network or telemetry: a
// silent analyser yields a baseline whose colour still proves option forwarding.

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
if (process.env.STRDL_REAL_SPECTRUM !== '1') {
  skip('real spectrum matrix disabled; set STRDL_REAL_SPECTRUM=1');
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

const PATTERN = 'note("c4 e4 g4 b4").s("sawtooth")';
const spectrum = (settings) => `${PATTERN}._spectrum(${settings})`;
const CASES = [
  { id: 'baseline', code: spectrum('') },
  { id: 'color-red', code: spectrum('{ color: "#ff0000" }') },
  { id: 'color-green', code: spectrum('{ color: "#00ff00" }') },
  { id: 'min-max', code: spectrum('{ min: -60, max: -20 }') },
  { id: 'scale', code: spectrum('{ scale: 0.9 }') },
  { id: 'pos', code: spectrum('{ pos: 0.2 }') },
  { id: 'lean', code: spectrum('{ lean: 0 }') },
  { id: 'thickness-noop', code: spectrum('{ thickness: 6 }') },
  { id: 'speed-noop', code: spectrum('{ speed: 5 }') },
  { id: 'smear-noop', code: spectrum('{ smear: 0.8 }') },
  {
    id: 'style-combo',
    code: spectrum('{ color: "#ffdd00", min: -70, max: -10, scale: 0.8, pos: 0.3, lean: 0.9 }'),
  },
  {
    id: 'two-spectra',
    code: `${PATTERN}._spectrum({ color: "#ff0000" })\n${PATTERN}._spectrum({ color: "#0000ff" })`,
    frames: 2,
  },
  {
    id: 'spectrum-scope',
    code: `${PATTERN}._spectrum({ color: "#00ff00" })\n${PATTERN}._scope({ color: "#ff0000" })`,
    scopeFrames: 1,
  },
  {
    id: 'many-options',
    code: spectrum('{ color: "#ffdd00", min: -90, max: -10, scale: 0.8, pos: 0.3, lean: 0.9, thickness: 12, speed: 9, smear: 0.75 }'),
  },
  { id: 'invalid-values', code: spectrum('{ scale: -1, pos: 5, lean: 9 }') },
];

// Without audio the analyser is silent, so only the baseline stroke colour and
// position can change the PNG. Bar geometry settings are proven by the pure
// helper specs; the no-op cases must stay hash-identical to the baseline here.
const CHANGED = new Set([
  'color-red', 'color-green', 'pos', 'style-combo', 'spectrum-scope', 'many-options',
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
  console.log(`INFO: systematic spectrum settings matrix (Node ${process.versions.node})`);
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
    const expectedScope = testCase.scopeFrames || 0;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    const fresh = () => images.slice(before).filter((image) => image.source === 'canvas');
    const uniqueKeys = () => new Set(fresh().map((image) => image.widget_key)).size;
    await waitFor(() => uniqueKeys() >= expected + expectedScope,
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
    const frames = firstByType('_spectrum');
    const scopeFrames = firstByType('_scope');
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} spectrum frame(s), got ${frames.length}`);
    }
    if (scopeFrames.length !== expectedScope) {
      throw new Error(`${testCase.id}: expected ${expectedScope} scope frame(s), got ${scopeFrames.length}`);
    }
    const keys = new Set([...frames, ...scopeFrames].map((frame) => frame.widget_key));
    if (keys.size !== expected + expectedScope) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...keys].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      if (frame.width !== 200 || frame.height !== 200) {
        throw new Error(`${testCase.id}: unexpected frame size ${frame.width}x${frame.height}`);
      }
    }
    for (const frame of scopeFrames) {
      if (frame.width !== 500 || frame.height !== 60) {
        throw new Error(`${testCase.id}: unexpected scope size ${frame.width}x${frame.height}`);
      }
    }
    if (testCase.id === 'baseline') {
      baselineHash = hashes[0];
    } else if (CHANGED.has(testCase.id) && hashes[0] === baselineHash) {
      throw new Error(`${testCase.id}: colour setting produced the baseline frame`);
    } else if (!CHANGED.has(testCase.id) && testCase.id !== 'two-spectra'
      && hashes[0] !== baselineHash) {
      throw new Error(`${testCase.id}: a silent no-op setting changed the baseline frame`);
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${frames.length} frame(s), ${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} spectrum settings cases rendered`);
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
