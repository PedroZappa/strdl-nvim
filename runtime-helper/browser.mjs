/**
 * Hidden Chromium lifecycle and local asset serving for the runtime helper.
 *
 * Resolves a browser executable, launches it headless and, when no external URL
 * is supplied, serves the bundled `public/` page over loopback HTTP. A page is
 * only usable once it exposes `window.strudelMirror`. Audio is never muted at
 * the launch level; per-session consent is still enforced by the dispatcher.
 *
 * @module strdl-helper/browser
 */

/**
 * Minimal mirror surface the hidden page exposes for readiness checks.
 *
 * @typedef {object} StrudelMirror
 * @property {boolean} [unavailable] - Set when the page failed to start.
 * @property {string|null} [reason] - Human-readable failure reason.
 */

/**
 * Window augmented with the hidden page's Strudel mirror.
 *
 * @typedef {object} MirrorWindow
 * @property {StrudelMirror} [strudelMirror] - Mirror installed by the page.
 */

/**
 * Page handle used by createBrowser for navigation and readiness.
 *
 * @typedef {object} BrowserPage
 * @property {Callable} goto - Navigate to a URL.
 * @property {Callable} waitForFunction - Poll a predicate in page context.
 * @property {Callable} evaluate - Evaluate a function in page context.
 */

/**
 * Browser handle returned by a launcher.
 *
 * @typedef {object} BrowserHandle
 * @property {() => Promise<BrowserPage>} newPage - Open a fresh page.
 * @property {() => Promise<string>} [version] - Browser version probe.
 * @property {() => Promise<void>} close - Close the browser.
 */

/**
 * Handle returned by createBrowser().
 *
 * @typedef {object} BrowserSession
 * @property {BrowserPage} page - Navigated hidden page.
 * @property {() => Promise<string>} version - Browser version probe.
 * @property {() => Promise<void>} close - Release browser and local server.
 */

import { execFile } from 'node:child_process';
import { access, constants, readFile, realpath, stat } from 'node:fs/promises';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { ProtocolError } from './protocol.mjs';
import { validateLaunchArgs, validatePageUrl } from './browser-policy.mjs';

/**
 * Promise-returning form of execFile, used only for `--version` probes.
 * @private
 */
const execFileAsync = promisify(execFile);

/**
 * Absolute directory of this helper module, used to locate bundled assets.
 */
const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));

/**
 * Absolute path of the bundled static site served to the hidden page.
 */
const PUBLIC_ROOT = path.join(HELPER_ROOT, 'public');

/**
 * Candidate executable names in search order when no browser path is supplied.
 */
const CHROMIUM_NAMES = ['chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable'];

/**
 * Browser installation paths that are absent from PATH on macOS.
 */
const CHROMIUM_ABSOLUTE_PATHS = Object.freeze([
  '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
  '/Applications/Chromium.app/Contents/MacOS/Chromium',
]);

/**
 * Content types applied by the local asset server.
 *
 * Unknown extensions fall back to `application/octet-stream`; text types carry
 * an explicit UTF-8 charset so the bundled engine loads consistently.
 */
/** @type {Readonly<Record<string, string>>} */
const MIME_TYPES = Object.freeze({
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.png': 'image/png',
});

/**
 * Check that a browser candidate is executable and reports a Chromium version.
 *
 * Probes `--version` with a two-second timeout so a broken wrapper is skipped
 * rather than handed to the launcher. No filesystem writes occur.
 *
 * @param {string} candidate - Executable path to probe.
 * @returns {Promise<boolean>} True when the candidate can be launched.
 * @private
 * @see findChromiumExecutable
 */
async function isUsableChromium(candidate) {
  if (!candidate) {
    return false;
  }
  try {
    await access(candidate, constants.X_OK);
    const { stdout } = await execFileAsync(candidate, ['--version'], {
      timeout: 2000,
      maxBuffer: 4096,
    });
    return /(chromium|chrome)/i.test(stdout);
  } catch {
    return false;
  }
}

/**
 * Locate the first usable Chromium-like binary on this machine.
 *
 * Checks the macOS application paths first, then each PATH directory in order,
 * trying every name in CHROMIUM_NAMES. Candidates must be executable and pass a
 * `--version` probe; failed probes are skipped so an absent or broken candidate
 * never aborts the search. Returns `null` when only Playwright's bundled
 * browser is available.
 *
 * @returns {Promise<string|null>} Absolute path to a usable browser, or `null`.
 * @private
 * @see resolveChromiumVersion
 * @see createBrowser
 */
async function findChromiumExecutable() {
  for (const candidate of CHROMIUM_ABSOLUTE_PATHS) {
    if (await isUsableChromium(candidate)) {
      return candidate;
    }
  }
  for (const directory of (process.env.PATH || '').split(path.delimiter)) {
    if (!directory) {
      continue;
    }
    for (const name of CHROMIUM_NAMES) {
      const candidate = path.join(directory, name);
      if (await isUsableChromium(candidate)) {
        return candidate;
      }
    }
  }
  return null;
}

/**
 * Report a human-readable Chromium version string for diagnostics.
 *
 * Resolution order is an explicit `options.chromium`, then `CHROMIUM_PATH`,
 * then a PATH search. The binary is invoked with `--version` under a two-second
 * timeout; any failure (no binary, timeout, non-zero exit) yields `'unknown'`
 * rather than propagating an error. This function never starts a browser.
 *
 * @param {object} [options={}] - Resolution options.
 * @param {string} [options.chromium] - Explicit executable path; wins over the
 *   environment and PATH search.
 * @returns {Promise<string>} First line of `--version` output, or `'unknown'`.
 * @see createBrowser
 */
export async function resolveChromiumVersion(options = {}) {
  const executable = options.chromium || process.env.CHROMIUM_PATH || await findChromiumExecutable();
  if (!executable) {
    return 'unknown';
  }

  try {
    const { stdout } = await execFileAsync(executable, ['--version'], {
      timeout: 2000,
      maxBuffer: 4096,
    });
    return stdout.trim().split('\n')[0] || 'unknown';
  } catch {
    return 'unknown';
  }
}

/** @typedef {object} SoundfontOptions
 * @property {boolean} [enable] - Whether to serve operator-supplied soundfonts.
 * @property {string|false} [dir] - Local directory with upstream soundfont JS.
 */

/** Maximum bytes accepted from one operator-supplied soundfont file. */
const MAX_SOUNDFONT_BYTES = 4 * 1024 * 1024;

/**
 * Read one confined, bounded operator-supplied soundfont `.js` file.
 *
 * Note that upstream evaluates these `.js` files in the hidden page; the
 * directory is a code-trust boundary, not passive asset data.
 *
 * @param {string} root - Realpath of the confined soundfont directory.
 * @param {string} relative - Relative `.js` filename from the request path.
 * @returns {Promise<Buffer>} Bounded soundfont file bytes.
 * @throws {Error} With `code = 'forbidden'` or `'too large'` on rejection.
 * @private
 */
async function readSoundfontFile(root, relative) {
  if (!/^[A-Za-z0-9_.-]+\.js$/.test(relative)) {
    const error = /** @type {Error & {code?: string}} */ (new Error('forbidden'));
    error.code = 'forbidden';
    throw error;
  }
  const file = await realpath(path.resolve(root, relative));
  if (!file.startsWith(`${root}${path.sep}`)) {
    const error = /** @type {Error & {code?: string}} */ (new Error('forbidden'));
    error.code = 'forbidden';
    throw error;
  }
  const info = await stat(file);
  if (info.size > MAX_SOUNDFONT_BYTES) {
    const error = /** @type {Error & {code?: string}} */ (new Error('too large'));
    error.code = 'too large';
    throw error;
  }
  return readFile(file);
}

/**
 * Start an ephemeral loopback HTTP server for the bundled static site.
 *
 * Binds port 0 on `127.0.0.1`, so the OS chooses a free port. Requests are
 * confined via `realpath`; a path that escapes the root receives 403 and any
 * read/stat failure receives 404. When `soundfontDir` is supplied, same-origin
 * `/soundfonts/*.js` requests serve bounded `.js` files from that directory
 * without CORS headers or a separate origin. Responses disable caching. The
 * returned server is listening and must be closed by the caller.
 *
 * @param {string|null} [soundfontDir=null] - Optional operator soundfont dir.
 * @returns {Promise<import('node:http').Server>} A listening HTTP server; its
 *   assigned port is available through `server.address().port`.
 * @throws {Error} If the server cannot bind or emits an `error` before listening.
 * @private
 */
async function serveLocalPage(soundfontDir = null) {
  const root = await realpath(PUBLIC_ROOT);
  const soundfontRoot = soundfontDir ? await realpath(soundfontDir) : null;
  const server = http.createServer(async (request, response) => {
    try {
      const pathname = decodeURIComponent(new URL(request.url ?? '/', 'http://127.0.0.1').pathname);
      if (soundfontRoot && pathname.startsWith('/soundfonts/')) {
        const body = await readSoundfontFile(soundfontRoot, pathname.slice('/soundfonts/'.length));
        response.writeHead(200, {
          'content-type': 'application/javascript; charset=utf-8',
          'cache-control': 'no-store',
        });
        response.end(body);
        return;
      }
      const relative = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
      const file = await realpath(path.resolve(root, relative));
      if (file !== root && !file.startsWith(`${root}${path.sep}`)) {
        response.writeHead(403).end('forbidden');
        return;
      }
      const body = await readFile(file);
      response.writeHead(200, {
        'content-type': MIME_TYPES[path.extname(file)] || 'application/octet-stream',
        'cache-control': 'no-store',
      });
      response.end(body);
    } catch (error) {
      const code = /** @type {Error & {code?: string}} */ (error).code;
      if (!['ENOENT', 'ENOTDIR', 'ERR_INVALID_URL', 'forbidden', 'too large'].includes(code ?? '')) {
        console.error('strdl local asset error:', String(code ?? 'unknown'),
          error instanceof Error ? error.message : String(error));
      }
      response.writeHead(code === 'forbidden' ? 403 : code === 'too large' ? 413 : 404)
        .end(code === 'forbidden' ? 'forbidden' : code === 'too large' ? 'too large' : 'not found');
    }
  });

  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => resolve(undefined));
  });
  return server;
}

/**
 * Close a local asset server if it is still listening.
 *
 * Safe to call with `null` or an already-closed server; in either case it
 * resolves without side effects. Waits for the `close` callback so callers can
 * await complete teardown before returning.
 *
 * @param {import('node:http').Server|null} server - Server to close.
 * @returns {Promise<void>} Resolves once the server is closed or was not open.
 * @private
 */
async function closeServer(server) {
  if (!server || !server.listening) {
    return;
  }
  await new Promise((resolve) => server.close(() => resolve(undefined)));
}

/**
 * Launch a hidden Chromium browser and open the Strudel engine page.
 *
 * The browser is always headless; `--mute-audio` is explicitly removed from
 * Playwright defaults so audio can be enabled later with consent. If no URL is
 * provided, serveLocalPage() supplies one. After navigation the page must
 * expose a ready `window.strudelMirror`; a failure is wrapped in a retryable
 * `engine_unavailable` ProtocolError together with any reason the page reports.
 * On any error the browser and local server are closed before rethrowing.
 *
 * @param {object} [options={}] - Launch options.
 * @param {string} [options.chromium] - Explicit browser executable path.
 * @param {string} [options.url] - External URL to load instead of the bundled
 *   page; no local server is started when this is set.
 * @param {string[]} [options.launch_args] - Extra Chromium launch arguments.
 * @param {boolean} [options.sample_maps] - When false, the local page URL carries
 *   `?sample_maps=0` to skip network sample-map registration.
 * @param {boolean} [options.feed_strudel] - When true, the local page URL
 *   carries `?feed_strudel=1` for opt-in Hydra feedStrudel parity (R-130).
 * @param {boolean} [options.websocket] - When true, the local page URL carries
 *   `?websocket=1` for opt-in external WebSocket sources (R-135, ADR-0076).
 * @param {SoundfontOptions} [options.soundfonts] - Opt-in operator-supplied
 *   soundfont `.js` directory served same-origin under `/soundfonts/`; its URL
 *   is passed as `?soundfont_url=` (R-130).
 * @param {number} [options.timeout_ms=10000] - Mirror readiness timeout.
 * @param {Callable} [options.onPage] - Optional hook receiving the new page
 *   before navigation, used to attach console and event listeners.
 * @param {Callable} [options.chromiumFactory] - Test seam returning a launcher;
 *   defaults to defaultChromiumFactory().
 * @param {Callable} [options.findChromium] - Test seam locating a system
 *   browser; defaults to findChromiumExecutable().
 * @returns {Promise<BrowserSession>} Handle with `page`, `version()` and
 *   `close()`.
 * @throws {ProtocolError} With `browser_unavailable` if launch fails, or
 *   `engine_unavailable` if the mirror never becomes ready.
 * @see resolveChromiumVersion
 */
export async function createBrowser(options = {}) {
  /** @type {string[]} */
  let launchArgs;
  /** @type {string|false|undefined} */
  let url;
  try {
    launchArgs = validateLaunchArgs(options.launch_args);
    url = /** @type {string|false|undefined} */ (validatePageUrl(options.url));
  } catch (error) {
    throw new ProtocolError('browser_policy_violation',
      error instanceof Error ? error.message : String(error), false);
  }
  const launch = /** @type {Callable} */ (
    /** @type {unknown} */ (options.chromiumFactory ?? defaultChromiumFactory()));
  const findChromium = /** @type {Callable} */ (
    /** @type {unknown} */ (options.findChromium ?? findChromiumExecutable));
  /** @type {BrowserHandle} */
  let browser;
  /** @type {import('node:http').Server|null} */
  let server = null;
  const executablePath = options.chromium || process.env.CHROMIUM_PATH
    || await findChromium() || undefined;

  try {
    browser = /** @type {BrowserHandle} */ (await launch({
      headless: true,
      executablePath,
      args: launchArgs,
      // Playwright mutes headless Chromium by default; consent still gates audio.
      ignoreDefaultArgs: ['--mute-audio'],
    }));
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new ProtocolError('browser_unavailable', `Could not start hidden Chromium: ${detail}`, true);
  }

  try {
    if (!url) {
      const soundfontDir = options.soundfonts && options.soundfonts.enable === true
        && typeof options.soundfonts.dir === 'string' && options.soundfonts.dir !== ''
        ? options.soundfonts.dir : null;
      server = await serveLocalPage(soundfontDir);
      const address = /** @type {import('node:net').AddressInfo} */ (
        /** @type {unknown} */ (server.address()));
      const pageOrigin = `http://127.0.0.1:${address.port}`;
      const query = new URLSearchParams();
      if (options.sample_maps === false) query.set('sample_maps', '0');
      if (options.feed_strudel === true) query.set('feed_strudel', '1');
      if (options.websocket === true) query.set('websocket', '1');
      if (process.env.STRDL_WAVE2_AUDITION === '1') query.set('wave2', '1');
      if (soundfontDir) query.set('soundfont_url', `${pageOrigin}/soundfonts`);
      const suffix = query.toString();
      url = `${pageOrigin}/index.html` + (suffix ? `?${suffix}` : '');
    }

    const page = await browser.newPage();
    if (typeof options.onPage === 'function') {
      await options.onPage(page);
    }
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    try {
      await page.waitForFunction(() => {
        const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
        return Boolean(mirror) && mirror?.unavailable !== true;
      }, null, {
        timeout: options.timeout_ms ?? 10000,
      });
    } catch (error) {
      let reason = null;
      try {
        reason = await page.evaluate(() => {
          const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
          return mirror?.reason ?? null;
        });
      } catch {
        // The page may be gone; fall back to the wait error.
      }
      const fallback = error instanceof Error ? error.message : String(error);
      const detail = typeof reason === 'string' && reason.length > 0 ? reason : fallback;
      throw new ProtocolError('engine_unavailable', `Could not load local Strudel engine: ${detail}`, true);
    }

    return {
      page,
      /**
       * Return the browser's own version string, or `'unknown'` if unsupported.
       *
       * @returns {Promise<string>} Version reported by the browser handle.
       */
      version: async () => (typeof browser.version === 'function' ? browser.version() : 'unknown'),
      /**
       * Close the browser and then the local asset server.
       *
       * The server is closed in a `finally` block so a browser close failure
       * cannot leak the listening socket.
       *
       * @returns {Promise<void>} Resolves after both resources are released.
       */
      close: async () => {
        try {
          await browser.close();
        } finally {
          await closeServer(server);
        }
      },
    };
  } catch (error) {
    if (!(error instanceof ProtocolError && error.code === 'engine_unavailable')) {
      const detail = error instanceof Error ? error.message : String(error);
      error = new ProtocolError('engine_unavailable', `Could not load local Strudel engine: ${detail}`, true);
    }
    await browser.close().catch(() => {});
    await closeServer(server).catch(() => {});
    throw error;
  }
}

/**
 * Build the default Playwright-based browser launcher.
 *
 * Defers importing `playwright-core` until launch time so the helper can run in
 * modes that never create a browser. A missing installation produces a clear
 * error instead of an opaque import failure.
 *
 * @returns {Callable} An async launcher accepting Playwright launch options and
 *   resolving to a browser handle.
 * @throws {Error} If `playwright-core` cannot be imported; the message names the
 *   command that installs the helper dependencies.
 * @private
 */
function defaultChromiumFactory() {
  /**
   * Launch Playwright Chromium with the supplied options.
   *
   * @param {object} launchOptions - Playwright launch options.
   * @returns {Promise<BrowserHandle>} Launched browser handle.
   */
  return async (launchOptions) => {
    let playwright;
    try {
      playwright = await import('playwright-core');
    } catch {
      throw new Error('playwright-core is not installed; run "npm ci --prefix runtime-helper" '
        + '(or "make install-runtime") in the plugin directory to install helper dependencies');
    }
    return /** @type {Promise<BrowserHandle>} */ (
      /** @type {unknown} */ (playwright.chromium.launch(launchOptions)));
  };
}
