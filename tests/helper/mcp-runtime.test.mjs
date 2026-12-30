/**
 * Structural and behavioral gate for the opt-in muted runtime listener.
 *
 * Checks policy constants, grant verification, prefilter rules, listener caps,
 * evaluation with a fake muted page, revoke acknowledgement and explicit
 * error codes. No real Chromium, MCP binary or visible window is launched.
 *
 * @module tests.helper.mcp-runtime
 */

import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import fs, { chmodSync, existsSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import net from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import vm from 'node:vm';

import { ADVISORY_BUDGET_MS, advisory_warnings } from '../../scripts/latency-baseline.mjs';
import {
  CAPS,
  GRANT_OPEN_FLAGS,
  PUBLIC_ROOT,
  evaluateMuted,
  isAllowedMutedAsset,
  MUTED_CSP,
  MUTED_ENTRYPOINT,
  MUTED_LAUNCH_ARGS,
  MUTED_PAGE_INIT,
  hasNetworkSampleMap,
  hasPlaybackEntrypoint,
  killBrowser,
  readGrant,
  startAssetServer,
  startListener,
  tokenMatches,
  validateEndpoint,
} from '../../runtime-helper/mcp_runtime.mjs';

/**
 * Send one NDJSON request to a live listener and read one NDJSON line.
 *
 * @param {string} endpoint Literal `127.0.0.1:<port>`.
 * @param {object} request Parsed request object.
 * @returns {Promise<{result?: any, error?: {code: string}}>} Parsed response.
 */
async function ask(endpoint, request) {
  const [host, port] = endpoint.split(':');
  return new Promise((resolve, reject) => {
    const socket = net.connect(Number(port), host);
    let buffer = '';
    socket.on('connect', () => socket.write(`${JSON.stringify(request)}\n`));
    socket.on('data', (chunk) => {
      buffer += chunk.toString();
      const index = buffer.indexOf('\n');
      if (index === -1) return;
      socket.destroy();
      resolve(JSON.parse(buffer.slice(0, index)));
    });
    socket.on('error', reject);
  });
}

/**
 * Send several NDJSON requests over one connection and collect responses.
 *
 * @param {string} endpoint Literal `127.0.0.1:<port>`.
 * @param {object[]} requests Parsed request objects in order.
 * @returns {Promise<Array<{result?: any, error?: {code: string}}>>} Responses.
 */
async function ask_many(endpoint, requests) {
  const [host, port] = endpoint.split(':');
  return new Promise((resolve, reject) => {
    const socket = net.connect(Number(port), host);
    /** @type {Array<{result?: any, error?: {code: string}}>} */
    const responses = [];
    let buffer = '';
    socket.on('connect', () => {
      for (const request of requests) socket.write(`${JSON.stringify(request)}\n`);
    });
    socket.on('data', (chunk) => {
      buffer += chunk.toString();
      let index;
      while ((index = buffer.indexOf('\n')) !== -1) {
        responses.push(JSON.parse(buffer.slice(0, index)));
        buffer = buffer.slice(index + 1);
        if (responses.length === requests.length) {
          socket.destroy();
          resolve(responses);
        }
      }
    });
    socket.on('error', reject);
  });
}

/** Policy constants and pure validation helpers. */
export default [
  {
    name: 'grant readers select platform-specific O_CLOEXEC flags',
    fn() {
      // Regression: 0o2000000 is Linux-only O_CLOEXEC; macOS uses 0o1000000.
      const expectedCloexec = process.platform === 'darwin' ? 0o1000000 : 0o2000000;
      assert.equal(GRANT_OPEN_FLAGS,
        fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | expectedCloexec);
      const runtimeSource = readFileSync(
        new URL('../../runtime-helper/mcp_runtime.mjs', import.meta.url), 'utf8');
      assert.ok(runtimeSource.includes('linux: 0o2000000'), 'Linux flag is mapped');
      assert.ok(runtimeSource.includes('darwin: 0o1000000'), 'macOS flag is mapped');
      for (const rel of ['runtime-helper/mcp_runtime.mjs',
        'runtime-helper/mcp_runtime_revoke.mjs']) {
        const source = readFileSync(new URL(`../../${rel}`, import.meta.url), 'utf8');
        assert.ok(source.includes('fs.openSync(grantFile, GRANT_OPEN_FLAGS)'),
          `${rel} uses shared open flags`);
      }
    },
  },
  {
    name: 'muted runtime policy pins flags, CSP, caps and endpoint grammar',
    fn() {
      assert.ok(MUTED_LAUNCH_ARGS.includes('--mute-audio'));
      assert.ok(MUTED_LAUNCH_ARGS.includes(
        '--force-webrtc-ip-handling-policy=disable_non_proxied_udp'));
      assert.ok(MUTED_LAUNCH_ARGS.includes(
        '--host-resolver-rules=MAP * 0.0.0.0, EXCLUDE 127.0.0.1'));
      assert.ok(MUTED_LAUNCH_ARGS.includes('--no-proxy-server'));
      assert.ok(MUTED_CSP.includes("connect-src 'none'"));
      assert.ok(MUTED_CSP.includes("object-src 'none'"));
      assert.ok(MUTED_CSP.includes("base-uri 'none'"));
      assert.ok(MUTED_CSP.includes("frame-src 'none'"));
      assert.equal(CAPS.maxLineBytes, 65536);
      assert.equal(CAPS.maxConnections, 4);
      assert.equal(CAPS.idleMs, 5000);
      assert.equal(validateEndpoint('127.0.0.1:43999'), '127.0.0.1:43999');
      for (const bad of ['http://127.0.0.1:43999', 'localhost:43999',
        '[::1]:43999', '127.0.0.1:0', '127.0.0.1:43999/path']) {
        assert.throws(() => validateEndpoint(bad), `rejects ${bad}`);
      }
    },
  },
  {
    name: 'page init stubs speech synthesis TTS audio',
    fn() {
      /** @type {{__strdlBlockedEgress: number, speechSynthesis: {speak: Callable}}} */
      const win = { __strdlBlockedEgress: 0, speechSynthesis: { speak: () => {
        throw new Error('real TTS called');
      } } };
      const context = vm.createContext({
        window: win, document: { addEventListener: () => {} },
      });
      vm.runInContext(MUTED_PAGE_INIT, context);
      assert.equal(win.__strdlBlockedEgress, 0);
      win.speechSynthesis.speak('hello');
      assert.equal(win.__strdlBlockedEgress, 1, 'TTS attempt counted as blocked audio');
    },
  },
  {
    name: 'prefilter, playback and constant-time token checks are deterministic',
    fn() {
      assert.equal(hasNetworkSampleMap('s("bd sd")'), false);
      assert.equal(hasNetworkSampleMap('samples("https://x/strudel.json")'), true);
      assert.equal(hasNetworkSampleMap('samples("github:kit")'), true);
      assert.equal(hasPlaybackEntrypoint('s("bd").play()'), true);
      assert.equal(hasPlaybackEntrypoint('initAudio()'), true);
      assert.equal(hasPlaybackEntrypoint('s("bd").start()'), true);
      assert.equal(hasPlaybackEntrypoint('globalThis["initAudio"]()'), true);
      assert.equal(hasPlaybackEntrypoint('s("bd sd")'), false);
      const token = 'a'.repeat(64);
      assert.equal(tokenMatches(token, token), true);
      assert.equal(tokenMatches(token, 'b'.repeat(64)), false);
      assert.equal(tokenMatches(token, 123), false);
    },
  },
  {
    name: 'grant reader rejects symlinks, bad modes, bad owners and expiry',
    fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-grant-'));
      try {
        const path = join(dir, 'grant.json');
        const grant = { token: 'a'.repeat(64), generation: 1,
          expires_at_ms: Date.now() + 60000 };
        writeFileSync(path, JSON.stringify(grant));
        chmodSync(path, 0o600);
        assert.equal(readGrant(path).generation, 1);
        chmodSync(path, 0o644);
        assert.throws(() => readGrant(path), /grant_mode_invalid/);
        chmodSync(path, 0o600);
        const link = join(dir, 'link.json');
        symlinkSync(path, link);
        assert.throws(() => readGrant(link), /ELOOP|grant_symlink_rejected/);
        writeFileSync(path, JSON.stringify({ ...grant, expires_at_ms: Date.now() - 1000 }));
        assert.throws(() => readGrant(path), /grant_expired/);
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'listener evaluates muted source and enforces caps and revoke',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-listener-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = 'c'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        /**
         * Fake Playwright chromium launcher returning a stub muted page.
         *
         * @returns {Promise<object>} Fake chromium factory.
         */
        const fakeChromium = async () => ({
          launch: async () => ({
            newContext: async () => ({
              route: async () => {},
              routeWebSocket: async () => {},
              newPage: async () => ({
                goto: async () => {},
                waitForFunction: async () => true,
                evaluate: async () => ({
                  ok: true,
                  events: [{ onset: 0, cycle: 0, value: '{"s":"bd"}',
                    kind: 'event', duration: 0.5 }],
                  truncated: false,
                }),
              }),
            }),
            version: () => 'test-chromium',
          }),
        });
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1,
          chromiumFactory: fakeChromium, exitOnRevoke: false,
        });
        const base = { version: 'strdl/1', token, generation: 1 };
        const valid = await ask(endpoint, { ...base, method: 'evaluate_muted',
          params: { source: 's("bd sd")', max_events: 50, max_ms: 4000 } });
        assert.equal(valid.result.evaluated, true);
        assert.equal(valid.result.audible, false);
        assert.equal(valid.result.events.length, 1);
        const blocked = await ask(endpoint, { ...base, method: 'evaluate_muted',
          params: { source: 'samples("https://x/strudel.json")',
            max_events: 50, max_ms: 4000 } });
        assert.equal(blocked.error?.code, 'network_samples_blocked');
        const playback = await ask(endpoint, { ...base, method: 'evaluate_muted',
          params: { source: 's("bd").play()', max_events: 50, max_ms: 4000 } });
        assert.equal(playback.error?.code, 'sandbox_failure');
        const stale = await ask(endpoint, { ...base, generation: 99,
          method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 50, max_ms: 4000 } });
        assert.equal(stale.error?.code, 'generation_stale');
        const revoked = await ask(endpoint, { ...base, method: 'revoke' });
        assert.equal(revoked.result.revoked, true);
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'browser-blocked egress is reported with truncated=true, never silent success',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-blocked-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = 'd'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        /**
         * Fake chromium whose page reports blocked egress.
         *
         * @returns {Promise<object>} Fake chromium factory.
         */
        const fakeChromium = async () => ({
          launch: async () => ({
            newContext: async () => ({
              route: async () => {},
              routeWebSocket: async () => {},
              newPage: async () => ({
                goto: async () => {},
                waitForFunction: async () => true,
                evaluate: async () => ({
                  ok: true,
                  events: [{ onset: 0, cycle: 0, value: '{"s":"bd"}',
                    kind: 'event', duration: 0.5 }],
                  truncated: false,
                  blocked: true,
                }),
              }),
            }),
            version: () => 'test-chromium',
          }),
        });
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1,
          chromiumFactory: fakeChromium, exitOnRevoke: false,
        });
        const response = await ask(endpoint, {
          version: 'strdl/1', token, generation: 1, method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 50, max_ms: 4000 },
        });
        assert.equal(response.result.network_samples_blocked, true);
        assert.equal(response.result.truncated, true);
        assert.equal(response.result.audible, false);
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'unknown fields, invalid tokens and oversized chunks are rejected before evaluation',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-frame-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = 'e'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1, exitOnRevoke: false,
        });
        const base = { version: 'strdl/1', token, generation: 1 };
        const extra = await ask(endpoint, { ...base, method: 'evaluate_muted',
          audio: true, params: { source: 's("bd")', max_events: 1, max_ms: 100 } });
        assert.equal(extra.error?.code, 'invalid_params');
        const invalid = { version: 'strdl/1', generation: 1, token: 'f'.repeat(64),
          method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 1, max_ms: 100 } };
        const validShape = { ...base, method: 'evaluate_muted',
          params: { source: '', max_events: 1, max_ms: 100 } };
        const [badToken, backoff] = await ask_many(endpoint, [invalid, validShape]);
        assert.equal(badToken.error?.code, 'consent_denied');
        assert.equal(backoff.error?.code, 'busy', 'same-connection backoff active');
        const otherPeer = await ask(endpoint, validShape);
        assert.equal(otherPeer.error?.code, 'invalid_params',
          'invalid-token backoff must not throttle another loopback connection');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'second-granularity rate cap bounds unauthenticated requests',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-rate-'));
      try {
        const grantFile = join(dir, 'grant.json');
        writeFileSync(grantFile, JSON.stringify({ token: 'e'.repeat(64), generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1, exitOnRevoke: false,
        });
        const bad = { version: 'strdl/1', method: 'evaluate_muted', token: 'f'.repeat(64),
          generation: 1, params: { source: 's("bd")', max_events: 1, max_ms: 100 } };
        // Fresh connections bypass per-connection backoff, so only the
        // listener-wide second-granularity cap can bound readGrant disk I/O.
        const responses = [];
        for (let i = 0; i < 25; i += 1) responses.push(await ask(endpoint, bad));
        const denied = responses.filter((item) => item.error?.code === 'consent_denied').length;
        const busy = responses.filter((item) => item.error?.code === 'busy').length;
        assert.ok(denied >= 10 && denied <= 20, `bounded readGrant calls: ${denied}`);
        assert.ok(busy >= 5, `second-granularity cap rejected excess requests: ${busy}`);
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'expired grant releases the listener port',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-expiry-release-'));
      try {
        const grantFile = join(dir, 'grant.json');
        writeFileSync(grantFile, JSON.stringify({ token: 'a'.repeat(64), generation: 1,
          expires_at_ms: Date.now() + 60 }));
        chmodSync(grantFile, 0o600);
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1, exitOnRevoke: false,
        });
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          setTimeout(resolve, 90));
        const response = await ask(endpoint, { version: 'strdl/1', method: 'evaluate_muted',
          token: 'a'.repeat(64), generation: 1,
          params: { source: 's("bd")', max_events: 1, max_ms: 100 } });
        assert.equal(response.error?.code, 'token_expired');
        // The listener closes itself after flushing the expired-grant error.
        let released = false;
        for (let i = 0; i < 20 && !released; i += 1) {
          await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
            setTimeout(resolve, 25));
          const next = net.createServer();
          released = await new Promise((/** @type {(value: boolean) => void} */ resolve) => {
            next.once('error', () => resolve(false));
            next.listen({ port, host: '127.0.0.1' }, () => {
              next.close(() => resolve(true));
            });
          });
        }
        assert.equal(released, true, 'stale listener released the port on expiry');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'evaluation failure reports sandbox_failure instead of stale events',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-eval-fail-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = 'a'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        /**
         * Fake chromium whose evaluation reports an error.
         *
         * @returns {Promise<object>} Fake chromium factory.
         */
        const fakeChromium = async () => ({
          launch: async () => ({
            newContext: async () => ({
              route: async () => {},
              routeWebSocket: async () => {},
              newPage: async () => ({
                goto: async () => {},
                waitForFunction: async () => true,
                evaluate: async () => ({ ok: false, eval_error: 'syntax error' }),
              }),
            }),
            version: () => 'test-chromium',
          }),
        });
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1,
          chromiumFactory: fakeChromium, exitOnRevoke: false,
        });
        const response = await ask(endpoint, {
          version: 'strdl/1', token, generation: 1, method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 50, max_ms: 4000 },
        });
        assert.equal(response.result, undefined, 'no evaluated success on failure');
        assert.equal(response.error?.code, 'sandbox_failure');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'blocked network sample load reports truncated partial events',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-blocked-load-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = '9'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        /**
         * Fake chromium whose sample loader fails on blocked egress.
         *
         * @returns {Promise<object>} Fake chromium factory.
         */
        const fakeChromium = async () => ({
          launch: async () => ({
            newContext: async () => ({
              route: async () => {},
              routeWebSocket: async () => {},
              newPage: async () => ({
                goto: async () => {},
                waitForFunction: async () => true,
                evaluate: async () => ({
                  ok: false,
                  eval_error: 'error loading "https://raw.githubusercontent.com/x/strudel.json"',
                }),
              }),
            }),
            version: () => 'test-chromium',
          }),
        });
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1,
          chromiumFactory: fakeChromium, exitOnRevoke: false,
        });
        const response = await ask(endpoint, {
          version: 'strdl/1', token, generation: 1, method: 'evaluate_muted',
          params: { source: 's("bd sd")', max_events: 50, max_ms: 4000 },
        });
        assert.equal(response.result.evaluated, true);
        assert.equal(response.result.network_samples_blocked, true);
        assert.equal(response.result.truncated, true);
        assert.equal(response.error, undefined);
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'listener enforces per-connection request cap across separate chunks',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-cap-chunks-'));
      try {
        const grantFile = join(dir, 'grant.json');
        const token = 'b'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        /**
         * Fake chromium returning a bounded success result.
         *
         * @returns {Promise<object>} Fake chromium factory.
         */
        const fakeChromium = async () => ({
          launch: async () => ({
            newContext: async () => ({
              route: async () => {},
              routeWebSocket: async () => {},
              newPage: async () => ({
                goto: async () => {},
                waitForFunction: async () => true,
                evaluate: async () => ({ ok: true, events: [], truncated: false }),
              }),
            }),
            version: () => 'test-chromium',
          }),
        });
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1,
          chromiumFactory: fakeChromium, exitOnRevoke: false,
        });
        const [host, listenPort] = endpoint.split(':');
        const socket = net.connect(Number(listenPort), host);
        socket.on('error', () => {});
        /** @type {object[]} */
        const lines = [];
        let buffer = '';
        socket.on('data', (chunk) => {
          buffer += chunk.toString();
          let index;
          while ((index = buffer.indexOf('\n')) !== -1) {
            lines.push(JSON.parse(buffer.slice(0, index)));
            buffer = buffer.slice(index + 1);
          }
        });
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          socket.once('connect', () => resolve(undefined)));
        const request = JSON.stringify({
          version: 'strdl/1', token, generation: 1, method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 1, max_ms: 1000 },
        });
        for (let index = 0; index < 3; index += 1) {
          if (socket.destroyed) break;
          socket.write(`${request}\n`);
          await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
            setTimeout(resolve, 40));
        }
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          setTimeout(resolve, 120));
        socket.destroy();
        assert.equal(lines.length, CAPS.maxRequestsPerConnection,
          'cap counts requests across separate data events');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'killBrowser reaps group members that ignore SIGTERM',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-kill-group-'));
      const pidsFile = join(dir, 'pids.json');
      /** @type {number|null} */
      let groupPid = null;
      try {
        const parentCode = [
          'const fs = require("node:fs");',
          'const { spawn } = require("node:child_process");',
          'const child = spawn(process.execPath, ["-e",',
          '  "process.on(\'SIGTERM\', () => {}); setInterval(() => {}, 1000)"],',
          '  { stdio: "ignore" });',
          'fs.writeFileSync(process.argv[1],',
          '  JSON.stringify({ parent: process.pid, child: child.pid }));',
          'process.on("SIGTERM", () => process.exit(0));',
          'setInterval(() => {}, 1000);',
        ].join('\n');
        const proc = spawn(process.execPath, ['-e', parentCode, pidsFile],
          { detached: true, stdio: 'ignore' });
        proc.unref();
        groupPid = proc.pid ?? null;
        /** @type {{parent: number, child: number}|null} */
        let pids = null;
        for (let i = 0; i < 40 && !pids; i += 1) {
          try {
            pids = JSON.parse(readFileSync(pidsFile, 'utf8'));
          } catch {
            await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
              setTimeout(resolve, 50));
          }
        }
        assert.ok(pids, 'detached group wrote child pid');
        await killBrowser({
          process: () => ({ pid: pids.parent }),
          close: async () => {},
        });
        assert.throws(() => process.kill(pids.child, 0),
          'SIGTERM-ignoring group member was reaped');
      } finally {
        if (groupPid) {
          try { process.kill(-groupPid, 'SIGKILL'); } catch {}
        }
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'revoke acknowledgement flushes before listener shutdown',
    async fn() {
      // Regression: setImmediate(close()) could destroy the ack socket before
      // the ack bytes flushed, causing spurious revoke failures.
      for (let round = 0; round < 12; round += 1) {
        const dir = mkdtempSync(join(tmpdir(), 'strdl-ack-'));
        try {
          const grantFile = join(dir, 'grant.json');
          const token = String(round + 10).repeat(16);
          writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
            expires_at_ms: Date.now() + 60000 }));
          chmodSync(grantFile, 0o600);
          const probe = net.createServer();
          await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
            probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
          const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
          await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
            probe.close(() => resolve(undefined)));
          const endpoint = `127.0.0.1:${port}`;
          const listener = await startListener({
            endpoint, grantFile, generation: 1, exitOnRevoke: false,
          });
          const response = await ask(endpoint, {
            version: 'strdl/1', token, generation: 1, method: 'revoke',
          });
          assert.equal(response.result?.revoked, true,
            `round ${round} received revoke ack before shutdown`);
          await listener.close();
        } finally {
          rmSync(dir, { recursive: true, force: true });
        }
      }
    },
  },
  {
    name: 'grant expiry uses a monotonic deadline and close unlinks the grant',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-monotonic-'));
      const grantFile = join(dir, 'grant.json');
      const originalNow = Date.now;
      try {
        const token = '1'.repeat(64);
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: originalNow() + 120 }));
        chmodSync(grantFile, 0o600);
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          setTimeout(resolve, 150));
        // Simulate a backward wall-clock jump after the real TTL elapsed.
        Date.now = () => originalNow() - 60000;
        assert.throws(() => readGrant(grantFile), /grant_expired/,
          'monotonic deadline prevents wall-clock rollback from extending a grant');
        Date.now = originalNow;
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        writeFileSync(grantFile, JSON.stringify({ token, generation: 1,
          expires_at_ms: originalNow() + 60000 }));
        chmodSync(grantFile, 0o600);
        const listener = await startListener({
          endpoint: `127.0.0.1:${port}`, grantFile, generation: 1, exitOnRevoke: false,
        });
        await listener.close();
        assert.equal(existsSync(grantFile), false, 'listener close removes its grant');
      } finally {
        Date.now = originalNow;
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'listener watchdog cleans up after an abrupt parent death',
    async fn() {
      const dir = mkdtempSync(join(tmpdir(), 'strdl-parent-death-'));
      const grantFile = join(dir, 'grant.json');
      const pidFile = join(dir, 'listener.pid');
      /** @type {number|null} */
      let parentPid = null;
      /** @type {number|null} */
      let listenerPid = null;
      try {
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        writeFileSync(grantFile, JSON.stringify({ token: '7'.repeat(64), generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        const parentCode = [
          'const fs = require("node:fs");',
          'const { spawn } = require("node:child_process");',
          'const child = spawn(process.execPath,',
          '  [process.argv[1], "--endpoint", process.argv[2],',
          '   "--grant-file", process.argv[3], "--generation", "1"],',
          '  { stdio: "ignore" });',
          'fs.writeFileSync(process.argv[4], String(child.pid));',
          'setTimeout(() => process.kill(process.pid, "SIGKILL"), 1500);',
        ].join('\n');
        const script = new URL('../../runtime-helper/mcp_runtime.mjs', import.meta.url)
          .pathname;
        const parent = spawn(process.execPath, ['-e', parentCode, script, endpoint,
          grantFile, pidFile], { detached: true, stdio: 'ignore' });
        parentPid = parent.pid ?? null;
        parent.unref();
        for (let i = 0; i < 40 && !existsSync(pidFile); i += 1) {
          await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
            setTimeout(resolve, 50));
        }
        assert.ok(existsSync(pidFile), 'listener pid written');
        listenerPid = Number(readFileSync(pidFile, 'utf8').trim());
        let cleaned = false;
        for (let i = 0; i < 80 && !cleaned; i += 1) {
          let alive = true;
          try { process.kill(listenerPid, 0); } catch { alive = false; }
          cleaned = !alive && !existsSync(grantFile);
          if (!cleaned) {
            await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
              setTimeout(resolve, 100));
          }
        }
        assert.equal(cleaned, true, 'listener exits and unlinks grant after parent SIGKILL');
      } finally {
        if (listenerPid) {
          try { process.kill(listenerPid, 'SIGKILL'); } catch {}
        }
        if (parentPid) {
          try { process.kill(parentPid, 'SIGKILL'); } catch {}
        }
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'late blocked egress is attributed to the next evaluation',
    async fn() {
      // Regression: resetting __strdlBlockedEgress at the start of each
      // evaluation discarded violations dispatched after its 100 ms wait.
      /** @type {{__strdlBlockedEgress: number, __strdlPattern: any, strudelMirror: object}} */
      const win = {
        __strdlBlockedEgress: 0,
        __strdlPattern: null,
        strudelMirror: { evaluate: async () => ({ ok: true }) },
      };
      const context = vm.createContext({
        window: win, setTimeout, Number, String, Boolean, JSON, Promise,
      });
      let calls = 0;
      const page = {
        evaluate: async (/** @type {Callable} */ fn, /** @type {object} */ arg) => {
          calls += 1;
          if (calls === 3) {
            setTimeout(() => { win.__strdlBlockedEgress += 1; }, 30);
          }
          return vm.runInContext(`(${fn.toString()})`, context)(arg);
        },
      };
      const first = await evaluateMuted(page, 's("bd sd")', 10);
      assert.equal(first.ok, true);
      if (first.ok) assert.equal(first.blocked, false, 'first evaluation is clean');
      const second = await evaluateMuted(page, 's("bd sd")', 10);
      // A violation dispatched after previous evaluations must surface in the
      // following evaluation rather than being erased by a counter reset.
      const third = await evaluateMuted(page, 's("bd sd")', 10);
      assert.equal(second.ok, true);
      assert.equal(third.ok, true);
      if (second.ok && third.ok) {
        assert.equal(second.blocked, false);
        assert.equal(third.blocked, true, 'late violation attributed to next evaluation');
        assert.equal(third.truncated, true);
      }
    },
  },
  {
    name: 'minimal muted entrypoint excludes editor and visual assets',
    async fn() {
      assert.equal(MUTED_ENTRYPOINT, '/muted.html');
      assert.equal(isAllowedMutedAsset('/muted.html'), true);
      assert.equal(isAllowedMutedAsset('/muted-entrypoint.mjs'), true);
      assert.equal(isAllowedMutedAsset('/vendor/@strudel/web.js'), true);
      assert.equal(isAllowedMutedAsset('/vendor/@strudel/web/dist/index.mjs'), true);
      assert.equal(isAllowedMutedAsset('/vendor/fraction.js/dist/fraction.mjs'), true);
      assert.equal(isAllowedMutedAsset('/vendor/@strudel/draw.js'), false);
      assert.equal(isAllowedMutedAsset('/vendor/@strudel/hydra.js'), false);
      assert.equal(isAllowedMutedAsset('/vendor/@strudel/repl.js'), false);
      assert.equal(isAllowedMutedAsset('/index.html'), false, 'operator REPL page is denied');
      assert.equal(isAllowedMutedAsset('/websocket-bridge.mjs'), false);
      assert.equal(isAllowedMutedAsset('/../package.json'), false);
      assert.equal(isAllowedMutedAsset('/muted.html/../index.html'), false);

      const html = readFileSync(join(PUBLIC_ROOT, 'muted.html'), 'utf8');
      const entry = readFileSync(join(PUBLIC_ROOT, 'muted-entrypoint.mjs'), 'utf8');
      for (const forbidden of ['@strudel/draw', '@strudel/hydra', 'logical-source.mjs',
        'websocket-bridge.mjs', 'slider-options.mjs', 'print-sink.mjs', 'full-window-options.mjs']) {
        assert.ok(!html.includes(forbidden) && !entry.includes(forbidden),
          `minimal entrypoint omits ${forbidden}`);
      }
      assert.ok(entry.includes('audioContext.suspend()'),
        'uses a suspended AudioContext under --mute-audio');
      assert.ok(entry.includes('initStrudel'), 'reuses the pinned authoritative evaluator');

      const { server, origin } = await startAssetServer(PUBLIC_ROOT, { minimal: true });
      try {
        const allowed = await fetch(`${origin}/muted-entrypoint.mjs`);
        assert.equal(allowed.status, 200, 'minimal module is served');
        assert.ok((allowed.headers.get('content-security-policy') || '').includes("connect-src 'none'"));
        const denied = await fetch(`${origin}/index.html`);
        assert.equal(denied.status, 404, 'operator REPL page is not served to muted browser');
      } finally {
        await new Promise((resolve) => server.close(resolve));
      }
    },
  },
  {
    name: 'unicode tokens and malformed frames obey backoff and rate budget',
    async fn() {
      // S1: 64 UTF-16 code units of multibyte text must not throw in timingSafeEqual.
      assert.equal(tokenMatches('e'.repeat(64), 'é'.repeat(64)), false);
      const dir = mkdtempSync(join(tmpdir(), 'strdl-hardening-'));
      try {
        const grantFile = join(dir, 'grant.json');
        writeFileSync(grantFile, JSON.stringify({ token: 'e'.repeat(64), generation: 1,
          expires_at_ms: Date.now() + 60000 }));
        chmodSync(grantFile, 0o600);
        const probe = net.createServer();
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.listen({ port: 0, host: '127.0.0.1' }, () => resolve(undefined)));
        const port = /** @type {import('node:net').AddressInfo} */ (probe.address()).port;
        await new Promise((/** @type {(value?: unknown) => void} */ resolve) =>
          probe.close(() => resolve(undefined)));
        const endpoint = `127.0.0.1:${port}`;
        const listener = await startListener({
          endpoint, grantFile, generation: 1, exitOnRevoke: false,
        });
        const unicode = { version: 'strdl/1', generation: 1, token: 'é'.repeat(64),
          method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 1, max_ms: 100 } };
        const validShape = { version: 'strdl/1', generation: 1, token: 'e'.repeat(64),
          method: 'evaluate_muted',
          params: { source: '', max_events: 1, max_ms: 100 } };
        const [denied, backoff] = await ask_many(endpoint, [unicode, validShape]);
        assert.equal(denied.error?.code, 'consent_denied', 'unicode token denied cleanly');
        assert.equal(backoff.error?.code, 'busy', 'invalid-token backoff engaged');

        // S2: invalid-version frames are charged against the 10 req/s budget
        // before validation rather than parsed without limit.
        const statuses = [];
        for (let i = 0; i < 12; i += 1) {
          const res = await ask(endpoint, { version: 'bad/1', generation: 1 });
          statuses.push(res.error?.code);
        }
        assert.ok(statuses.includes('busy'), 'malformed frames consume the rate budget');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'advisory latency warnings stay warn-only at n=30',
    fn() {
      // Regression: 5-sample p95/p99 was just the slowest sample, so a budget
      // derived from it was brittle. Warnings are advisory and never fail.
      const source = readFileSync(
        new URL('../../scripts/latency-baseline.mjs', import.meta.url), 'utf8');
      assert.ok(source.includes('STRDL_LATENCY_ITERATIONS || 30'),
        'defaults to 30 fresh loopback connections');
      assert.ok(source.includes('if (invokedDirectly)'),
        'importing the harness never launches a real listener');
      assert.deepEqual(ADVISORY_BUDGET_MS, { p50: 250, p95: 1000, p99: 1000 });
      assert.deepEqual(advisory_warnings('warm requests', Array(30).fill(100)), []);
      const warnings = advisory_warnings('warm requests', [
        ...Array(28).fill(100), 300, 1200,
      ]);
      assert.equal(warnings.length, 1, 'only p99 exceeded');
      assert.ok(warnings[0].includes('[ADVISORY WARN]') && warnings[0].includes('p99=1200.00ms'),
        'warning names the percentile and limit');
      const perf = readFileSync(
        new URL('../advisory/perf.lua', import.meta.url), 'utf8');
      assert.ok(perf.includes('R142_ADVISORY_P99_MS = 2.0'),
        'Lua-side eval/auto-eval p99 has a 2ms advisory ceiling');
      assert.ok(perf.includes('ADVISORY WARN'), 'Lua-side warning is explicit');
    },
  },
];
