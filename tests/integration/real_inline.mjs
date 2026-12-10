#!/usr/bin/env node
// Opt-in real hidden-engine inline visual verification. Never called by
// tests/run.sh or make check/verify. Evaluates a fixture with Strudel widget
// calls, starts a native visual stream, and requires real pattern events.
// No visible window, no audio consent, no composition data leaves the machine.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { attachPageEvents } from '../../runtime-helper/events.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');
const FIXTURE = path.resolve(HERE, '../fixtures/inline/multiple.strudel');
const SCOPE_FIXTURE = path.resolve(HERE, '../fixtures/inline/widgets/widget-scope.strudel');
const TIMEOUT_MS = 10000;

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real inline verification is disabled; set STRDL_REAL_ENGINE=1');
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
if (!fs.existsSync(FIXTURE)) {
  skip('inline fixture corpus is missing');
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

const batches = [];
const images = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;

function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') {
    return;
  }
  if (envelope.event === 'pattern_events') {
    batches.push(envelope.params || {});
  } else if (envelope.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code || 'eval_error'));
  } else if (envelope.event === 'visual_image') {
    images.push(envelope.params || {});
  }
}

const engineFactory = async (resolved, { session }) => {
  let detachPageEvents = null;
  const hidden = await createBrowser({
    ...resolved,
    chromium,
    onPage: async (page) => {
      detachPageEvents = await attachPageEvents(page, emit, session);
    },
  });
  const real = createEngine(hidden.page, { session });
  return {
    ...real,
    async close() {
      if (detachPageEvents) {
        await detachPageEvents();
      }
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
  console.log(`INFO: real inline visual verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio consent, visible window, network, or telemetry');

  expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  const status = expectOk(await dispatch('status', {}), 'status');
  if (status.state !== 'ready' || status.consent !== 'not granted') {
    throw new Error('unexpected initial state or consent');
  }

  const started = expectOk(await dispatch('start_visual', {
    source: 'native', view: 'steps', window: 'strdl://visual/native', fps: 4,
  }), 'start_visual');
  const code = fs.readFileSync(FIXTURE, 'utf8');
  const evaluated = expectOk(await dispatch('evaluate', {
    code,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate');
  if (evaluated.ok !== true) {
    throw new Error('fixture evaluation did not complete');
  }

  await waitFor(() => batches.some((batch) => Array.isArray(batch.events)
    && batch.events.length > 0), 'pattern_events from inline fixture', TIMEOUT_MS);
  await waitFor(() => ['_pianoroll', '_punchcard'].every((type) => images.some(
    (image) => image.widget_type === type && image.source === 'canvas',
  )), 'one canvas frame per graphics line', TIMEOUT_MS);

  const multiFrames = images.filter((image) => image.source === 'canvas'
    && ['_pianoroll', '_punchcard'].includes(image.widget_type));
  if (multiFrames.some((image) => !/^_[\w]+:\d+$/.test(String(image.widget_key || '')))) {
    throw new Error('refresh-only eval did not capture per-line widget keys');
  }
  console.log(`PASS: ${multiFrames.length} refresh-only frames keyed per widget line`);

  const scopeCode = fs.readFileSync(SCOPE_FIXTURE, 'utf8');
  expectOk(await dispatch('evaluate', {
    code: scopeCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate scope fixture');
  await waitFor(() => images.some((image) => image.widget_type === '_scope'
    && image.source === 'canvas'), 'baseline scope frame without audio consent', TIMEOUT_MS);
  console.log('PASS: baseline scope frame without audio consent');

  const beforeRepeated = images.length;
  const repeatedCode = [
    'note("c4")._pianoroll()',
    'note("e4")._pianoroll()',
    'note("g4")._pianoroll()',
  ].join('\n');
  expectOk(await dispatch('evaluate', {
    code: repeatedCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate repeated widget');
  await waitFor(() => {
    const keys = new Set(images.slice(beforeRepeated)
      .filter((image) => image.widget_type === '_pianoroll' && image.source === 'canvas')
      .map((image) => String(image.widget_key || '')));
    return keys.size >= 3;
  }, 'three distinct frames for repeated pianoroll lines', TIMEOUT_MS);
  console.log('PASS: repeated widget lines keep distinct occurrence keys');

  const animateCode = 'note("c4 e4 g4").s("sawtooth")._animate({ smear: 0.5 })';
  const animateEval = expectOk(await dispatch('evaluate', {
    code: animateCode,
    meta: {
      bufnr: 1, scope: 'buffer', autostart: false, should_hush: true,
      fragment_context: 'buffer', session: 'default',
    },
  }), 'evaluate animate');
  if (animateEval.ok !== true) {
    throw new Error('plugin-only _animate call prevented evaluation');
  }
  await waitFor(() => images.some((image) => image.widget_type === '_animate'
    && image.source === 'canvas'
    && typeof image.path === 'string'
    && image.width > 0 && image.height > 0), 'real-canvas _animate image', TIMEOUT_MS);

  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted: ${evalErrors.join(', ')}`);
  }
  if (typeof started.stream_id === 'string') {
    expectOk(await dispatch('stop_visual', { stream_id: started.stream_id }), 'stop_visual');
  }
  expectOk(await dispatch('quit', {}), 'quit');
  console.log(`PASS: ${batches.length} pattern batches from the real hidden engine`);
  console.log(`PASS: ${images.length} inline images, including real-canvas _animate frames`);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
    process.exit(1);
  });
