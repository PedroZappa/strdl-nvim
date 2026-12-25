/**
 * Gating specs for helper I/O: exports, OSC/MIDI gates and audio knobs.
 *
 * Drives `makeDispatcher()` and `handleLine()` with a fake engine, fake OSC
 * and MIDI peers and temporary directories. Covers capability advertisement,
 * opt-in export paths, RIFF/WAV byte output and path containment, event-log
 * redaction, and version-dependent audio settings. All I/O is local and
 * deterministic: no real browser, visible window, LSP server, network socket
 * or MIDI device is involved, and temporary files are removed after use.
 *
 * @module tests.helper.io
 */
import assert from 'node:assert/strict';
import { access, mkdir, mkdtemp, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { createDispatcher, handleLine } from '../../runtime-helper/index.mjs';
import { request, serialize } from '../../runtime-helper/protocol.mjs';
import { oscWebSocketUrl } from '../../runtime-helper/osc.mjs';
import { createOscPeer } from '../harness/osc_peer.mjs';

/**
 * Recording fake engine used by the I/O specs.
 *
 * @typedef {object} IoEngine
 * @property {Array<{method: string, options?: object, payload?: {data?: string, mime?: string}}>} calls - Recorded method calls.
 * @property {object[]} audioApplied - Audio option tables received by the engine.
 * @property {number} reinitCount - Audio reinitialisation count.
 * @property {Callable} configureAudio - Apply audio options.
 * @property {Callable} renderPatternAudio - Render one pattern to WAV bytes.
 * @property {Callable} initAudio - Reinitialise audio.
 * @property {Callable} playAudioPreview - Play one WAV preview.
 * @property {Callable} logs - Read engine logs.
 * @property {Callable} stop - Stop the current set.
 * @property {Callable} pause - Pause the current set.
 * @property {Callable} hush - Hush the current set.
 * @property {Callable} tempo - Change tempo.
 * @property {Callable} mute - Change mute state.
 * @property {Callable} close - Close the engine.
 */

/**
 * Recording fake MIDI peer.
 *
 * @typedef {object} MidiPeer
 * @property {Array<{enable: boolean}>} requests - Configuration requests received by the peer.
 * @property {Callable} configure - Configure the peer.
 */

/**
 * Capabilities advertised by the hello response.
 *
 * @typedef {object} IoCapabilities
 * @property {string[]} export - Advertised export formats.
 * @property {boolean} osc - Whether OSC is enabled.
 * @property {boolean} midi - Whether MIDI is enabled.
 */

/**
 * Success payload carried by I/O responses.
 *
 * @typedef {object} IoResult
 * @property {IoCapabilities} capabilities - Hello capabilities.
 * @property {{applied: object, ignored: string[]}} audio - Applied and ignored audio knobs.
 * @property {boolean} audio_reinitialized - Whether audio was reinitialised.
 * @property {number} count - Event-log entry count.
 * @property {number} [duration_ms] - WAV preview duration.
 */

/**
 * Response envelope collected from `handleLine()`.
 *
 * @typedef {object} Envelope
 * @property {number} id - Request id.
 * @property {boolean} ok - Success flag.
 * @property {IoResult} result - Success payload.
 * @property {{code: string}} error - Failure payload.
 */

/**
 * Dispatcher created by the hidden runtime helper.
 *
 * @typedef {object} IoDispatcher
 * @property {Callable} close - Stop the dispatcher.
 */

/**
 * Dispatcher handle exposed by `dispatcherFor()`.
 *
 * @typedef {object} DispatcherHandle
 * @property {IoDispatcher} dispatcher - Dispatcher passed to `handleLine()`.
 * @property {Array<Envelope>} emitted - Collected response envelopes.
 * @property {Callable} close - Close callback.
 */

/**
 * Typed alias for the dispatcher factory used by these specs.
 *
 * @type {function(object): IoDispatcher}
 */
const makeDispatcher = /** @type {function(object): IoDispatcher} */ (/** @type {unknown} */ (createDispatcher));


/**
 * Build a minimal PCM WAV payload with a valid 44-byte header.
 *
 * Stands in for the hidden engine's rendered audio so export specs can assert
 * RIFF/WAVE bytes and byte counts without an audio device.
 *
 * @returns {Buffer} An 8 kHz mono 16-bit WAV buffer with four sample bytes.
 */
function wavBytes() {
  const data = Buffer.from([0x00, 0x01, 0x00, 0xff]);
  const header = Buffer.alloc(44);
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + data.length, 4);
  header.write('WAVE', 8);
  header.write('fmt ', 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(1, 22);
  header.writeUInt32LE(8000, 24);
  header.writeUInt32LE(16000, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write('data', 36);
  header.writeUInt32LE(data.length, 40);
  return Buffer.concat([header, data]);
}

/**
 * Build a recording fake engine for dispatcher I/O specs.
 *
 * `configureAudio()` records each options object, `renderPatternAudio()`
 * returns `wavBytes()`, `playAudioPreview()` records preview payloads, and
 * `initAudio()` counts audio reinitialisations. The remaining transport methods are no-ops that satisfy
 * the engine surface; no browser or audio work is performed.
 *
 * @returns {IoEngine} Fake engine exposing `calls`, `audioApplied`,
 *   `reinitCount` and the engine method surface.
 */
function makeEngine() {
  return {
    calls: [],
    audioApplied: [],
    reinitCount: 0,
    async configureAudio(/** @type {object} */ options) {
      this.audioApplied.push(options);
      return { applied: { ...options } };
    },
    async renderPatternAudio(/** @type {object} */ options) {
      this.calls.push({ method: 'renderPatternAudio', options });
      return wavBytes();
    },
    async initAudio() {
      this.reinitCount += 1;
    },
    async playAudioPreview(/** @type {object} */ payload) {
      this.calls.push({ method: 'playAudioPreview', payload });
      return { duration_ms: 500 };
    },
    async logs() {
      return [];
    },
    async stop() {},
    async pause() {},
    async hush() {},
    async tempo() {},
    async mute() {},
    async close() {},
  };
}

/**
 * Build a fake MIDI peer that records configuration requests.
 *
 * `configure()` reports `applied: true` only for a literal `enable: true`, so
 * specs can verify the helper's enable gate without a real MIDI device.
 *
 * @returns {MidiPeer} Fake peer with a `requests` array and a `configure` method.
 */
function makeMidiPeer() {
  return {
    requests: [],
    configure(/** @type {{enable: boolean}} */ options) {
      this.requests.push(options);
      return { applied: options.enable === true };
    },
  };
}

/**
 * Create a dispatcher wired to recording fakes and an emitted-message sink.
 *
 * Supplies a fake Chromium version resolver and an engine factory that uses
 * `options.engine` when present. Caller options are spread before `emit`, so
 * the collector always captures the dispatcher's real output envelopes.
 *
 * @param {object} [options={}] - `makeDispatcher()` overrides such as
 *   `engine`, `io`, `oscPeer`, `midiPeer` and `strudelPackages`.
 * @returns {DispatcherHandle} Handle
 *   with the dispatcher, collected envelopes and a close callback.
 */
function dispatcherFor(options = {}) {
  /** @type {Array<Envelope>} */
  const emitted = [];
  const dispatcher = makeDispatcher({
    chromiumVersionResolver: async () => 'fake-chromium',
    engineFactory: async () => /** @type {{engine?: IoEngine}} */ (options).engine || makeEngine(),
    ...options,
    emit: (/** @type {Envelope} */ message) => emitted.push(message),
  });
  return {
    dispatcher,
    emitted,
    close: () => dispatcher.close(),
  };
}

/**
 * Send one protocol request through `handleLine()` and find its response.
 *
 * Clears `handle.emitted` first, serialises a `request()` envelope, dispatches
 * it and returns the envelope with the matching `id` and a boolean `ok`. A
 * missing response fails the current spec instead of returning `undefined`.
 *
 * @param {DispatcherHandle} handle - Handle returned by `dispatcherFor()`.
 * @param {number} id - Request identifier to match.
 * @param {string} method - Dispatcher method name.
 * @param {object} [params={}] - JSON-serialisable request parameters.
 * @returns {Promise<Envelope>} The matching response envelope.
 */
async function call(handle, id, method, params = {}) {
  handle.emitted.length = 0;
  await handleLine(serialize(request(id, method, params)), handle.dispatcher, (/** @type {Envelope} */ message) => handle.emitted.push(message));
  const response = handle.emitted.find((message) => message.id === id && typeof message.ok === 'boolean');
  assert.ok(response, `no response for ${method}`);
  return response;
}

/**
 * Bring a fake dispatcher to a ready session with hello and connect.
 *
 * Sends `hello` for a hidden engine and `connect` for the headless provider,
 * asserting both replies succeed so each spec starts from a connected
 * dispatcher with no browser launch.
 *
 * @param {DispatcherHandle} handle - Handle returned by `dispatcherFor()`.
 * @returns {Promise<void>} Resolves once the dispatcher is connected.
 */
async function ready(handle) {
  const hello = await call(handle, 1, 'hello', { engine: { mode: 'hidden' } });
  assert.equal(hello.ok, true);
  const connect = await call(handle, 2, 'connect', { provider: 'headless' });
  assert.equal(connect.ok, true);
}

export default [
  {
    name: 'I/O capabilities reflect explicit opt-in settings',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp11-cap-'));
      const dispatcher = dispatcherFor({
        io: {
          export: { dir: root, wav: true, png: false, events: true },
          osc: { enable: true, host: '127.0.0.1', port: 9001 },
          midi: { enable: false },
        },
      });
      const defaults = dispatcherFor({});
      try {
        const hello = await call(dispatcher, 1, 'hello', {});
        assert.equal(hello.ok, true);
        assert.deepEqual(hello.result.capabilities.export, ['wav', 'events']);
        assert.equal(hello.result.capabilities.osc, true);
        assert.equal(hello.result.capabilities.midi, false);

        const defaultHello = await call(defaults, 1, 'hello', {});
        assert.deepEqual(defaultHello.result.capabilities.export, []);
        assert.equal(defaultHello.result.capabilities.osc, false);
        assert.equal(defaultHello.result.capabilities.midi, false);
      } finally {
        await dispatcher.close();
        await defaults.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'hello I/O settings drive helper capabilities and export gates',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp11-hello-io-'));
      const engine = makeEngine();
      const dispatcher = dispatcherFor({ engine });
      try {
        const hello = await call(dispatcher, 1, 'hello', {
          io: {
            export: { dir: root, wav: true, png: false, events: false },
            osc: { enable: false, host: '127.0.0.1', port: 9003 },
            midi: { enable: true },
          },
        });
        assert.equal(hello.ok, true);
        assert.deepEqual(hello.result.capabilities.export, ['wav']);
        assert.equal(hello.result.capabilities.osc, false);
        assert.equal(hello.result.capabilities.midi, true);

        const connect = await call(dispatcher, 2, 'connect', {
          provider: 'headless',
          io: { export: { dir: root, wav: true, png: false, events: false } },
        });
        assert.equal(connect.ok, true);
        const consent = await call(dispatcher, 30, 'consent', { autoplay: true });
        assert.equal(consent.ok, true);
        engine.reinitCount = 0;
        const result = await call(dispatcher, 3, 'export.wav', { path: path.join(root, 'hello.wav') });
        assert.equal(result.ok, true);
        assert.equal(engine.reinitCount, 1);
        const bytes = await readFile(path.join(root, 'hello.wav'));
        assert.equal(bytes.subarray(0, 4).toString(), 'RIFF');
      } finally {
        await dispatcher.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'audio knobs respect the reported Strudel version',
    fn: async () => {
      const engineParams = {
        max_polyphony: 24,
        multi_channel_orbits: true,
        audio_device_name: 'BuiltIn',
        disable_worklets: true,
      };
      const expected = {
        maxPolyphony: 24,
        multiChannelOrbits: true,
        audioDeviceName: 'BuiltIn',
        disableWorklets: true,
      };
      const supportedEngine = makeEngine();
      const supported = dispatcherFor({
        engine: supportedEngine,
        strudelPackages: {
          '@strudel/web': '1.3.0',
          '@strudel/repl': '1.3.0',
          '@strudel/draw': '1.2.6',
        },
      });
      const legacyEngine = makeEngine();
      const legacy = dispatcherFor({
        engine: legacyEngine,
        strudelPackages: {
          '@strudel/web': '1.2.0',
          '@strudel/repl': '1.2.0',
          '@strudel/draw': '1.2.6',
        },
      });

      try {
        const supportedHello = await call(supported, 1, 'hello', { engine: engineParams });
        assert.equal(supportedHello.ok, true);
        assert.deepEqual(supportedHello.result.audio.applied, expected);
        assert.deepEqual(supportedHello.result.audio.ignored, []);
        const supportedConnect = await call(supported, 2, 'connect', { provider: 'headless' });
        assert.equal(supportedConnect.ok, true);
        assert.ok(supportedEngine.audioApplied.length > 0);
        assert.deepEqual(supportedEngine.audioApplied.at(-1), {
          maxPolyphony: 24,
          multiChannelOrbits: true,
          audioDeviceName: undefined,
          disableWorklets: true,
        }, 'audio device name stays withheld until capture consent');
        const capture = await call(supported, 3, 'audio.capture_consent', { grant: true });
        assert.equal(capture.ok, true);
        assert.deepEqual(supportedEngine.audioApplied.at(-1), expected,
          'capture consent activates the configured output device');

        const legacyHello = await call(legacy, 1, 'hello', { engine: engineParams });
        assert.equal(legacyHello.ok, true);
        assert.deepEqual(legacyHello.result.audio.applied, {});
        assert.deepEqual(legacyHello.result.audio.ignored, Object.keys(engineParams));
        const legacyConnect = await call(legacy, 2, 'connect', { provider: 'headless' });
        assert.equal(legacyConnect.ok, true);
        assert.deepEqual(legacyEngine.audioApplied, []);
      } finally {
        await supported.close();
        await legacy.close();
      }
    },
  },
  {
    name: 'hidden WAV rendering suppresses the vendored download click',
    fn: async () => {
      const html = await readFile(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      assert.match(html, /HTMLAnchorElement\.prototype\.click\s*=\s*function suppressDownloadClick/);
      assert.match(html, /this\.download\s*&&\s*String\(this\.href\)\.startsWith\('blob:'\)/);
      assert.match(html, /return 'blob:strdl-local-export'/);
      assert.match(html, /HTMLAnchorElement\.prototype\.click\s*=\s*anchorClick/);
    },
  },
  {
    name: 'WAV export writes local bytes and reinitializes audio',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp11-wav-'));
      const engine = makeEngine();
      const dispatcher = dispatcherFor({
        engine,
        io: { export: { dir: root, wav: true }, osc: { enable: false }, midi: { enable: false } },
      });
      try {
        await ready(dispatcher);
        const consent = await call(dispatcher, 30, 'consent', { autoplay: true });
        assert.equal(consent.ok, true);
        engine.reinitCount = 0;
        engine.calls.length = 0;
        const target = path.join(root, 'set.wav');
        const result = await call(dispatcher, 3, 'export.wav', { path: target, session: 'default' });
        assert.equal(result.ok, true);
        assert.equal(result.result.audio_reinitialized, true);
        assert.equal(engine.reinitCount, 1);
        assert.equal(engine.calls[0].method, 'renderPatternAudio');
        const bytes = await readFile(target);
        assert.equal(bytes.subarray(0, 4).toString(), 'RIFF');
        assert.equal(bytes.subarray(8, 12).toString(), 'WAVE');

        const escaped = await call(dispatcher, 4, 'export.wav', { path: '/tmp/outside.wav' });
        assert.equal(escaped.ok, false);
        assert.equal(escaped.error.code, 'path_outside_export_dir');
      } finally {
        await dispatcher.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'WAV export without consent does not resume the audio context',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wav-consent-'));
      const engine = makeEngine();
      const dispatcher = dispatcherFor({
        engine,
        io: { export: { dir: root, wav: true }, osc: { enable: false }, midi: { enable: false } },
      });
      try {
        await ready(dispatcher);
        const result = await call(dispatcher, 31, 'export.wav', {
          path: path.join(root, 'silent.wav'),
        });
        assert.equal(result.ok, true);
        assert.equal(result.result.audio_reinitialized, false);
        assert.equal(engine.reinitCount, 0);
      } finally {
        await dispatcher.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'audio.preview enforces consent, confinement and WAV bounds',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wav-preview-'));
      const engine = makeEngine();
      const dispatcher = dispatcherFor({
        engine,
        io: { export: { dir: root, wav: true }, osc: { enable: false }, midi: { enable: false } },
      });
      try {
        await ready(dispatcher);
        const wav = path.join(root, 'set.wav');
        await writeFile(wav, wavBytes());

        const denied = await call(dispatcher, 70, 'audio.preview', { path: wav });
        assert.equal(denied.ok, false);
        assert.equal(denied.error.code, 'autoplay_consent_required');

        const consent = await call(dispatcher, 71, 'consent', { autoplay: true });
        assert.equal(consent.ok, true);

        const outside = await call(dispatcher, 72, 'audio.preview', {
          path: path.join(os.tmpdir(), 'strdl-outside.wav'),
        });
        assert.equal(outside.ok, false);
        assert.equal(outside.error.code, 'path_outside_export_dir');

        const badExt = path.join(root, 'events.jsonl');
        await writeFile(badExt, '{}');
        const extension = await call(dispatcher, 73, 'audio.preview', { path: badExt });
        assert.equal(extension.ok, false);
        assert.equal(extension.error.code, 'invalid_params');

        const badWav = path.join(root, 'broken.wav');
        await writeFile(badWav, 'not a wav');
        const invalid = await call(dispatcher, 74, 'audio.preview', { path: badWav });
        assert.equal(invalid.ok, false);
        assert.equal(invalid.error.code, 'invalid_export');

        const preview = await call(dispatcher, 75, 'audio.preview', { path: wav });
        const errInfo = /** @type {{message?: string}} */ (preview.error || {});
        assert.equal(preview.ok, true, errInfo.message);
        const previewResult = /** @type {{path?: string, duration_ms?: number}} */ (preview.result || {});
        assert.equal(previewResult.path, wav);
        assert.equal(previewResult.duration_ms, 500);
        const play = engine.calls.find((item) => item.method === 'playAudioPreview');
        assert.ok(play && typeof play.payload?.data === 'string', 'base64 WAV forwarded to engine');
        assert.equal(play?.payload?.mime, 'audio/wav');
      } finally {
        await dispatcher.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'export paths cannot escape through a symlink inside the root',
    fn: async () => {
      // Windows needs elevated privileges for symlinks; first-release targets
      // are Linux and macOS, so the case is skipped there only. Print the skip
      // so a PASS never silently stands in for an assertion that did not run.
      if (process.platform === 'win32') {
        console.log('SKIP: symlink export containment needs privileges unavailable on Windows');
        return;
      }
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp11-symlink-'));
      const outside = await mkdtemp(path.join(os.tmpdir(), 'strdl-outside-'));
      const dispatcher = dispatcherFor({
        engine: makeEngine(),
        io: { export: { dir: root, wav: true }, osc: { enable: false }, midi: { enable: false } },
      });
      try {
        await ready(dispatcher);
        await symlink(outside, path.join(root, 'link'));
        const escaped = await call(dispatcher, 3, 'export.wav', { path: path.join(root, 'link', 'escape.wav') });
        assert.equal(escaped.ok, false);
        assert.equal(escaped.error.code, 'path_outside_export_dir');
        await assert.rejects(() => access(path.join(outside, 'escape.wav')));

        const inner = path.join(root, 'inner');
        await mkdir(inner);
        await symlink(inner, path.join(root, 'inner-link'));
        const allowed = await call(dispatcher, 4, 'export.wav', { path: path.join(root, 'inner-link', 'ok.wav') });
        assert.equal(allowed.ok, true);
        await access(path.join(inner, 'ok.wav'));
      } finally {
        await dispatcher.close();
        await rm(root, { recursive: true, force: true });
        await rm(outside, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'disabled exports and event-log redaction are enforced',
    fn: async () => {
      const root = await mkdtemp(path.join(os.tmpdir(), 'strdl-wp11-events-'));
      const dispatcher = dispatcherFor({ io: { export: { dir: root, wav: false, events: false } } });
      try {
        await ready(dispatcher);
        const disabled = await call(dispatcher, 3, 'export.events', { path: path.join(root, 'off.jsonl') });
        assert.equal(disabled.ok, false);
        assert.equal(disabled.error.code, 'io_disabled');
      } finally {
        await dispatcher.close();
      }

      const enabledDispatcher = dispatcherFor({
        io: { export: { dir: root, wav: false, events: true } },
      });
      try {
        await ready(enabledDispatcher);
        const target = path.join(root, 'events.jsonl');
        const result = await call(enabledDispatcher, 4, 'export.events', { path: target });
        assert.equal(result.ok, true);
        assert.ok(result.result.count >= 1);
        const lines = (await readFile(target, 'utf8')).trim().split('\n');
        for (const line of lines) {
          const entry = JSON.parse(line);
          assert.equal(entry.code, 'status');
          assert.equal(entry.code_ready === undefined, true);
          assert.equal(entry.base64 === undefined, true);
        }
      } finally {
        await enabledDispatcher.close();
        await rm(root, { recursive: true, force: true });
      }
    },
  },
  {
    name: 'OSC peer records connections only when enabled',
    fn: async () => {
      const peer = createOscPeer();
      const dispatcher = dispatcherFor({ oscPeer: peer, io: { osc: { enable: false } } });
      try {
        await ready(dispatcher);
        const off = await call(dispatcher, 3, 'osc.configure', { enable: false });
        assert.equal(off.ok, true);
        assert.equal(peer.attempts.length, 0);

        const on = await call(dispatcher, 4, 'osc.configure', {
          enable: true,
          host: '127.0.0.1',
          port: 9002,
        });
        assert.equal(on.ok, true);
        assert.equal(peer.attempts.length, 1);
        assert.equal(peer.attempts[0].host, '127.0.0.1');
        assert.equal(peer.attempts[0].port, 9002);

        const invalid = await call(dispatcher, 5, 'osc.configure', { enable: true, port: 70000 });
        assert.equal(invalid.ok, false);
        assert.equal(invalid.error.code, 'invalid_params');
        assert.equal(peer.attempts.length, 1);
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'OSC host validation rejects URL syntax and accepts IP literals',
    fn: async () => {
      const peer = createOscPeer();
      const dispatcher = dispatcherFor({ oscPeer: peer, io: { osc: { enable: false } } });
      try {
        await ready(dispatcher);
        assert.equal(oscWebSocketUrl('127.0.0.1', 9002), 'ws://127.0.0.1:9002');
        assert.equal(oscWebSocketUrl('::1', 9002), 'ws://[::1]:9002');
        assert.equal(oscWebSocketUrl('[::1]', 9002), 'ws://[::1]:9002');
        let id = 60;
        for (const host of [
          'user@evil.example', 'evil.example/#', '127.0.0.1:9002',
          ' localhost', 'evil.example/path',
        ]) {
          assert.throws(() => oscWebSocketUrl(host, 9002), /bare hostname/, host);
          const response = await call(dispatcher, id++, 'osc.configure', {
            enable: true, host, port: 9002,
          });
          assert.equal(response.ok, false, host);
          assert.equal(response.error.code, 'invalid_params', host);
        }
        const rejectedIo = await call(dispatcher, id++, 'connect', {
          provider: 'headless',
          io: { osc: { enable: true, host: 'user@evil.example', port: 9002 } },
        });
        assert.equal(rejectedIo.ok, false);
        assert.equal(rejectedIo.error.code, 'invalid_params');
        assert.equal(peer.attempts.length, 0);
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'MIDI peer records access only when enabled',
    fn: async () => {
      const peer = makeMidiPeer();
      const dispatcher = dispatcherFor({ midiPeer: peer, io: { midi: { enable: false } } });
      try {
        await ready(dispatcher);
        const off = await call(dispatcher, 3, 'midi.configure', { enable: false });
        assert.equal(off.ok, true);
        assert.equal(peer.requests.length, 0);

        const on = await call(dispatcher, 4, 'midi.configure', { enable: true });
        assert.equal(on.ok, true);
        assert.equal(peer.requests.length, 1);
        assert.equal(peer.requests[0].enable, true);
      } finally {
        await dispatcher.close();
      }
    },
  },
];
