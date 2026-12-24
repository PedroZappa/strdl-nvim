#!/usr/bin/env node
/**
 * Real-engine opt-in WebSocket parity and cleanup check (R-135, ADR-0076).
 *
 * OPT-IN real-engine check, gated by `STRDL_REAL_WEBSOCKET=1`. Starts a
 * temporary RFC6455 loopback WebSocket server with no external dependencies,
 * drives the hidden engine with `runtime.network.websocket = true`, and
 * verifies JSON signal delivery plus socket teardown on `:StrdlStop`. Never
 * part of `make check` or `make verify`.
 *
 * @module tests/integration.real_websocket_bridge
 */
import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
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
const WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';

/**
 * Decoded helper envelope.
 *
 * @typedef {object} Envelope
 * @property {string} [version] - Protocol version.
 * @property {number} [id] - Request identifier.
 * @property {string} [method] - Request method name.
 * @property {boolean} [ok] - Success flag on responses.
 * @property {string} [event] - Event name on event envelopes.
 * @property {object} [params] - Event payload.
 * @property {object} [result] - Response result payload.
 * @property {{code?: string, message?: string}} [error] - Error descriptor.
 */

/**
 * Dispatcher handle returned by the helper.
 *
 * @typedef {object} DispatcherHandle
 * @property {(envelope: Envelope) => Promise<Envelope>} dispatch - Send one envelope.
 * @property {() => Promise<void>} close - Tear down the helper.
 */

/**
 * Hidden browser handle returned by createBrowser().
 *
 * @typedef {object} BrowserHandle
 * @property {object} page - Playwright page hosting Strudel.
 * @property {() => Promise<void>} close - Close the browser and its resources.
 */

/**
 * Strudel engine handle returned by createEngine().
 *
 * @typedef {object} EngineHandle
 * @property {(code: string, meta: Record<string, unknown>) => Promise<object>} evaluate - Evaluate source.
 * @property {() => Promise<void>} stop - Stop playback.
 * @property {() => Promise<void>} close - Close the engine.
 */

/**
 * Print a SKIP notice and terminate with success when a gate is unavailable.
 *
 * @param {string} reason - Human-readable reason printed to stdout.
 * @returns {never} Does not return; exits the process with status 0.
 */
function skip(reason) {
  console.log(`SKIP: ${reason}`);
  process.exit(0);
}
if (process.env.STRDL_REAL_WEBSOCKET !== '1') {
  skip('real websocket bridge check disabled; set STRDL_REAL_WEBSOCKET=1');
}
const require = createRequire(import.meta.url);
try {
  require.resolve('playwright-core', { paths: [HELPER_DIR, process.cwd()] });
} catch {
  skip('playwright-core is not available to the helper; no install is attempted');
}
for (const relative of ['public/vendor/@strudel/web.js', 'public/vendor/@strudel/repl.js']) {
  if (!fs.existsSync(path.join(HELPER_DIR, relative))) {
    skip(`bundled local Strudel asset is missing: ${relative}`);
  }
}

/**
 * Locate an executable on PATH.
 *
 * @param {string} name - Executable file name.
 * @returns {string|null} Absolute path to the first executable, or null.
 */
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

/**
 * Encode one unmasked server text frame.
 *
 * @param {string} text - JSON payload.
 * @returns {Buffer} RFC6455 text frame.
 */
function textFrame(text) {
  const payload = Buffer.from(text, 'utf8');
  return Buffer.concat([Buffer.from([0x81, payload.length]), payload]);
}

/**
 * Handle for the temporary loopback WebSocket test server.
 *
 * @typedef {object} WsServerHandle
 * @property {http.Server} server - HTTP server hosting the upgrade handler.
 * @property {number} port - Ephemeral loopback port.
 * @property {{closes: number}} state - Observed socket close counter.
 * @property {Array<import('node:stream').Duplex>} sockets - Upgraded sockets.
 */

/**
 * Start a temporary loopback WebSocket server that sends one JSON message.
 *
 * @returns {Promise<WsServerHandle>} Listening server, port and close counter.
 */
async function startWsServer() {
  /** @type {Array<import('node:stream').Duplex>} */
  const sockets = [];
  const state = { closes: 0 };
  const server = http.createServer((_request, response) => response.writeHead(404).end());
  server.on('upgrade', (request, socket) => {
    const key = String(request.headers['sec-websocket-key'] || '');
    const accept = crypto.createHash('sha1').update(key + WS_GUID).digest('base64');
    socket.write([
      'HTTP/1.1 101 Switching Protocols',
      'Upgrade: websocket',
      'Connection: Upgrade',
      `Sec-WebSocket-Accept: ${accept}`,
      '', '',
    ].join('\r\n'));
    sockets.push(socket);
    socket.on('data', (chunk) => {
      if (chunk.length > 0 && (chunk[0] & 0x0f) === 0x08) socket.end();
    });
    socket.write(textFrame(JSON.stringify({ note: 60 })));
    socket.on('close', () => { state.closes += 1; });
    socket.on('error', () => {});
  });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => resolve(undefined));
  });
  const address = /** @type {import('node:net').AddressInfo} */ (
    /** @type {unknown} */ (server.address()));
  return { server, port: address.port, state, sockets };
}

/**
 * Validate a helper response envelope and unwrap its result.
 *
 * @param {Envelope|null|undefined} response - Decoded response envelope.
 * @param {string} method - Method name for error messages.
 * @returns {Record<string, unknown>} The response result, or an empty object.
 * @throws {Error} On an unexpected version or unsuccessful response.
 */
function expectOk(response, method) {
  if (!response || response.version !== 'strdl/1') {
    throw new Error(`${method}: unexpected envelope version`);
  }
  if (!response.ok) {
    const error = response.error || {};
    throw new Error(`${method}: ${error.code || 'unknown_error'}: ${error.message || 'no message'}`);
  }
  return /** @type {Record<string, unknown>} */ (response.result || {});
}

/** @type {Array<{action?: string, message?: string}>} */
const events = [];
/** @type {DispatcherHandle|null} */
let dispatcher = null;
let nextId = 1;

/**
 * Collect bounded `websocket_event` log entries.
 *
 * @param {Envelope} envelope - Decoded event envelope from the helper.
 * @returns {void} No return value; `events` is mutated.
 */
function emit(envelope) {
  if (envelope?.event !== 'log') return;
  const params = /** @type {Record<string, unknown>} */ (envelope.params || {});
  const data = params.data && typeof params.data === 'object'
    ? /** @type {Record<string, unknown>} */ (params.data) : {};
  if (data.code !== 'websocket_event') return;
  events.push({
    action: typeof data.action === 'string' ? data.action : undefined,
    message: typeof params.message === 'string' ? params.message : undefined,
  });
}

/**
 * Build an engine whose close() also detaches page event listeners.
 *
 * @param {object} resolved - Resolved helper options forwarded to createBrowser().
 * @param {{session?: string}} options.session - Session id.
 * @returns {Promise<object>} Engine whose close() tears down all resources.
 */
const engineFactory = async (resolved, { session }) => {
  /** @type {Callable|null} */
  let detach = null;
  const hidden = /** @type {BrowserHandle} */ (await createBrowser({
    ...resolved,
    chromium,
    websocket: true,
    onPage: async (page) => {
      detach = await attachPageEvents(page, emit, session);
    },
  }));
  const real = /** @type {EngineHandle} */ (createEngine(hidden.page, { session }));
  return {
    ...real,
    async close() {
      if (detach) await detach();
      await real.close();
      await hidden.close();
    },
  };
};

/**
 * Send a protocol request with a monotonically increasing id.
 *
 * @param {string} method - Non-empty protocol method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} Response envelope from the helper.
 */
function dispatch(method, params = {}) {
  return /** @type {DispatcherHandle} */ (dispatcher).dispatch(request(nextId++, method, params));
}

/**
 * Poll a predicate until it succeeds or the timeout expires.
 *
 * @param {Callable} predicate - Condition checked on each poll.
 * @param {string} label - Description used in the timeout error.
 * @param {number} timeoutMs - Deadline in milliseconds.
 * @returns {Promise<void>} Resolves when the predicate becomes true.
 * @throws {Error} If the predicate is still false at the deadline.
 */
function waitFor(predicate, label, timeoutMs) {
  return new Promise((resolve, reject) => {
    const deadline = Date.now() + timeoutMs;
    /**
     * Poll once and reschedule until success or deadline.
     *
     * @returns {void} No return value; settles the outer promise instead.
     */
    const check = () => {
      if (predicate()) { resolve(); return; }
      if (Date.now() >= deadline) { reject(new Error(`timed out waiting for ${label}`)); return; }
      setTimeout(check, 25);
    };
    check();
  });
}

/**
 * Run the real WebSocket parity and teardown sequence.
 *
 * @returns {Promise<void>} Resolves after connected, signal and stop teardown
 *   are verified against the local loopback server.
 * @throws {Error} On evaluation, connection or teardown failure.
 */
async function main() {
  const wsServer = await startWsServer();
  try {
    dispatcher = /** @type {DispatcherHandle} */ (createDispatcher(/** @type {object} */ ({
      emit, chromium, engineFactory,
    })));
    console.log('INFO: local loopback WebSocket server; no external host contacted');
    expectOk(await dispatch('hello', {}), 'hello');
    expectOk(await dispatch('connect', { provider: 'headless' }), 'connect');
    const source = `websocket('ws://127.0.0.1:${wsServer.port}/state').note('c4')`;
    expectOk(await dispatch('evaluate', {
      code: source,
      meta: {
        bufnr: 1, scope: 'buffer', autostart: false, should_hush: false, session: 'default',
      },
    }), 'evaluate');
    await waitFor(() => events.some((item) => item.action === 'connected'),
      'websocket connected event', 8000);
    await waitFor(() => events.length >= 2, 'websocket connected event', 8000);
    expectOk(await dispatch('stop', {}), 'stop');
    await waitFor(() => wsServer.state.closes > 0,
      'loopback socket closed on stop', 8000);
    await waitFor(() => events.some((item) => item.action === 'disconnected'),
      'disconnected lifecycle event', 8000);
    console.log(`PASS: live WebSocket signal bridged and closed on stop (${events.length} events)`);
  } finally {
    if (dispatcher) {
      try { expectOk(await dispatch('quit', {}), 'quit'); } catch { /* cleanup */ }
      await /** @type {DispatcherHandle} */ (dispatcher).close();
    }
    for (const socket of wsServer.sockets) socket.destroy();
    wsServer.server.closeAllConnections?.();
    await new Promise((resolve) => wsServer.server.close(() => resolve(undefined)));
  }
}

try {
  await main();
} catch (error) {
  console.log(`FAIL: ${/** @type {{message?: string}} */ (error).message}`);
  process.exitCode = 1;
}
