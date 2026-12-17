#!/bin/sh
# Opt-in real hidden-engine smoke check. This script is NOT part of tests/run.sh
# or make test. It performs no install and contacts no network service.
set -eu

repo=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
. "$repo/scripts/terminal-colors.sh"
helper="$repo/runtime-helper/index.mjs"
NODE=${NODE:-node}

if [ "${STRDL_REAL_ENGINE:-}" != "1" ]; then
  printf '%sSKIP%s: real headless engine smoke is disabled; set STRDL_REAL_ENGINE=1 to run it\n' "$STRDL_YELLOW" "$STRDL_RESET"
  exit 0
fi

if ! command -v "$NODE" >/dev/null 2>&1; then
  printf '%sSKIP%s: Node executable not found (%s)\n' "$STRDL_YELLOW" "$STRDL_RESET" "$NODE"
  exit 0
fi

if [ ! -f "$helper" ]; then
  printf '%sSKIP%s: runtime helper not found at %s\n' "$STRDL_YELLOW" "$STRDL_RESET" "$helper"
  exit 0
fi

node_version=$("$NODE" -p 'process.versions.node' 2>/dev/null || true)
if [ -z "$node_version" ]; then
  printf '%sSKIP%s: Node is not runnable\n' "$STRDL_YELLOW" "$STRDL_RESET"
  exit 0
fi

printf '%sINFO%s: real headless engine smoke (Node %s)\n' "$STRDL_CYAN" "$STRDL_RESET" "$node_version"

NODE_BIN="$NODE" HELPER_PATH="$helper" "$NODE" - <<'JS'
'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const helper = process.env.HELPER_PATH;
const node = process.env.NODE_BIN || process.execPath;
const helperDir = path.dirname(helper);

// Colour labels come from the sourced terminal-colors.sh, so shell and Node
// output follow the same NO_COLOR / TTY decision.
const LABEL_COLORS = {
  PASS: process.env.STRDL_GREEN || '',
  FAIL: process.env.STRDL_RED || '',
  SKIP: process.env.STRDL_YELLOW || '',
  INFO: process.env.STRDL_CYAN || '',
  RESET: process.env.STRDL_RESET || '',
};

function label(kind) {
  return `${LABEL_COLORS[kind] || ''}${kind}${LABEL_COLORS.RESET}`;
}

function info(message) {
  console.log(`${label('INFO')}: ${message}`);
}

function skip(reason) {
  console.log(`${label('SKIP')}: ${reason}`);
  process.exit(0);
}

try {
  require.resolve('playwright-core', { paths: [helperDir, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}

const missingAssets = [
  'public/vendor/@strudel/web.js',
  'public/vendor/@strudel/repl.js',
  'public/vendor/@strudel/draw.js',
].filter((relative) => !fs.existsSync(path.join(helperDir, relative)));
if (missingAssets.length > 0) {
  skip(`bundled local Strudel assets are missing: ${missingAssets.join(', ')}; no network fallback is used`);
}

function executableOnPath(name) {
  for (const dir of (process.env.PATH || '').split(path.delimiter)) {
    if (!dir) continue;
    const candidate = path.join(dir, name);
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

const child = spawn(node, [helper], {
  env: { ...process.env, CHROMIUM_PATH: chromium },
  stdio: ['pipe', 'pipe', 'pipe'],
});
let stderr = '';
let stdoutBuffer = '';
let finished = false;
let expectingExit = false;
let exitInfo = null;
let exitTimer;
let nextId = 1;
const pending = new Map();
const events = [];

child.stderr.setEncoding('utf8');
child.stderr.on('data', (chunk) => {
  stderr = (stderr + chunk).slice(-8192);
});

function finish(kind, message) {
  if (finished) return;
  finished = true;
  clearTimeout(overallTimer);
  clearTimeout(exitTimer);
  console.log(`${label(kind)}: ${message}`);
  if (!exitInfo) {
    try { child.kill(); } catch { /* already gone */ }
  }
  process.exit(kind === 'PASS' ? 0 : 1);
}

function fail(message) {
  const detail = stderr.trim() ? ` (helper stderr: ${stderr.trim()})` : '';
  finish('FAIL', message + detail);
}

const overallTimer = setTimeout(() => fail('timed out waiting for the helper protocol'), 45000);

child.on('error', (error) => fail(`could not start the helper: ${error.message}`));
child.on('exit', (code, signal) => {
  exitInfo = { code, signal };
  if (!finished && !expectingExit) {
    fail(`helper exited before quit (code=${code}, signal=${signal})`);
  }
});

child.stdout.setEncoding('utf8');
child.stdout.on('data', (chunk) => {
  stdoutBuffer += chunk;
  let newline;
  while ((newline = stdoutBuffer.indexOf('\n')) !== -1) {
    const line = stdoutBuffer.slice(0, newline).replace(/\r$/, '');
    stdoutBuffer = stdoutBuffer.slice(newline + 1);
    if (!line.trim()) continue;

    let message;
    try {
      message = JSON.parse(line);
    } catch {
      fail('helper emitted a non-JSON stdout line');
      return;
    }

    if (message && typeof message.event === 'string') {
      events.push(message);
      continue;
    }
    const waiter = pending.get(message && message.id);
    if (waiter) {
      pending.delete(message.id);
      waiter(message);
    }
  }
});

function request(method, params) {
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, resolve);
    const envelope = { version: 'strdl/1', id, method, params: params || {} };
    child.stdin.write(`${JSON.stringify(envelope)}\n`, (error) => {
      if (error) reject(new Error(`write failed: ${error.message}`));
    });
  });
}

function expectOk(response, method) {
  if (!response || response.version !== 'strdl/1') {
    fail(`${method}: unexpected envelope version`);
    return {};
  }
  if (!response.ok) {
    const error = response.error || {};
    fail(`${method}: ${error.code || 'unknown_error'}: ${error.message || 'no message'}`);
    return {};
  }
  return response.result || {};
}

function waitForEvent(predicate, label, timeoutMs = 5000) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    function check() {
      const found = events.find(predicate);
      if (found) {
        resolve(found);
        return;
      }
      if (Date.now() >= deadline) {
        reject(new Error(`timed out waiting for ${label}`));
        return;
      }
      setTimeout(check, 50);
    }
    check();
  });
}

async function main() {
  const hello = expectOk(await request('hello', {}), 'hello');
  for (const key of ['helper_version', 'protocol_version', 'strudel_packages', 'chromium_version', 'capabilities']) {
    if (hello[key] === undefined) fail(`hello result is missing ${key}`);
  }
  if (hello.protocol_version !== 'strdl/1') {
    fail(`hello reported unsupported protocol_version: ${hello.protocol_version}`);
  }
  info(`handshake ${JSON.stringify(hello)}`);

  const connected = expectOk(await request('connect', { provider: 'headless' }), 'connect');
  info(`connect ${JSON.stringify(connected)}`);

  const evaluated = expectOk(await request('evaluate', {
    code: 'note("bd sd")',
    meta: {
      bufnr: 1,
      scope: 'buffer',
      autostart: false,
      should_hush: true,
      fragment_context: 'definitions',
      session: 'default',
    },
  }), 'evaluate');
  if (evaluated.ok !== true) fail(`evaluate did not succeed: ${JSON.stringify(evaluated)}`);
  info(`evaluate ${JSON.stringify(evaluated)}`);
  if (events.some((entry) => entry.event === 'eval_error')) {
    fail('helper emitted an eval_error event during the smoke check');
  }

  const started = expectOk(await request('start_visual', {
    source: 'draw',
    view: 'pianoroll',
    window: 'strdl://visual/draw',
    fps: 4,
  }), 'start_visual');
  if (started.stream_id !== 'draw-1') fail(`unexpected draw stream: ${JSON.stringify(started)}`);
  info(`start_visual ${JSON.stringify(started)}`);

  const frameEvent = await waitForEvent((entry) => (
    entry.event === 'visual_frame' && entry.params?.source === 'draw'
  ), 'a real draw visual_frame');
  const frame = frameEvent.params;
  if (frame.stream_id !== started.stream_id) fail('visual_frame stream_id mismatch');
  if (frame.window !== 'strdl://visual/draw') fail('visual_frame window mismatch');
  if (frame.view !== 'pianoroll') fail('visual_frame view mismatch');
  if (!Number.isInteger(frame.seq) || frame.seq < 1) fail('visual_frame seq is invalid');
  if (!Number.isInteger(frame.width) || frame.width <= 0) fail('visual_frame width is invalid');
  if (!Number.isInteger(frame.height) || frame.height <= 0) fail('visual_frame height is invalid');
  if (typeof frame.data !== 'string' || !/^[A-Za-z0-9+/]+={0,2}$/.test(frame.data)) {
    fail('visual_frame data is not base64 PNG payload');
  }
  const png = Buffer.from(frame.data, 'base64');
  if (png.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a') {
    fail('visual_frame payload is not a PNG');
  }
  if (png.length !== frame.bytes) fail('visual_frame byte count does not match payload');
  info(`visual_frame ${JSON.stringify({
    seq: frame.seq, width: frame.width, height: frame.height, bytes: frame.bytes,
  })}`);

  const stopped = expectOk(await request('stop_visual', { source: 'draw' }), 'stop_visual');
  if (stopped.stopped !== true) fail(`draw visual did not stop: ${JSON.stringify(stopped)}`);
  info(`stop_visual ${JSON.stringify(stopped)}`);

  const quit = expectOk(await request('quit', {}), 'quit');
  info(`quit ${JSON.stringify(quit)}`);

  expectingExit = true;
  child.stdin.end();
  await new Promise((resolve) => {
    if (exitInfo) return resolve();
    exitTimer = setTimeout(resolve, 5000);
    child.once('exit', resolve);
  });
  if (!exitInfo) {
    fail('helper did not exit after quit and stdin close');
    return;
  }
  if (exitInfo.code !== 0 && exitInfo.signal !== 'SIGTERM') {
    fail(`helper exited with code=${exitInfo.code}, signal=${exitInfo.signal}`);
    return;
  }
  finish('PASS', 'hello/connect/evaluate/draw-capture/quit completed against the hidden local engine');
}

main().catch((error) => fail(error && error.message ? error.message : String(error)));
JS
