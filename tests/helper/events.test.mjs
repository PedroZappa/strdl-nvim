/**
 * Gating specs for page-event bridging and inline visual frames.
 *
 * Covers `strudel.log` custom-event bridging into structured envelopes,
 * hidden-page source assertions for mirror ordering and pinned painters, and
 * the inline-image binding's size/format validation, bounded payloads and
 * per-widget frame coalescing. Page objects and the clock are faked; source
 * checks read local files and image checks use a local temporary path. No real
 * browser, visible window, LSP server or network access is used.
 *
 * @module tests.helper.events
 */
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { attachPageEvents, INLINE_IMAGE_LIMITS } from '../../runtime-helper/events.mjs';

/**
 * Envelope emitted by the page-event bridge.
 *
 * @typedef {object} Envelope
 * @property {string} event - Event name.
 * @property {string} [version] - Envelope protocol version.
 * @property {{session?: string, level?: string, message?: string, seq?: number, data?: object, widget_type?: string, width?: number, height?: number, source?: string, path: string}} params - Event payload.
 */


/**
 * Minimal valid PNG data URL used as a fake real-canvas frame payload.
 */
const TINY_PNG = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

/**
 * Build a minimal fake page for inline-image binding tests.
 *
 * Records exposed binding handlers in `exposed` and implements only the
 * `on`/`off`, `exposeFunction`, `addInitScript` and `removeExposedFunction`
 * members that `attachPageEvents()` uses. Specs invoke the captured handlers
 * directly, so no Chromium instance is launched.
 *
 * @param {Map<string, Callable>} exposed - Map that receives exposed handlers.
 * @returns {object} Fake page whose bindings can be driven synchronously.
 */
function imagePage(exposed) {
  return {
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
}

export default [
  {
    name: 'strudel.log custom events bridge into structured log envelopes',
    async fn() {
      /** @type {Array<Envelope>} */
      const emitted = [];
      const listeners = new Map();
      const exposed = new Map();
      let initScript = null;
      const page = {
        on(/** @type {string} */ name, /** @type {Callable} */ handler) {
          listeners.set(name, handler);
        },
        off(/** @type {string} */ name, /** @type {Callable} */ handler) {
          if (listeners.get(name) === handler) {
            listeners.delete(name);
          }
        },
        async exposeFunction(/** @type {string} */ name, /** @type {Callable} */ handler) {
          exposed.set(name, handler);
        },
        async addInitScript(/** @type {Callable} */ handler) {
          initScript = handler;
        },
        async removeExposedFunction(/** @type {string} */ name) {
          exposed.delete(name);
        },
      };

      const detach = await attachPageEvents(page, (/** @type {Envelope} */ envelope) => emitted.push(envelope), 'unit');
      assert.equal(typeof exposed.get('__strdlEmitLog'), 'function', 'log binding is exposed');
      assert.equal(typeof initScript, 'function', 'page listener is installed before load');

      const previousWindow = globalThis.window;
      const previousDocument = globalThis.document;
      /** @type {Map<string, Callable>} */
      const windowListeners = new Map();
      /** @type {Map<string, Callable>} */
      const documentListeners = new Map();
      globalThis.window = /** @type {Window & typeof globalThis} */ (/** @type {unknown} */ ({
        addEventListener(/** @type {string} */ name, /** @type {Callable} */ handler) {
          windowListeners.set(name, handler);
        },
        __strdlEmitLog: /** @type {Callable} */ ((...args) => /** @type {Callable} */ (exposed.get('__strdlEmitLog'))(...args)),
      }));
      globalThis.document = /** @type {Document} */ (/** @type {unknown} */ ({
        addEventListener(/** @type {string} */ name, /** @type {Callable} */ handler) {
          documentListeners.set(name, handler);
        },
      }));
      try {
        /** @type {Callable} */ (/** @type {unknown} */ (initScript))();
        const handler = windowListeners.get('strudel.log');
        assert.equal(typeof handler, 'function', 'init script listens on window');
        /** @type {Callable} */ (handler)({ detail: { level: 'warn', message: 'pattern failed', data: { code: 'log_test' } } });
        /** @type {Callable} */ (handler)({ detail: 'plain log' });

        const documentHandler = documentListeners.get('strudel.log');
        assert.equal(typeof documentHandler, 'function', 'init script listens on document');
        /** @type {Callable} */ (documentHandler)({ detail: { message: 'strudel error', type: 'error:foo' } });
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
        /editor\.setCode\(evalCode\);[\s\S]{0,400}editor\.(?:repl\.evaluate\(evalCode, autostart, shouldHush\)|evaluate\(autostart\))/,
        'mirror code is set before Strudel evaluates it',
      );
    },
  },
  {
    name: 'inline image binding forwards bounded real-canvas frames',
    async fn() {
      const exposed = new Map();
      /** @type {Array<Envelope>} */
      const emitted = [];
      let clock = 1000;
      const detach = await attachPageEvents(
        imagePage(exposed), (/** @type {Envelope} */ envelope) => emitted.push(envelope), 'unit', { now: () => clock },
      );
      const handler = exposed.get('__strdlEmitInlineImage');
      assert.equal(typeof handler, 'function', 'image binding is exposed');
      handler({
        widget_type: '_pianoroll', seq: 7, data_url: TINY_PNG,
        width: 500, height: 60, source: 'canvas',
      });

      const images = emitted.filter((entry) => entry.event === 'visual_image');
      assert.equal(images.length, 1);
      assert.equal(images[0].version, 'strdl/1');
      const params = images[0].params;
      assert.equal(params.widget_type, '_pianoroll');
      assert.equal(params.seq, 7);
      assert.equal(params.width, 500);
      assert.equal(params.height, 60);
      assert.equal(params.source, 'canvas');
      assert.equal(params.session, 'unit');
      assert.match(params.path, /strdl-inline-_pianoroll-[0-9a-f-]{36}\.png$/);
      const bytes = await readFile(params.path);
      assert.equal(bytes.length, Buffer.from(TINY_PNG.slice('data:image/png;base64,'.length), 'base64').length);

      await detach();
      assert.equal(exposed.has('__strdlEmitInlineImage'), false, 'detach removes the image binding');
      await assert.rejects(readFile(params.path), { code: 'ENOENT' }, 'detach removes temp frames');
    },
  },
  {
    name: 'inline image binding rejects oversize and malformed frames',
    async fn() {
      const exposed = new Map();
      /** @type {Array<Envelope>} */
      const emitted = [];
      let clock = 2000;
      const detach = await attachPageEvents(
        imagePage(exposed), (/** @type {Envelope} */ envelope) => emitted.push(envelope), 'unit', { now: () => clock },
      );
      const handler = exposed.get('__strdlEmitInlineImage');
      const oversize = `data:image/png;base64,${'A'.repeat(INLINE_IMAGE_LIMITS.max_bytes * 2)}`;
      handler({ widget_type: '_wide', data_url: TINY_PNG, width: INLINE_IMAGE_LIMITS.max_dimension + 1, source: 'canvas' });
      handler({ widget_type: '_tall', data_url: TINY_PNG, height: INLINE_IMAGE_LIMITS.max_dimension + 1, source: 'canvas' });
      handler({ widget_type: '_fraction', data_url: TINY_PNG, width: 1.5, source: 'canvas' });
      handler({ widget_type: '_source', data_url: TINY_PNG, source: 'geometry' });
      handler({ widget_type: '_data', data_url: 'not-a-png', source: 'canvas' });
      handler({ widget_type: '_bytes', data_url: oversize, source: 'canvas' });
      assert.equal(emitted.length, 0, 'invalid frames never leave the helper');
      await detach();
    },
  },
  {
    name: 'inline image binding bounds frames per widget',
    async fn() {
      const exposed = new Map();
      /** @type {Array<Envelope>} */
      const emitted = [];
      let clock = 3000;
      const detach = await attachPageEvents(
        imagePage(exposed), (/** @type {Envelope} */ envelope) => emitted.push(envelope), 'unit', { now: () => clock },
      );
      const handler = exposed.get('__strdlEmitInlineImage');
      const frame = { widget_type: '_animate', data_url: TINY_PNG, width: 500, height: 60, source: 'canvas' };
      handler({ ...frame, seq: 1 });
      clock += 1;
      handler({ ...frame, seq: 2 });
      clock += 100;
      handler({ ...frame, seq: 3 });
      const seqs = emitted.filter((entry) => entry.event === 'visual_image').map((entry) => entry.params.seq);
      assert.deepEqual(seqs, [1, 3], 'rapid frames for one widget are coalesced by the fps bound');
      await detach();
    },
  },
  {
    name: 'hidden page renders pinned painters on a real offscreen canvas',
    async fn() {
      const pagePath = fileURLToPath(new URL('../../runtime-helper/public/index.html', import.meta.url));
      const source = await readFile(pagePath, 'utf8');
      assert.match(source, /function widgetCanvasFrame\(width, height, paint, options = \{\}\)/, 'offscreen canvas helper exists');
      assert.match(source, /canvas\.getContext\('2d'\)/, 'real 2D context is used');
      assert.match(source, /source: 'canvas'/, 'canvas frames are marked additively');
      assert.match(source, /const emitCanvasFrame = \(widgetType, widgetKey, width, height, paint,\s*options = \{\}, presentation = null\)/,
        'canvas-only emitter with per-widget key');
      assert.doesNotMatch(source, /__strdlEmitGeometry|geometryContext|geometryToPng/,
        'geometry rendering is removed');
      assert.doesNotMatch(source, /function widgetCanvasFrame[\s\S]{0,600}document\.body\.appendChild/, 'no visible canvas');
      assert.match(source, /const autostart = meta\.autostart === true;/,
        'page autostart requires an explicit boolean flag');
      assert.doesNotMatch(source, /getUserMedia/,
        'hidden page never calls getUserMedia');
      assert.doesNotMatch(source, /addListener\(['"]midimessage['"]/,
        'hidden page never installs MIDI input listeners');
      assert.match(source, /get\('sample_maps'\) !== '0'/,
        'hidden page can disable network sample maps at startup');
      assert.match(source, /code: 'sample_maps_network'/,
        'hidden page emits a non-modal notice before network map fetches');
      assert.match(source, /web\.setDefaultAudioContext\(\)/,
        'hidden page resets a closed audio context before offline WAV render');
    },
  },
  {
    name: 'hidden page drives upstream animate from the helper frame clock',
    async fn() {
      const pagePath = fileURLToPath(new URL('../../runtime-helper/public/index.html', import.meta.url));
      const source = await readFile(pagePath, 'utf8');
      assert.match(source, /function installAnimate\(pattern, code\)/, 'scoped shim helper exists');
      assert.match(source, /pattern\.animate\(\{\s*smear,\s*callback:/,
        'upstream animate is invoked with the note-to-bar callback');
      assert.match(source, /window\.requestAnimationFrame = \(callback\)/, 'rAF is captured, not scheduled');
      assert.match(source, /animateHook\(Math\.round\(performance\.now\(\)\)\)/,
        'frames follow the monotonic millisecond clock');
      assert.match(source, /widget_type: '_animate'/, 'canvas frames are tagged for the inline widget');
      assert.match(source, /async stop\(\) \{\s*teardownAnimate\(\);/, 'stop tears down the hidden canvas');
      assert.match(source, /async hush\(\) \{\s*teardownAnimate\(\);/, 'hush tears down the hidden canvas');
      assert.ok(source.includes('/_animate\\s*\\(/'), 'evaluation opts in from source code');
      assert.ok(source.includes("stripAnimateCalls } from './animate-options.mjs'"),
        'plugin-only call stripping uses the pure helper');
      assert.ok(source.includes('stripAnimateCalls(stripFullWindowCalls(code))'),
        'stripped code is what Strudel evaluates');
      assert.match(source, /repl\.evaluate\(evalCode/, 'REPL receives the stripped code');
      assert.ok(source.includes('editor.setCode(evalCode)'), 'editor receives the stripped code');
    },
  },
  {
    name: 'animate shim matches the pinned draw bundle',
    async fn() {
      const bundlePath = fileURLToPath(new URL(
        '../../runtime-helper/public/vendor/@strudel/draw/dist/index.mjs', import.meta.url,
      ));
      const bundle = await readFile(bundlePath, 'utf8');
      assert.match(bundle, /prototype\.animate\s*=\s*function/, 'pinned bundle exports Pattern.animate');
      assert.match(bundle, /slow\(1e3\)\.queryArc/, 'frame time is millisecond-scaled');
      assert.match(bundle, /requestAnimationFrame/, 'upstream loop is rAF driven');
    },
  },
];
