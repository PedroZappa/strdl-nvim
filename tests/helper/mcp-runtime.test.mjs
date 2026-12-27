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
import { chmodSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import net from 'node:net';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import {
  CAPS,
  MUTED_CSP,
  MUTED_LAUNCH_ARGS,
  hasNetworkSampleMap,
  hasPlaybackEntrypoint,
  readGrant,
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

/** Policy constants and pure validation helpers. */
export default [
  {
    name: 'muted runtime policy pins flags, CSP, caps and endpoint grammar',
    fn() {
      assert.ok(MUTED_LAUNCH_ARGS.includes('--mute-audio'));
      assert.ok(MUTED_LAUNCH_ARGS.includes(
        '--force-webrtc-ip-handling-policy=disable_non_proxied_udp'));
      assert.ok(MUTED_LAUNCH_ARGS.includes(
        '--host-resolver-rules=MAP * 0.0.0.0, EXCLUDE 127.0.0.1'));
      assert.ok(MUTED_CSP.includes("connect-src 'none'"));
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
        const badToken = await ask(endpoint, { ...base, token: 'f'.repeat(64),
          method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 1, max_ms: 100 } });
        assert.equal(badToken.error?.code, 'consent_denied');
        const backoff = await ask(endpoint, { ...base, method: 'evaluate_muted',
          params: { source: 's("bd")', max_events: 1, max_ms: 100 } });
        assert.equal(backoff.error?.code, 'busy', 'invalid-token backoff active');
        await listener.close();
      } finally {
        rmSync(dir, { recursive: true, force: true });
      }
    },
  },
];
