import { execFile } from 'node:child_process';
import { access, constants, readFile } from 'node:fs/promises';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import { ProtocolError } from './protocol.mjs';

const execFileAsync = promisify(execFile);
const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_ROOT = path.join(HELPER_ROOT, 'public');
const CHROMIUM_NAMES = ['chromium', 'chromium-browser', 'google-chrome', 'google-chrome-stable'];
const MIME_TYPES = Object.freeze({
  '.css': 'text/css; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.png': 'image/png',
});

async function findChromiumExecutable() {
  for (const directory of (process.env.PATH || '').split(path.delimiter)) {
    if (!directory) {
      continue;
    }
    for (const name of CHROMIUM_NAMES) {
      const candidate = path.join(directory, name);
      try {
        await access(candidate, constants.X_OK);
        return candidate;
      } catch {
        // Keep looking.
      }
    }
  }
  return null;
}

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

async function serveLocalPage() {
  const root = path.resolve(PUBLIC_ROOT);
  const server = http.createServer(async (request, response) => {
    try {
      const pathname = decodeURIComponent(new URL(request.url, 'http://127.0.0.1').pathname);
      const relative = pathname === '/' ? 'index.html' : pathname.replace(/^\/+/, '');
      const file = path.resolve(root, relative);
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
    } catch {
      response.writeHead(404).end('not found');
    }
  });

  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  return server;
}

async function closeServer(server) {
  if (!server || !server.listening) {
    return;
  }
  await new Promise((resolve) => server.close(() => resolve()));
}

export async function createBrowser(options = {}) {
  const launch = options.chromiumFactory ?? defaultChromiumFactory();
  let browser;
  let server = null;
  let url = options.url;

  try {
    browser = await launch({
      headless: true,
      executablePath: options.chromium || process.env.CHROMIUM_PATH || undefined,
      args: Array.isArray(options.launch_args) ? options.launch_args : [],
      // Playwright mutes headless Chromium by default; consent still gates audio.
      ignoreDefaultArgs: ['--mute-audio'],
    });
  } catch (error) {
    throw new ProtocolError('browser_unavailable', `Could not start hidden Chromium: ${error.message}`, true);
  }

  try {
    if (!url) {
      server = await serveLocalPage();
      url = `http://127.0.0.1:${server.address().port}/index.html`;
    }

    const page = await browser.newPage();
    if (typeof options.onPage === 'function') {
      await options.onPage(page);
    }
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    try {
      await page.waitForFunction(() => Boolean(window.strudelMirror)
        && window.strudelMirror.unavailable !== true, null, {
        timeout: options.timeout_ms ?? 10000,
      });
    } catch (error) {
      let reason = null;
      try {
        reason = await page.evaluate(() => window.strudelMirror?.reason ?? null);
      } catch {
        // The page may be gone; fall back to the wait error.
      }
      const detail = typeof reason === 'string' && reason.length > 0 ? reason : error.message;
      throw new ProtocolError('engine_unavailable', `Could not load local Strudel engine: ${detail}`, true);
    }

    return {
      page,
      version: async () => (typeof browser.version === 'function' ? browser.version() : 'unknown'),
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
      error = new ProtocolError('engine_unavailable', `Could not load local Strudel engine: ${error.message}`, true);
    }
    await browser.close().catch(() => {});
    await closeServer(server).catch(() => {});
    throw error;
  }
}

function defaultChromiumFactory() {
  return async (launchOptions) => {
    let playwright;
    try {
      playwright = await import('playwright-core');
    } catch {
      throw new Error('playwright-core is not installed');
    }
    return playwright.chromium.launch(launchOptions);
  };
}
