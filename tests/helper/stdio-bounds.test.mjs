/**
 * Deterministic bounds tests for helper stdio and log messages (R-127).
 *
 * Verifies that oversized stdin lines are dropped with a warning and that
 * normalised log messages are truncated before entering the event stream.
 * No helper process, browser or network is involved.
 *
 * @module tests.helper.stdio-bounds
 */
import assert from 'node:assert/strict';
import { createDispatcher, handleLine } from '../../runtime-helper/index.mjs';
import { attachPageEvents } from '../../runtime-helper/events.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

export default [
  {
    name: 'handleLine drops oversized stdin lines without dispatching',
    fn: async () => {
      /** @type {Array<Record<string, any>>} */
      const emitted = [];
      const dispatcher = createDispatcher({ emit: (e) => emitted.push(e) });
      try {
        await handleLine('x'.repeat(9 * 1024 * 1024), dispatcher, (e) => emitted.push(e));
        const warning = emitted.find((e) => e.event === 'log' && e.params?.data?.code === 'line_too_large');
        assert.ok(warning, 'oversized line produces a structured warning');
        assert.equal(warning.params.level, 'warn');
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'page log detail truncates oversized messages',
    fn: async () => {
      const exposed = new Map();
      /** @type {Array<Record<string, any>>} */
      const emitted = [];
      const page = {
        on() {},
        off() {},
        async exposeFunction(/** @type {string} */ name, /** @type {Callable} */ handler) {
          exposed.set(name, handler);
        },
        async addInitScript() {},
        async removeExposedFunction(/** @type {string} */ name) {
          exposed.delete(name);
        },
      };
      const detach = await attachPageEvents(page, (e) => emitted.push(e), 'unit');
      try {
        exposed.get('__strdlEmitLog')('x'.repeat(10000));
        const log = emitted.find((e) => e.event === 'log');
        assert.ok(log, 'page log emitted');
        assert.ok(log.params.message.length < 9000, 'message is bounded');
        assert.ok(log.params.message.endsWith('[truncated]'), 'truncation is explicit');
        assert.equal(request(1, 'hello').method, 'hello', 'normal protocol requests unchanged');
      } finally {
        await detach();
      }
    },
  },
  {
    name: 'Playwright console and pageerror lines obey the log message bound',
    fn: async () => {
      const handlers = new Map();
      /** @type {Array<Record<string, any>>} */
      const emitted = [];
      const page = {
        on(/** @type {string} */ name, /** @type {Callable} */ handler) {
          handlers.set(name, handler);
        },
        off() {},
        async exposeFunction() {},
        async addInitScript() {},
        async removeExposedFunction() {},
      };
      const detach = await attachPageEvents(page, (e) => emitted.push(e), 'unit');
      try {
        handlers.get('console')?.({ text: () => 'c'.repeat(10000) });
        handlers.get('pageerror')?.(new Error('p'.repeat(10000)));
        const logs = emitted.filter((e) => e.event === 'log');
        assert.equal(logs.length, 2, 'both page events emitted a log');
        for (const log of logs) {
          assert.ok(log.params.message.length < 9000, 'console log is bounded');
          assert.ok(log.params.message.endsWith('[truncated]'), 'truncation is explicit');
        }
      } finally {
        await detach();
      }
    },
  },
];
