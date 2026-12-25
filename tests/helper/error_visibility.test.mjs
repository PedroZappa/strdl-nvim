/**
 * Deterministic regression specs for user-visible helper diagnostics.
 *
 * Ensures hidden-page startup/visual failures, inline PNG write failures,
 * MIDI refusal, OSC peer errors and status probe failures emit structured
 * `log` events or protocol errors instead of being swallowed silently.
 * No real browser, network or visible window is involved.
 *
 * @module tests.helper.error_visibility
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

import { attachPageEvents } from '../../runtime-helper/events.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { createMidiController } from '../../runtime-helper/midi.mjs';
import { createOscController } from '../../runtime-helper/osc.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

/**
 * Shape of the diagnostic envelopes inspected by these specs.
 *
 * @typedef {object} DiagnosticEnvelope
 * @property {string} [event] - Envelope event name (helper protocol).
 * @property {string} [type] - Envelope event name (page bridge).
 * @property {{level?: string, message?: string, data?: Record<string, unknown>}} [params] - Event detail.
 */

/**
 * Record one emitted envelope in a typed diagnostic list.
 *
 * @param {DiagnosticEnvelope[]} list - Target list.
 * @param {unknown} envelope - Emitted envelope.
 * @returns {void} No return value.
 * @private
 */
function pushEnvelope(list, envelope) {
  list.push(/** @type {DiagnosticEnvelope} */ (envelope));
}

export default [
  {
    name: 'inline image write failures emit a structured warn log',
    async fn() {
      /** @type {DiagnosticEnvelope[]} */
      const events = [];
      /** @type {Record<string, Callable>} */
      const bindings = {};
      const page = {
        on() {}, off() {}, addInitScript: async () => {},
        /** @param {string} name @param {Callable} fn @returns {Promise<void>} */
        async exposeFunction(name, fn) { bindings[name] = fn; },
      };
      const detach = await attachPageEvents(page, (envelope) => pushEnvelope(events, envelope));
      try {
        const emitImage = bindings.__strdlEmitInlineImage;
        assert.equal(typeof emitImage, 'function', 'inline image binding is installed');
        await emitImage({
          widget_type: '_pianoroll', widget_key: 'widget_1', seq: 1,
          data_url: 'data:image/png;base64,aGVsbG8=', width: 64, height: 64,
          source: 'canvas',
        });
        const warn = events.find((item) =>
          item.event === 'log' && item.params?.data?.code === 'inline_image_failed');
        assert.ok(warn, 'malformed PNG write emits inline_image_failed');
        assert.equal(warn.params?.level, 'warn');
        assert.equal(events.filter((item) => item.type === 'visual_image').length, 0,
          'no visual_image event is emitted for an invalid PNG');
      } finally {
        await detach();
      }
    },
  },
  {
    name: 'hidden page logs startup and visual-stream degradation codes',
    fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      for (const code of [
        'pattern_events_failed', 'repl_init_degraded', 'draw_unavailable',
        'widget_capture_failed', 'canvas_capture_failed', 'inline_frame_failed',
        'soundfont_url_invalid',
      ]) {
        assert.ok(html.includes(`'${code}'`), `hidden page reports ${code}`);
      }
      assert.ok(html.includes('function logWarnOnce('),
        'hidden page uses a rate-limited warning helper');
    },
  },
  {
    name: 'MIDI enable refusal surfaces io_unavailable with the page reason',
    async fn() {
      const midi = /** @type {{configure: function(object): Promise<unknown>}} */ (
        /** @type {unknown} */ (createMidiController({
          engine: {
            configureMidi: async () => ({ applied: { enable: false, reason: 'SecurityError' } }),
          },
        })));
      await assert.rejects(
        () => midi.configure({ enable: true }),
        (error) => {
          const detail = /** @type {{code?: string, message?: string}} */ (error);
          return detail.code === 'io_unavailable'
            && String(detail.message).includes('SecurityError');
        },
        'denied WebMIDI access fails loudly with the reason',
      );
    },
  },
  {
    name: 'OSC peer socket errors reach the onPeerError diagnostic sink',
    fn() {
      /** @type {Array<string>} */
      const errors = [];
      const OriginalWebSocket = globalThis.WebSocket;
      /**
       * Fake WebSocket that emits an error on listener registration.
       *
       * @class
       */
      class FailingWebSocket {
        /**
         * @param {string} type - Event name.
         * @param {function(object): void} handler - Event listener.
         * @returns {void} No return value.
         */
        addEventListener(type, handler) {
          if (type === 'error') handler({ message: 'connection refused' });
        }
        /** @returns {void} No return value. */
        close() {}
      }
      globalThis.WebSocket = /** @type {typeof WebSocket} */ (
        /** @type {unknown} */ (FailingWebSocket));
      try {
        const osc = /** @type {{configure: function(object): unknown, close: function(): void}} */ (
          /** @type {unknown} */ (createOscController({
            io: { osc: { enable: false, host: '127.0.0.1', port: 8080 } },
            onPeerError: (message) => errors.push(message),
          })));
        osc.configure({ enable: true });
        assert.equal(errors.length, 1, 'peer error is reported once');
        assert.ok(errors[0].includes('connection refused'), 'error carries peer detail');
        osc.close();
      } finally {
        globalThis.WebSocket = OriginalWebSocket;
      }
    },
  },
  {
    name: 'status probe failure emits status_probe_failed log',
    async fn() {
      /** @type {DiagnosticEnvelope[]} */
      const events = [];
      const dispatcher = createDispatcher({
        emit: (envelope) => pushEnvelope(events, envelope),
        engineFactory: async () => ({
          status: async () => { throw new Error('transport detached'); },
          close: async () => ({}),
        }),
      });
      try {
        dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', { provider: 'headless' }));
        const result = /** @type {{ok?: boolean}} */ (
          /** @type {unknown} */ (await dispatcher.dispatch(request(3, 'status', {}))));
        assert.equal(result.ok, true, 'status still returns the documented null-clock shape');
        const warn = events.find((item) =>
          item.event === 'log' && item.params?.data?.code === 'status_probe_failed');
        assert.ok(warn, 'status probe failure emits a structured warn log');
        assert.ok(String(warn.params?.data?.message ?? warn.params?.message ?? '')
          .includes('transport detached'), 'error detail is preserved');
      } finally {
        await dispatcher.close();
      }
    },
  },
];
