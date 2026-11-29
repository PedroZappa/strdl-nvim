import assert from 'node:assert/strict';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

function makeEngine(evaluateImpl = async () => ({ ok: true, eval_error: null, latency_ms: 5 })) {
  const calls = {
    evaluate: [],
    stop: 0,
    pause: 0,
    hush: 0,
    tempo: [],
    mute: [],
    logs: 0,
    detach: 0,
    close: 0,
  };

  return {
    calls,
    async evaluate(code, meta) {
      calls.evaluate.push({ code, meta });
      return evaluateImpl(code, meta);
    },
    async stop() {
      calls.stop += 1;
      return {};
    },
    async pause() {
      calls.pause += 1;
      return {};
    },
    async hush() {
      calls.hush += 1;
      return {};
    },
    async tempo(bpm) {
      calls.tempo.push(bpm);
      return {};
    },
    async mute(state) {
      calls.mute.push(state);
      return {};
    },
    async logs() {
      calls.logs += 1;
      return [{ level: 'info', message: 'ok' }];
    },
    detach() {
      calls.detach += 1;
    },
    async close() {
      calls.close += 1;
      return {};
    },
  };
}

function makeDeferredEngine() {
  const calls = [];
  return {
    calls,
    async evaluate(code, meta) {
      let resolve;
      const promise = new Promise((done) => {
        resolve = done;
      });
      calls.push({ code, meta, resolve });
      return promise;
    },
  };
}

async function flush() {
  await new Promise((resolve) => setImmediate(resolve));
}

export default [
  {
    name: 'handshake reports versions and capabilities without starting a browser',
    async fn() {
      const emitted = [];
      let browserLaunches = 0;
      const dispatcher = createDispatcher({
        emit: (envelope) => emitted.push(envelope),
        browserFactory: async () => {
          browserLaunches += 1;
          throw new Error('browser must not start during hello');
        },
      });

      const response = await dispatcher.dispatch(request(1, 'hello', {}));
      assert.equal(response.ok, true);
      assert.equal(response.result.protocol_version, 'strdl/1');
      assert.equal(response.result.helper_version, '0.1.0');
      assert.ok(Array.isArray(response.result.capabilities.visual_sources));
      assert.deepEqual(response.result.capabilities.layouts, ['float', 'split', 'buffer', 'focus']);
      assert.equal(browserLaunches, 0);
      assert.equal(emitted.some((item) => item.event === 'status' && item.params.handshake === true), true);

      const beforeHello = createDispatcher({ emit: () => {} });
      const refused = await beforeHello.dispatch(request(1, 'stop', {}));
      assert.equal(refused.ok, false);
      assert.equal(refused.error.code, 'hello_required');
      await dispatcher.close();
      await beforeHello.close();
    },
  },
  {
    name: 'helper enforces consent independently of the client',
    async fn() {
      const engine = makeEngine();
      let browserLaunches = 0;
      const dispatcher = createDispatcher({
        emit: () => {},
        engineFactory: async () => engine,
        browserFactory: async () => {
          browserLaunches += 1;
          throw new Error('browser factory is not used with an injected engine');
        },
      });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      const deniedConsent = await dispatcher.dispatch(request(3, 'consent', { autoplay: false }));
      assert.equal(deniedConsent.result.granted, false);

      const deniedEval = await dispatcher.dispatch(request(4, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 10, autostart: true },
      }));
      assert.equal(deniedEval.ok, false);
      assert.equal(deniedEval.error.code, 'autoplay_consent_required');
      assert.equal(engine.calls.evaluate.length, 0);

      const granted = await dispatcher.dispatch(request(5, 'consent', { autoplay: true }));
      assert.equal(granted.result.granted, true);
      assert.equal(dispatcher.consent, 'granted');

      const accepted = await dispatcher.dispatch(request(6, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 11, scope: 'buffer', autostart: true, should_hush: true },
      }));
      assert.equal(accepted.ok, true);
      assert.equal(engine.calls.evaluate.length, 1);
      assert.equal(engine.calls.evaluate[0].meta.bufnr, 11);
      assert.equal(engine.calls.evaluate[0].meta.should_hush, true);
      assert.equal(browserLaunches, 0);
      await dispatcher.close();
    },
  },
  {
    name: 'hidden browser factory receives headless launch options',
    async fn() {
      const calls = { launch: null, goto: null, waits: 0, closes: 0 };
      const page = {
        async goto(url, options) {
          calls.goto = { url, options };
        },
        async waitForFunction() {
          calls.waits += 1;
        },
      };
      const browser = {
        async newPage() {
          return page;
        },
        async version() {
          return 'test-chromium';
        },
        async close() {
          calls.closes += 1;
        },
      };

      const opened = await createBrowser({
        url: 'about:blank',
        chromiumFactory: async (options) => {
          calls.launch = options;
          return browser;
        },
      });

      assert.equal(calls.launch.headless, true);
      assert.equal(calls.launch.executablePath, undefined);
      assert.deepEqual(calls.launch.args, []);
      assert.equal(calls.goto.url, 'about:blank');
      assert.equal(calls.goto.options.waitUntil, 'domcontentloaded');
      assert.equal(calls.waits, 1);
      assert.equal(await opened.version(), 'test-chromium');
      await opened.close();
      assert.equal(calls.closes, 1);
    },
  },
  {
    name: 'control methods dispatch with validated parameters',
    async fn() {
      const engine = makeEngine();
      const dispatcher = createDispatcher({ emit: () => {}, engineFactory: async () => engine });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      await dispatcher.dispatch(request(3, 'stop', {}));
      await dispatcher.dispatch(request(4, 'pause', {}));
      await dispatcher.dispatch(request(5, 'hush', {}));
      await dispatcher.dispatch(request(6, 'tempo', { bpm: 120 }));
      await dispatcher.dispatch(request(7, 'mute', { state: true }));
      const logs = await dispatcher.dispatch(request(8, 'logs', {}));

      assert.equal(engine.calls.stop, 1);
      assert.equal(engine.calls.pause, 1);
      assert.equal(engine.calls.hush, 1);
      assert.deepEqual(engine.calls.tempo, [120]);
      assert.deepEqual(engine.calls.mute, [true]);
      assert.equal(logs.result.entries.length, 1);

      const badTempo = await dispatcher.dispatch(request(9, 'tempo', { bpm: 0 }));
      const badMute = await dispatcher.dispatch(request(10, 'mute', { state: 'yes' }));
      assert.equal(badTempo.error.code, 'invalid_params');
      assert.equal(badMute.error.code, 'invalid_params');

      await dispatcher.dispatch(request(11, 'disconnect', {}));
      assert.equal(engine.calls.detach, 1);
      assert.equal(engine.calls.close, 0, 'disconnect does not close the engine');

      await dispatcher.dispatch(request(12, 'quit', {}));
      assert.equal(engine.calls.close, 1, 'quit closes the engine');
      await dispatcher.close();
    },
  },
  {
    name: 'eval errors emit one structured eval_error event',
    async fn() {
      const emitted = [];
      const engine = makeEngine(async () => {
        throw new Error('boom');
      });
      const dispatcher = createDispatcher({
        emit: (envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      const response = await dispatcher.dispatch(request(3, 'evaluate', {
        code: 'note("oops")',
        meta: { bufnr: 9, autostart: false },
      }));

      assert.equal(response.ok, false);
      assert.equal(response.error.code, 'eval_error');
      const errorEvents = emitted.filter((item) => item.event === 'eval_error');
      assert.equal(errorEvents.length, 1);
      assert.equal(errorEvents[0].params.message, 'boom');
      assert.equal(errorEvents[0].params.session, 'default');
      await dispatcher.close();
    },
  },
  {
    name: 'helper coalesces evals and supersedes the active request once',
    async fn() {
      const emitted = [];
      const engine = makeDeferredEngine();
      const dispatcher = createDispatcher({
        emit: (envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      const first = dispatcher.dispatch(request(3, 'evaluate', {
        code: 'first',
        meta: { bufnr: 1, autostart: false },
      }));
      const second = dispatcher.dispatch(request(4, 'evaluate', {
        code: 'second',
        meta: { bufnr: 2, autostart: false },
      }));

      assert.equal(engine.calls.length, 1);
      const firstResponse = await first;
      assert.equal(firstResponse.ok, false);
      assert.equal(firstResponse.error.code, 'eval_superseded');

      engine.calls[0].resolve({ ok: true, eval_error: null, latency_ms: 1 });
      await flush();
      assert.equal(engine.calls.length, 2);

      engine.calls[1].resolve({ ok: true, eval_error: null, latency_ms: 2 });
      const secondResponse = await second;
      assert.equal(secondResponse.ok, true);
      assert.equal(secondResponse.result.latency_ms, 2);

      const successIds = emitted
        .filter((item) => item.ok === true && item.result && item.result.latency_ms !== undefined)
        .map((item) => item.id);
      assert.deepEqual(successIds, [4], 'superseded eval has no success response');
      await dispatcher.close();
    },
  },
];
