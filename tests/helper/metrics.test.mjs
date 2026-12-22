/**
 * Gating specs for advisory helper metrics and evaluation cancellation.
 *
 * Verifies bounded sample buffers, budget counters, metrics disablement and
 * dispatcher integration, plus the `latest` and control-cancellation policy
 * for queued, started and coalesced evaluations. Fake engines keep every spec
 * deterministic and local: no real browser, visible window, LSP server or
 * network access is used.
 *
 * @module tests.helper.metrics
 */
import assert from 'node:assert/strict';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { METRICS_VERSION, createMetrics } from '../../runtime-helper/metrics.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

/**
 * Advisory budget counters recorded by the metrics helper.
 *
 * @typedef {object} MetricsCounters
 * @property {{triggered: number, completed: number, budget_exceeded: number, cancelled: number}} eval - Evaluation counters.
 * @property {{queued: number, invalid: number, budget_exceeded: number}} frame - Frame counters.
 * @property {{received: number, dispatched: number}} events - Event counters.
 * @property {{priority: number, queued: number, executed: number}} controls - Control counters.
 */

/**
 * Snapshot produced by `makeMetrics().snapshot()`.
 *
 * @typedef {object} MetricsSnapshot
 * @property {string} schema - Snapshot schema version.
 * @property {boolean} advisory - Whether metrics are advisory only.
 * @property {boolean} telemetry - Whether telemetry is enabled.
 * @property {{eval_ms: number, track_metrics: boolean}} budgets - Budget settings.
 * @property {MetricsCounters} counters - Budget counters.
 * @property {{eval: number, events: number}} samples - Bounded sample buffers.
 */

/**
 * Metrics handle returned by `makeMetrics()`.
 *
 * @typedef {object} MetricsHandle
 * @property {Callable} recordEvalTrigger - Count a triggered evaluation.
 * @property {function(number, string): void} recordEval - Record one evaluation.
 * @property {function(string, number): void} recordFrame - Record one frame.
 * @property {function(string, string, number=): void} recordEvent - Record one event.
 * @property {function(string, string): void} recordControl - Record one control.
 * @property {function(): MetricsSnapshot} snapshot - Read a snapshot.
 * @property {Callable} reset - Clear counters and samples.
 */

/**
 * Envelope written to the dispatcher's emit sink.
 *
 * @typedef {object} Envelope
 * @property {string} event - Event name.
 * @property {{state: string}} params - Event payload.
 */

/**
 * Success or failure payload carried by a dispatcher response.
 *
 * @typedef {object} ResponseResult
 * @property {boolean} skipped - Whether work was skipped.
 * @property {string} reason - Reason for a skipped evaluation.
 */

/**
 * Response returned by `dispatcher.dispatch()`.
 *
 * @typedef {object} Response
 * @property {boolean} ok - Success flag.
 * @property {ResponseResult} result - Success payload.
 * @property {{code: string}} error - Failure payload.
 */

/**
 * Dispatcher handle exposing integrated advisory metrics.
 *
 * @typedef {object} Dispatcher
 * @property {function(object): Promise<Response>} dispatch - Dispatch one request.
 * @property {Callable} close - Stop the dispatcher.
 * @property {MetricsSnapshot} metrics - Integrated metrics snapshot.
 */

/**
 * Typed alias for the dispatcher factory used by these specs.
 *
 * @type {function(object): Dispatcher}
 */
const makeDispatcher = /** @type {function(object): Dispatcher} */ (/** @type {unknown} */ (createDispatcher));

/**
 * Typed alias for the metrics factory used by these specs.
 *
 * @type {function(object): MetricsHandle}
 */
const makeMetrics = /** @type {function(object): MetricsHandle} */ (/** @type {unknown} */ (createMetrics));


/**
 * Yield once to the event loop so pending dispatcher work settles.
 *
 * @returns {Promise<void>} Resolves after one `setImmediate` turn.
 */
const flush = () => new Promise((resolve) => setImmediate(resolve));

/**
 * Tiny PNG data URL used as a fake captured visual frame payload.
 */
const PNG_DATA_URL = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAAAAAA6fptVAAAACklEQVR4nGNgAAAAAgABSK+kcQAAAABJRU5ErkJggg==';

export default [
  {
    name: 'helper metrics enforce advisory budgets and bounded samples',
    fn: async () => {
      const metrics = makeMetrics({ evalBudgetMs: 1, frameBudgetMs: 2, trackMetrics: true });
      metrics.recordEvalTrigger();
      metrics.recordEval(3, 'completed');
      metrics.recordEval(0.5, 'completed');
      metrics.recordFrame('queued', 4);
      metrics.recordFrame('invalid', 0);
      metrics.recordEvent('received', 'evaluate');
      metrics.recordEvent('dispatched', 'visual_frame', 5);
      metrics.recordControl('queued', 'stop');
      metrics.recordControl('executed', 'stop');

      const snapshot = metrics.snapshot();
      assert.equal(snapshot.schema, METRICS_VERSION);
      assert.equal(snapshot.advisory, true);
      assert.equal(snapshot.telemetry, false);
      assert.equal(snapshot.budgets.eval_ms, 1);
      assert.equal(snapshot.counters.eval.triggered, 1);
      assert.equal(snapshot.counters.eval.completed, 2);
      assert.equal(snapshot.counters.eval.budget_exceeded, 1);
      assert.equal(snapshot.counters.eval.cancelled, 0);
      assert.equal(snapshot.counters.frame.queued, 1);
      assert.equal(snapshot.counters.frame.invalid, 1);
      assert.equal(snapshot.counters.frame.budget_exceeded, 1);
      assert.equal(snapshot.counters.events.received, 1);
      assert.equal(snapshot.counters.events.dispatched, 1);
      assert.equal(snapshot.counters.controls.priority, 1);
      assert.equal(snapshot.samples.eval, 2);

      for (let index = 0; index < 200; index += 1) {
        metrics.recordEval(0.1, 'completed');
      }
      assert.equal(metrics.snapshot().samples.eval, 128, 'samples stay bounded');

      metrics.reset();
      assert.equal(metrics.snapshot().counters.eval.completed, 0, 'reset clears counters');
      metrics.recordControl('queued', 'stop');
      assert.equal(metrics.snapshot().counters.controls.priority, 1, 'priority survives reset');
    },
  },
  {
    name: 'dispatcher records emitted visual frames in bounded event metrics',
    fn: async () => {
      /** @type {Array<Envelope>} */
      const emitted = [];
      const engine = {
        attach: async () => {},
        detach() {},
        close: async () => {},
        captureFrame: async () => ({ data_url: PNG_DATA_URL, width: 1, height: 1 }),
        patternEvents: async () => null,
      };
      const dispatcher = makeDispatcher({
        emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });
      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      const started = await dispatcher.dispatch(request(3, 'start_visual', {
        source: 'draw',
        fps: 1000,
      }));
      assert.equal(started.ok, true, 'the visual stream started');

      const deadline = Date.now() + 1000;
      while (!emitted.some((entry) => entry.event === 'visual_frame') && Date.now() < deadline) {
        await new Promise((resolve) => setTimeout(resolve, 10));
      }
      const frames = emitted.filter((entry) => entry.event === 'visual_frame');
      assert.ok(frames.length > 0, 'the helper emitted a real visual_frame envelope');
      assert.ok(dispatcher.metrics.counters.events.dispatched >= frames.length);
      assert.ok(dispatcher.metrics.samples.events <= 128, 'event samples stay bounded');

      await dispatcher.dispatch(request(4, 'stop_visual', { source: 'draw' }));
      await dispatcher.close();
    },
  },
  {
    name: 'helper metrics can be disabled without breaking counters',
    fn: async () => {
      const metrics = makeMetrics({ trackMetrics: false });
      metrics.recordEval(20, 'completed');
      const snapshot = metrics.snapshot();
      assert.equal(snapshot.budgets.track_metrics, false);
      assert.equal(snapshot.counters.eval.completed, 1);
      assert.equal(snapshot.counters.eval.budget_exceeded, 0);
    },
  },
  {
    name: 'dispatcher exposes integrated advisory counters',
    fn: async () => {
      const dispatcher = makeDispatcher({ emit: () => {} });
      const hello = await dispatcher.dispatch(request(1, 'hello', {}));
      assert.equal(hello.ok, true);
      const snapshot = dispatcher.metrics;
      assert.equal(snapshot.counters.events.received, 1);
      assert.equal(snapshot.counters.controls.queued, 1);
      assert.equal(snapshot.counters.controls.executed, 1);
      assert.equal(snapshot.telemetry, false);
      await dispatcher.close();
    },
  },
  {
    name: 'a stop control cancels an evaluate before the helper starts it',
    fn: async () => {
      let evaluateCalls = 0;
      const engine = {
        attach: async () => {},
        evaluate: async () => {
          evaluateCalls += 1;
          return { latency_ms: 1 };
        },
        stop: async () => {},
        pause: async () => {},
        hush: async () => {},
      };
      const dispatcher = makeDispatcher({
        emit: () => {},
        engineFactory: async () => engine,
      });
      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));

      const evaluatePromise = dispatcher.dispatch(request(3, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 1, autostart: false },
      }));
      const stopPromise = dispatcher.dispatch(request(4, 'stop', {}));
      const [evaluation, stopped] = await Promise.all([evaluatePromise, stopPromise]);

      assert.equal(stopped.ok, true);
      assert.equal(evaluateCalls, 0, 'stop cancelled the queued helper evaluation');
      assert.equal(evaluation.ok, true);
      assert.equal(evaluation.result.skipped, true);
      assert.equal(evaluation.result.reason, 'control_cancelled');
      assert.equal(dispatcher.metrics.counters.eval.triggered, 1);
      assert.equal(dispatcher.metrics.counters.eval.cancelled, 1);
      await dispatcher.close();
    },
  },
  {
    name: 'a stop control suppresses an already-started evaluation',
    fn: async () => {
      /** @type {Array<Envelope>} */
      const emitted = [];
      let resolveEvaluate = /** @type {Callable} */ (/** @type {unknown} */ (null));
      const engine = {
        attach: async () => {},
        evaluate: () => new Promise((resolve) => { resolveEvaluate = resolve; }),
        stop: async () => {},
        pause: async () => {},
        hush: async () => {},
      };
      const dispatcher = makeDispatcher({
        emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope),
        engineFactory: async () => engine,
      });
      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));

      const evaluationPromise = dispatcher.dispatch(request(3, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 1, autostart: false },
      }));
      await flush();
      assert.equal(typeof resolveEvaluate, 'function', 'the engine evaluation started');

      const stopPromise = dispatcher.dispatch(request(4, 'stop', {}));
      await flush();
      resolveEvaluate({ latency_ms: 5 });
      const [evaluation, stopped] = await Promise.all([evaluationPromise, stopPromise]);

      assert.equal(stopped.ok, true);
      assert.equal(evaluation.result.skipped, true, 'cancelled engine work is not reported as a set');
      assert.equal(evaluation.result.reason, 'control_cancelled');
      const states = emitted
        .filter((envelope) => envelope.event === 'status')
        .map((envelope) => envelope.params.state);
      assert.ok(states.includes('evaluating'), 'the evaluation status was emitted');
      assert.equal(states[states.length - 1], 'ready', 'helper status returns to ready');
      assert.equal(dispatcher.metrics.counters.eval.triggered, 1);
      assert.equal(dispatcher.metrics.counters.eval.cancelled, 1);
      await dispatcher.close();
    },
  },
  {
    name: 'a stop control cancels a coalesced pending evaluation',
    fn: async () => {
      let evaluateCalls = 0;
      let resolveFirst = /** @type {Callable} */ (/** @type {unknown} */ (null));
      const engine = {
        attach: async () => {},
        evaluate: (/** @type {string} */ code) => {
          evaluateCalls += 1;
          if (code === 'first') {
            return new Promise((resolve) => { resolveFirst = resolve; });
          }
          return Promise.resolve({ latency_ms: 1 });
        },
        stop: async () => {},
        pause: async () => {},
        hush: async () => {},
      };
      const dispatcher = makeDispatcher({
        emit: () => {},
        engineFactory: async () => engine,
      });
      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));

      const firstPromise = dispatcher.dispatch(request(3, 'evaluate', {
        code: 'first',
        meta: { bufnr: 1, autostart: false },
      }));
      await flush();
      assert.equal(evaluateCalls, 1, 'the first evaluation is active');

      const secondPromise = dispatcher.dispatch(request(4, 'evaluate', {
        code: 'second',
        meta: { bufnr: 2, autostart: false },
      }));
      const stopPromise = dispatcher.dispatch(request(5, 'stop', {}));
      await flush();
      resolveFirst({ latency_ms: 5 });
      const [firstResponse, secondResponse, stopResponse] = await Promise.all([
        firstPromise,
        secondPromise,
        stopPromise,
      ]);
      await flush();
      await flush();

      assert.equal(stopResponse.ok, true);
      assert.equal(firstResponse.error.code, 'eval_superseded', 'the older eval was coalesced');
      assert.equal(secondResponse.result.skipped, true, 'the pending eval was cancelled');
      assert.equal(secondResponse.result.reason, 'control_cancelled');
      assert.equal(evaluateCalls, 1, 'the pending eval never reached the engine');
      assert.equal(dispatcher.metrics.counters.eval.cancelled, 2);
      await dispatcher.close();
    },
  },
];
