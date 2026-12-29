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

/** Minimal HTML entrypoint that replaces the operator REPL page (ADR-0087). */
export const MUTED_ENTRYPOINT = '/muted.html';

/** Asset paths served to the minimal muted entrypoint; all others are denied. */
export const MUTED_ASSET_ALLOWLIST = Object.freeze([
  MUTED_ENTRYPOINT,
  '/muted-entrypoint.mjs',
  '/vendor/@strudel/web.js',
  '/vendor/@strudel/web/dist/',
  '/vendor/fraction.js/dist/',
]);

/**
 * Platform-specific `O_CLOEXEC` values; Node's `fs.constants` omits it.
 *
 * @type {Readonly<Record<string, number>>}
 */
const O_CLOEXEC_BY_PLATFORM = Object.freeze({
  linux: 0o2000000,
  darwin: 0o1000000,
});

const CLOEXEC = O_CLOEXEC_BY_PLATFORM[process.platform];
if (typeof CLOEXEC !== 'number') {
  throw new Error(`O_CLOEXEC is unsupported on ${process.platform}`);
}

/** Open flags for private grant reads (`O_RDONLY|O_NOFOLLOW|O_CLOEXEC`). */
export const GRANT_OPEN_FLAGS =
  fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | CLOEXEC;

/** Wall-clock and monotonic origin for absolute grant expiry. */
const EXPIRY_ORIGIN_WALL_MS = Date.now();
const EXPIRY_ORIGIN_UPTIME_MS = process.uptime() * 1000;

/** Strict muted Chromium flag allowlist; operator flags are never inherited. */
export const MUTED_LAUNCH_ARGS = Object.freeze([
  '--mute-audio',
  '--autoplay-policy=document-user-activation-required',
  '--disable-features=WebMidi,WebHID,WebUSB,WebSerial,WebBluetooth,MediaCapture',
  '--host-resolver-rules=MAP * 0.0.0.0, EXCLUDE 127.0.0.1',
  '--force-webrtc-ip-handling-policy=disable_non_proxied_udp',
  '--no-proxy-server',
  '--js-flags=--max-old-space-size=256',
]);

/** Sanitized environment allowlist passed to the muted Chromium process. */
export const MUTED_ENV_KEYS = Object.freeze(['PATH', 'HOME', 'XDG_RUNTIME_DIR', 'TMPDIR', 'LANG']);

/** CSP delivered with every local asset response. */
export const MUTED_CSP = Object.freeze([
  "default-src 'self'",
  "connect-src 'none'",
  "worker-src 'none'",
  "object-src 'none'",
  "base-uri 'none'",
  "frame-src 'none'",
  "form-action 'none'",
  "img-src 'self' data:",
  "style-src 'self' 'unsafe-inline'",
  "script-src 'self' 'unsafe-inline'",
].join('; '));

/**
 * Mutable per-connection state for invalid-token backoff.
 *
 * @typedef {object} ConnectionState
 * @property {{until: number, failures: number}|null} backoff Backoff window, or null.
 */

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

/** Playback entrypoints rejected before muted evaluation (coarse prefilter). */
const PLAYBACK_PATTERNS = [
  /\.play\s*\(/,
  /\binitAudio\b/,
  /\bsetPattern\s*\(/,
  /\bstart\s*\(\s*\)/,
  /\[\s*['"`](play|initAudio|setPattern|start)['"`]\s*\]/,
];

/** Exact allowed request and params keys (unknown fields rejected). */
const REQUEST_KEYS = Object.freeze(['version', 'method', 'token', 'generation', 'params']);
const PARAMS_KEYS = Object.freeze(['source', 'max_events', 'max_ms']);

/** Pure page init script: no Node bridge; counts CSP violations and audio starts. */
export const MUTED_PAGE_INIT = `(() => {
  window.__strdlBlockedEgress = 0;
  document.addEventListener('securitypolicyviolation', () => {
    window.__strdlBlockedEgress += 1;
  });
  const AudioCtor = window.AudioContext || window.webkitAudioContext;
  if (AudioCtor) {
    AudioCtor.prototype.resume = function () {
      window.__strdlBlockedEgress += 1;
      return Promise.reject(new Error('muted runtime: audio blocked'));
    };
  }
  // Strudel's speak() and direct TTS calls bypass AudioContext; stub the
  // speech synthesis entrypoint so audio cannot start via TTS voices.
  if (window.speechSynthesis) {
    try {
      Object.defineProperty(window.speechSynthesis, 'speak', {
        value: function () {
          window.__strdlBlockedEgress += 1;
        },
        configurable: true,
      });
    } catch {}
  }
})();`;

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
  const fd = fs.openSync(grantFile, GRANT_OPEN_FLAGS);
  try {
    const opened = fs.fstatSync(fd);
    if (!opened.isFile()) throw new Error('grant_not_regular_file');
    if ((opened.mode & 0o7777) !== 0o600) throw new Error('grant_mode_invalid');
    if (typeof process.getuid === 'function' && opened.uid !== process.getuid()) {
      throw new Error('grant_owner_invalid');
    }
    if (opened.size <= 0 || opened.size > 4096) throw new Error('grant_size_invalid');
    const buffer = Buffer.alloc(opened.size);
    let read = 0;
    while (read < opened.size) {
      const n = fs.readSync(fd, buffer, read, opened.size - read, null);
      if (n === 0) throw new Error('grant_short_read');
      read += n;
    }
    const grant = JSON.parse(buffer.toString('utf8'));
    if (typeof grant.token !== 'string' || grant.token.length < 32
      || grant.token.length > 256 || !Number.isInteger(grant.generation)
      || !Number.isFinite(grant.expires_at_ms)) {
      throw new Error('grant_payload_invalid');
    }
    const monotonicDeadline = EXPIRY_ORIGIN_UPTIME_MS
      + (grant.expires_at_ms - EXPIRY_ORIGIN_WALL_MS);
    if (Date.now() >= grant.expires_at_ms
      || process.uptime() * 1000 >= monotonicDeadline) {
      throw new Error('grant_expired');
    }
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
  if (typeof actual !== 'string') return false;
  const expectedBytes = Buffer.from(expected);
  const actualBytes = Buffer.from(actual);
  // Compare UTF-8 byte lengths: a 64-char multibyte token has the same UTF-16
  // length as a 64-char hex grant but would throw in timingSafeEqual.
  if (actualBytes.length !== expectedBytes.length) return false;
  return crypto.timingSafeEqual(expectedBytes, actualBytes);
}

/**
 * Decide whether a pathname is served by the minimal muted entrypoint.
 *
 * @param {string} pathname Decoded request path starting with `/`.
 * @returns {boolean} True only for the minimal page, its module or vendor assets.
 */
export function isAllowedMutedAsset(pathname) {
  if (pathname.includes('\0') || pathname.split('/').includes('..')) return false;
  return MUTED_ASSET_ALLOWLIST.some((prefix) => pathname === prefix
    || (prefix.endsWith('/') && pathname.startsWith(prefix)));
}

/**
 * Start a loopback-only static asset server with CSP and confinement.
 *
 * @param {string} assetRoot Absolute public asset directory.
 * @param {{minimal?: boolean}} [options] Asset-surface restriction options.
 * @returns {Promise<{server: import('node:http').Server, origin: string}>} Server.
 */
export async function startAssetServer(assetRoot, options = {}) {
  const root = await fs.promises.realpath(assetRoot);
  const minimal = options.minimal === true;
  const server = http.createServer(async (req, res) => {
    try {
      const url = new URL(req.url || '/', 'http://127.0.0.1');
      const pathname = decodeURIComponent(url.pathname);
      if (minimal && !isAllowedMutedAsset(pathname)) {
        res.writeHead(404).end();
        return;
      }
      const target = path.resolve(root, '.' + pathname);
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
 * Dedicated muted browser session handle.
 *
 * @typedef {{browser: {process?: Callable, close?: Callable},
 *   page: {evaluate: Callable}, version: string,
 *   takeBlocked: Callable}} MutedSession
 */

/**
 * Launch the dedicated muted browser with strict routes and CSP.
 *
 * @param {string} origin Local asset origin.
 * @param {{chromiumFactory?: Callable}} [options] Test seams.
 * @returns {Promise<MutedSession>} Muted session.
 */
export async function launchMutedBrowser(origin, options = {}) {
  let blockedEgress = false;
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
    newPage: Callable, addInitScript?: Callable}} */ (
    /** @type {unknown} */ (await browser.newContext({
    serviceWorkers: 'block',
    acceptDownloads: false,
  })));
  if (typeof context.addInitScript === 'function') {
    await context.addInitScript({ content: MUTED_PAGE_INIT });
  }
  await context.route('**/*', (/** @type {{request: Callable, continue: Callable, abort: Callable}} */ route) => {
    const url = /** @type {string} */ (
      (/** @type {{url: Callable}} */ (route.request())).url());
    if (url.startsWith(origin + '/')) return route.continue();
    blockedEgress = true;
    return route.abort();
  });
  if (typeof context.routeWebSocket === 'function') {
    await context.routeWebSocket('**/*', (/** @type {{close: Callable}} */ ws) => {
      blockedEgress = true;
      return ws.close();
    });
  }
  const page = /** @type {{goto: Callable, waitForFunction: Callable,
    evaluate: Callable, on?: Callable}} */ (
    /** @type {unknown} */ (await context.newPage()));
  if (typeof page.on === 'function') {
    page.on('requestfailed', () => { blockedEgress = true; });
  }
  try {
    await page.goto(`${origin}${MUTED_ENTRYPOINT}?sample_maps=0`, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => {
      const mirror = /** @type {{unavailable?: boolean}} */ (
        /** @type {unknown} */ (/** @type {any} */ (window).strudelMirror)
      );
      return Boolean(mirror) && mirror.unavailable !== true;
    }, null, { timeout: 15000 });
  } catch (error) {
    await killBrowser(browser);
    throw error;
  }
  const version = typeof browser.version === 'function'
    ? /** @type {string} */ (browser.version()) : 'unknown';
  /**
   * Read and reset the per-session blocked-egress flag.
   *
   * @returns {boolean} True when any egress was aborted since the last check.
   */
  const takeBlocked = () => {
    const blocked = blockedEgress;
    blockedEgress = false;
    return blocked;
  };
  // Default sample maps are blocked by CSP during page boot; clear boot noise
  // so blocked-egress reporting reflects only the current evaluation. Strip
  // audio/websocket globals only after the REPL has finished booting.
  takeBlocked();
  await page.evaluate(() => {
    for (const name of ['initAudio', 'renderPatternAudio', 'getAudioDevices', 'websocket']) {
      try {
        Object.defineProperty(window, name, { value: undefined, configurable: true });
      } catch {}
    }
    /** @type {any} */ (window).__strdlBlockedEgress = 0;
  });
  return { browser, page, version, takeBlocked };
}

/**
 * Result of one muted evaluation inside the isolated page.
 *
 * @typedef {{ok: true, events: object[], truncated: boolean, blocked: boolean}
 *   |{ok: false, eval_error: string}} MutedEvaluation
 */

/**
 * Evaluate bounded pattern events in the dedicated muted page.
 *
 * @param {{evaluate: Callable}} page Playwright page handle.
 * @param {string} source Strudel source.
 * @param {number} maxEvents Event cap.
 * @returns {Promise<MutedEvaluation>} Bounded muted result or evaluation failure.
 */
export async function evaluateMuted(page, source, maxEvents) {
  const response = await page.evaluate(async (
    /** @type {{code: string, limit: number}} */ { code, limit },
  ) => {
    /** @type {any} */
    const win = window;
    // Keep the counter cumulative so violations after this evaluation's wait
    // window are attributed to the next evaluation rather than discarded.
    const blockedBefore = Number(win.__strdlBlockedEgress || 0);
    win.__strdlPattern = null;
    const mirror = /** @type {{evaluate: Callable}} */ (win.strudelMirror);
    const outcome = /** @type {{ok?: boolean, eval_error?: string}|undefined} */ (
      /** @type {unknown} */ (await mirror.evaluate({
        code, meta: { autostart: false, should_hush: false },
      })));
    // Strudel's network sample loader throws `error loading "<url>"` when
    // egress is denied; report bounded partial events instead of a fake error.
    const blockedLoad = typeof outcome?.eval_error === 'string'
      && /error loading .*https?:\/\//i.test(outcome.eval_error);
    if (outcome?.ok !== true && !blockedLoad) {
      return { ok: false,
        eval_error: String(outcome?.eval_error || 'muted evaluation failed').slice(0, 256) };
    }
    // CSP violation / requestfailed events are dispatched asynchronously.
    await new Promise((resolve) => setTimeout(resolve, 100));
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
    const blockedDelta = Number(win.__strdlBlockedEgress || 0) > blockedBefore;
    return { ok: true, events,
      truncated: Boolean(blockedLoad) || blockedDelta || events.length >= limit,
      blocked: Boolean(blockedLoad) || blockedDelta };
  }, { code: source, limit: maxEvents });
  const outcome = /** @type {MutedEvaluation} */ (/** @type {unknown} */ (response));
  if (outcome.ok === false && /error loading .*https?:\/\//i.test(outcome.eval_error)) {
    return { ok: true, events: [], truncated: true, blocked: true };
  }
  return outcome;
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
        setTimeout(() => resolve(undefined), 500)),
    ]);
  } catch {
    // Fall through to signal escalation.
  }
  if (!pid) return;
  /** @type {number|null} */
  let group = null;
  try {
    // A live group with pgid == pid proves pid is the group leader.
    process.kill(-pid, 0);
    group = -pid;
  } catch {
    group = null;
  }
  const targets = group ? [group, pid] : [pid];
  /**
   * Send one signal to the browser process and its group.
   *
   * @param {string} signal Signal name.
   * @returns {void}
   */
  const signalTree = (/** @type {any} */ signal) => {
    for (const target of targets) {
      try {
        process.kill(target, signal);
      } catch {
        // Process or group already gone.
      }
    }
  };
  /**
   * Check whether the browser root process or any group member still exists.
   *
   * @returns {boolean} True while any target responds to signal 0 or reports
   * EPERM, which macOS returns for an orphaned group while members exit.
   */
  const alive = () => {
    for (const target of targets) {
      try {
        process.kill(target, 0);
        return true;
      } catch (error) {
        const code = /** @type {NodeJS.ErrnoException} */ (error).code;
        if (code === 'EPERM') return true;
        // ESRCH: target already gone.
      }
    }
    return false;
  };
  signalTree('SIGTERM');
  for (let i = 0; i < 10 && alive(); i += 1) {
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
      setTimeout(() => resolve(undefined), 50));
  }
  signalTree('SIGKILL');
  for (let i = 0; i < 20 && alive(); i += 1) {
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
      setTimeout(() => resolve(undefined), 50));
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
  const { server: assetServer, origin } = await startAssetServer(assetRoot, { minimal: true });
  /** @type {MutedSession|null} */
  let session = null;
  let busy = false;
  let revoked = false;
  let respawnFailures = 0;
  let lastRespawn = 0;
  let rateWindow = 0;
  let rateCount = 0;
  /**
   * Consume one request from the second-granularity rate budget.
   *
   * @returns {{error: {code: string, message: string}}|null} Busy error, or null.
   */
  function takeRateBudget() {
    const now = Date.now();
    const second = Math.floor(now / 1000);
    if (rateWindow !== second) { rateWindow = second; rateCount = 0; }
    rateCount += 1;
    if (rateCount > CAPS.maxRequestsPerSecond) {
      return { error: { code: 'busy', message: 'rate limit exceeded' } };
    }
    return null;
  }
  let grantExpired = false;
  let generation = options.generation;

  /**
   * Ensure the dedicated muted browser session is running with backoff.
   *
   * @returns {Promise<{evaluate: Callable}>} Playwright page handle.
   */
  async function ensureSession() {
    if (session) return session.page;
    const backoff = Math.min(200 * (2 ** respawnFailures), 3000);
    if (respawnFailures >= 3 || Date.now() - lastRespawn < backoff) {
      throw new Error('sandbox_unavailable');
    }
    try {
      /** @type {ReturnType<typeof setTimeout>|null} */
      let timer = null;
      let timedOut = false;
      const launch = launchMutedBrowser(origin, { chromiumFactory: options.chromiumFactory });
      // F-A4: kill a browser that finishes booting after the race timed out;
      // otherwise it becomes an unkillable orphan (teardown sees session null).
      void launch.then(
        (/** @type {MutedSession} */ result) => {
          if (timedOut) void killBrowser(result.browser);
        },
        () => {},
      );
      session = /** @type {MutedSession} */ (/** @type {unknown} */ (await Promise.race([
        launch,
        new Promise((/** @type {(value?: unknown) => void} */ _resolve, reject) => {
          timer = setTimeout(() => {
            timedOut = true;
            reject(new Error('browser launch timeout'));
          }, 4000);
        }),
      ]).finally(() => {
        if (timer) clearTimeout(timer);
      })));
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
   * Verify exact request key allowlists (unknown fields rejected).
   *
   * @param {MutedRequest} request Parsed request.
   * @returns {boolean} True when only allowlisted keys are present.
   */
  function keysAllowed(request) {
    if (Object.keys(request).some((key) => !REQUEST_KEYS.includes(key))) return false;
    if (request.params !== undefined) {
      if (!request.params || typeof request.params !== 'object') return false;
      if (Object.keys(request.params).some((key) => !PARAMS_KEYS.includes(key))) return false;
    }
    return true;
  }

  /**
   * Verify grant token, generation and absolute expiry still hold.
   *
   * @param {{token: string, generation: number}} expected Token and generation.
   * @returns {string|null} Error code when stale, otherwise null.
   */
  function grantState(expected) {
    if (revoked) return 'generation_stale';
    try {
      const current = readGrant(options.grantFile);
      if (!tokenMatches(current.token, expected.token)) return 'consent_denied';
      if (current.generation !== expected.generation || expected.generation < generation) {
        return 'generation_stale';
      }
      return null;
    } catch {
      return 'token_expired';
    }
  }

  /**
   * Handle one parsed NDJSON request and return its response object.
   *
   * @param {MutedRequest} request Parsed request.
   * @param {ConnectionState} conn Per-connection invalid-token backoff state.
   * @returns {Promise<MutedResponse>} Structured result or error.
   */
  async function handle(request, conn) {
    // Rate budget is charged before parsing/validation (and malformed frames
    // charge it in drain) so torn forms cannot bypass the 10 req/s cap.
    const budgetError = takeRateBudget();
    if (budgetError) return budgetError;
    const now = Date.now();
    const backoff = conn.backoff;
    if (backoff && now < backoff.until) {
      return { error: { code: 'busy', message: 'invalid-token backoff active' } };
    }
    assertDepth(request);
    if (!keysAllowed(request)) {
      return { error: { code: 'invalid_params', message: 'unknown request field' } };
    }
    if (request.version !== 'strdl/1') {
      return { error: { code: 'invalid_params', message: 'version must be strdl/1' } };
    }
    let grant;
    try {
      grant = readGrant(options.grantFile);
    } catch (error) {
      const code = error instanceof Error ? error.message : 'consent_denied';
      if (code === 'grant_expired') grantExpired = true;
      return { error: { code: code === 'grant_expired' ? 'token_expired' : 'consent_denied',
        message: 'no active runtime grant' } };
    }
    /** @type {boolean} */
    let tokenOk = false;
    try {
      tokenOk = tokenMatches(grant.token, request.token);
    } catch {
      tokenOk = false;
    }
    if (!tokenOk) {
      const failures = (backoff && now < backoff.until + 2000 ? backoff.failures : 0) + 1;
      conn.backoff = { until: now + Math.min(200 * (2 ** failures), 5000), failures };
      return { error: { code: 'consent_denied', message: 'invalid grant token' } };
    }
    conn.backoff = null;
    if (request.generation !== grant.generation || request.generation < generation) {
      return { error: { code: 'generation_stale', message: 'grant generation is stale' } };
    }
    if (request.method === 'revoke') {
      revoked = true;
      generation = grant.generation + 1;
      await teardown();
      return { result: { revoked: true, generation } };
    }
    if (revoked) return { error: { code: 'generation_stale', message: 'grant revoked' } };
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
    const expected = { token: grant.token, generation: grant.generation };
    try {
      const page = await ensureSession();
      /** @type {ReturnType<typeof setTimeout>|null} */
      let timer = null;
      const result = /** @type {{ok: true, events: object[], truncated: boolean, blocked: boolean}
        |{ok: false, eval_error: string}} */ (/** @type {unknown} */ (await Promise.race([
        evaluateMuted(page, source, maxEvents),
        new Promise((/** @type {(value?: unknown) => void} */ _resolve, reject) => {
          timer = setTimeout(() => reject(new Error('timeout')), maxMs);
        }),
      ]).finally(() => {
        if (timer) clearTimeout(timer);
      })));
      if (!result.ok) {
        return { error: { code: 'sandbox_failure', message: result.eval_error } };
      }
      const stale = grantState(expected);
      if (stale) return { error: { code: stale, message: 'grant changed during evaluation' } };
      const blocked = Boolean(result.blocked) || Boolean(session && /** @type {boolean} */ (session.takeBlocked()));
      return { result: { evaluated: true, audible: false,
        runtime_version: session?.version || 'unknown',
        events: result.events, cycle_duration: 1,
        truncated: blocked || Boolean(result.truncated),
        network_samples_blocked: blocked } };
    } catch (error) {
      respawnFailures += 1;
      lastRespawn = Date.now();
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
    /** @type {ConnectionState} */
    const conn = { backoff: null };
    /** @type {Buffer} */
    let buffer = Buffer.alloc(0);
    let requests = 0;
    let inFlight = false;
    socket.on('timeout', () => {
      if (!inFlight) socket.destroy();
    });
    /**
     * Handle buffered NDJSON lines sequentially on this connection.
     *
     * @param {import('node:net').Socket} sock - Active client socket.
     * @param {ConnectionState} state - Per-connection backoff state.
     * @returns {Promise<void>} Resolves after buffered lines are processed.
     */
    const drain = async (sock, state) => {
      let index;
      while ((index = buffer.indexOf(0x0a)) !== -1) {
        const line = buffer.subarray(0, index).toString('utf8');
        buffer = buffer.subarray(index + 1);
        requests += 1;
        if (requests > CAPS.maxRequestsPerConnection) {
          sock.destroy();
          return;
        }
        /** @type {MutedResponse} */
        let response;
        inFlight = true;
        try {
          response = await handle(/** @type {MutedRequest} */ (JSON.parse(line)), state);
        } catch (error) {
          response = takeRateBudget() ?? { error: { code: 'invalid_params',
            message: error instanceof Error ? error.message : 'malformed request' } };
        } finally {
          inFlight = false;
        }
        sock.write(`${JSON.stringify(response)}\n`, () => {
          const result = /** @type {{revoked?: boolean}|undefined} */ (response.result);
          if (result && result.revoked) {
            // Flush the ack and FIN before close() destroys other sockets.
            sock.end(() => {
              setImmediate(async () => {
                await close();
                if (options.exitOnRevoke !== false) process.exit(0);
              });
            });
          } else if (grantExpired) {
            // Defense in depth: an expired grant must not leave a stale
            // listener holding the port after the response has been flushed.
            setImmediate(async () => {
              await close();
              if (options.exitOnRevoke !== false) process.exit(0);
            });
          }
        });
      }
    };
    /** @type {Promise<void>} */
    let queue = Promise.resolve();
    socket.on('data', (chunk) => {
      if (chunk.length + buffer.length > CAPS.maxLineBytes) {
        socket.destroy();
        return;
      }
      buffer = Buffer.concat([buffer, chunk]);
      queue = queue.then(() => drain(socket, conn));
    });
    socket.on('close', () => sockets.delete(socket));
    socket.on('error', () => sockets.delete(socket));
  });
  try {
    await new Promise((/** @type {(value?: unknown) => void} */ resolve, reject) => {
      server.once('error', reject);
      server.listen({ port: Number(port), host }, () => resolve());
    });
  } catch (error) {
    // Do not leak the already-bound asset server when the NDJSON port fails.
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) => {
      assetServer.close(() => resolve());
    });
    throw error;
  }
  /** @type {ReturnType<typeof setInterval>|null} */
  let watchdog = null;
  /**
   * Tear down the browser, sockets, servers and this generation's grant file.
   *
   * @returns {Promise<void>} Resolves when all resources are released.
   */
  const close = async () => {
    if (watchdog) {
      clearInterval(watchdog);
      watchdog = null;
    }
    await teardown();
    for (const socket of sockets) socket.destroy();
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) => server.close(() => resolve()));
    await new Promise((/** @type {(value?: unknown) => void} */ resolve) => assetServer.close(() => resolve()));
    try {
      const current = JSON.parse(fs.readFileSync(options.grantFile, 'utf8'));
      if (current.generation === options.generation) fs.unlinkSync(options.grantFile);
    } catch {
      // Grant already removed, expired or unreadable.
    }
  };
  if (options.exitOnRevoke !== false && typeof process.ppid === 'number') {
    const parent = process.ppid;
    watchdog = setInterval(() => {
      try {
        process.kill(parent, 0);
      } catch {
        void close().finally(() => process.exit(0));
      }
    }, 1000);
    watchdog.unref();
  }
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
