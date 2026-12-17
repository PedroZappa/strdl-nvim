/**
 * Deterministic unit gate for the `strdl/1` wire protocol and dispatcher.
 *
 * Pins envelope builders, strict version and JSON validation, the dispatcher's
 * error responses, and a dependency-free stdio handshake with the local helper.
 * The only process spawned is `runtime-helper/index.mjs` via Node; no real
 * browser, visible window, LSP server, Telescope picker, network listener or
 * telemetry is involved, so this suite is local and reproducible in the gate.
 *
 * @module tests.helper.protocol
 */
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import {
  VERSION,
  ProtocolError,
  assertVersion,
  decode,
  event,
  failure,
  isRequest,
  request,
  serialize,
  success,
} from '../../runtime-helper/protocol.mjs';
import { createDispatcher, handleLine } from '../../runtime-helper/index.mjs';

const helperPath = fileURLToPath(new URL('../../runtime-helper/index.mjs', import.meta.url));

/** Envelope, validation, dispatcher and stdio handshake cases. */

/**
 * Envelope collected from the stdio helper's sinks.
 *
 * @typedef {object} Envelope
 * @property {string} [event] - Event name for log envelopes.
 * @property {{level: string, data: {code: string}}} params - Event payload.
 * @property {number} [id] - Response request id.
 * @property {boolean} [ok] - Success flag.
 * @property {{code: string}} error - Failure payload.
 */

/**
 * Dispatcher handle created by the hidden runtime helper.
 *
 * @typedef {object} ProtocolDispatcher
 * @property {Callable} close - Stop the dispatcher.
 */

/**
 * Typed alias for the dispatcher factory used by this spec.
 *
 * @type {function(object): ProtocolDispatcher}
 */
const makeDispatcher = /** @type {function(object): ProtocolDispatcher} */ (/** @type {unknown} */ (createDispatcher));

export default [
  {
    name: 'protocol helpers build strict strdl/1 envelopes',
    fn() {
      assert.equal(VERSION, 'strdl/1');

      const envelope = request(7, 'hello', []);
      assert.deepEqual(envelope, { version: VERSION, id: 7, method: 'hello', params: {} });
      assert.equal(isRequest(envelope), true);

      const ok = success(7, { state: 'ready' });
      assert.deepEqual(ok, { version: VERSION, id: 7, ok: true, result: { state: 'ready' } });

      const err = failure(7, 'bad_request', 'nope', true);
      assert.deepEqual(err, {
        version: VERSION,
        id: 7,
        ok: false,
        error: { code: 'bad_request', message: 'nope', retryable: true },
      });

      const notice = event('status', { state: 'ready' });
      assert.deepEqual(notice, {
        version: VERSION,
        event: 'status',
        params: { state: 'ready' },
      });

      assert.equal(serialize(notice), `${JSON.stringify(notice)}\n`);
      assert.deepEqual(decode(JSON.stringify(envelope)), envelope);
      assert.equal(isRequest({ version: VERSION, method: 'hello' }), false);
    },
  },
  {
    name: 'protocol rejects malformed JSON and unknown versions',
    fn() {
      assert.throws(
        () => decode('{not json'),
        (error) => error instanceof ProtocolError && error.code === 'malformed_message',
      );
      assert.throws(
        () => decode('[]'),
        (error) => error instanceof ProtocolError && error.code === 'malformed_message',
      );
      assert.throws(
        () => assertVersion({ version: 'strdl/2', id: 1, method: 'hello' }),
        (error) => error instanceof ProtocolError && error.code === 'protocol_version_mismatch',
      );
    },
  },
  {
    name: 'handleLine logs malformed lines and answers unknown versions',
    async fn() {
      /** @type {Array<Envelope>} */
      const emitted = [];
      const dispatcher = makeDispatcher({ emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope) });

      await handleLine('{not json', dispatcher, (/** @type {Envelope} */ envelope) => emitted.push(envelope));
      assert.equal(emitted.length, 1);
      assert.equal(emitted[0].event, 'log');
      assert.equal(emitted[0].params.level, 'warn');
      assert.equal(emitted[0].params.data.code, 'malformed_message');

      emitted.length = 0;
      await handleLine(
        JSON.stringify({ version: 'strdl/2', id: 12, method: 'hello', params: {} }),
        dispatcher,
        (/** @type {Envelope} */ envelope) => emitted.push(envelope),
      );
      const mismatch = /** @type {Envelope} */ (emitted.find((item) => item.id === 12 && item.ok === false));
      assert.ok(mismatch, 'unknown version receives a failure response');
      assert.equal(mismatch.error.code, 'protocol_version_mismatch');
      await dispatcher.close();
    },
  },
  {
    name: 'stdio helper completes a dependency-free versioned handshake',
    async fn() {
      const child = spawn(process.execPath, [helperPath], {
        stdio: ['pipe', 'pipe', 'pipe'],
      });
      const lines = createInterface({ input: child.stdout });

      try {
        const response = new Promise((resolve, reject) => {
          lines.on('line', (line) => {
            const envelope = JSON.parse(line);
            if (envelope.id === 1) {
              resolve(envelope);
            }
          });
          child.once('error', reject);
        });

        child.stdin.write(`${JSON.stringify(request(1, 'hello', {}))}\n`);
        const envelope = await response;

        assert.equal(envelope.version, VERSION);
        assert.equal(envelope.ok, true);
        assert.equal(envelope.result.protocol_version, VERSION);
        assert.equal(typeof envelope.result.helper_version, 'string');
        assert.equal(typeof envelope.result.chromium_version, 'string');
        assert.ok(envelope.result.capabilities, 'capabilities are reported');
        assert.equal(typeof envelope.result.strudel_packages['@strudel/web'], 'string');

        child.stdin.end();
        await once(child, 'exit');
      } finally {
        lines.close();
        if (child.exitCode === null) {
          child.kill();
        }
      }
    },
  },
];
