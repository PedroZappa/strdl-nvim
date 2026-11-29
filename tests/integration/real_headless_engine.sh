#!/bin/sh
# Opt-in real hidden-engine smoke check. This script is NOT part of tests/run.sh
# or make test. It performs no install and contacts no network service.
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
helper="$repo/runtime-helper/index.mjs"
NODE=${NODE:-node}

if [ "${STRDL_REAL_ENGINE:-}" != "1" ]; then
  printf 'SKIP: real headless engine smoke is disabled; set STRDL_REAL_ENGINE=1 to run it\n'
  exit 0
fi

if ! command -v "$NODE" >/dev/null 2>&1; then
  printf 'SKIP: Node executable not found (%s)\n' "$NODE"
  exit 0
fi

if [ ! -f "$helper" ]; then
  printf 'SKIP: runtime helper not found at %s\n' "$helper"
  exit 0
fi

node_version=$("$NODE" -p 'process.versions.node' 2>/dev/null || true)
if [ -z "$node_version" ]; then
  printf 'SKIP: Node is not runnable\n'
  exit 0
fi

printf 'INFO: real headless engine smoke (Node %s)\n' "$node_version"

NODE_BIN="$NODE" HELPER_PATH="$helper" "$NODE" - <<'JS'
'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const helper = process.env.HELPER_PATH;
const node = process.env.NODE_BIN || process.execPath;
const helperDir = path.dirname(helper);

function skip(reason) {
  console.log(`SKIP: ${reason}`);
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
  console.log(`${kind}: ${message}`);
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

async function main() {
  const hello = expectOk(await request('hello', {}), 'hello');
  for (const key of ['helper_version', 'protocol_version', 'strudel_packages', 'chromium_version', 'capabilities']) {
    if (hello[key] === undefined) fail(`hello result is missing ${key}`);
  }
  if (hello.protocol_version !== 'strdl/1') {
    fail(`hello reported unsupported protocol_version: ${hello.protocol_version}`);
  }
  console.log(`INFO: handshake ${JSON.stringify(hello)}`);

  const connected = expectOk(await request('connect', { provider: 'headless' }), 'connect');
  console.log(`INFO: connect ${JSON.stringify(connected)}`);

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
  console.log(`INFO: evaluate ${JSON.stringify(evaluated)}`);
  if (events.some((entry) => entry.event === 'eval_error')) {
    fail('helper emitted an eval_error event during the smoke check');
  }

  const quit = expectOk(await request('quit', {}), 'quit');
  console.log(`INFO: quit ${JSON.stringify(quit)}`);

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
  finish('PASS', 'hello/connect/evaluate/quit completed against the hidden local engine');
}

main().catch((error) => fail(error && error.message ? error.message : String(error)));
JS
