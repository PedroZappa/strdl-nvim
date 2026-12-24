/**
 * Thin adapter over the page-side `window.strudelMirror` engine.
 *
 * createEngine() returns a transport handle whose methods forward to the
 * mirror inside the hidden page. The handle tracks attachment locally: once
 * detached or closed, control calls fail with a retryable `engine_not_connected`
 * error until attach() is called again. Visual payloads are normalised through
 * the shared visuals module before leaving this layer.
 *
 * @module strdl-helper/engine
 */

/**
 * Page-side mirror methods used by this adapter.
 *
 * Each method is called through Playwright and returns a serialisable value.
 *
 * @typedef {object} EngineMirror
 * @property {Callable} [evaluate] - Evaluate source text.
 * @property {Callable} [stop] - Stop the current pattern.
 * @property {Callable} [pause] - Pause the current pattern.
 * @property {Callable} [hush] - Silence all patterns.
 * @property {Callable} [tempo] - Set the tempo.
 * @property {Callable} [mute] - Set the mute state.
 * @property {Callable} [logs] - Read accumulated logs.
 * @property {Callable} [renderPatternAudio] - Render WAV bytes.
 * @property {Callable} [initAudio] - Initialise audio after consent.
 * @property {Callable} [playAudioPreview] - Decode and play a WAV preview.
 * @property {Callable} [playAudioPreview] - Decode and play a WAV preview.
 * @property {Callable} [configureAudio] - Apply audio settings.
 * @property {Callable} [configureMidi] - Apply MIDI settings.
 * @property {Callable} [captureFrame] - Capture a visual frame.
 * @property {Callable} [patternEvents] - Read native pattern events.
 * @property {Callable} [status] - Read transport status.
 * @property {{state?: {evalError?: string|null}}} [repl] - REPL error state.
 */

/**
 * Window augmented with the page-side mirror.
 *
 * @typedef {object} MirrorWindow
 * @property {EngineMirror} [strudelMirror] - Mirror installed by the page.
 */

/**
 * Minimal Playwright page surface used by createEngine().
 *
 * @typedef {object} EnginePage
 * @property {Callable} evaluate - Evaluate a function in page context.
 */

/**
 * Options accepted by createEngine().
 *
 * @typedef {object} EngineOptions
 * @property {string} [session] - Session identifier recorded on the handle.
 */

/**
 * Evaluation result returned by the mirror.
 *
 * @typedef {object} EvalResult
 * @property {boolean} ok - Whether evaluation succeeded.
 * @property {string|null} eval_error - Evaluation error, when present.
 * @property {number} latency_ms - Round-trip latency in milliseconds.
 */

/**
 * Raw audio payload returned by the page renderer.
 *
 * @typedef {string|{encoding?: unknown, data?: unknown}} AudioPayload
 */

/**
 * Options accepted by visual capture calls.
 *
 * @typedef {object} CaptureOptions
 * @property {number} [max_width] - Maximum frame width in pixels.
 * @property {number} [max_height] - Maximum frame height in pixels.
 * @property {number} [max_events] - Maximum native events in a batch.
 */

/**
 * Engine transport handle returned by createEngine().
 *
 * @typedef {object} EngineHandle
 * @property {Callable} evaluate - Evaluate source text.
 * @property {Callable} stop - Stop the current pattern.
 * @property {Callable} pause - Pause the current pattern.
 * @property {Callable} hush - Silence all patterns.
 * @property {Callable} tempo - Set the tempo.
 * @property {Callable} mute - Set the mute state.
 * @property {Callable} logs - Read accumulated logs.
 * @property {Callable} renderPatternAudio - Render WAV bytes.
 * @property {Callable} initAudio - Initialise audio after consent.
 * @property {Callable} playAudioPreview - Play a bounded WAV preview.
 * @property {Callable} configureAudio - Apply audio settings.
 * @property {Callable} configureMidi - Apply MIDI settings.
 * @property {Callable} captureFrame - Capture a visual frame.
 * @property {Callable} patternEvents - Read native pattern events.
 * @property {Callable} status - Read transport status.
 * @property {Callable} setSlider - Update a live slider value.
 * @property {Callable} getAudioDevices - Enumerate audio output devices after
 *   explicit capture consent.
 * @property {Callable} attach - Re-enable the transport.
 * @property {Callable} detach - Detach the transport.
 * @property {Callable} close - Mark the transport closed.
 * @property {string} session - Session identifier echoed by the handle.
 */

import { ProtocolError } from './protocol.mjs';
import { normalizeCaptureResult, normalizePatternPayload } from './visuals.mjs';

/**
 * Create a mirror-backed engine handle for one session.
 *
 * No browser or page is created here; `page` must already be a live Playwright
 * page hosting the Strudel mirror. The returned object exposes transport,
 * transport control, transport-parameter, logging, export and visual-capture
 * operations. `session` is echoed in returned metadata for callers that need it.
 *
 * @param {object} page - Playwright page exposing `window.strudelMirror`.
 * @param {EngineOptions} [options={}] - Engine options; `session` defaults to
 *   `'default'` and is recorded on the handle.
 * @returns {EngineHandle} Engine transport handle; see its methods for
 *   contracts.
 * @see createBrowser
 */
export function createEngine(page, options = {}) {
  const enginePage = /** @type {EnginePage} */ (/** @type {unknown} */ (page));
  const session = options.session || 'default';
  let detached = false;

  /**
   * Reject control calls made after the transport has been detached.
   *
   * @returns {void} Resolves without value while attached.
   * @throws {ProtocolError} With retryable `engine_not_connected` when detached.
   * @private
   */
  function requireConnected() {
    if (detached) {
      throw new ProtocolError('engine_not_connected', 'The engine transport is detached.', true);
    }
  }

  /**
   * Invoke one named mirror method inside the page with positional arguments.
   *
   * Checks attachment before crossing the CDP boundary. The method name and
   * arguments are serialised by Playwright; a missing method is reported by the
   * page as a rejected evaluation, not swallowed locally.
   *
   * @param {string} method - Name of the `window.strudelMirror` method to call.
   * @param {Array<unknown>} [args=[]] - Arguments forwarded in order.
   * @returns {Promise<unknown>} The mirror method's resolved value.
   * @throws {ProtocolError} If the transport is detached.
   * @throws {Error} If the mirror method is missing or rejects in the page.
   * @private
   */
  async function callMirror(method, args = []) {
    requireConnected();
    return enginePage.evaluate(
      /**
       * @param {{methodName: string, methodArgs: unknown[]}} call - Mirror call
       *   descriptor forwarded through the page boundary.
       * @returns {Promise<unknown>} The mirror method's resolved value.
       */
      async ({ methodName, methodArgs }) => {
      const mirror = /** @type {Record<string, Callable>} */ (/** @type {unknown} */ (
        /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror));
      if (!mirror || typeof mirror[methodName] !== 'function') {
        throw new Error(`strudelMirror.${methodName} is unavailable`);
      }
      return mirror[methodName](...methodArgs);
    }, { methodName: method, methodArgs: args });
  }

  return {
    /**
     * Evaluate Strudel source inside the page and report timing.
     *
     * Measures round-trip latency with `performance.now()` in the page and
     * falls back to wall-clock `Date.now()` when the page omits a finite value.
     * A mirror-reported `eval_error`, or a failed `ok` flag, is surfaced as a
     * non-retryable `eval_error` ProtocolError; no partial result is returned.
     *
     * @param {string} code - Strudel source text to evaluate.
     * @param {object} meta - Evaluation metadata forwarded to the mirror,
     *   including the explicit buffer number and autostart intent.
     * @returns {Promise<object>} `{ ok, eval_error, latency_ms }` with `ok: true`
     *   and `eval_error: null` on success.
     * @throws {ProtocolError} If detached, or if evaluation fails.
     */
    async evaluate(code, meta) {
      requireConnected();
      const started = Date.now();
      const result = /** @type {EvalResult} */ (await enginePage.evaluate(
        /**
         * @param {{code: string, meta: object}} payload - Evaluation payload.
         * @returns {Promise<{ok: boolean, eval_error: string|null,
         *   latency_ms?: number}>} Mirror evaluation outcome and timing.
         */
        async (payload) => {
        const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
        if (!mirror || typeof mirror.evaluate !== 'function') {
          return { ok: false, eval_error: 'strudelMirror.evaluate is unavailable' };
        }
        const startedAt = performance.now();
        const output = /** @type {{ok?: boolean, eval_error?: string|null}} */ (
          await mirror.evaluate({
            code: payload.code,
            meta: payload.meta,
          }));
        return {
          ok: output?.ok !== false,
          eval_error: output?.eval_error ?? mirror.repl?.state?.evalError ?? null,
          latency_ms: Math.round(performance.now() - startedAt),
        };
      }, { code, meta }));

      if (!result?.ok || result.eval_error) {
        throw new ProtocolError('eval_error', String(result?.eval_error ?? 'evaluation failed'), false);
      }
      return {
        ok: true,
        eval_error: null,
        latency_ms: Number.isFinite(result.latency_ms) ? result.latency_ms : Date.now() - started,
      };
    },

    /**
     * Stop the currently playing pattern via the mirror.
     *
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async stop() {
      await callMirror('stop');
      return {};
    },

    /**
     * Pause the currently playing pattern via the mirror.
     *
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async pause() {
      await callMirror('pause');
      return {};
    },

    /**
     * Silence all playing patterns via the mirror.
     *
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async hush() {
      await callMirror('hush');
      return {};
    },

    /**
     * Set the transport tempo in beats per minute.
     *
     * The value is forwarded unvalidated; the dispatcher validates `bpm`.
     *
     * @param {number} bpm - Positive beats-per-minute value.
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async tempo(bpm) {
      await callMirror('tempo', [bpm]);
      return {};
    },

    /**
     * Set the transport mute state.
     *
     * @param {boolean} state - `true` to mute, `false` to unmute.
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async mute(state) {
      await callMirror('mute', [state]);
      return {};
    },

    /**
     * Fetch the mirror's accumulated log entries.
     *
     * @returns {Promise<unknown>} The raw log payload produced by the page.
     * @throws {ProtocolError} If the transport is detached.
     */
    async logs() {
      return callMirror('logs');
    },

    /**
     * Render the current pattern to WAV audio inside the page.
     *
     * The hidden engine may return a base64 string or a `{ encoding, data }`
     * object; both are decoded into a Node Buffer. A missing or unsupported
     * payload is rejected with a non-retryable `invalid_export` error.
     * Rendering is a side-effecting audio operation in the page.
     *
     * @param {object} [options={}] - Render options passed to the mirror
     *   (session, audio config, cps, begin, end and sample rate).
     * @returns {Promise<Buffer>} Decoded WAV bytes.
     * @throws {ProtocolError} If detached, or if the payload is missing or
     *   unsupported (`invalid_export`).
     */
    async renderPatternAudio(options = {}) {
      requireConnected();
      const raw = /** @type {AudioPayload|null|undefined} */ (await enginePage.evaluate(
        /**
         * @param {object} payload - Audio render options forwarded to the mirror.
         * @returns {Promise<AudioPayload|null|undefined>} Raw audio payload.
         */
        async (payload) => {
        const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
        if (!mirror || typeof mirror.renderPatternAudio !== 'function') {
          throw new Error('strudelMirror.renderPatternAudio is unavailable');
        }
        return /** @type {Promise<AudioPayload|null|undefined>} */ (
          /** @type {unknown} */ (mirror.renderPatternAudio(payload)));
      }, options));
      if (!raw) {
        throw new ProtocolError('invalid_export', 'The hidden engine returned no audio data.', false);
      }
      if (typeof raw === 'string') {
        return Buffer.from(raw, 'base64');
      }
      if (raw.encoding === 'base64' && typeof raw.data === 'string') {
        return Buffer.from(raw.data, 'base64');
      }
      throw new ProtocolError('invalid_export', 'The hidden engine returned unsupported audio data.', false);
    },

    /**
     * Initialise the page's audio context after an explicit consent grant.
     *
     * This is the operation that may start audio output in the hidden browser;
     * callers must enforce consent before invoking it.
     *
     * @param {object} [options={}] - Audio options forwarded to the mirror.
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async initAudio(options = {}) {
      await callMirror('initAudio', [options]);
      return {};
    },

    /**
     * Decode and play a bounded base64 WAV preview through the hidden engine.
     *
     * Callers must enforce per-session audio consent before invoking this;
     * playback does not touch the Strudel pattern or scheduler state.
     *
     * @param {{data: string, mime?: string}} payload - Base64 WAV payload.
     * @returns {Promise<object>} Mirror result including `duration_ms`.
     * @throws {ProtocolError} If the transport is detached or the payload fails.
     */
    async playAudioPreview(payload) {
      requireConnected();
      return /** @type {Promise<object>} */ (
        /** @type {unknown} */ (await callMirror('playAudioPreview', [payload])));
    },

    /**
     * Apply audio configuration to the page without starting playback.
     *
     * @param {object} [options={}] - Audio knobs forwarded to the mirror.
     * @returns {Promise<object>} Empty result object on success.
     * @throws {ProtocolError} If the transport is detached.
     */
    async configureAudio(options = {}) {
      await callMirror('configureAudio', [options]);
      return {};
    },

    /**
     * Apply WebMIDI configuration to the page.
     *
     * @param {object} [options={}] - MIDI options forwarded to the mirror.
     * @returns {Promise<unknown>} The mirror's raw configure result.
     * @throws {ProtocolError} If the transport is detached.
     */
    async configureMidi(options = {}) {
      return callMirror('configureMidi', [options]);
    },

    /**
     * Capture one visual frame for an image-based source.
     *
     * Forwards size caps to the page and passes the raw result through
     * normalizeCaptureResult(), so a `null` result stays `null` and a malformed
     * result raises `invalid_params`.
     *
     * @param {string} source - Visual source, `draw` or `hydra`.
     * @param {string} view - View name requested for this capture.
     * @param {CaptureOptions} [options={}] - Optional `max_width` /
     *   `max_height` caps.
     * @returns {Promise<object|null>} Normalised `{ data_url, width, height }`,
     *   or `null` when the page had no frame.
     * @throws {ProtocolError} If detached, or the capture result is malformed.
     * @see normalizeCaptureResult
     */
    async captureFrame(source, view, options = {}) {
      requireConnected();
      const raw = await enginePage.evaluate(
        /**
         * @param {{source: string, view: string, max_width: number|null,
         *   max_height: number|null}} payload - Capture request.
         * @returns {Promise<unknown>} Raw capture result from the page.
         */
        async (payload) => {
        const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
        if (!mirror || typeof mirror.captureFrame !== 'function') {
          throw new Error('strudelMirror.captureFrame is unavailable');
        }
        return mirror.captureFrame(payload);
      }, {
        source,
        view,
        max_width: options.max_width ?? null,
        max_height: options.max_height ?? null,
      });
      return normalizeCaptureResult(raw);
    },

    /**
     * Fetch one batch of native pattern events from the page.
     *
     * A `null`/`undefined` page result maps to `null` so "no data yet" is
     * distinguishable from a malformed batch, which is validated by
     * normalizePatternPayload().
     *
     * @param {string} source - Visual source, expected to be `native`.
     * @param {string} view - Native view name requested for this batch.
     * @param {CaptureOptions} [options={}] - Optional `max_events` cap.
     * @returns {Promise<object|null>} Normalised pattern payload, or `null` when
     *   the page produced no data.
     * @throws {ProtocolError} If detached, or the payload is malformed.
     * @see normalizePatternPayload
     */
    async patternEvents(source, view, options = {}) {
      requireConnected();
      const raw = await enginePage.evaluate(
        /**
         * @param {{source: string, view: string, max_events: number|null}} payload
         *   - Native event batch request.
         * @returns {Promise<unknown>} Raw event batch from the page.
         */
        async (payload) => {
        const mirror = /** @type {MirrorWindow} */ (/** @type {unknown} */ (window)).strudelMirror;
        if (!mirror || typeof mirror.patternEvents !== 'function') {
          throw new Error('strudelMirror.patternEvents is unavailable');
        }
        return mirror.patternEvents(payload);
      }, { source, view, max_events: options.max_events ?? null });
      if (raw === null || raw === undefined) {
        return null;
      }
      return normalizePatternPayload(/** @type {Record<string, unknown>} */ (
        /** @type {unknown} */ (raw)));
    },

    /**
     * Fetch the mirror's raw status payload.
     *
     * @returns {Promise<unknown>} Raw status object reported by the page.
     * @throws {ProtocolError} If the transport is detached.
     */
    async status() {
      return callMirror('status');
    },

    /**
     * Update one registered slider value in the hidden page at query time.
     *
     * @param {string} id - Stable buffer-derived slider id.
     * @param {number} value - Finite slider value.
     * @returns {Promise<object>} Mirror result with `ok`, `id` and `value`.
     * @throws {ProtocolError} If the transport is detached or the mirror fails.
     */
    async setSlider(id, value) {
      requireConnected();
      const result = await callMirror('setSlider', [id, value]);
      return /** @type {object} */ (/** @type {unknown} */ (result));
    },

    /**
     * Enumerate hidden-browser audio output devices with capture consent.
     *
     * @returns {Promise<object>} Mirror result with `ok` and bounded `devices`.
     * @throws {ProtocolError} If the transport is detached or the mirror fails.
     */
    async getAudioDevices() {
      requireConnected();
      const result = await callMirror('getAudioDevices');
      return /** @type {object} */ (/** @type {unknown} */ (result));
    },

    /**
     * Re-enable the transport after a detach.
     *
     * Clears the local detached flag; it does not reopen a browser that was
     * closed with close().
     *
     * @returns {object} Empty result object.
     */
    attach() {
      detached = false;
      return {};
    },

    /**
     * Detach the transport without shutting down the browser or page.
     *
     * Subsequent control calls fail until attach() is called. No result is
     * returned.
     *
     * @returns {void} No value.
     */
    detach() {
      detached = true;
    },

    /**
     * Mark the transport permanently closed for this handle.
     *
     * Like detach(), this only flips local state; the caller owns browser and
     * page teardown.
     *
     * @returns {Promise<object>} Empty result object.
     */
    async close() {
      detached = true;
      return {};
    },

    session,
  };
}
