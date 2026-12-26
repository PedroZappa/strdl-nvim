/**
 * Deterministic specs for the bounded opt-in WebSocket signal bridge.
 *
 * Uses a fake WebSocket constructor and fake `signal` / `log` seams; no real
 * browser, socket, network or audio runtime is involved.
 *
 * @module tests.helper.websocket-bridge
 */
import assert from 'node:assert/strict';
import {
  WEBSOCKET_LOG_CODE,
  WEBSOCKET_MAX_CONNECTIONS,
  WEBSOCKET_MAX_MESSAGE_BYTES,
  WEBSOCKET_MAX_RECONNECTS,
  createWebsocketRegistry,
  extractWebsocketAddresses,
  normalizeWebsocketAddress,
  parseWebsocketMessage,
  websocketPolicyError,
} from '../../runtime-helper/public/websocket-bridge.mjs';

/**
 * Minimal fake WebSocket with event listeners and close tracking.
 */
class FakeSocket {
  /**
   * @param {string} url - Normalized address.
   */
  constructor(url) {
    this.url = url;
    this.closed = false;
    /** @type {Record<string, Callable[]>} */
    this.listeners = {};
  }

  /**
   * @param {string} type - Event name.
   * @param {Callable} handler - Listener.
   * @returns {void} No return value.
   */
  addEventListener(type, handler) {
    (this.listeners[type] ||= []).push(handler);
  }

  /**
   * @param {string} type - Event name.
   * @param {object} [event={}] - Event payload.
   * @returns {void} No return value.
   */
  emit(type, event = {}) {
    for (const handler of this.listeners[type] || []) handler(event);
  }

  /**
   * Close like a real browser WebSocket: asynchronously emit `close`.
   *
   * @returns {void} No return value.
   */
  close() {
    this.closed = true;
    queueMicrotask(() => this.emit('close'));
  }
}

export default [
  {
    name: 'address validation allows arbitrary ws/wss hosts and rejects unsafe forms',
    fn() {
      assert.deepEqual(normalizeWebsocketAddress('ws://127.0.0.1:3000/state'),
        { ok: true, url: 'ws://127.0.0.1:3000/state' });
      assert.deepEqual(normalizeWebsocketAddress('wss://example.org/feed'),
        { ok: true, url: 'wss://example.org/feed' });
      assert.equal(normalizeWebsocketAddress('http://example.org').reason, 'invalid_scheme');
      assert.equal(normalizeWebsocketAddress('ws://user:pw@example.org').reason, 'invalid_address');
      assert.equal(normalizeWebsocketAddress('ws://example.org/#frag').reason, 'invalid_address');
      assert.equal(normalizeWebsocketAddress('ws://').reason, 'invalid_address');
      assert.equal(normalizeWebsocketAddress(42).reason, 'invalid_address');
      assert.equal(normalizeWebsocketAddress('w'.repeat(600)).reason, 'invalid_address');
    },
  },
  {
    name: 'message parsing bounds size and rejects non-JSON',
    fn() {
      const ok = parseWebsocketMessage('{"note":60}');
      assert.equal(ok.ok, true);
      assert.deepEqual(ok.value, { note: 60 });
      assert.equal(parseWebsocketMessage('not json').reason, 'invalid_json');
      assert.equal(parseWebsocketMessage('x'.repeat(WEBSOCKET_MAX_MESSAGE_BYTES + 1)).reason,
        'message_too_large');
      assert.equal(parseWebsocketMessage(Buffer.from('{}')).reason, 'message_too_large');
      assert.equal(parseWebsocketMessage('"' + 'a'.repeat(WEBSOCKET_MAX_MESSAGE_BYTES) + '"').reason,
        'message_too_large');
    },
  },
  {
    name: 'policy errors and address extraction are bounded and comment-aware',
    fn() {
      assert.ok(websocketPolicyError(false).includes('runtime.network.websocket = true'));
      assert.ok(websocketPolicyError(true, 'invalid_scheme').includes('ws: or wss:'));
      const addresses = extractWebsocketAddresses([
        '// websocket("ws://ignored:1")',
        '/* websocket("ws://also-ignored:2") */',
        'note("websocket(\'ws://in-string:3\')")',
        'websocket("ws://127.0.0.1:4").note("c4")',
        'websocket(\'wss://example.org:5\')',
        'const t = `websocket("ws://template:6")`',
      ].join('\n'));
      assert.deepEqual(addresses, ['ws://127.0.0.1:4', 'wss://example.org:5']);
    },
  },
  {
    name: 'disabled bridge fails loudly without opening a socket',
    fn() {
      /** @type {FakeSocket[]} */
      const opened = [];
      /**
       * @param {string} url - Normalized address.
       * @returns {FakeSocket} Fake socket instance.
       */
      function WebSocketCtor(url) {
        const socket = new FakeSocket(url);
        opened.push(socket);
        return socket;
      }
      const registry = createWebsocketRegistry({
        enabled: false,
        WebSocketCtor,
        signal: (fn) => fn,
        log: () => {},
      });
      const ws = /** @type {function(unknown): object} */ (
        /** @type {unknown} */ (registry.websocket));
      assert.throws(() => ws('ws://127.0.0.1:9'), /ADR-0076/);
      assert.equal(opened.length, 0);
      assert.equal(/** @type {{enabled: boolean}} */ (registry.status()).enabled, false);
    },
  },
  {
    name: 'enabled bridge bounds connections, messages, reconnects and teardown',
    fn() {
      /** @type {FakeSocket[]} */
      const opened = [];
      /** @type {Array<object>} */
      const logs = [];
      /**
       * @param {string} url - Normalized address.
       * @returns {FakeSocket} Fake socket instance.
       */
      function WebSocketCtor(url) {
        const socket = new FakeSocket(url);
        opened.push(socket);
        return socket;
      }
      const registry = createWebsocketRegistry({
        enabled: true,
        WebSocketCtor,
        signal: (fn) => fn,
        log: (detail) => logs.push(detail),
      });
      const ws = /** @type {function(unknown): function(): unknown} */ (
        /** @type {unknown} */ (registry.websocket));
      const read = ws('ws://127.0.0.1:3000/state');
      assert.deepEqual(read(), {});
      const first = opened[0];
      first.emit('open');
      first.emit('message', { data: '{"note":60}' });
      first.emit('message', { data: 'bad json' });
      first.emit('message', { data: 'x'.repeat(WEBSOCKET_MAX_MESSAGE_BYTES + 1) });
      assert.deepEqual(read(), { note: 60 });
      assert.ok(logs.some((item) => /** @type {Record<string, unknown>} */ (item).data
        && Object.values(/** @type {Record<string, unknown>} */ (
          /** @type {Record<string, unknown>} */ (item).data)).includes(WEBSOCKET_LOG_CODE)));
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 1);
      const readAgain = ws('ws://127.0.0.1:3000/state');
      assert.deepEqual(readAgain(), { note: 60 });
      assert.equal(opened.length, 1, 'same address reuses one socket');

      for (let index = 1; index < WEBSOCKET_MAX_CONNECTIONS; index += 1) {
        ws(`ws://127.0.0.1:${3000 + index}`);
      }
      assert.throws(() => ws('ws://127.0.0.1:9999'), /connection cap/);

      registry.retainOnly(['ws://127.0.0.1:3000/state']);
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 1);
      assert.equal(first.closed, false);
      assert.equal(first.listeners.error !== undefined, true);

      for (let index = 0; index < WEBSOCKET_MAX_RECONNECTS + 1; index += 1) {
        first.emit('error');
        first.emit('close');
      }
      assert.ok(logs.some((item) => String(
        /** @type {{message?: string}} */ (item).message || '').includes('reconnect_limit')));
      registry.closeAll();
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 0);
      assert.equal(/** @type {{values: number}} */ (registry.status()).values, 0);
    },
  },
  {
    name: 'intentional teardown does not reconnect or leak query secrets in logs',
    async fn() {
      /** @type {FakeSocket[]} */
      const opened = [];
      /** @type {Array<object>} */
      const logs = [];
      /**
       * @param {string} url - Normalized address.
       * @returns {FakeSocket} Fake socket instance.
       */
      function WebSocketCtor(url) {
        const socket = new FakeSocket(url);
        opened.push(socket);
        return socket;
      }
      const registry = createWebsocketRegistry({
        enabled: true,
        WebSocketCtor,
        signal: (fn) => fn,
        log: (detail) => logs.push(detail),
      });
      const ws = /** @type {function(unknown): function(): unknown} */ (
        /** @type {unknown} */ (registry.websocket));
      const read = ws('ws://127.0.0.1:3000/state?token=secret');
      const socket = opened[0];
      socket.emit('open');
      socket.emit('message', { data: '{"note":60}' });
      assert.deepEqual(read(), { note: 60 });
      assert.ok(logs.every((item) => !String(
        /** @type {{message?: string}} */ (item).message || '').includes('token=secret')),
      'WebSocket lifecycle logs omit query strings');
      registry.closeAll();
      await new Promise((resolve) => setTimeout(resolve, 300));
      assert.equal(opened.length, 1, 'closing a socket never schedules a reconnect');
      assert.ok(logs.some((item) => {
        const detail = /** @type {{data?: {code?: string, action?: string}}} */ (item);
        return detail.data?.code === WEBSOCKET_LOG_CODE
          && detail.data?.action === 'disconnected';
      }), 'intentional teardown still emits the disconnected lifecycle log');
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 0);
      assert.deepEqual(read(), {}, 'closed socket values are cleared');
    },
  },
  {
    name: 'retainOnly normalizes literal addresses and cancels pending reconnects',
    async fn() {
      /** @type {FakeSocket[]} */
      const opened = [];
      /**
       * @param {string} url - Normalized address.
       * @returns {FakeSocket} Fake socket instance.
       */
      function WebSocketCtor(url) {
        const socket = new FakeSocket(url);
        opened.push(socket);
        return socket;
      }
      const registry = createWebsocketRegistry({
        enabled: true,
        WebSocketCtor,
        signal: (fn) => fn,
        log: () => {},
      });
      const ws = /** @type {function(unknown): function(): unknown} */ (
        /** @type {unknown} */ (registry.websocket));
      ws('ws://127.0.0.1:3000');
      const socket = opened[0];
      registry.retainOnly(['ws://127.0.0.1:3000']);
      assert.equal(socket.closed, false, 'host-only literal matches its normalized URL');
      socket.emit('close');
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 0);
      registry.retainOnly([]);
      await new Promise((resolve) => setTimeout(resolve, 300));
      assert.equal(opened.length, 1, 'pending reconnect timer is cancelled by retainOnly');
      assert.equal(/** @type {{connections: number}} */ (registry.status()).connections, 0);
    },
  },
];
