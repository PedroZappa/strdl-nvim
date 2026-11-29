import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { attachPageEvents } from '../../runtime-helper/events.mjs';

export default [
  {
    name: 'strudel.log custom events bridge into structured log envelopes',
    async fn() {
      const emitted = [];
      const listeners = new Map();
      const exposed = new Map();
      let initScript = null;
      const page = {
        on(name, handler) {
          listeners.set(name, handler);
        },
        off(name, handler) {
          if (listeners.get(name) === handler) {
            listeners.delete(name);
          }
        },
        async exposeFunction(name, handler) {
          exposed.set(name, handler);
        },
        async addInitScript(handler) {
          initScript = handler;
        },
        async removeExposedFunction(name) {
          exposed.delete(name);
        },
      };

      const detach = await attachPageEvents(page, (envelope) => emitted.push(envelope), 'unit');
      assert.equal(typeof exposed.get('__strdlEmitLog'), 'function', 'log binding is exposed');
      assert.equal(typeof initScript, 'function', 'page listener is installed before load');

      const previousWindow = globalThis.window;
      const previousDocument = globalThis.document;
      const windowListeners = new Map();
      const documentListeners = new Map();
      globalThis.window = {
        addEventListener(name, handler) {
          windowListeners.set(name, handler);
        },
        __strdlEmitLog: (...args) => exposed.get('__strdlEmitLog')(...args),
      };
      globalThis.document = {
        addEventListener(name, handler) {
          documentListeners.set(name, handler);
        },
      };
      try {
        initScript();
        const handler = windowListeners.get('strudel.log');
        assert.equal(typeof handler, 'function', 'init script listens on window');
        handler({ detail: { level: 'warn', message: 'pattern failed', data: { code: 'log_test' } } });
        handler({ detail: 'plain log' });

        const documentHandler = documentListeners.get('strudel.log');
        assert.equal(typeof documentHandler, 'function', 'init script listens on document');
        documentHandler({ detail: { message: 'strudel error', type: 'error:foo' } });
      } finally {
        globalThis.window = previousWindow;
        globalThis.document = previousDocument;
      }

      await new Promise((resolve) => setImmediate(resolve));
      const logs = emitted.filter((entry) => entry.event === 'log' && entry.params.session === 'unit');
      assert.equal(logs.length, 3);
      assert.deepEqual(logs[0].params, {
        level: 'warn',
        message: 'pattern failed',
        data: { code: 'log_test' },
        session: 'unit',
      });
      assert.equal(logs[1].params.level, 'info', 'string details default to info');
      assert.equal(logs[1].params.message, 'plain log');
      assert.equal(logs[2].params.level, 'error', 'strudel type maps to log level');
      assert.deepEqual(logs[2].params.data, { type: 'error:foo' });

      detach();
      assert.equal(exposed.has('__strdlEmitLog'), false, 'detach removes the log binding');
    },
  },
  {
    name: 'hidden page emits strudel.log custom events for its log buffer',
    async fn() {
      const pagePath = fileURLToPath(new URL('../../runtime-helper/public/index.html', import.meta.url));
      const source = await readFile(pagePath, 'utf8');
      assert.match(source, /new CustomEvent\(['"]strudel\.log['"]/, 'page dispatches runtime logs');
      assert.match(source, /detail:\s*\{[^}]*level:[^}]*message:/, 'event detail is structured');
    },
  },
  {
    name: 'hidden page sets mirror code before evaluating',
    async fn() {
      const pagePath = fileURLToPath(new URL('../../runtime-helper/public/index.html', import.meta.url));
      const source = await readFile(pagePath, 'utf8');
      assert.match(
        source,
        /editor\.setCode\(code\);[\s\S]{0,400}editor\.(?:repl\.evaluate\(code, autostart, shouldHush\)|evaluate\(autostart\))/,
        'mirror code is set before Strudel evaluates it',
      );
    },
  },
];
