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
 * @param {object} [options={}] - Engine options.
 * @param {string} [options.session='default'] - Session identifier recorded on
 *   the handle.
 * @returns {object} Engine transport handle; see its methods for contracts.
 * @see createBrowser
 */
export function createEngine(page, options = {}) {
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
   * @param {Array<*>} [args=[]] - Arguments forwarded in order.
   * @returns {Promise<*>} The mirror method's resolved value.
   * @throws {ProtocolError} If the transport is detached.
   * @throws {Error} If the mirror method is missing or rejects in the page.
   * @private
   */
  async function callMirror(method, args = []) {
    requireConnected();
    return page.evaluate(async ({ methodName, methodArgs }) => {
      const mirror = window.strudelMirror;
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
      const result = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.evaluate !== 'function') {
          return { ok: false, eval_error: 'strudelMirror.evaluate is unavailable' };
        }
        const startedAt = performance.now();
        const output = await mirror.evaluate({
          code: payload.code,
          meta: payload.meta,
        });
        return {
          ok: output?.ok !== false,
          eval_error: output?.eval_error ?? mirror.repl?.state?.evalError ?? null,
          latency_ms: Math.round(performance.now() - startedAt),
        };
      }, { code, meta });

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
     * @returns {Promise<*>} The raw log payload produced by the page.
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
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.renderPatternAudio !== 'function') {
          throw new Error('strudelMirror.renderPatternAudio is unavailable');
        }
        return mirror.renderPatternAudio(payload);
      }, options);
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
     * @returns {Promise<*>} The mirror's raw configure result.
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
     * @param {object} [options={}] - Optional `max_width` / `max_height` caps.
     * @returns {Promise<object|null>} Normalised `{ data_url, width, height }`,
     *   or `null` when the page had no frame.
     * @throws {ProtocolError} If detached, or the capture result is malformed.
     * @see normalizeCaptureResult
     */
    async captureFrame(source, view, options = {}) {
      requireConnected();
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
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
     * @param {object} [options={}] - Optional `max_events` cap.
     * @returns {Promise<object|null>} Normalised pattern payload, or `null` when
     *   the page produced no data.
     * @throws {ProtocolError} If detached, or the payload is malformed.
     * @see normalizePatternPayload
     */
    async patternEvents(source, view, options = {}) {
      requireConnected();
      const raw = await page.evaluate(async (payload) => {
        const mirror = window.strudelMirror;
        if (!mirror || typeof mirror.patternEvents !== 'function') {
          throw new Error('strudelMirror.patternEvents is unavailable');
        }
        return mirror.patternEvents(payload);
      }, { source, view, max_events: options.max_events ?? null });
      if (raw === null || raw === undefined) {
        return null;
      }
      return normalizePatternPayload(raw);
    },

    /**
     * Fetch the mirror's raw status payload.
     *
     * @returns {Promise<*>} Raw status object reported by the page.
     * @throws {ProtocolError} If the transport is detached.
     */
    async status() {
      return callMirror('status');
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
