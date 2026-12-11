#!/usr/bin/env node
// Opt-in systematic _pianoroll() settings matrix. Never called by tests/run.sh.
// Each case is evaluated in the real hidden engine and must emit a canvas
// _pianoroll frame. No audio consent, visible window, network or telemetry.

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
if (process.env.STRDL_REAL_PIANOROLL !== '1') {
  skip('real pianoroll matrix disabled; set STRDL_REAL_PIANOROLL=1');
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

const PATTERN = 'note("c4 e4 g4 b4")';
const option = (id, settings) => ({ id, code: `${PATTERN}._pianoroll(${settings})` });

// Authoritative option set: runtime-helper/public/vendor/@strudel/draw/dist/index.mjs
// (pianoroll wrapper + ee painter). ctx is a canvas object and cannot be
// expressed in a .strudel call; timeframe is deprecated but still parsed.
const CASES = [
  option('baseline', ''),

  // One non-default value per option.
  option('cycles-1', '{ cycles: 1 }'),
  option('playhead-0', '{ playhead: 0 }'),
  option('overscan-2', '{ overscan: 2 }'),
  option('hide-negative', '{ hideNegative: true }'),
  option('id-2', '{ id: 2 }'),
  option('flip-time', '{ flipTime: 1 }'),
  option('flip-values', '{ flipValues: 1 }'),
  option('inactive-color', '{ inactive: "#ff0000" }'),
  option('active-color', '{ active: "#00ff00" }'),
  option('background-color', '{ background: "#102030" }'),
  option('playhead-color', '{ playheadColor: "blue" }'),
  option('smear-half', '{ smear: 0.5 }'),
  option('min-midi', '{ minMidi: 40 }'),
  option('max-midi', '{ maxMidi: 70 }'),
  option('autorange', '{ autorange: 1 }'),
  option('timeframe-deprecated', '{ timeframe: 2 }'),
  option('fold-2', '{ fold: 2 }'),
  option('vertical', '{ vertical: true }'),
  option('labels', '{ labels: true }'),
  option('fill-0', '{ fill: 0 }'),
  option('fill-active', '{ fillActive: true }'),
  option('stroke-inactive', '{ strokeActive: false }'),
  option('stroke-color', '{ stroke: "yellow" }'),
  option('hide-inactive', '{ hideInactive: 1 }'),
  option('colorize-inactive', '{ colorizeInactive: 0 }'),
  option('font-family', '{ fontFamily: "monospace" }'),

  // Boundaries and extreme values.
  option('cycles-0', '{ cycles: 0 }'),
  option('cycles-8', '{ cycles: 8 }'),
  option('playhead-1', '{ playhead: 1 }'),
  option('min-max-inverted', '{ minMidi: 100, maxMidi: 20 }'),
  option('fold-0', '{ fold: 0 }'),
  option('smear-full', '{ smear: 1 }'),
  option('autorange-with-range', '{ autorange: 1, minMidi: 40, maxMidi: 70 }'),

  // Interactions between settings.
  option('vertical-labels-fill', '{ vertical: true, labels: true, fillActive: true }'),
  option('flip-hide-negative', '{ flipTime: 1, flipValues: 1, hideNegative: true }'),
  option('early-playhead-overscan', '{ cycles: 1, playhead: 0, overscan: 1 }'),
  option('outline-only', '{ fill: 0, strokeActive: false }'),
  option('hidden-inactive', '{ hideInactive: 1, colorizeInactive: 0 }'),
  option('fold-zero-labels', '{ fold: 0, labels: true }'),

  // Quoted commas/parentheses are covered by the Lua parser spec; Strudel's
  // own object parser rejects them, so they are not valid evaluation cases.
  {
    id: 'many-options',
    code: `${PATTERN}._pianoroll({ cycles: 2, playhead: 0.25, overscan: 1, `
      + `hideNegative: true, flipTime: 1, flipValues: 1, inactive: "#4444ff", `
      + `active: "#ffdd00", background: "#001122", playheadColor: "white", `
      + `smear: 0.25, minMidi: 30, maxMidi: 80, autorange: 1, fold: 2, `
      + `vertical: true, labels: true, fill: 1, fillActive: true, `
      + `strokeActive: false, stroke: "white", hideInactive: 0, `
      + `colorizeInactive: 1, fontFamily: "monospace" })`,
  },
  {
    // The LSP formatter turns the same call into a chained multi-line block.
    // Logical statement/call scanning must preserve every option and produce
    // the identical frame rather than an eval error or a default frame.
    id: 'formatted-many',
    sameAs: 'many-options',
    code: `${PATTERN}
  ._pianoroll(
    {
      cycles: 2,
      playhead: 0.25,
      overscan: 1,
      hideNegative: true,
      flipTime: 1,
      flipValues: 1,
      inactive: "#4444ff",
      active: "#ffdd00",
      background: "#001122",
      playheadColor: "white",
      smear: 0.25,
      minMidi: 30,
      maxMidi: 80,
      autorange: 1,
      fold: 2,
      vertical: true,
      labels: true,
      fill: 1,
      fillActive: true,
      strokeActive: false,
      stroke: "white",
      hideInactive: 0,
      colorizeInactive: 1,
      fontFamily: "monospace",
    },
  )`,
  },
];

// Settings that must visibly change the frame under this no-audio, fixed-time
// capture. The rest are intentionally no-ops in a single static frame (smear,
// overscan, ranges already containing the notes, labels-dependent font, etc.).
// hideNegative is applied by the hidden page: the raw painter ignores it, so
// dropping negative-onset haps must change the captured frame.
const CHANGED = new Set([
  // `id` is intentionally not forwarded to the raw painter: captured haps
  // carry no matching tag, so it would filter out every note.
  'cycles-1', 'playhead-0', 'hide-negative', 'flip-time', 'flip-values',
  'inactive-color', 'active-color', 'background-color', 'playhead-color',
  'timeframe-deprecated', 'vertical', 'labels', 'fill-0', 'stroke-inactive',
  'stroke-color', 'hide-inactive', 'cycles-0', 'cycles-8', 'playhead-1',
  'fold-0', 'vertical-labels-fill', 'flip-hide-negative',
  'early-playhead-overscan', 'outline-only', 'hidden-inactive',
  'fold-zero-labels', 'many-options',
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
  console.log(`INFO: systematic pianoroll settings matrix (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');
  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready') throw new Error('helper not ready');
  expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');

  let baselineHash = null;
  const hashesById = new Map();
  for (const testCase of CASES) {
    const before = images.length;
    const evaluated = expectOk(await dispatch('evaluate', {
      code: testCase.code,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
        fragment_context: 'buffer', session: 'default',
      },
    }), `evaluate ${testCase.id}`);
    if (evaluated.ok !== true) throw new Error(`${testCase.id}: evaluation failed`);
    await waitFor(() => images.slice(before).some((image) => image.widget_type === '_pianoroll'
      && image.source === 'canvas'), `canvas frame for ${testCase.id}`, TIMEOUT_MS);
    const frame = images.slice(before).find((image) => image.widget_type === '_pianoroll'
      && image.source === 'canvas');
    if (!fs.existsSync(frame.path)) throw new Error(`${testCase.id}: missing PNG path`);
    const png = fs.readFileSync(frame.path);
    const bytes = png.length;
    const hash = crypto.createHash('sha256').update(png).digest('hex').slice(0, 12);
    if (bytes < 64) throw new Error(`${testCase.id}: empty PNG frame`);
    hashesById.set(testCase.id, hash);
    if (testCase.sameAs && hashesById.get(testCase.sameAs) !== hash) {
      throw new Error(`${testCase.id}: expected the same frame as ${testCase.sameAs}`);
    }
    if (testCase.id === 'baseline') {
      baselineHash = hash;
    } else if (CHANGED.has(testCase.id) && hash === baselineHash) {
      throw new Error(`${testCase.id}: setting produced the baseline frame; options were ignored`);
    }
    if (CHANGED.has(testCase.id) && !baselineHash) {
      throw new Error(`${testCase.id}: changed case ran before baseline`);
    }
    for (const key of ['width', 'height']) {
      if (!Number.isInteger(frame[key]) || frame[key] < 1 || frame[key] > 1024) {
        throw new Error(`${testCase.id}: invalid ${key} ${frame[key]}`);
      }
    }
    if (evalErrors.length > 0) {
      throw new Error(`${testCase.id}: eval_error ${evalErrors[0]}`);
    }
    console.log(`PASS: ${testCase.id} (${bytes} bytes, ${frame.width}x${frame.height}, ${hash})`);
  }

  console.log(`PASS: ${CASES.length} pianoroll settings cases rendered`);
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
