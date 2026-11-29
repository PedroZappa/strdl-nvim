#!/usr/bin/env node
// Opt-in real hidden-engine performance verification. This script is never
// called by tests/run.sh or make check/verify. It drives the helper in-process
// so advisory metrics can be read without adding a protocol method.

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const HELPER_DIR = path.resolve(HERE, '../../runtime-helper');
const FRAME_TARGET = 140;
const EVAL_TERM_COUNTS = [32, 64, 96];

function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}

if (process.env.STRDL_REAL_ENGINE !== '1') {
  skip('real engine performance verification is disabled; set STRDL_REAL_ENGINE=1');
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

function percentile(values, fraction) {
  if (values.length === 0) return 0;
  const sorted = [...values].sort((left, right) => left - right);
  const index = Math.min(sorted.length - 1, Math.max(0, Math.ceil(fraction * sorted.length) - 1));
  return sorted[index];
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

function heavyCode(terms) {
  const names = ['bd', 'sd', 'hh', 'cp'];
  const voices = Array.from({ length: terms }, (_, index) => (
    `note("${names[index % names.length]}").gain(0.001)`
  ));
  return `stack(${voices.join(',')})`;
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

function assertBoundedMetrics(metrics, frameCount, evalCount) {
  if (metrics.schema !== 'strdl/metrics/1') {
    throw new Error(`metrics schema mismatch: ${metrics.schema}`);
  }
  if (metrics.advisory !== true || metrics.telemetry !== false) {
    throw new Error('metrics advisory/telemetry contract mismatch');
  }
  for (const group of ['eval', 'frame', 'events', 'controls']) {
    const counter = metrics.counters?.[group];
    if (!counter || typeof counter !== 'object') {
      throw new Error(`missing metrics counter group: ${group}`);
    }
    for (const value of Object.values(counter)) {
      if (!Number.isFinite(value) || value < 0) {
        throw new Error(`invalid ${group} counter value: ${value}`);
      }
    }
  }
  for (const group of ['eval', 'frame', 'events']) {
    const count = metrics.samples?.[group];
    if (!Number.isInteger(count) || count < 0 || count > 128) {
      throw new Error(`unbounded ${group} samples: ${count}`);
    }
  }
  if (metrics.counters.events.dispatched < frameCount) {
    throw new Error('visual_frame emissions were not counted by helper metrics');
  }
  if (metrics.counters.eval.completed < evalCount) {
    throw new Error('heavy evaluations were not counted by helper metrics');
  }
  if (metrics.samples.events !== 128) {
    throw new Error(`expected event samples to cap at 128, got ${metrics.samples.events}`);
  }
}

const events = [];
const frames = [];
const evalErrors = [];
let dispatcher = null;
let nextId = 1;

function emit(envelope) {
  if (!envelope || typeof envelope.event !== 'string') return;
  if (envelope.event === 'visual_frame') {
    const params = envelope.params || {};
    const decoded = Buffer.from(typeof params.data === 'string' ? params.data : '', 'base64');
    frames.push({
      stream_id: params.stream_id,
      source: params.source,
      seq: params.seq,
      width: params.width,
      height: params.height,
      bytes: decoded.length,
      declared_bytes: params.bytes,
      png_signature: decoded.subarray(0, 8).toString('hex'),
    });
    return;
  }
  if (envelope.event === 'eval_error') {
    evalErrors.push(String(envelope.params?.message || 'eval_error'));
    return;
  }
  events.push({ event: envelope.event, state: envelope.params?.state });
}

function dispatch(method, params = {}) {
  return dispatcher.dispatch(request(nextId++, method, params));
}

async function main() {
  dispatcher = createDispatcher({ emit, chromium });
  console.log(`INFO: real engine performance verification (Node ${process.versions.node})`);
  console.log('INFO: local page only; no audio autostart, network fetch, or telemetry');

  const hello = expectOk(await dispatch('hello', {}), 'hello');
  expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
  expectOk(await dispatch('configure_visual', {
    fps: 20,
    pause_when_hidden: false,
    sources: {
      draw: { enabled: true, view: 'pianoroll', max_width: 160, max_height: 90 },
    },
  }), 'configure_visual');
  const started = expectOk(await dispatch('start_visual', {
    source: 'draw',
    view: 'pianoroll',
    window: 'strdl://visual/draw',
    fps: 20,
  }), 'start_visual');

  await waitFor(() => frames.length > 0, 'the first real draw frame', 30000);
  const framesBeforeEval = frames.length;

  const evalLatencies = [];
  const observedLatencies = [];
  for (const terms of EVAL_TERM_COUNTS) {
    const startedAt = Date.now();
    const evaluated = expectOk(await dispatch('evaluate', {
      code: heavyCode(terms),
      meta: {
        bufnr: 1,
        scope: 'buffer',
        autostart: false,
        should_hush: true,
        fragment_context: 'definitions',
        session: 'default',
      },
    }), 'evaluate');
    if (evaluated.ok !== true) {
      throw new Error(`evaluate did not report ok for ${terms} terms`);
    }
    observedLatencies.push(Date.now() - startedAt);
    evalLatencies.push(Number(evaluated.latency_ms) || 0);
  }
  if (evalErrors.length > 0) {
    throw new Error(`helper emitted eval_error: ${evalErrors.join(', ')}`);
  }
  if (frames.length <= framesBeforeEval) {
    throw new Error('no draw frames arrived while heavier evaluations ran');
  }

  await waitFor(() => frames.length >= FRAME_TARGET, `${FRAME_TARGET} real draw frames`, 90000);
  const streamId = started.stream_id;
  let previousSeq = 0;
  for (const frame of frames) {
    if (frame.stream_id !== streamId || frame.source !== 'draw') {
      throw new Error('unexpected visual_frame stream metadata');
    }
    if (!Number.isInteger(frame.seq) || frame.seq <= previousSeq) {
      throw new Error('visual_frame sequence is not strictly increasing');
    }
    previousSeq = frame.seq;
    if (frame.png_signature !== '89504e470d0a1a0a') {
      throw new Error('visual_frame payload is not a PNG');
    }
    if (frame.bytes !== frame.declared_bytes || frame.bytes <= 0) {
      throw new Error('visual_frame byte count does not match payload');
    }
  }

  const stopped = expectOk(await dispatch('stop_visual', { source: 'draw' }), 'stop_visual');
  if (stopped.stopped !== true) {
    throw new Error('draw visual did not stop');
  }

  const metrics = dispatcher.metrics;
  assertBoundedMetrics(metrics, frames.length, EVAL_TERM_COUNTS.length);

  const byteCounts = frames.map((frame) => frame.bytes);
  const canvas = `${frames[0].width}x${frames[0].height}`;
  console.log(`INFO: handshake protocol=${hello.protocol_version} chromium=${hello.chromium_version}`);
  console.log(`INFO: frame_burst frames=${frames.length} seq=${frames[0].seq}..${frames[frames.length - 1].seq} canvas=${canvas} bytes_median=${percentile(byteCounts, 0.5)}`);
  console.log(`INFO: heavy_eval count=${EVAL_TERM_COUNTS.length} max_terms=${Math.max(...EVAL_TERM_COUNTS)} observed_ms_median=${percentile(observedLatencies, 0.5)} latency_ms_median=${percentile(evalLatencies, 0.5)}`);
  console.log(`INFO: helper_metrics events_dispatched=${metrics.counters.events.dispatched} eval_completed=${metrics.counters.eval.completed} samples.events=${metrics.samples.events} samples.eval=${metrics.samples.eval} telemetry=${metrics.telemetry}`);

  expectOk(await dispatch('quit', {}), 'quit');
  await dispatcher.close();
  console.log('PASS: real frame burst, heavy evaluation, and bounded helper metrics verified');
}

main().catch(async (error) => {
  if (dispatcher) {
    await dispatcher.close().catch(() => {});
  }
  console.error(`FAIL: ${error && error.message ? error.message : String(error)}`);
  process.exitCode = 1;
});
