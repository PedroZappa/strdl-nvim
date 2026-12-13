#!/usr/bin/env node
// Opt-in systematic _spiral() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _spiral frame. No audio consent, visible window, network or telemetry: the
// painter is driven by refresh-only haps, so a fixed frame is expected.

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
import { spiralCanvasSize } from '../../runtime-helper/public/spiral-options.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');
const TIMEOUT_MS = 8000;

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_SPIRAL !== '1') {
  skip('real spiral matrix disabled; set STRDL_REAL_SPIRAL=1');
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

const PATTERN = 'note("c4 e4 g4 b4")';
const spiral = (settings) => `${PATTERN}._spiral(${settings})`;
const CASES = [
  { id: 'baseline', code: spiral('') },
  { id: 'size', code: spiral('{ size: 320 }') },
  { id: 'inset', code: spiral('{ inset: 5 }') },
  // At the default inset of 3 the playhead sits outside the canvas, so the
  // playhead cases use this smaller-inset frame as their reference.
  { id: 'inset-one', code: spiral('{ inset: 1 }') },
  { id: 'stretch', code: spiral('{ stretch: 2 }') },
  { id: 'steady', code: spiral('{ steady: 0.5 }') },
  { id: 'fade', code: spiral('{ fade: false }') },
  { id: 'cap', code: spiral('{ cap: "round" }') },
  { id: 'thickness', code: spiral('{ thickness: 18 }') },
  { id: 'active-color', code: spiral('{ activeColor: "#ff0000" }') },
  { id: 'playhead-color', code: spiral('{ inset: 1, playheadColor: "#00ff00" }'), compare: 'inset-one' },
  {
    id: 'playhead-combo',
    code: spiral('{ inset: 1, playheadLength: 0.2, playheadThickness: 9, playheadColor: "#0000ff" }'),
    compare: 'inset-one',
  },
  { id: 'padding', code: spiral('{ padding: 2 }') },
  { id: 'colorize-inactive', code: spiral('{ colorizeInactive: true, inactiveColor: "#ff0000" }') },
  {
    id: 'two-spirals',
    code: `${PATTERN}._spiral({ activeColor: "#ff0000" })\n${PATTERN}._spiral({ activeColor: "#0000ff" })`,
    frames: 2,
  },
  {
    id: 'spiral-pianoroll',
    code: `${PATTERN}._spiral()\n${PATTERN}._pianoroll()`,
    rollFrames: 1,
  },
  {
    id: 'option-overload',
    code: spiral('{ size: 300, inset: 4, stretch: 1.5, thickness: 14, cap: "round", padding: 1, steady: 0.96, fade: false, activeColor: "#ffdd00", inactiveColor: "#884400", colorizeInactive: true, playheadLength: 0.1, playheadThickness: 8, playheadColor: "#00ff00" }'),
  },
  { id: 'invalid-values', code: spiral('{ stretch: -1, inset: NaN, cap: "diamond", size: 0 }') },
];

// `steady` is forwarded but only changes a live, moving clock, so a fixed
// refresh-only snapshot may be hash-identical to the baseline. Every other
// setting must visibly change the painted frame; invalid values must not.
const CHANGED = new Set([
  'size', 'inset', 'inset-one', 'stretch', 'fade', 'cap', 'thickness',
  'active-color', 'playhead-color', 'playhead-combo', 'padding',
  'colorize-inactive', 'option-overload',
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
  console.log(`INFO: systematic spiral settings matrix (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');

  const referenceHashes = {};
  for (const testCase of CASES) {
    const before = images.length;
    const expected = testCase.frames || 1;
    const expectedRoll = testCase.rollFrames || 0;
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
    await waitFor(() => uniqueKeys() >= expected + expectedRoll,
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
    const frames = firstByType('_spiral');
    const rollFrames = firstByType('_pianoroll');
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} spiral frame(s), got ${frames.length}`);
    }
    if (rollFrames.length !== expectedRoll) {
      throw new Error(`${testCase.id}: expected ${expectedRoll} piano-roll frame(s), got ${rollFrames.length}`);
    }
    const keys = new Set([...frames, ...rollFrames].map((frame) => frame.widget_key));
    if (keys.size !== expected + expectedRoll) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...keys].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      const settings = testCase.code.split('._spiral(')[1]?.split(')')[0] || '';
      const sizeMatch = settings.match(/\bsize:\s*(\d+)/);
      const expectedSize = spiralCanvasSize(sizeMatch ? { size: Number(sizeMatch[1]) } : {});
      if (frame.width !== expectedSize || frame.height !== expectedSize) {
        throw new Error(`${testCase.id}: expected ${expectedSize}x${expectedSize}, got ${frame.width}x${frame.height}`);
      }
    }
    if (testCase.id === 'baseline') {
      referenceHashes.baseline = hashes[0];
    } else if (testCase.id === 'inset-one') {
      referenceHashes['inset-one'] = hashes[0];
    }
    const reference = referenceHashes[testCase.compare || 'baseline'];
    if (CHANGED.has(testCase.id) && reference && hashes[0] === reference) {
      throw new Error(`${testCase.id}: setting produced the reference frame`);
    }
    if (testCase.id === 'invalid-values' && hashes[0] !== referenceHashes.baseline) {
      throw new Error(`${testCase.id}: invalid values changed the baseline frame`);
    }
    if (testCase.id === 'two-spirals' && hashes[0] === hashes[1]) {
      throw new Error('two-spirals: both frames use the same colour');
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${frames.length} frame(s), ${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} spiral settings cases rendered`);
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
