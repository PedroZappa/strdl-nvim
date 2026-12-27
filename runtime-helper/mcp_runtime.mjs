#!/usr/bin/env node
/**
 * Dedicated, opt-in muted runtime listener for `strudel-mcp` (ADR-0083).
 *
 * Serves raw TCP NDJSON on `127.0.0.1:<port>` with a 256-bit grant token and
 * generation epoch, and runs evaluations in a dedicated muted Chromium
 * process with no Node page bindings, sanitized environment and hard
 * browser-enforced egress denial. Never shares the operator's REPL page or
 * audio consent. Opt-in only; never invoked by tests/run.sh, make check,
 * make verify or CI.
 *
 * Usage: node runtime-helper/mcp_runtime.mjs --endpoint 127.0.0.1:<port>
 *        --grant-file <path> --generation <N>
 *
 * @module strdl-helper.mcp-runtime
 * @see docs/adr/0083-opt-in-muted-runtime-evaluation-endpoint.md
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import { dirname } from 'node:path';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

/** Absolute path of the local asset root served to the muted page. */
export const PUBLIC_ROOT = path.resolve(dirname(fileURLToPath(import.meta.url)), 'public');

/** Strict muted Chromium flag allowlist; operator flags are never inherited. */
export const MUTED_LAUNCH_ARGS = Object.freeze([
  '--mute-audio',
  '--autoplay-policy=document-user-activation-required',
  '--disable-features=WebMidi,WebHID,WebUSB,WebSerial,WebBluetooth,MediaCapture',
  '--host-resolver-rules=MAP * 0.0.0.0, EXCLUDE 127.0.0.1',
  '--force-webrtc-ip-handling-policy=disable_non_proxied_udp',
  '--js-flags=--max-old-space-size=256',
]);

/** Sanitized environment allowlist passed to the muted Chromium process. */
export const MUTED_ENV_KEYS = Object.freeze(['PATH', 'HOME', 'XDG_RUNTIME_DIR', 'TMPDIR', 'LANG']);

/** CSP delivered with every local asset response. */
export const MUTED_CSP = Object.freeze([
  "default-src 'self'",
  "connect-src 'none'",
  "worker-src 'none'",
  "form-action 'none'",
  "img-src 'self' data:",
  "style-src 'self' 'unsafe-inline'",
  "script-src 'self' 'unsafe-inline'",
].join('; '));

/** Hard listener caps pinned in RUNTIME_A1_THREAT_MODEL.md. */
export const CAPS = Object.freeze({
  maxLineBytes: 65536,
  maxConnections: 4,
  idleMs: 5000,
  maxRequestsPerConnection: 2,
  maxRequestsPerSecond: 10,
  maxJsonDepth: 8,
  maxSourceBytes: 65536,
  maxEvents: 200,
  maxMs: 5000,
});

/**
 * One parsed NDJSON request from `strudel-mcp`.
 *
 * @typedef {{version?: unknown, method?: unknown, token?: unknown,
 *   generation?: unknown,
 *   params?: {source?: unknown, max_events?: unknown, max_ms?: unknown}}}
 *   MutedRequest
 */

/**
 * One structured NDJSON response to `strudel-mcp`.
 *
 * @typedef {{result?: object, error?: {code: string, message: string}}}
 *   MutedResponse
 */

/** Static network-map prefilter patterns (3A coarse check, not egress control). */
const NETWORK_PATTERNS = [
  /https?:\/\//i,
  /strudel\.json/i,
  /\bsamples\s*\(\s*['"`][^'"`]*(github:|shabda:)/i,
];

/** Playback entrypoints rejected before muted evaluation. */
const PLAYBACK_PATTERNS = [
  /\.play\s*\(/,
  /\binitAudio\b/,
  /\bsetPattern\s*\(/,
];

/**
 * Reject a server response after JSON.parse when nesting exceeds CAPS.
 *
 * @param {unknown} value Parsed JSON value.
 * @param {number} depth Current nesting depth.
 * @returns {void}
 * @throws {Error} When nesting is too deep.
 */
function assertDepth(value, depth = 0) {
  if (depth > CAPS.maxJsonDepth) throw new Error('json_depth_exceeded');
  if (!value || typeof value !== 'object') return;
  for (const child of Object.values(value)) assertDepth(child, depth + 1);
}

/**
 * Coarse static prefilter for network sample maps (3A).
 *
 * @param {string} source Strudel source text.
 * @returns {boolean} True when a network map reference is present.
 */
export function hasNetworkSampleMap(source) {
  return NETWORK_PATTERNS.some((pattern) => pattern.test(source));
}

/**
 * Reject source that explicitly requests audible playback.
 *
 * @param {string} source Strudel source text.
 * @returns {boolean} True when a playback entrypoint is present.
 */
export function hasPlaybackEntrypoint(source) {
  return PLAYBACK_PATTERNS.some((pattern) => pattern.test(source));
}

/**
 * Read and verify the private grant file without following symlinks.
 *
 * @param {string} grantFile Absolute path to the `0600` grant file.
 * @returns {{token: string, generation: number, expires_at_ms: number}} Grant.
 * @throws {Error} On symlink, bad permissions, bad owner or invalid JSON.
 */
export function readGrant(grantFile) {
  const stat = fs.lstatSync(grantFile);
  if (stat.isSymbolicLink()) throw new Error('grant_symlink_rejected');
  const fd = fs.openSync(grantFile, 'r');
  try {
    const opened = fs.fstatSync(fd);
    if ((opened.mode & 0o777) !== 0o600) throw new Error('grant_mode_invalid');
    if (typeof process.getuid === 'function' && opened.uid !== process.getuid()) {
      throw new Error('grant_owner_invalid');
    }
    const raw = fs.readFileSync(fd, 'utf8');
    const grant = JSON.parse(raw);
    if (typeof grant.token !== 'string' || grant.token.length < 32
      || grant.token.length > 256 || !Number.isInteger(grant.generation)
      || !Number.isFinite(grant.expires_at_ms)) {
      throw new Error('grant_payload_invalid');
    }
    if (Date.now() >= grant.expires_at_ms) throw new Error('grant_expired');
    return grant;
  } finally {
    fs.closeSync(fd);
  }
}

/**
 * Compare two tokens in constant time.
 *
 * @param {string} expected Token from the verified grant file.
 * @param {unknown} actual Token from the request.
 * @returns {boolean} True when equal.
 */
export function tokenMatches(expected, actual) {
  if (typeof actual !== 'string' || actual.length !== expected.length) return false;
  return crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(actual));
}

/**
 * Start a loopback-only static asset server with CSP and confinement.
 *
 * @param {string} assetRoot Absolute public asset directory.
 * @returns {Promise<{server: import('node:http').Server, origin: string}>} Server.
 */
export async function startAssetServer(assetRoot) {
  const root = await fs.promises.realpath(assetRoot);
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url || '/', 'http://127.0.0.1');
      const target = path.resolve(root, '.' + decodeURIComponent(url.pathname));
      const real = await fs.promises.realpath(target);
      if (!real.startsWith(root + path.sep) && real !== root) {
        res.writeHead(403).end();
        return;
      }
      const body = await fs.promises.readFile(real);
      res.writeHead(200, {
        'Content-Type': guessType(real),
        'Content-Security-Policy': MUTED_CSP,
        'Cache-Control': 'no-store',
      }).end(body);
    } catch {
      res.writeHead(404).end();
    }
  });
  await new Promise((/** @type {(value?: unknown) => void} */ resolve, reject) => {
    server.once('error', reject);
    server.listen({ port: 0, host: '127.0.0.1' }, () => resolve());
  });
  const address = /** @type {import('node:net').AddressInfo} */ (server.address());
  return { server, origin: `http://127.0.0.1:${address.port}` };
}

/**
 * Guess a conservative MIME type for local assets.
 *
 * @param {string} filePath Resolved asset path.
 * @returns {string} MIME type.
 */
function guessType(filePath) {
  if (filePath.endsWith('.html')) return 'text/html; charset=utf-8';
  if (filePath.endsWith('.mjs') || filePath.endsWith('.js')) return 'text/javascript; charset=utf-8';
  if (filePath.endsWith('.json')) return 'application/json; charset=utf-8';
  if (filePath.endsWith('.css')) return 'text/css; charset=utf-8';
  return 'application/octet-stream';
}

/**
 * Build the sanitized environment for the muted Chromium process.
 *
 * @returns {Record<string, string>} Minimal env allowlist.
 */
export function sanitizedEnv() {
  /** @type {Record<string, string>} */
  const env = {};
  for (const key of MUTED_ENV_KEYS) {
    if (typeof process.env[key] === 'string') env[key] = process.env[key];
  }
  return env;
}

/**
 * Launch the dedicated muted browser with strict routes and CSP.
 *
 * @param {string} origin Local asset origin.
 * @param {{chromiumFactory?: Callable}} [options] Test seams.
 * @returns {Promise<{browser: {process?: Callable, close?: Callable, version?: Callable},
 *   page: {evaluate: Callable}, version: string}>} Muted session.
 */
export async function launchMutedBrowser(origin, options = {}) {
  /** @type {{chromium: {launch: Callable}}} */
  let playwright;
  if (typeof options.chromiumFactory === 'function') {
    playwright = { chromium: /** @type {{launch: Callable}} */ (
      /** @type {unknown} */ (await options.chromiumFactory())) };
  } else {
    try {
      playwright = /** @type {{chromium: {launch: Callable}}} */ (
        /** @type {unknown} */ (await import('playwright-core')));
    } catch {
      throw new Error('playwright-core is missing; run "make install-runtime"');
    }
  }
  const browser = /** @type {{newContext: Callable, version?: Callable,
    process?: Callable, close?: Callable}} */ (
    /** @type {unknown} */ (await playwright.chromium.launch({
    headless: true,
    args: [...MUTED_LAUNCH_ARGS],
    env: sanitizedEnv(),
    ignoreDefaultArgs: ['--mute-audio', '--autoplay-policy=no-user-gesture-required'],
  })));
  const context = /** @type {{route: Callable, routeWebSocket?: Callable,
    newPage: Callable}} */ (/** @type {unknown} */ (await browser.newContext({
    serviceWorkers: 'block',
    acceptDownloads: false,
  })));
  await context.route('**/*', (/** @type {{request: Callable, continue: Callable, abort: Callable}} */ route) => {
    const url = /** @type {string} */ (
      (/** @type {{url: Callable}} */ (route.request())).url());
    if (url.startsWith(origin + '/')) return route.continue();
    return route.abort();
  });
  if (typeof context.routeWebSocket === 'function') {
    await context.routeWebSocket('**/*', (/** @type {{close: Callable}} */ ws) => ws.close());
  }
  const page = /** @type {{goto: Callable, waitForFunction: Callable,
    evaluate: Callable}} */ (/** @type {unknown} */ (await context.newPage()));
  await page.goto(`${origin}/index.html?sample_maps=0`, { waitUntil: 'domcontentloaded' });
  await page.waitForFunction(() => {
    const mirror = /** @type {{unavailable?: boolean}} */ (
      /** @type {unknown} */ (/** @type {any} */ (window).strudelMirror)
    );
    return Boolean(mirror) && mirror.unavailable !== true;
  }, null, { timeout: 15000 });
  const version = typeof browser.version === 'function'
    ? /** @type {string} */ (browser.version()) : 'unknown';
  return { browser, page, version };
}

/**
 * Evaluate bounded pattern events in the dedicated muted page.
 *
 * @param {{evaluate: Callable}} page Playwright page handle.
 * @param {string} source Strudel source.
 * @param {number} maxEvents Event cap.
 * @returns {Promise<{events: object[], truncated: boolean, network_samples_blocked: boolean}>}
 *   Bounded muted result.
 */
export async function evaluateMuted(page, source, maxEvents) {
  const response = await page.evaluate(async (
    /** @type {{code: string, limit: number}} */ { code, limit },
  ) => {
    /** @type {any} */
    const win = window;
    const mirror = /** @type {{evaluate: Callable}} */ (win.strudelMirror);
    await mirror.evaluate({ code, meta: { autostart: false, should_hush: false } });
    const pattern = win.__strdlPattern;
    /** @type {object[]} */
    const events = [];
    if (pattern && typeof pattern.queryArc === 'function') {
      const haps = pattern.queryArc(0, 1) || [];
      for (const hap of haps) {
        if (events.length >= limit) break;
        const begin = Number(hap.whole?.begin?.valueOf?.() ?? hap.part?.begin?.valueOf?.() ?? 0);
        const duration = Number(hap.duration?.valueOf?.() ?? 0);
        let valueText;
        try {
          valueText = typeof hap.value === 'string'
            ? hap.value : (JSON.stringify(hap.value) ?? String(hap.value));
        } catch {
          valueText = String(hap.value);
        }
        events.push({
          onset: Number.isFinite(begin) ? begin : 0,
          cycle: 0,
          value: String(valueText ?? '').slice(0, 256),
          kind: 'event',
          duration: Number.isFinite(duration) ? duration : 0,
        });
      }
    }
    return { events, truncated: events.length >= limit };
  }, { code: source, limit: maxEvents });
  return { .../** @type {{events: object[], truncated: boolean}} */ (
    /** @type {unknown} */ (response)), network_samples_blocked: false };
}

/**
 * Hard-kill a browser process tree, reap and confirm exit.
 *
 * @param {{process?: Callable, close?: Callable}|null} browser Browser handle.
 * @returns {Promise<void>} Resolves once the process is gone.
 */
export async function killBrowser(browser) {
  if (!browser) return;
  const child = typeof browser.process === 'function'
    ? /** @type {{pid?: number}} */ (browser.process()) : null;
  const pid = child && typeof child.pid === 'number' ? child.pid : null;
  try {
    await Promise.race([
      browser.close && browser.close(),
      new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
        setTimeout(() => resolve(undefined), 1000)),
    ]);
  } catch {
    // Fall through to signal escalation.
  }
  if (pid) {
    for (const signal of ['SIGTERM', 'SIGKILL']) {
      try {
        process.kill(pid, signal);
      } catch {
        // Process already exited.
      }
    }
  }
}

/**
 * Verify the literal loopback endpoint grammar.
 *
 * @param {unknown} endpoint Candidate endpoint string.
 * @returns {string} Validated endpoint.
 * @throws {Error} When the endpoint is not `127.0.0.1:<port>`.
 */
export function validateEndpoint(endpoint) {
  if (typeof endpoint !== 'string' || !/^127\.0\.0\.1:([1-9]\d{0,4})$/.test(endpoint)) {
    throw new Error('endpoint must be 127.0.0.1:<port>');
  }
  const port = Number(endpoint.split(':')[1]);
  if (port < 1 || port > 65535) throw new Error('endpoint port out of range');
  return endpoint;
}

/**
 * Start the raw TCP NDJSON muted runtime listener.
 *
 * @param {{endpoint: string, grantFile: string, generation: number,
 *   assetRoot?: string, chromiumFactory?: Callable,
 *   exitOnRevoke?: boolean}} options Listener options.
 * @returns {Promise<{server: import('node:net').Server, close: Callable}>}
 *   Running listener and close function.
 */
export async function startListener(options) {
  const endpoint = validateEndpoint(options.endpoint);
  const [host, port] = endpoint.split(':');
  const assetRoot = options.assetRoot || PUBLIC_ROOT;
  const { server: assetServer, origin } = await startAssetServer(assetRoot);
  /** @type {{browser: {process?: Callable, close?: Callable},
   *   page: {evaluate: Callable}, version: string}|null} */
  let session = null;
  let busy = false;
  let respawnFailures = 0;
  let lastRespawn = 0;
  let rateWindow = 0;
  let rateCount = 0;
  let generation = options.generation;

  /**
   * Ensure the dedicated muted browser session is running.
   *
   * @returns {Promise<{evaluate: Callable}>} Playwright page handle.
   */
  async function ensureSession() {
    if (session) return session.page;
    if (respawnFailures >= 3 || Date.now() - lastRespawn < 500) {
      throw new Error('sandbox_unavailable');
    }
    try {
      session = await launchMutedBrowser(origin, {
        chromiumFactory: options.chromiumFactory,
      });
      respawnFailures = 0;
      return session.page;
    } catch (error) {
      respawnFailures += 1;
      lastRespawn = Date.now();
      throw new Error(`sandbox_failure: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  /**
   * Tear down the muted browser process tree after timeout or revocation.
   *
   * @returns {Promise<void>} Resolves when torn down.
   */
  async function teardown() {
    const current = session;
    session = null;
    await killBrowser(current?.browser ?? null);
  }

  /**
   * Handle one parsed NDJSON request and return its response object.
   *
   * @param {MutedRequest} request Parsed request.
   * @returns {Promise<MutedResponse>} Structured result or error.
   */
  async function handle(request) {
    assertDepth(request);
    if (request.version !== 'strdl/1') {
      return { error: { code: 'invalid_params', message: 'version must be strdl/1' } };
    }
    const now = Date.now();
    if (now - rateWindow >= 1000) {
      rateWindow = now;
      rateCount = 0;
    }
    rateCount += 1;
    if (rateCount > CAPS.maxRequestsPerSecond) {
      return { error: { code: 'busy', message: 'rate limit exceeded' } };
    }
    let grant;
    try {
      grant = readGrant(options.grantFile);
    } catch (error) {
      const code = error instanceof Error ? error.message : 'consent_denied';
      return { error: { code: code === 'grant_expired' ? 'token_expired' : 'consent_denied',
        message: 'no active runtime grant' } };
    }
    if (!tokenMatches(grant.token, request.token)) {
      return { error: { code: 'consent_denied', message: 'invalid grant token' } };
    }
    if (request.generation !== grant.generation || request.generation < generation) {
      return { error: { code: 'generation_stale', message: 'grant generation is stale' } };
    }
    if (request.method === 'revoke') {
      generation = grant.generation + 1;
      busy = false;
      await teardown();
      setImmediate(async () => {
        await close();
        if (options.exitOnRevoke !== false) process.exit(0);
      });
      return { result: { revoked: true, generation } };
    }
    if (request.method !== 'evaluate_muted') {
      return { error: { code: 'invalid_params', message: 'unknown method' } };
    }
    const params = request.params || {};
    const source = params.source;
    const maxEvents = Number(params.max_events);
    const maxMs = Number(params.max_ms);
    if (typeof source !== 'string' || source.length < 1 || source.length > CAPS.maxSourceBytes
      || !Number.isInteger(maxEvents) || maxEvents < 1 || maxEvents > CAPS.maxEvents
      || !Number.isInteger(maxMs) || maxMs < 1 || maxMs > CAPS.maxMs) {
      return { error: { code: 'invalid_params', message: 'request bounds exceeded' } };
    }
    if (hasNetworkSampleMap(source)) {
      return { error: { code: 'network_samples_blocked', message: 'network sample map detected; muted evaluation is offline' } };
    }
    if (hasPlaybackEntrypoint(source)) {
      return { error: { code: 'sandbox_failure', message: 'playback entrypoints are not allowed in muted evaluation' } };
    }
    if (busy) return { error: { code: 'busy', message: 'evaluation in flight' } };
    busy = true;
    const eventLimit = maxEvents;
    const timeoutMs = maxMs;
    try {
      const page = await ensureSession();
      /** @type {ReturnType<typeof setTimeout>|null} */
      let timer = null;
      const result = /** @type {{events: object[], truncated: boolean,
        network_samples_blocked: boolean}} */ (/** @type {unknown} */ (await Promise.race([
        evaluateMuted(page, source, eventLimit),
        new Promise((/** @type {(value?: unknown) => void} */ _resolve, reject) => {
          timer = setTimeout(() => reject(new Error('timeout')), timeoutMs);
        }),
      ]).finally(() => {
        if (timer) clearTimeout(timer);
      })));
      return { result: { evaluated: true, audible: false,
        runtime_version: session?.version || 'unknown',
        events: result.events, cycle_duration: 1,
        truncated: Boolean(result.truncated),
        network_samples_blocked: Boolean(result.network_samples_blocked) } };
    } catch (error) {
      await teardown();
      const code = error instanceof Error && error.message === 'timeout'
        ? 'timeout' : 'sandbox_failure';
      return { error: { code, message: error instanceof Error ? error.message : String(error) } };
    } finally {
      busy = false;
    }
  }

  /** @type {Set<import('node:net').Socket>} */
  const sockets = new Set();
  const server = net.createServer((socket) => {
    if (sockets.size >= CAPS.maxConnections) {
      socket.destroy();
      return;
    }
    sockets.add(socket);
    socket.setTimeout(CAPS.idleMs);
    /** @type {Buffer} */
    let buffer = Buffer.alloc(0);
    let requests = 0;
    socket.on('data', async (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      if (buffer.length > CAPS.maxLineBytes) {
        socket.destroy();
        return;
      }
      let index;
      while ((index = buffer.indexOf(0x0a)) !== -1) {
        const line = buffer.subarray(0, index).toString('utf8');
        buffer = buffer.subarray(index + 1);
        requests += 1;
        if (requests > CAPS.maxRequestsPerConnection) {
          socket.destroy();
          return;
        }
        /** @type {MutedResponse} */
        let response;
        try {
          response = await handle(/** @type {MutedRequest} */ (JSON.parse(line)));
        } catch (error) {
          response = { error: { code: 'invalid_params',
            message: error instanceof Error ? error.message : 'malformed request' } };
        }
        socket.write(`${JSON.stringify(response)}\n`, () => {
          const result = /** @type {{revoked?: boolean}|undefined} */ (response.result);
          if (result && result.revoked) socket.end();
        });
      }
    });
    socket.on('timeout', () => socket.destroy());
    socket.on('close', () => sockets.delete(socket));
    socket.on('error', () => sockets.delete(socket));
  });
  await new Promise((/** @type {(value?: unknown) => void} */ resolve, reject) => {
    server.once('error', reject);
    server.listen({ port: Number(port), host }, () => resolve());
  });
  /**
   * Tear down the browser, active sockets and both loopback servers.
   *
   * @returns {Promise<void>} Resolves when all resources are released.
   */
  const close = async () => {
    await teardown();
    for (const socket of sockets) socket.destroy();
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) => server.close(() => resolve()));
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) => assetServer.close(() => resolve()));
  };
  return { server, close };
}

const invokedDirectly = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  const args = process.argv.slice(2);
  try {
    const listener = /** @type {{close: Callable}} */ (
      await startListener({
      endpoint: args[args.indexOf('--endpoint') + 1],
      grantFile: args[args.indexOf('--grant-file') + 1],
      generation: Number(args[args.indexOf('--generation') + 1] || '1'),
      }));
    process.on('SIGTERM', () => {
      void /** @type {Promise<void>} */ (listener.close())
        .finally(() => process.exit(0));
    });
    process.on('SIGINT', () => {
      void /** @type {Promise<void>} */ (listener.close())
        .finally(() => process.exit(0));
    });
  } catch (error) {
    process.stderr.write(`muted runtime listener failed: ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  }
}
