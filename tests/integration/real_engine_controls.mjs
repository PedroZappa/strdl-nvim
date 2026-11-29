#!/usr/bin/env node
// Opt-in real hidden-engine evaluation and control verification. This script
// is never called by tests/run.sh or make check/verify. It drives the real
// helper browser and Strudel mirror; evaluate is wrapped with a short local
// delay so client-visible cancellation can be observed deterministically.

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
const EVAL_DELAY_MS = 250;
const STATUS_TIMEOUT_MS = 10000;

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real engine control verification is disabled; set STRDL_REAL_ENGINE=1');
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

function evaluateParams(code, scope) {
  return {
    code,
    meta: {
      bufnr: 1,
      scope,
      autostart: false,
      should_hush: true,
      fragment_context: 'buffer',
      session: 'default',
    },
  };
}

const emitted = [];
const statuses = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;
let delayedEvalCalls = 0;

function countStatus(state) {
  return statuses.filter((entry) => entry === state).length;
}

function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') {
    return;
  }
  if (envelope.event === 'status') {
    statuses.push(String(envelope.params?.state ?? 'unknown'));
  } else if (envelope.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.code ?? 'eval_error'));
  }
  emitted.push(envelope.event);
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
    async evaluate(code, meta) {
      delayedEvalCalls += 1;
      await new Promise((resolve) => setTimeout(resolve, EVAL_DELAY_MS));
      return real.evaluate(code, meta);
    },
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
  console.log(`INFO: real engine control verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio autostart, visible window, network, or telemetry');

  const hello = expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');

  const initialStatus = expectOk(await dispatch('status', {}), 'status');
  if (initialStatus.state !== 'ready' || initialStatus.engine !== 'hidden') {
    throw new Error(`unexpected initial state: ${initialStatus.state}/${initialStatus.engine}`);
  }
  if (initialStatus.consent !== 'not granted') {
    throw new Error('audio consent must remain not granted');
  }

  const first = expectOk(await dispatch('evaluate',
    evaluateParams('note("c4").gain(0.001)', 'buffer')), 'evaluate');
  if (first.ok !== true || first.skipped !== false) {
    throw new Error('the no-autostart real evaluation did not complete');
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during regular evaluation: ${evalErrors.join(', ')}`);
  }

  // The first evaluation already emitted `evaluating`; require a new one and
  // confirm the delayed engine wrapper was entered before stopping.
  const evaluatingBefore = countStatus('evaluating');
  const delayedBefore = delayedEvalCalls;
  const inFlight = dispatch('evaluate',
    evaluateParams('note("e5").gain(0.001)', 'buffer'));
  await waitFor(() => countStatus('evaluating') > evaluatingBefore
    && delayedEvalCalls > delayedBefore, 'second in-flight evaluation', STATUS_TIMEOUT_MS);
  expectOk(await dispatch('stop', {}), 'stop');
  const cancelled = expectOk(await inFlight, 'in-flight evaluate');
  if (cancelled.ok !== true || cancelled.skipped !== true
    || cancelled.reason !== 'control_cancelled') {
    throw new Error('stop did not suppress the in-flight evaluation result');
  }
  if (statuses[statuses.length - 1] !== 'ready') {
    throw new Error('helper did not return to ready after cancellation');
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during cancellation: ${evalErrors.join(', ')}`);
  }

  for (const [method, params] of [
    ['mute', { state: true }],
    ['stop', {}],
    ['hush', {}],
    ['mute', { state: false }],
  ]) {
    expectOk(await dispatch(method, params), method);
  }

  const finalStatus = expectOk(await dispatch('status', {}), 'status');
  if (finalStatus.state !== 'ready') {
    throw new Error(`state changed after panic control sequence: ${finalStatus.state}`);
  }
  if (evalErrors.length > 0) {
    throw new Error(`eval_error emitted during controls: ${evalErrors.join(', ')}`);
  }

  const metrics = dispatcher.metrics;
  if (metrics.counters.eval.completed < 1) {
    throw new Error('regular evaluation was not counted as completed');
  }
  if (metrics.counters.eval.cancelled < 1) {
    throw new Error('stop cancellation was not counted by helper metrics');
  }
  if (metrics.counters.controls.priority < 3) {
    throw new Error('priority controls were not counted by helper metrics');
  }

  console.log(`INFO: handshake protocol=${hello.protocol_version} chromium=${hello.chromium_version}`);
  console.log(`INFO: evaluation completed=1 delayed_ms=${EVAL_DELAY_MS} delayed_calls=${delayedEvalCalls} cancelled=1 reason=control_cancelled`);
  console.log(`INFO: panic sequence mute,stop,hush completed; priority_controls=${metrics.counters.controls.priority} eval_cancelled=${metrics.counters.eval.cancelled}`);
  console.log(`INFO: event_count=${emitted.length} eval_errors=${evalErrors.length} telemetry=${metrics.telemetry}`);

  expectOk(await dispatch('quit', {}), 'quit');
  await dispatcher.close();
  console.log('PASS: real evaluation, stop cancellation, and panic control sequence verified');
}

main().catch(async (error) => {
  if (dispatcher) {
    await dispatcher.close().catch(() => {});
  }
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
