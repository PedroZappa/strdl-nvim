/**
 * Deterministic specs for hidden Chromium launch policy (R-126).
 *
 * Enforces loopback-only page URLs and rejects flags that would open a CDP TCP
 * listener or weaken Chromium isolation. No real browser or network is used.
 *
 * @module tests.helper.browser-policy
 */
import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import {
  FORBIDDEN_LAUNCH_FLAGS, validateLaunchArgs, validatePageUrl,
} from '../../runtime-helper/browser-policy.mjs';

export default [
  {
    name: 'launch policy rejects CDP and isolation-weakening flags',
    fn() {
      assert.deepEqual(validateLaunchArgs(undefined), []);
      assert.deepEqual(validateLaunchArgs(['--enable-webgl']), ['--enable-webgl']);
      for (const flag of [
        '--remote-debugging-port=9222',
        '--remote-debugging-address=0.0.0.0',
        '--remote-allow-origins=*',
        '--no-sandbox',
        '--disable-web-security',
        '--user-data-dir=/tmp/profile',
        '--headless=new',
      ]) {
        assert.throws(() => validateLaunchArgs([flag]), /launch_args rejects/,
          `${flag} is refused`);
      }
      assert.ok(FORBIDDEN_LAUNCH_FLAGS.includes('--no-sandbox'));
      assert.throws(() => validateLaunchArgs('not-an-array'));
    },
  },
  {
    name: 'page URL policy allows only loopback HTTP origins',
    fn() {
      assert.equal(validatePageUrl(false), false);
      assert.equal(validatePageUrl(undefined), undefined);
      assert.equal(validatePageUrl('http://127.0.0.1:8765/index.html'),
        'http://127.0.0.1:8765/index.html');
      assert.equal(validatePageUrl('http://localhost/page'),
        'http://localhost/page');
      for (const url of [
        'https://example.com/strudel',
        'http://0.0.0.0:9222/json',
        'file:///etc/passwd',
        'http://127.0.0.1.evil.test/',
        'http://user:pass@127.0.0.1/',
      ]) {
        assert.throws(() => validatePageUrl(url), /loopback/, `${url} is refused`);
      }
    },
  },
  {
    name: 'createBrowser enforces policy before launching Chromium',
    async fn() {
      /** @type {Array<object>} */
      const launches = [];
      /**
       * Fake Chromium launcher recording launch options.
       *
       * @param {object} opts - Launch options.
       * @returns {Promise<object>} Fake browser handle.
       */
      const chromiumFactory = async (/** @type {object} */ opts) => {
        launches.push(opts);
        return {
          newPage: async () => ({
            goto: async () => {}, waitForFunction: async () => {},
            on() {}, off() {}, evaluate: async () => null,
          }),
          close: async () => {},
          version: async () => 'test',
        };
      };
      await assert.rejects(
        () => createBrowser({
          chromium: '/fake/chromium',
          chromiumFactory,
          findChromium: async () => '/fake/chromium',
          launch_args: ['--remote-debugging-port=9222'],
        }),
        (error) => /** @type {{code?: string}} */ (error).code === 'browser_policy_violation',
      );
      await assert.rejects(
        () => createBrowser({
          chromium: '/fake/chromium',
          chromiumFactory,
          findChromium: async () => '/fake/chromium',
          url: 'https://example.com/',
        }),
        (error) => /** @type {{code?: string}} */ (error).code === 'browser_policy_violation',
      );
      assert.equal(launches.length, 0, 'no browser was launched for a policy violation');
      /** @type {string|null} */
      let navigated = null;
      const page = {
        /** @param {string} url @returns {Promise<void>} */
        async goto(url) { navigated = String(url); },
        async waitForFunction() {},
        on() {}, off() {}, evaluate: async () => null,
      };
      const opened = await createBrowser({
        chromium: '/fake/chromium',
        chromiumFactory: async () => ({
          newPage: async () => page,
          close: async () => {},
          version: async () => 'test',
        }),
        findChromium: async () => '/fake/chromium',
        feed_strudel: true,
      });
      assert.ok((/** @type {string|null} */ (navigated) || '').includes('feed_strudel=1'),
        'opt-in feed_strudel reaches the hidden page URL');
      await opened.close();
      navigated = null;
      const wsOpened = await createBrowser({
        chromium: '/fake/chromium',
        chromiumFactory: async () => ({
          newPage: async () => page,
          close: async () => {},
          version: async () => 'test',
        }),
        findChromium: async () => '/fake/chromium',
        websocket: true,
      });
      assert.ok((/** @type {string|null} */ (navigated) || '').includes('websocket=1'),
        'opt-in websocket reaches the hidden page URL (R-135)');
      await wsOpened.close();
    },
  },
  {
    name: 'soundfonts are served same-origin with realpath and size confinement',
    async fn() {
      const dir = await mkdtemp(join(tmpdir(), 'strdl-soundfonts-'));
      /** @type {string|null} */
      let navigated = null;
      const page = {
        /** @param {string} url @returns {Promise<void>} */
        async goto(url) { navigated = String(url); },
        async waitForFunction() {},
        on() {}, off() {}, evaluate: async () => null,
      };
      let opened = null;
      try {
        await writeFile(join(dir, 'GM.js'), 'export const zones = {};\n');
        await writeFile(join(dir, 'big.js'), 'x'.repeat(4 * 1024 * 1024 + 1));
        opened = await createBrowser({
          chromium: '/fake/chromium',
          chromiumFactory: async () => ({
            newPage: async () => page,
            close: async () => {},
            version: async () => 'test',
          }),
          findChromium: async () => '/fake/chromium',
          soundfonts: { enable: true, dir },
        });
        assert.ok(typeof navigated === 'string', 'page URL was captured');
        const target = new URL(/** @type {string} */ (navigated));
        const soundfontBase = new URLSearchParams(target.search).get('soundfont_url');
        assert.equal(soundfontBase, `${target.origin}/soundfonts`,
          'soundfont URL shares the bundled page origin (no CORS fetch)');
        const ok = await fetch(`${soundfontBase}/GM.js`);
        assert.equal(ok.status, 200);
        assert.equal(ok.headers.get('access-control-allow-origin'), null);
        assert.match(await ok.text(), /zones/);
        const escape = await fetch(`${soundfontBase}/../outside.js`);
        assert.ok(escape.status === 403 || escape.status === 404,
          'path escape outside the soundfont directory is refused');
        const oversize = await fetch(`${soundfontBase}/big.js`);
        assert.equal(oversize.status, 413, 'oversized soundfont file is rejected before reading');
      } finally {
        if (opened) await opened.close();
        await rm(dir, { recursive: true, force: true });
      }
    },
  },
];
