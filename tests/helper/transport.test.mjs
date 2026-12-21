/**
 * Deterministic gating specs for read-only clock introspection.
 *
 * Covers the additive `clock` field on the existing `strdl/1` status response
 * with a fake hidden engine. No browser, network or protocol version change is
 * involved; unavailable values must stay null rather than becoming zero/false.
 *
 * @module tests.helper.transport
 */
import assert from 'node:assert/strict';
import { createDispatcher, normalizeClock } from '../../runtime-helper/index.mjs';
import { request } from '../../runtime-helper/protocol.mjs';

/**
 * Build a fake engine with an optional read-only status payload.
 *
 * @param {{clock?: unknown, noStatus?: boolean}} [options={}] - Status knobs.
 * @returns {object} Engine stub implementing only the dispatcher seams used.
 * @private
 */
function transportEngine(options = {}) {
  /** @type {Record<string, unknown>} */
  const engine = {
    /** @returns {object} Empty transport handle. */
    attach() {
      return {};
    },
    /** @returns {void} No value. */
    detach() {},
    /** @returns {Promise<object>} Empty result. */
    async close() {
      return {};
    },
  };
  if (!options.noStatus) {
    /** @returns {Promise<object>} Raw page status. */
    engine.status = async () => ({
      state: 'ready',
      clock: options.clock ?? {
        cps: 1.5, time: 2, started: true, pattern: true,
      },
    });
  }
  return engine;
}

/**
 * Dispatch hello, connect and status against a fake engine.
 *
 * @param {object} engine - Engine stub returned by the factory.
 * @returns {Promise<Record<string, unknown>>} Status result payload.
 * @private
 */
async function statusResult(engine) {
  const dispatcher = createDispatcher({ engineFactory: async () => engine });
  await dispatcher.dispatch(request(1, 'hello', {}));
  await dispatcher.dispatch(request(2, 'connect', { provider: 'headless' }));
  const response = await dispatcher.dispatch(request(3, 'status', {}));
  await dispatcher.close();
  const envelope = /** @type {Record<string, unknown>} */ (
    /** @type {unknown} */ (response));
  return /** @type {Record<string, unknown>} */ (envelope.result || {});
}

export default [
  {
    name: 'clock normalization bounds values and keeps unavailable fields null',
    fn() {
      assert.deepEqual(normalizeClock({
        clock: { cps: 1.5, time: 2, started: true, pattern: true },
      }), { cps: 1.5, time: 2, started: true, pattern: true });
      assert.deepEqual(normalizeClock(null), {
        cps: null, time: null, started: null, pattern: null,
      });
      assert.deepEqual(normalizeClock({ clock: {
        cps: 0, time: -1, started: 'true', pattern: 'yes',
      } }), { cps: null, time: null, started: null, pattern: null });
      assert.deepEqual(normalizeClock({ clock: {
        cps: Number.NaN, time: Number.POSITIVE_INFINITY, started: false, pattern: false,
      } }), { cps: null, time: null, started: false, pattern: false });
    },
  },
  {
    name: 'status exposes normalized clock without a new protocol method',
    async fn() {
      const result = await statusResult(transportEngine());
      assert.deepEqual(result.clock, {
        cps: 1.5, time: 2, started: true, pattern: true,
      });
      assert.equal(result.state, 'ready');
      assert.equal(result.provider, 'headless');
    },
  },
  {
    name: 'status reports null clock fields when the engine has no status',
    async fn() {
      const result = await statusResult(transportEngine({ noStatus: true }));
      assert.deepEqual(result.clock, {
        cps: null, time: null, started: null, pattern: null,
      });
    },
  },
];
