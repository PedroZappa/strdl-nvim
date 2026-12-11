#!/usr/bin/env node
// Opt-in systematic _punchcard() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _punchcard frame. No audio consent, visible window, network or telemetry.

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
if (process.env.STRDL_REAL_PUNCHCARD !== '1') {
  skip('real punchcard matrix disabled; set STRDL_REAL_PUNCHCARD=1');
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
const card = (settings) => `${PATTERN}._punchcard(${settings})`;
const CASES = [
  { id: 'baseline', code: card('') },

  // One non-default value per documented painter setting.
  { id: 'fold-0', code: card('{ fold: 0, minMidi: 36, maxMidi: 72 }') },
  { id: 'vertical', code: card('{ vertical: 1 }') },
  { id: 'labels', code: card('{ labels: 1 }') },
  { id: 'flip-time', code: card('{ flipTime: 1 }') },
  { id: 'flip-values', code: card('{ flipValues: 1 }') },
  { id: 'active-color', code: card('{ active: "#ff0000" }') },
  { id: 'inactive-color', code: card('{ inactive: "#0000ff" }') },
  { id: 'background-color', code: card('{ background: "#102030" }') },
  { id: 'playhead-color', code: card('{ playheadColor: "yellow" }') },
  { id: 'fill-0', code: card('{ fill: 0, stroke: "white" }') },
  { id: 'fill-active', code: card('{ fillActive: true }') },
  { id: 'stroke-inactive', code: card('{ strokeActive: false }') },
  { id: 'hide-inactive', code: card('{ hideInactive: 1 }') },
  { id: 'colorize-inactive', code: card('{ colorizeInactive: 0 }'), sameAsBaseline: true },
  { id: 'hide-negative', code: card('{ hideNegative: true }') },
  { id: 'smear-half', code: card('{ smear: 0.5 }'), sameAsBaseline: true },
  { id: 'font-family', code: card('{ fontFamily: "monospace" }'), sameAsBaseline: true },

  // Deliberate no-ops in this wrapper: the painter derives cycles/playhead from
  // the fixed timeframe and captures haps carry no REPL tag. Both must still
  // render the same frame as baseline rather than dropping every note.
  { id: 'cycles-noop', code: card('{ cycles: 8 }'), sameAsBaseline: true },
  { id: 'playhead-noop', code: card('{ playhead: 0 }'), sameAsBaseline: true },
  { id: 'id-noop', code: card('{ id: 2 }'), sameAsBaseline: true },

  // Boundaries and interactions.
  { id: 'min-midi', code: card('{ fold: 0, minMidi: 40 }') },
  { id: 'max-midi', code: card('{ fold: 0, maxMidi: 70 }') },
  { id: 'timeframe-deprecated', code: card('{ timeframe: 2 }') },
  { id: 'labels-vertical', code: card('{ labels: true, vertical: true }') },
  { id: 'flip-hide-negative', code: card('{ flipTime: 1, flipValues: 1, hideNegative: true }') },
  {
    id: 'many-options',
    code: card('{ active: "#ffdd00", inactive: "#4444ff", background: "#001122", playheadColor: "white", fold: 2, vertical: true, labels: true, fill: 1, fillActive: true, strokeActive: false, stroke: "white", hideInactive: 0, colorizeInactive: 1, fontFamily: "monospace", minMidi: 30, maxMidi: 80, autorange: 1, smear: 0.25 }'),
  },
  {
    id: 'two-cards',
    code: `${PATTERN}._punchcard({ labels: 1 })\n${PATTERN}._punchcard({ vertical: 1 })`,
    frames: 2,
  },
];

// Settings that must visibly change a static frame. Cases marked sameAsBaseline
// are either wrapper no-ops (cycles/playhead/id) or settings that cannot change
// a silent, label-free frame (colorizeInactive, smear, fontFamily); they must
// still match baseline exactly. hideNegative now filters negative onsets and
// is expected to change the frame.
const CHANGED = new Set([
  'fold-0', 'vertical', 'labels', 'flip-time', 'flip-values',
  'active-color', 'inactive-color', 'background-color', 'playhead-color',
  'fill-0', 'fill-active', 'stroke-inactive', 'hide-inactive',
  'min-midi', 'max-midi', 'timeframe-deprecated', 'labels-vertical',
  'hide-negative', 'flip-hide-negative', 'many-options',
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
  console.log(`INFO: systematic punchcard settings matrix (Node ${process.versions.node})`);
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
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    const fresh = () => images.slice(before).filter((image) => image.widget_type === '_punchcard'
      && image.source === 'canvas');
    await waitFor(() => new Set(fresh().map((image) => image.widget_key)).size >= expected,
      `canvas frame(s) for ${testCase.id}`, TIMEOUT_MS);
    const seen = new Set();
    const frames = [];
    for (const frame of fresh()) {
      if (seen.has(frame.widget_key)) continue;
      seen.add(frame.widget_key);
      frames.push(frame);
    }
    if (frames.length !== expected) {
      throw new Error(`${testCase.id}: expected ${expected} frame(s), got ${frames.length}`);
    }
    if (expected > 1 && seen.size !== expected) {
      throw new Error(`${testCase.id}: duplicate widget keys ${[...seen].join(', ')}`);
    }
    const hashes = [];
    for (const frame of frames) {
      if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
      const png = fs.readFileSync(frame.path);
      if (png.length < 64) throw new Error(`${testCase.id}: empty PNG frame`);
      hashes.push(crypto.createHash('sha256').update(png).digest('hex').slice(0, 12));
      for (const key of ['width', 'height']) {
        if (!Number.isInteger(frame[key]) || frame[key] < 1 || frame[key] > 1024) {
          throw new Error(`${testCase.id}: invalid ${key} ${frame[key]}`);
        }
      }
    }
    if (testCase.id === 'baseline') {
      baselineHash = hashes[0];
    } else if (testCase.sameAsBaseline) {
      if (hashes[0] !== baselineHash) {
        throw new Error(`${testCase.id}: no-op setting changed the frame`);
      }
    } else if (CHANGED.has(testCase.id) && hashes[0] === baselineHash) {
      throw new Error(`${testCase.id}: setting produced the baseline frame; options were ignored`);
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${hashes.join(', ')})`);
  }

  console.log(`PASS: ${CASES.length} punchcard settings cases rendered`);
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
