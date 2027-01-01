/**
 * Gating specs for the hidden engine, dispatcher and browser factory.
 *
 * Static assertions check that the hidden page reports Strudel evaluation
 * errors, registers upstream sample maps and implements per-widget visual
 * capture with option-derived windows and analyser ids, and that a missing
 * Playwright install names the command that installs helper dependencies.
 * Runtime specs inject fake engines, pages and Chromium factories into
 * `makeDispatcher()` and `makeBrowser()` so consent, session state, request
 * coalescing, control validation, I/O gating and headless launch options are
 * verified without a
 * visible window, real LSP server or external network. The sole HTTP request
 * here targets the loopback server the browser helper starts and stops itself.
 *
 * @module tests.helper.engine
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createBrowser } from '../../runtime-helper/browser.mjs';
import { createEngine } from '../../runtime-helper/engine.mjs';
import { createDispatcher } from '../../runtime-helper/index.mjs';
import { ProtocolError, request } from '../../runtime-helper/protocol.mjs';

/**
 * Capabilities advertised by the hello response envelope.
 *
 * @typedef {object} Capabilities
 * @property {string[]} visual_sources - Canonical visual source ids.
 * @property {string[]} layouts - Supported visual layouts.
 * @property {string[]} export - Advertised export formats.
 * @property {boolean} osc - Whether OSC is enabled.
 * @property {boolean} midi - Whether MIDI is enabled.
 * @property {boolean} echo - Whether echo is enabled.
 */

/**
 * Success payload carried by a response envelope.
 *
 * Only fields asserted by these specs are declared; individual methods return
 * different subsets of them.
 *
 * @typedef {object} DispatchResult
 * @property {string} [protocol_version] - Envelope protocol version.
 * @property {string} [helper_version] - Helper version string.
 * @property {Capabilities} capabilities - Hello capabilities.
 * @property {boolean} [granted] - Consent state after a consent request.
 * @property {number} [latency_ms] - Evaluation latency reported by the engine.
 * @property {{enable: boolean}} applied - Effective I/O settings.
 * @property {object[]} entries - Log entries.
 * @property {string} [chromium_version] - Resolved Chromium version.
 */

/**
 * Failure payload carried by a response envelope.
 *
 * @typedef {object} DispatchError
 * @property {string} code - Stable protocol error code.
 * @property {string} [message] - Human-readable detail.
 * @property {boolean} [retryable] - Whether the caller may retry.
 */

/**
 * Response returned by `dispatcher.dispatch()`.
 *
 * @typedef {object} Response
 * @property {boolean} ok - Success flag.
 * @property {number} [id] - Request id echoed on success responses.
 * @property {DispatchResult} result - Success payload.
 * @property {DispatchError} error - Failure payload.
 */

/**
 * Envelope written to the dispatcher's `emit` sink.
 *
 * @typedef {object} Envelope
 * @property {string} [event] - Event name for status and visual envelopes.
 * @property {{handshake?: boolean, message?: string, session?: string, level?: string}} params - Event payload.
 * @property {number} id - Response request id.
 * @property {boolean} ok - Success flag for response envelopes.
 * @property {DispatchResult} result - Success payload.
 * @property {string} [version] - Envelope protocol version.
 */

/**
 * Dispatcher handle created by the hidden runtime helper.
 *
 * @typedef {object} Dispatcher
 * @property {function(object): Promise<Response>} dispatch - Dispatch one request.
 * @property {Callable} close - Stop the dispatcher and release resources.
 * @property {string} [consent] - Current audio consent state.
 */

/**
 * Counters recorded by the recording engine fake.
 *
 * @typedef {object} EngineCalls
 * @property {Array<{code: string, meta: {bufnr: number, should_hush?: boolean}}>} evaluate - Evaluation calls.
 * @property {number} stop - Stop count.
 * @property {number} pause - Pause count.
 * @property {number} hush - Hush count.
 * @property {Array<number>} tempo - Requested tempos.
 * @property {Array<boolean>} mute - Requested mute states.
 * @property {number} logs - Log count.
 * @property {number} attach - Attach count.
 * @property {number} detach - Detach count.
 * @property {number} close - Close count.
 */

/**
 * Recording engine fake returned by `makeEngine()`.
 *
 * @typedef {object} FakeEngine
 * @property {EngineCalls} calls - Recorded calls.
 * @property {boolean} attached - Whether the fake transport is attached.
 * @property {Callable} evaluate - Evaluate one pattern.
 * @property {Callable} stop - Stop the current set.
 * @property {Callable} pause - Pause the current set.
 * @property {Callable} hush - Hush the current set.
 * @property {Callable} tempo - Change tempo.
 * @property {Callable} mute - Change mute state.
 * @property {Callable} logs - Read logs.
 * @property {Callable} attach - Reattach the transport.
 * @property {Callable} detach - Detach the transport.
 * @property {Callable} close - Close the transport.
 */

/**
 * One deferred evaluation recorded by `makeDeferredEngine()`.
 *
 * @typedef {object} DeferredCall
 * @property {string} code - Evaluated source.
 * @property {object} meta - Evaluation metadata.
 * @property {Callable} resolve - Resolve the pending evaluation.
 */

/**
 * Engine fake whose evaluations stay pending until the spec resolves them.
 *
 * @typedef {object} DeferredEngine
 * @property {Array<DeferredCall>} calls - Pending calls.
 * @property {Callable} evaluate - Queue an evaluation.
 */

/**
 * Engine result returned by the hidden engine transport.
 *
 * @typedef {object} EngineResult
 * @property {boolean} ok - Whether evaluation succeeded.
 * @property {unknown} eval_error - Structured evaluation error when any.
 * @property {number} latency_ms - Evaluation latency.
 */

/**
 * Engine transport handle returned by `createEngine()`.
 *
 * @typedef {object} RuntimeEngine
 * @property {Callable} detach - Detach without closing.
 * @property {function(string, object): Promise<EngineResult>} evaluate - Evaluate a pattern.
 * @property {function(): Promise<object>} stop - Stop the current set.
 * @property {Callable} attach - Reattach the transport.
 * @property {Callable} hush - Hush the current set.
 * @property {Callable} close - Close the transport.
 */

/**
 * Chromium launch options captured by the browser-factory fake.
 *
 * @typedef {object} LaunchOptions
 * @property {boolean} headless - Whether Chromium launches headless.
 * @property {string|undefined} executablePath - Configured executable path.
 * @property {string[]} args - Extra launch arguments.
 * @property {string[]} ignoreDefaultArgs - Default arguments to drop.
 * @property {string} [chromium] - Configured Chromium path.
 */

/**
 * Calls recorded by the browser-factory fake.
 *
 * @typedef {object} BrowserCalls
 * @property {LaunchOptions} launch - Captured launch options.
 * @property {{url: string, options: {waitUntil: string}}} goto - Captured navigation.
 * @property {number} waits - Page wait count.
 * @property {number} closes - Browser close count.
 * @property {string[]} order - Ordered hook names.
 */

/**
 * Hidden browser handle returned by `makeBrowser()`.
 *
 * @typedef {object} BrowserHandle
 * @property {Callable} version - Resolve the browser version.
 * @property {Callable} close - Close the browser.
 */

/**
 * Typed alias for the dispatcher factory used by these specs.
 *
 * @type {function(object): Dispatcher}
 */
const makeDispatcher = /** @type {function(object): Dispatcher} */ (/** @type {unknown} */ (createDispatcher));

/**
 * Typed alias for the hidden browser factory used by these specs.
 *
 * @type {function(object): Promise<BrowserHandle>}
 */
const makeBrowser = /** @type {function(object): Promise<BrowserHandle>} */ (/** @type {unknown} */ (createBrowser));

/**
 * Typed alias for the hidden engine factory used by these specs.
 *
 * @type {function(object, object=): RuntimeEngine}
 */
const makeRuntimeEngine = /** @type {function(object, object=): RuntimeEngine} */ (/** @type {unknown} */ (createEngine));


/**
 * Build a recording fake engine with explicit attach/detach state.
 *
 * Every mutating method increments a counter on the shared `calls` object and
 * refuses work while detached by throwing a retryable `engine_not_connected`
 * ProtocolError. `evaluate()` records `{ code, meta }` and delegates the result
 * to `evaluateImpl`, letting a spec inject success, failure or a pending
 * promise without starting a browser.
 *
 * @param {Callable} [evaluateImpl] - Async implementation of `evaluate`;
 *   defaults to a successful result with `latency_ms: 5`.
 * @returns {FakeEngine} Fake engine exposing `calls`, an `attached` getter and the
 *   engine method surface.
 */
function makeEngine(evaluateImpl = async () => ({ ok: true, eval_error: null, latency_ms: 5 })) {
  const calls = /** @type {EngineCalls} */ ({
    evaluate: [],
    stop: 0,
    pause: 0,
    hush: 0,
    tempo: [],
    mute: [],
    logs: 0,
    attach: 0,
    detach: 0,
    close: 0,
  });
  let attached = true;

  /**
   * Refuse engine work while the fake transport is detached.
   *
   * @returns {void} Nothing on success.
   * @throws {ProtocolError} With code `engine_not_connected` and
   *   `retryable: true` when `attached` is false.
   * @private
   */
  function requireAttached() {
    if (!attached) {
      throw new ProtocolError('engine_not_connected', 'The engine transport is detached.', true);
    }
  }

  return {
    calls,
    get attached() {
      return attached;
    },
    async evaluate(/** @type {string} */ code, /** @type {{bufnr: number, should_hush?: boolean}} */ meta) {
      requireAttached();
      calls.evaluate.push({ code, meta });
      return evaluateImpl(code, meta);
    },
    async stop() {
      requireAttached();
      calls.stop += 1;
      return {};
    },
    async pause() {
      requireAttached();
      calls.pause += 1;
      return {};
    },
    async hush() {
      requireAttached();
      calls.hush += 1;
      return {};
    },
    async tempo(/** @type {number} */ bpm) {
      requireAttached();
      calls.tempo.push(bpm);
      return {};
    },
    async mute(/** @type {boolean} */ state) {
      requireAttached();
      calls.mute.push(state);
      return {};
    },
    async logs() {
      requireAttached();
      calls.logs += 1;
      return [{ level: 'info', message: 'ok' }];
    },
    attach() {
      calls.attach += 1;
      attached = true;
      return {};
    },
    detach() {
      calls.detach += 1;
      attached = false;
    },
    async close() {
      calls.close += 1;
      attached = false;
      return {};
    },
  };
}

/**
 * Build a fake engine whose evaluations stay pending until a spec resolves them.
 *
 * Each `evaluate()` call creates a promise, records its `code`, `meta` and
 * resolver on `calls`, and returns the promise. This gives specs explicit
 * control over ordering when checking the dispatcher's `latest` in-flight
 * policy and supersession responses.
 *
 * @returns {DeferredEngine} Fake engine with a `calls` array of
 *   `{ code, meta, resolve }` records and an `evaluate` method.
 */
function makeDeferredEngine() {
  /** @type {Array<DeferredCall>} */
  const calls = [];
  return {
    calls,
    async evaluate(/** @type {string} */ code, /** @type {object} */ meta) {
      let resolve = /** @type {Callable} */ (/** @type {unknown} */ (null));
      const promise = new Promise((done) => {
        resolve = done;
      });
      calls.push({ code, meta, resolve });
      return promise;
    },
  };
}

/**
 * Yield once to the event loop so queued dispatcher work settles.
 *
 * Used after dispatching or resolving coalesced evaluations, before assertions
 * inspect recorded calls or emitted envelopes.
 *
 * @returns {Promise<void>} Resolves after one `setImmediate` turn.
 */
async function flush() {
  await new Promise((resolve) => setImmediate(resolve));
}

export default [
  {
    name: 'missing Playwright names the helper install command',
    async fn() {
      const source = readFileSync(
        new URL('../../runtime-helper/browser.mjs', import.meta.url), 'utf8');
      assert.ok(source.includes("throw new Error('playwright-core is not installed; run"),
        'reports the missing dependency without an opaque import error');
      assert.ok(source.includes('npm ci --prefix runtime-helper'),
        'names the command that installs helper dependencies');
      assert.ok(source.includes('make install-runtime'),
        'names the source-checkout alternative');
    },
  },
  {
    name: 'hidden page source reports Strudel evaluation errors',
    async fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      assert.ok(html.includes('engineError'), 'checks Strudel repl state for errors');
      assert.ok(html.includes('return { ok: false, eval_error: message }'),
        'reports engine errors back to the helper');
    },
  },
  {
    name: 'hidden page captures Hydra frames inside the render loop',
    async fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      assert.ok(html.includes("canvas.dataset.strdlSource !== 'hydra'"),
        'only the tagged Hydra WebGL canvas needs frame-synchronised capture');
      assert.ok(html.includes('preserveDrawingBuffer'),
        'the page records why an out-of-frame WebGL read would be blank');
      assert.ok(html.includes('requestAnimationFrame(tick)'),
        'Hydra capture retries across animation frames');
      assert.ok(html.includes('captureNow(canvas, payload, { requireVisible: true })'),
        'a transparent WebGL read is rejected instead of emitted');
      assert.ok(html.includes('setTimeout(() => resolve(null), 2000)'),
        'a stalled animation frame cannot hang a capture request');
    },
  },
  {
    name: 'hidden page source declares upstream sample map registration',
    async fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      assert.ok(html.includes('web.samples(url)'), 'registers maps with the playback instance');
      assert.ok(html.includes('tidal-drum-machines.json'), 'uses the upstream drum-machine map');
      assert.ok(html.includes('Dirt-Samples.json'), 'uses the upstream Dirt-Samples map');
      assert.ok(html.includes('sampleRegistration'), 'evaluation waits for sample registration');
      assert.ok(html.includes('uzu-drumkit/main/rd/'),
        'registers the ride cymbal alias from uzu-drumkit rd');
      assert.ok(html.includes("import { registerGmSoundfonts, WAVE2_CANDIDATES } from './soundfonts.mjs'"),
        'imports the bounded GM soundfont loader and audition candidates');
      assert.ok(html.includes('wave2Audition ? WAVE2_CANDIDATES : undefined'),
        'Wave 2 candidates stay behind an explicit audition flag');
      const fonts = readFileSync(new URL('../../runtime-helper/public/soundfonts.mjs', import.meta.url), 'utf8');
      assert.ok(fonts.includes('webaudiofontdata/sound'),
        'loads WebAudioFont presets from the upstream MIT data host');
      assert.ok(fonts.includes('gm_tenor_sax') && fonts.includes('gm_electric_piano_1'),
        'covers the audited GM instruments');
      assert.ok(!html.includes('fillActive: true'),
        'pianoroll keeps the pinned painter default so the active note is outlined');
      assert.ok(html.includes('!hasOnset && !current'),
        'current sustained haps are emitted for the source highlight');
      assert.ok(html.includes("import { buildSourceOffsetMap } from './source-offset-map.mjs';"),
        'offset translator is loaded by the hidden page');
      assert.ok(html.includes('globalThis.__strdlSourceOffsetMap = buildSourceOffsetMap(code, evalCode);'),
        'multi-line stack offsets are translated back to buffer offsets');
      assert.ok(html.includes('const toSource = globalThis.__strdlSourceOffsetMap'),
        'pattern events use the translated offsets');
      assert.ok(html.includes(
        "import { selectMiniLocation, selectVoiceLocation } from './mini-location.mjs';",
      ), 'mini-notation and voice range selection are loaded by the hidden page');
      assert.ok(html.includes('event.voice_range = {'),
        'pattern events carry a separate voice range for synth highlighting');
      assert.ok(html.includes('selectMiniLocation(locations, miniLocations, {'),
        'pattern events pass source text and the hap label to range selection');
      assert.ok(html.includes('const sourceLabel ='),
        'note and sample labels disambiguate mini ranges from repeat counts');
      assert.ok(html.includes('const noteLabel ='),
        'string note labels are preferred over synth names for source matching');
      assert.match(html, /const noteLabel =[\s\S]{0,200}?note !== null \? String\(note\)/,
        'numeric notes win over a sample name when choosing the source token');
      assert.ok(html.includes('globalThis.__strdlEvalCode = evalCode;'),
        'the generated program is retained for label matching');
      assert.ok(html.includes('repl?.state?.miniLocations'),
        'transpiler mini ranges come from the active REPL instance');
      assert.ok(html.indexOf('repl.evaluate(evalCode, autostart, shouldHush)')
        < html.indexOf('editor.repl.evaluate(evalCode, autostart, shouldHush)'),
      'the web playback instance is preferred over the editor instance');
    },
  },
  {
    name: 'hidden page source bounds pattern events for long note patterns',
    async fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      const visuals = readFileSync(new URL('../../runtime-helper/visuals.mjs', import.meta.url), 'utf8');
      assert.ok(html.includes('PATTERN_EVENT_LIMIT = 256'),
        'the page bounds pattern events at the Lua normalizer limit');
      assert.ok(!html.includes('events.length >= 64'),
        'the old 16-notes-per-cycle cap is gone');
      assert.ok(visuals.includes('DEFAULT_MAX_EVENTS = 512'),
        'the helper accepts the batch the page emits');
      assert.ok(html.includes("import { isSourceCurrent } from './active-onset.mjs';"),
        'the page uses the shared current-onset rule');
      assert.ok(html.includes('lastPatternEventTime = time'),
        'the poll remembers its previous time');
      assert.ok(html.includes('lastPatternEventTime = null'),
        'a fresh evaluation clears the previous poll time');
      assert.ok(html.includes('if (Number.isFinite(value.time)) time = value.time;'),
        'the mirror forwards batch time to the helper');
      assert.ok(html.includes('if (Number.isFinite(value.phase)) phase = value.phase;'),
        'the mirror forwards batch phase to the helper');
      assert.ok(html.includes('if (time !== null) result.time = time;')
        && html.includes('if (phase !== null) result.phase = phase;'),
      'the mirror result keeps the timing fields the editor needs');
      assert.ok(html.includes('batch.playing = Boolean(globalThis.__strdlRepl?.state?.started)'),
        'the page reports whether a set is playing');
      assert.ok(html.includes('if (playing !== null) result.playing = playing;'),
        'the mirror forwards the playing flag');
      assert.ok(!html.includes('const analyserSilent = (id)'),
        'the page does not shadow the imported silence helper');
      assert.ok(html.includes('analyserSilent(timeData)')
        && html.includes('analyserSilent(timeSamples(analyserId))'),
      'analyser samples are checked with the imported pure helper');
    },
  },
  {
    name: 'hidden page source keys visual frames per widget occurrence',
    async fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      const events = readFileSync(new URL('../../runtime-helper/events.mjs', import.meta.url), 'utf8');
      assert.ok(html.includes('captureWidgetPatterns'), 'captures a pattern for each graphics line');
      assert.ok(html.includes("call.name === '_pianoroll'"),
        'only piano-roll capture stops at the graphics call');
      assert.ok(html.includes('call.end - call.statementStart'),
        'piano-roll capture excludes later transformations');
      assert.ok(html.includes('widget_key: widgetKey'), 'page emits the per-widget key');
      assert.ok(events.includes('widget_key: rawName'), 'helper forwards the per-widget key');
      assert.ok(html.includes('widgetFrameHeight('),
        'canvas height scales with the widget note count');
      assert.ok(html.includes("from './pattern-combiner.mjs';"),
        'multi-line buffers are combined before evaluation');
      const replImport = html.indexOf("await import('@strudel/repl')");
      const webImport = html.indexOf("await import('@strudel/web')");
      assert.ok(replImport >= 0 && webImport > replImport,
        'the second Strudel copy imports before web installs its evaluation globals');
      const combiner = readFileSync(
        new URL('../../runtime-helper/public/pattern-combiner.mjs', import.meta.url),
        'utf8'
      );
      assert.ok(combiner.includes("return prefix + 'stack("),
        'standalone expressions are stacked into one playing pattern');
      assert.ok(html.includes("import { argumentOfCall, logicalStatements, findCalls } from './logical-source.mjs';"),
        'the hidden page uses logical statement and call scanning');
      assert.ok(combiner.includes('const statements = logicalStatements(source)'),
        'combining uses logical statements, not physical lines');
      assert.ok(html.includes('const graphicCalls = findCalls(code, GRAPHIC_METHODS);')
        && html.includes('for (const call of graphicCalls)'),
      'widget capture scans whole-code call spans');
      assert.ok(html.includes('captureWidgetPatterns(sliderRewrite.code)'),
        'visuals are captured from slider-rewritten lines so live slider values apply');
      assert.ok(html.includes('even when evaluation is refresh-only'),
        'per-widget patterns are also captured without an audio grant');
      assert.ok(!html.includes('} else {\n              globalThis.__strdlWidgetPatterns = {};'),
        'the refresh-only branch no longer discards per-widget patterns');
      assert.ok(html.includes('repl.evaluate(captureExpression, false, false)'),
        'captures carry buffer declarations into the isolated REPL block');
      assert.ok(html.includes('const evaluated = await repl.evaluate(captureExpression, false, false);'),
        'capture uses the pattern returned by the evaluate call');
      assert.ok(html.includes("import { pianorollWindow, hideNegativeHaps } from './pianoroll-window.mjs';"),
        'pianoroll imports the wrapper-parity helpers');
      assert.ok(html.includes('pianorollWindow(widgetOptionsForFrame)'),
        'pianoroll derives its query window from the user options');
      assert.ok(html.includes('time + rollWindow.lookbehind, time + rollWindow.lookahead'),
        'pianoroll queries the option-derived window, not a fixed four cycles');
      assert.ok(html.includes('hideNegativeHaps(rollSourceHaps, widgetOptionsForFrame)'),
        'pianoroll applies the wrapper hideNegative filter');
      assert.ok(html.includes('widgetFrameHeight(rollVisibleHaps)'),
        'pianoroll canvas height uses the filtered window haps');
      assert.ok(html.includes('const rollCycle = Math.floor(time);'),
        'pianoroll uses a cycle-relative clock');
      assert.ok(html.includes('span.withTime((t) => t.sub(rollCycle))'),
        'pianoroll haps are shifted into the current cycle');
      assert.ok(html.includes('time: rollTime, haps: rollHaps'),
        'pianoroll painter receives the relative clock and haps');
      assert.ok(html.includes("import { punchcardOptions, punchcardVisibleHaps, PUNCHCARD_TIMEFRAME } from './punchcard-options.mjs';"),
        'punchcard imports the pure option and sliding-window helpers');
      assert.ok(html.includes('drawModule.getPunchcardPainter(punchcardOptions(widgetOptionsForFrame))'),
        'punchcard drops the tag filter before creating the painter');
      assert.match(html, /hideNegativeHaps\(\s*punchcardVisibleHaps\(widgetPattern, widgetHaps, time\),\s*widgetOptionsForFrame\)/,
        'punchcard applies the wrapper-level hideNegative filter to sliding-window haps');
      assert.ok(html.includes('const compositeLayers = new Map()')
        && html.includes('function acquireCompositeLayer(method)')
        && html.includes('ctx.drawImage(reused.layer, 0, 0)')
        && html.includes('compositeLayers.clear()'),
        'multi-painter full-window layers are reused and cleared per frame (R-136)');
      assert.ok(html.includes('compositeMetrics: () =>'),
        'hidden page exposes bounded composite paint metrics (R-136)');
      assert.ok(html.includes('const smearCanvases = new Map()'),
        'smear keeps a persistent canvas per widget');
      assert.ok(html.includes('smear: Number(options.smear) || 0'),
        'frame capture receives the smear setting');
      assert.ok(html.includes('smearCanvases.clear()'),
        'smear history resets on each evaluation');
      assert.ok(html.includes('painter(ctx, time, punchHaps, PUNCHCARD_TIMEFRAME)'),
        'punchcard uses the pinned four-cycle timeframe');
      assert.ok(html.includes("call.statement.slice(0, call.start - call.statementStart)"),
        'spiral captures the plain pattern before the REPL painter and tag');
      assert.ok(html.includes("import { spiralCanvasSize, spiralOptions } from './spiral-options.mjs';"),
        'spiral imports the pure option helper');
      assert.ok(html.includes('widgetPattern.spiral(spiralOptions(widgetOptionsForFrame))'),
        'spiral forwards bounded user options to the pinned painter');
      assert.ok(html.includes('const painter = painters[painters.length - 1];'),
        'spiral paints with the appended painter, not the REPL-ctx one');
      assert.ok(html.includes('const size = spiralCanvasSize(widgetOptionsForFrame);'),
        'spiral canvas size follows the wrapper size option');
      assert.ok(html.includes("emitCanvasFrame('_spiral', widgetKey, size, size,"),
        'spiral frames use the option-derived canvas size');
      assert.ok(html.includes("widgetType === '_pitchwheel'"),
        'pitchwheel frames are gated by the widget type');
      assert.ok(html.includes('drawModule.pitchwheel === \'function\''),
        'pitchwheel uses the pinned upstream painter');
      assert.ok(html.includes("import { pitchwheelOptions } from './pitchwheel-options.mjs';"),
        'pitchwheel imports the pure option helper');
      assert.ok(html.includes('...pitchwheelOptions(widgetOptionsForFrame),'),
        'pitchwheel forwards bounded user options to the painter');
      assert.ok(html.includes("emitCanvasFrame('_pitchwheel', widgetKey, 200, 200,"),
        'pitchwheel emits a bounded 200x200 canvas frame');
      assert.ok(html.includes('pitchHaps'),
        'pitchwheel filters captured haps to the current time');
      assert.ok(html.includes("haps: pitchHaps, ctx,"),
        'pitchwheel passes only sounding haps to the painter');
      assert.ok(html.includes("import { ANIMATE_HEIGHT, ANIMATE_WIDTH, parseSmear, stripAnimateCalls } from './animate-options.mjs';"),
        'animate imports the pure option helpers');
      assert.ok(html.includes('const smear = parseSmear(code);'),
        'animate parses and clamps the smear option');
      assert.ok(html.includes('pattern.animate({') && html.includes('smear,'),
        'animate forwards the bounded smear and callback to upstream');
      assert.ok(html.includes('assignAnalyserIds(stripAnimateCalls(stripFullWindowCalls(code)))'),
        'animate markers are removed before Strudel evaluation');
      assert.ok(html.includes("if (/_animate\\s*\\(/.test(code))"),
        'animate installation is gated by the marker');
      assert.ok(html.includes('const drawBaseline = (ctx, options = {}) => {'),
        'spectrum draws a baseline frame without audio consent');
      assert.ok(html.includes('drawBaseline(ctx, widgetOptionsForFrame)'),
        'spectrum forwards colour to the silent baseline');
      assert.ok(html.includes("import { spectrumGeometry, spectrumOptions, paintSpectrum } from './spectrum-frame.mjs';"),
        'spectrum imports the pure frame helpers');
      assert.ok(html.includes("import { waterfallFrame, waterfallOptions } from './spectrum-waterfall.mjs';"),
        'spectrum imports the upstream waterfall helpers (R-131)');
      assert.ok(html.includes('const y = settings.pos * ctx.canvas.height;'),
        'the silent baseline uses the configured pos, not mid-canvas');
      assert.ok(html.includes("web.getAnalyzerData('frequency', analyserId)"),
        'spectrum paints frequency data for its own key');
      assert.ok(html.includes('paintWaterfall(ctx, 200, 200, samples, widgetOptionsForFrame)'),
        'spectrum paints the scrolling waterfall with user settings');
      assert.ok(html.includes('persist: true'),
        'waterfall keeps a persistent canvas across frames');
      assert.ok(html.includes("smear = Number(options.smear) || 0"),
        'fscope full-window painter forwards smear fade (R-131)');
      assert.ok(!html.includes('min: -80, max: 0'),
        'spectrum no longer overwrites user min/max with hardcoded values');
      assert.ok(html.includes("import { assignAnalyserIds, scopeGeometry, paintScope } from './scope-frame.mjs';"),
        'scope imports the pure frame helpers');
      assert.ok(html.includes("web.getAnalyzerData('time', id)"),
        'scope reads analyser samples for its own id');
      assert.ok(html.includes('scopeGeometry(samples, {'),
        'scope derives canvas geometry from those samples');
      assert.ok(html.includes('paintScope(ctx, geometry, widgetOptionsForFrame)'),
        'scope forwards user settings to the canvas painter');
      assert.ok(!html.includes('widgetPainters('),
        'scope no longer relies on a rAF draw loop that queryArc cannot retrieve');
      assert.ok(html.includes('const analyserId = Number.isInteger(explicitId) && explicitId > 0 ? explicitId : occurrence;'),
        'scope and spectrum read the numeric id assigned to their occurrence');
      assert.ok(html.includes('stripAnimateCalls(stripFullWindowCalls(code))'),
        'user code is rewritten with numeric analyser ids in playing and captured patterns');
      assert.ok(html.includes('...pianorollOptions, time: rollTime, haps: rollHaps, ctx'),
        'pianoroll forwards user settings to the raw draw painter');
      assert.ok(html.includes('const { id: _pianorollTag, ...pianorollOptions } = widgetOptionsForFrame;'),
        'pianoroll drops the tag filter that would remove captured haps');
      assert.ok(html.includes('patterns[call.name + \':\' + index] = { pattern, options };'),
        'per-widget capture keeps the settings object');
      assert.ok(html.includes("import { analyserSilent } from './analyser-silence.mjs';"),
        'silent analyser detection uses the pure helper');
      assert.ok(html.includes('if (!analyserSilent(timeData))'),
        'silent analyser data produces a baseline instead of a stale waveform');
      assert.ok(html.includes("const ANALYSER_METHODS = ['_scope', '_spectrum'];")
        && html.includes('ANALYSER_METHODS.includes(call.name)'),
      'each analyser widget is captured up to its own call site');
      assert.ok(html.includes('const audioContext = new AudioContext();')
        && html.includes('await audioContext.suspend();')
        && html.includes('web.initStrudel({ audioContext })'),
        'initStrudel receives one explicit suspended context so it stays silent before consent');
      assert.ok(html.includes("if (context && context.state === 'suspended') {\n            await context.resume();"),
        'consent is the only path that resumes the hidden AudioContext');
      assert.ok(html.includes('audioState() {'),
        'the hidden mirror exposes AudioContext state for real-engine diagnostics');
      assert.ok(html.includes('punchcardVisibleHaps(pattern, haps, time)'),
        'full-window punchcard and wordfall use the continuous sliding window');
      assert.ok(html.includes('punchcardVisibleHaps(widgetPattern, widgetHaps, time)'),
        'inline punchcard and wordfall use the continuous sliding window');
      assert.ok(html.includes('attachFullWindowAnalyser('),
        'full-window analyser methods attach to the code line, past comments');
      assert.ok(html.includes('fullWindowCompositeKey(fullWindowMethods)'),
        'multiple full-window methods composite into one background placement');
    },
  },
  {
    name: 'handshake reports versions and capabilities without starting a browser',
    async fn() {
      /** @type {Array<Envelope>} */
      const emitted = [];
      let browserLaunches = 0;
      const dispatcher = makeDispatcher({
        emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope),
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
      assert.deepEqual(response.result.capabilities.export, [], 'deferred exports are not advertised');
      assert.equal(browserLaunches, 0);
      assert.equal(emitted.some((item) => item.event === 'status' && item.params.handshake === true), true);

      const beforeHello = makeDispatcher({ emit: () => {} });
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
      const dispatcher = makeDispatcher({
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

      // A missing autostart flag must not fall through to the page's implicit
      // autostart default; fail closed at the helper boundary.
      const missingAutostart = await dispatcher.dispatch(request(40, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 10 },
      }));
      assert.equal(missingAutostart.ok, false);
      assert.equal(missingAutostart.error.code, 'invalid_params');
      assert.equal(engine.calls.evaluate.length, 0);

      const granted = await dispatcher.dispatch(request(5, 'consent', { autoplay: true }));

      const missingAfterGrant = await dispatcher.dispatch(request(41, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 10 },
      }));
      assert.equal(missingAfterGrant.ok, false);
      assert.equal(missingAfterGrant.error.code, 'invalid_params');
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
      const calls = /** @type {BrowserCalls} */ (/** @type {unknown} */ ({
        launch: null, goto: null, waits: 0, closes: 0, order: [],
      }));
      const page = {
        async goto(/** @type {string} */ url, /** @type {{waitUntil: string}} */ options) {
          calls.order.push('goto');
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

      const opened = await makeBrowser({
        url: 'http://127.0.0.1:8765/page',
        findChromium: async () => null,
        chromiumFactory: async (/** @type {LaunchOptions} */ options) => {
          calls.launch = options;
          return browser;
        },
        onPage: async () => {
          calls.order.push('onPage');
        },
      });

      assert.equal(calls.launch.headless, true);
      assert.equal(calls.launch.executablePath, process.env.CHROMIUM_PATH || undefined,
        'launcher honors CHROMIUM_PATH when provided');
      assert.deepEqual(calls.launch.args, []);
      assert.deepEqual(calls.launch.ignoreDefaultArgs, ['--mute-audio'],
        'headless Chromium must not be launched with Playwright\'s default mute flag');
      assert.equal(calls.goto.url, 'http://127.0.0.1:8765/page');
      assert.equal(calls.goto.options.waitUntil, 'domcontentloaded');
      assert.deepEqual(calls.order, ['onPage', 'goto'], 'page hooks run before navigation');
      assert.equal(calls.waits, 1);
      const source = readFileSync(new URL('../../runtime-helper/browser.mjs', import.meta.url), 'utf8');
      assert.match(source, /\?sample_maps=0/, 'offline startup passes sample_maps=0');
      assert.equal(await opened.version(), 'test-chromium');
      await opened.close();
      assert.equal(calls.closes, 1);
    },
  },
  {
    name: 'auto-detects a system browser when no executable is configured',
    async fn() {
      const originalPath = process.env.CHROMIUM_PATH;
      process.env.CHROMIUM_PATH = '';
      let launch = /** @type {LaunchOptions|null} */ (null);
      const page = {
        async goto() {},
        async waitForFunction() {},
      };
      const browser = {
        async newPage() {
          return page;
        },
        async version() {
          return 'detected-chromium';
        },
        async close() {},
      };
      try {
        await makeBrowser({
          url: 'http://127.0.0.1:8765/page',
          findChromium: async () => '/opt/test/chromium',
          chromiumFactory: async (/** @type {LaunchOptions} */ options) => {
            launch = options;
            return browser;
          },
        });
      } finally {
        if (originalPath === undefined) {
          delete process.env.CHROMIUM_PATH;
        } else {
          process.env.CHROMIUM_PATH = originalPath;
        }
      }
      assert.ok(launch, 'launcher received options');
      assert.equal(launch.executablePath, '/opt/test/chromium',
        'discovered system browser is used when no path is configured');
    },
  },
  {
    name: 'default hidden page is served from loopback HTTP',
    async fn() {
      let requested = /** @type {string} */ (/** @type {unknown} */ (null));
      const page = {
        async goto(/** @type {string} */ url) {
          requested = url;
        },
        async waitForFunction() {},
      };
      const browser = {
        async newPage() {
          return page;
        },
        async version() {
          return 'test-chromium';
        },
        async close() {},
      };

      const opened = await makeBrowser({ chromiumFactory: async () => browser });
      assert.match(requested, /^http:\/\/127\.0\.0\.1:\d+\/index\.html$/, 'local page uses loopback HTTP');

      const response = await fetch(requested);
      assert.equal(response.status, 200);
      assert.match(await response.text(), /strdl hidden engine/);

      await opened.close();
      await assert.rejects(fetch(requested), 'local server closes with the browser');
    },
  },
  {
    name: 'an unavailable hidden engine fails connect with an actionable error',
    async fn() {
      const calls = { waits: 0, closes: 0 };
      const page = {
        async goto() {},
        async waitForFunction() {
          calls.waits += 1;
          throw new Error('timed out waiting for function');
        },
        async evaluate() {
          return 'bundled Strudel assets are unavailable: missing vendor files';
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

      const error = await makeBrowser({
        url: 'http://127.0.0.1:8765/page',
        chromiumFactory: async () => browser,
      }).catch((/** @type {unknown} */ failure) => failure);

      assert.ok(error instanceof ProtocolError, 'createBrowser rejects with a protocol error');
      assert.equal(error.code, 'engine_unavailable');
      assert.match(error.message, /bundled Strudel assets are unavailable/);
      assert.equal(calls.waits, 1);
      assert.equal(calls.closes, 1, 'a failed engine launch closes the browser');
    },
  },
  {
    name: 'handshake resolves the chromium version without launching a browser',
    async fn() {
      let browserLaunches = 0;
      let resolverOptions = /** @type {LaunchOptions} */ (/** @type {unknown} */ (null));
      const dispatcher = makeDispatcher({
        emit: () => {},
        chromium: '/tmp/chromium-test',
        chromiumVersionResolver: async (/** @type {LaunchOptions} */ options) => {
          resolverOptions = options;
          return 'Chromium 140.0.0';
        },
        browserFactory: async () => {
          browserLaunches += 1;
          throw new Error('hello must not launch a browser');
        },
      });

      const response = await dispatcher.dispatch(request(1, 'hello', {}));
      assert.equal(response.ok, true);
      assert.equal(response.result.chromium_version, 'Chromium 140.0.0');
      assert.equal(resolverOptions.chromium, '/tmp/chromium-test');
      assert.equal(browserLaunches, 0);
      await dispatcher.close();
    },
  },
  {
    name: 'control methods dispatch with validated parameters',
    async fn() {
      const engine = makeEngine();
      const dispatcher = makeDispatcher({ emit: () => {}, engineFactory: async () => engine });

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
      /** @type {Array<Envelope>} */
      const emitted = [];
      const engine = makeEngine(async () => {
        throw new Error('boom');
      });
      const dispatcher = makeDispatcher({
        emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope),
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
      /** @type {Array<Envelope>} */
      const emitted = [];
      const engine = makeDeferredEngine();
      const dispatcher = makeDispatcher({
        emit: (/** @type {Envelope} */ envelope) => emitted.push(envelope),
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

      await flush();
      assert.equal(engine.calls.length, 1);
      const firstResponse = await first;
      assert.equal(firstResponse.ok, false);
      assert.equal(firstResponse.error.code, 'eval_superseded');

      engine.calls[0].resolve({ ok: true, eval_error: null, latency_ms: 1 });
      await flush();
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
  {
    name: 'engine refuses evaluate and mirror calls while detached',
    async fn() {
      let evaluations = 0;
      const page = {
        async evaluate() {
          evaluations += 1;
          return { ok: true, eval_error: null, latency_ms: 1 };
        },
      };
      const engine = makeRuntimeEngine(page, { session: 'unit' });

      engine.detach();
      const refusedEval = await engine.evaluate('note("bd")', { bufnr: 1 }).catch((/** @type {unknown} */ error) => error);
      const refusedControl = /** @type {DispatchError} */ (await engine.stop().catch((/** @type {unknown} */ error) => error));
      assert.ok(refusedEval instanceof ProtocolError);
      assert.equal(refusedEval.code, 'engine_not_connected');
      assert.equal(refusedEval.retryable, true);
      assert.equal(refusedControl.code, 'engine_not_connected');
      assert.equal(evaluations, 0, 'a detached engine does not touch the page');

      assert.deepEqual(engine.attach(), {});
      const result = await engine.evaluate('note("sd")', { bufnr: 2 });
      assert.equal(result.ok, true);
      await engine.hush();
      assert.equal(evaluations, 2);
      await engine.close();
    },
  },
  {
    name: 'disconnect detaches, reconnect reattaches, and evaluation resumes',
    async fn() {
      const engine = makeEngine();
      const dispatcher = makeDispatcher({ emit: () => {}, engineFactory: async () => engine });

      await dispatcher.dispatch(request(1, 'hello', {}));
      await dispatcher.dispatch(request(2, 'connect', {}));
      assert.equal(engine.calls.attach, 1);
      assert.equal(engine.attached, true);

      await dispatcher.dispatch(request(3, 'disconnect', {}));
      assert.equal(engine.attached, false);
      assert.equal(engine.calls.close, 0, 'disconnect does not close the engine');

      const refusedControl = await dispatcher.dispatch(request(4, 'stop', {}));
      assert.equal(refusedControl.ok, false);
      assert.equal(refusedControl.error.code, 'engine_not_connected');
      assert.equal(refusedControl.error.retryable, true);
      assert.equal(engine.calls.stop, 0);

      const refusedEval = await dispatcher.dispatch(request(5, 'evaluate', {
        code: 'note("bd")',
        meta: { bufnr: 12, autostart: false },
      }));
      assert.equal(refusedEval.ok, false);
      assert.equal(refusedEval.error.code, 'engine_not_connected');
      assert.equal(engine.calls.evaluate.length, 0);

      await dispatcher.dispatch(request(6, 'connect', {}));
      assert.equal(engine.calls.attach, 2);
      assert.equal(engine.attached, true);

      const accepted = await dispatcher.dispatch(request(7, 'evaluate', {
        code: 'note("sd")',
        meta: { bufnr: 13, autostart: false },
      }));
      assert.equal(accepted.ok, true);
      assert.equal(engine.calls.evaluate.length, 1);
      assert.equal(engine.calls.evaluate[0].code, 'note("sd")');
      await dispatcher.close();
    },
  },
  {
    name: 'I/O defaults are disabled and unknown methods report method_not_found',
    async fn() {
      const dispatcher = makeDispatcher({ emit: () => {} });
      const hello = await dispatcher.dispatch(request(1, 'hello', {}));
      assert.deepEqual(hello.result.capabilities.export, []);
      assert.equal(hello.result.capabilities.osc, false);
      assert.equal(hello.result.capabilities.midi, false);

      let id = 2;
      for (const method of ['export.wav', 'export.png', 'export.events']) {
        const response = await dispatcher.dispatch(request(id, method, {}));
        assert.equal(response.ok, false, `${method} must not succeed`);
        assert.equal(response.error.code, 'io_disabled', method);
        assert.equal(response.error.retryable, false);
        id += 1;
      }

      const osc = await dispatcher.dispatch(request(id, 'osc.configure', {}));
      assert.equal(osc.ok, true);
      assert.equal(osc.result.applied.enable, false);
      id += 1;

      const midi = await dispatcher.dispatch(request(id, 'midi.configure', {}));
      assert.equal(midi.ok, true);
      assert.equal(midi.result.applied.enable, false);
      id += 1;

      const snapshot = await dispatcher.dispatch(request(id, 'visual.snapshot', { source: 'draw' }));
      assert.equal(snapshot.ok, false);
      assert.equal(snapshot.error.code, 'io_disabled');
      id += 1;

      const unknown = await dispatcher.dispatch(request(id, 'totally.unknown', {}));
      assert.equal(unknown.error.code, 'method_not_found');
      assert.equal(unknown.error.message, 'Unknown method: totally.unknown');
      await dispatcher.close();
    },
  },
  {
    name: 'slider.set validates the id and value before reaching the engine',
    async fn() {
      /** @type {Array<object>} */
      const calls = [];
      const engine = {
        evaluate: async () => ({ ok: true }),
        /** @param {string} id @param {number} value */
        setSlider: async (id, value) => {
          calls.push({ id, value });
          return { ok: true, id, value };
        },
        close: async () => ({}),
      };
      const dispatcher = makeDispatcher({
        emit: () => {},
        engineFactory: async () => /** @type {any} */ (engine),
      });
      try {
        dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', { provider: 'headless' }));
        const badId = await dispatcher.dispatch(request(3, 'slider.set', {
          id: 'evil', value: 0.5,
        }));
        assert.equal(badId.ok, false);
        assert.equal(badId.error.code, 'invalid_params');
        const badValue = await dispatcher.dispatch(request(4, 'slider.set', {
          id: 'slider_buf_26', value: 'half',
        }));
        assert.equal(badValue.ok, false);
        assert.equal(badValue.error.code, 'invalid_params');
        const ok = await dispatcher.dispatch(request(5, 'slider.set', {
          id: 'slider_buf_26', value: 0.6,
        }));
        assert.equal(ok.ok, true);
        assert.deepEqual(calls, [{ id: 'slider_buf_26', value: 0.6 }]);
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'audio.devices requires explicit capture consent',
    async fn() {
      /** @type {number} */
      let deviceCalls = 0;
      const engine = {
        evaluate: async () => ({ ok: true }),
        getAudioDevices: async () => {
          deviceCalls += 1;
          return { ok: true, devices: [{ label: 'Null Sink', id: 'null' }] };
        },
        close: async () => ({}),
      };
      const dispatcher = makeDispatcher({
        emit: () => {},
        engineFactory: async () => /** @type {any} */ (engine),
      });
      try {
        dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', { provider: 'headless' }));
        const denied = await dispatcher.dispatch(request(3, 'audio.devices', {}));
        assert.equal(denied.ok, false);
        assert.equal(denied.error.code, 'audio_capture_consent_required');
        assert.equal(deviceCalls, 0);
        const granted = await dispatcher.dispatch(request(4, 'audio.capture_consent', {
          grant: true,
        }));
        assert.equal(granted.ok, true);
        assert.equal(granted.result.granted, true);
        const devices = await dispatcher.dispatch(request(5, 'audio.devices', {}));
        assert.equal(devices.ok, true);
        assert.equal(/** @type {{devices: unknown[]}} */ (
          /** @type {unknown} */ (devices.result)).devices.length, 1);
        assert.equal(deviceCalls, 1);
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'audio output device name is withheld until capture consent (ADR-0072)',
    async fn() {
      /** @type {Array<object>} */
      const applied = [];
      let initCalls = 0;
      const engine = {
        evaluate: async () => ({ ok: true }),
        initAudio: async () => { initCalls += 1; },
        configureAudio: async (/** @type {object} */ options) => {
          applied.push({ ...options });
          return { applied: options };
        },
        close: async () => ({}),
      };
      const dispatcher = makeDispatcher({
        emit: () => {},
        engineFactory: async () => /** @type {any} */ (engine),
      });
      try {
        dispatcher.dispatch(request(1, 'hello', {}));
        await dispatcher.dispatch(request(2, 'connect', {
          provider: 'headless',
          engine: { audio_device_name: 'Null Sink' },
        }));
        await dispatcher.dispatch(request(3, 'consent', { autoplay: true }));
        assert.equal(initCalls, 1, 'playback consent initialises audio');
        assert.equal(/** @type {{audioDeviceName?: unknown}} */ (applied.at(-1) || {}).audioDeviceName,
          undefined, 'playback consent never passes audioDeviceName to upstream initAudio');
        const granted = await dispatcher.dispatch(request(4, 'audio.capture_consent', {
          grant: true,
        }));
        assert.equal(granted.ok, true);
        assert.equal(/** @type {{audioDeviceName?: unknown}} */ (applied.at(-1) || {}).audioDeviceName,
          'Null Sink', 'capture consent activates the configured output device');
        await dispatcher.dispatch(request(5, 'audio.capture_consent', { grant: false }));
        assert.equal(/** @type {{audioDeviceName?: unknown}} */ (applied.at(-1) || {}).audioDeviceName,
          undefined, 'revoking capture consent removes the output device name');
      } finally {
        await dispatcher.close();
      }
    },
  },
  {
    name: 'hidden page rewrites slider calls and exposes the live slider mirror method',
    fn() {
      const html = readFileSync(new URL('../../runtime-helper/public/index.html', import.meta.url), 'utf8');
      assert.ok(html.includes("import { restoreSliderValues, rewriteSliderCalls } from './slider-options.mjs';"),
        'hidden page imports the slider rewrite and value-restore helpers');
      assert.ok(html.includes('const sliderRewrite = rewriteSliderCalls(code, visualCode);'),
        'evaluated code uses stable buffer-derived slider ids');
      assert.ok(html.includes('restoreSliderValues(previousSliderValues, previousSliders,'),
        're-evaluation restores live slider values for unchanged calls');
      assert.ok(html.includes('setSlider(id, value)'),
        'hidden mirror exposes setSlider for live control');
      assert.ok(html.includes("get('feed_strudel') === '1'"),
        'hidden page wires opt-in Hydra feedStrudel parity (R-130)');
      assert.ok(html.includes("import {\n      MAX_PRINT_LINES, PRINT_LOG_CODE, createPrintSink, normalizePrintLine,\n      printLogDetail, printWidgetKey,\n    } from './print-sink.mjs';"),
        'hidden page imports the print log sink helpers (R-132)');
      assert.ok(html.includes("first.startsWith('%c[print(line:')"),
        'hidden page routes print() console output into strudel.log');
      assert.ok(html.includes("message.startsWith('[print(line:')")
        && html.includes('event.stopPropagation()'),
        'hidden page suppresses the duplicate DOM strudel.log print event');
      assert.ok(html.includes('installPrintBridge(activeProto)')
        && html.includes('return this.print({ ...options, id: key, el: sink });'),
        'hidden page bridges _print() to a bounded log sink without a DOM widget');
      assert.ok(html.includes("from './websocket-bridge.mjs';"),
        'hidden page imports the bounded websocket bridge (R-135)');
      assert.ok(html.includes("get('websocket') === '1'")
        && html.includes('createWebsocketRegistry({')
        && html.includes('installWebsocketScope()')
        && html.includes('websocketRegistry.closeAll()'),
        'hidden page gates, installs and tears down websocket sources');
      assert.ok(html.includes('async getAudioDevices()'),
        'hidden mirror exposes consent-gated audio device enumeration (R-130)');
      assert.ok(html.includes("get('soundfont_url')")
        && html.includes("parsed.origin === location.origin && parsed.pathname === '/soundfonts'")
        && html.includes('replModule.setSoundfontUrl(localSoundfontUrl)')
        && html.includes('await replModule.registerSoundfonts()'),
        'hidden page registers upstream soundfonts from the same-origin loopback route only (R-130)');
      const browserSource = readFileSync(
        new URL('../../runtime-helper/browser.mjs', import.meta.url), 'utf8');
      assert.ok(browserSource.includes('async function readSoundfontFile(')
        && browserSource.includes('await stat(file)')
        && browserSource.includes('pathname.startsWith(\'/soundfonts/\')')
        && browserSource.includes("query.set('soundfont_url'"),
        'operator soundfont directory is confined, size-checked and served same-origin (R-130)');
    },
  },
];
