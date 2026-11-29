import { fileURLToPath, pathToFileURL } from 'node:url';
import path from 'node:path';
import { ProtocolError } from './protocol.mjs';

const HELPER_ROOT = path.dirname(fileURLToPath(import.meta.url));

export async function createBrowser(options = {}) {
  const launch = options.chromiumFactory ?? defaultChromiumFactory();
  let browser;

  try {
    browser = await launch({
      headless: true,
      executablePath: options.chromium || process.env.CHROMIUM_PATH || undefined,
      args: Array.isArray(options.launch_args) ? options.launch_args : [],
    });
  } catch (error) {
    throw new ProtocolError('browser_unavailable', `Could not start hidden Chromium: ${error.message}`, true);
  }

  try {
    const page = await browser.newPage();
    const url = options.url || pathToFileURL(path.join(HELPER_ROOT, 'public', 'index.html')).href;
    await page.goto(url, { waitUntil: 'domcontentloaded' });
    await page.waitForFunction(() => Boolean(window.strudelMirror), null, {
      timeout: options.timeout_ms ?? 10000,
    });
    return {
      page,
      version: async () => (typeof browser.version === 'function' ? browser.version() : 'unknown'),
      close: async () => {
        await browser.close();
      },
    };
  } catch (error) {
    await browser.close().catch(() => {});
    throw new ProtocolError('engine_unavailable', `Could not load local Strudel engine: ${error.message}`, true);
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
