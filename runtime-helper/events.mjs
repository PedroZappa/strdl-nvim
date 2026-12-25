/**
 * Bridges page-side logs and inline visual images into protocol events.
 *
 * attachPageEvents() wires Playwright console/pageerror listeners, exposes two
 * functions into the page for structured log and PNG delivery, and installs an
 * init script that forwards Strudel's own `strudel.log` DOM events. Inline
 * images are written to a bounded temporary PNG path and emitted additively;
 * a failed write never affects audio. The returned function detaches every
 * listener and removes the exposed bindings.
 *
 * @module strdl-helper/events
 */

/**
 * Minimal Playwright page surface used by the event bridge.
 *
 * Every method is optional so a test double can expose only the seams it needs.
 *
 * @typedef {object} EventPage
 * @property {Callable} [on] - Register a page event listener.
 * @property {Callable} [off] - Remove a page event listener.
 * @property {Callable} [exposeFunction] - Bind a function into the page.
 * @property {Callable} [addInitScript] - Install a page init script.
 * @property {Callable} [removeExposedFunction] - Remove a page binding.
 */

/**
 * Console message shape used by the console listener.
 *
 * @typedef {object} ConsoleMessage
 * @property {() => string} [text] - Return the rendered console text.
 */

/**
 * Mutable rate-limit state for additive inline images.
 *
 * @typedef {object} ImageState
 * @property {Map<string, number>} last_at - Last emission time per widget.
 * @property {Set<string>} widgets - Distinct widget names already seen.
 * @property {Map<string, string>} files - Latest temp PNG path per widget.
 * @property {() => number} now - Clock used for rate limiting.
 */

/**
 * Test seams accepted by attachPageEvents().
 *
 * @typedef {object} EventOptions
 * @property {() => number} [now] - Clock used for image rate limiting.
 */

import { unlinkSync } from 'node:fs';
import { event } from './protocol.mjs';
import { writeTempPng } from './tmp_png.mjs';

/**
 * Name of the page-exposed function used for structured log delivery.
 */
const LOG_BINDING = '__strdlEmitLog';

/**
 * Name of the page-exposed function used for additive inline PNG delivery.
 */
const IMAGE_BINDING = '__strdlEmitInlineImage';

/**
 * Log severities accepted verbatim before fuzzy keyword fallback.
 */
const LEVELS = new Set(['debug', 'info', 'warn', 'error']);

// Bounds for the additive inline-image path. The page mirrors the dimension cap.
/**
 * Hard limits applied to inline PNG events and mirrored by the page.
 *
 * Oversized payloads, too many distinct widgets, invalid dimensions and
 * frames arriving faster than max_fps are silently dropped.
 *
 * @property {number} max_bytes - Maximum decoded PNG size in bytes.
 * @property {number} max_dimension - Maximum allowed width or height in pixels.
 * @property {number} max_widgets - Maximum distinct widget names retained.
 * @property {number} max_fps - Maximum emissions per widget per second.
 */
export const INLINE_IMAGE_LIMITS = Object.freeze({
  max_bytes: 1024 * 1024,
  max_dimension: 1024,
  max_widgets: 32,
  max_fps: 60,
});

/**
 * Emit a `log` event with a normalised payload.
 *
 * Pure with respect to the page: it only builds and forwards an envelope. The
 * `data` field is passed through unchanged and may be `null`.
 *
 * @param {Callable} emit - Sink receiving the constructed event envelope.
 * @param {string} session - Session identifier included in the payload.
 * @param {string} level - Severity label (`debug`, `info`, `warn` or `error`).
 * @param {string} message - Human-readable log text.
 * @param {unknown} [data=null] - Optional structured detail.
 * @returns {void} No value; the event is delivered through `emit`.
 */
export function emitLog(emit, session, level, message, data = null) {
  const text = typeof message === 'string' ? message : String(message ?? '');
  emit(event('log', {
    level,
    message: truncateLogMessage(text),
    data,
    session,
  }));
}

/**
 * Coerce an arbitrary log-level value to a supported severity.
 *
 * Exact members of LEVELS pass through; otherwise the lower-cased string is
 * searched for `error` or `warn`, falling back to `info`. Never throws.
 *
 * @param {unknown} value - Candidate severity from a page log object.
 * @returns {string} One of `debug`, `info`, `warn` or `error`.
 * @private
 */
function logLevel(value) {
  if (typeof value === 'string' && LEVELS.has(value)) {
    return value;
  }
  const text = String(value ?? '').toLowerCase();
  if (text.includes('error')) {
    return 'error';
  }
  if (text.includes('warn')) {
    return 'warn';
  }
  return 'info';
}

/** Maximum length of a normalised log message before truncation. */
const MAX_LOG_MESSAGE = 8192;

/**
 * Bound an unstructured log message before it enters the event stream.
 *
 * @param {string} message - Raw log message.
 * @returns {string} Message truncated to MAX_LOG_MESSAGE characters.
 * @private
 */
function truncateLogMessage(message) {
  return message.length > MAX_LOG_MESSAGE
    ? `${message.slice(0, MAX_LOG_MESSAGE)}... [truncated]`
    : message;
}

/**
 * Normalise a page log detail into level, message and data fields.
 *
 * Strings and non-objects become `info` entries with no data. For objects,
 * severity comes from `level` or `type`, the message from `message` or `text`,
 * and `data` is retained only when primitive-safe; a present `type` is folded
 * into data so the information is not lost. Never throws.
 *
 * @param {unknown} detail - Raw detail delivered by the page bridge.
 * @returns {{level: string, message: string, data: unknown}} Normalised log fields.
 * @private
 */
function normalizeLogDetail(detail) {
  if (typeof detail === 'string') {
    return { level: 'info', message: truncateLogMessage(detail), data: null };
  }
  if (!detail || typeof detail !== 'object') {
    return { level: 'info', message: truncateLogMessage(String(detail ?? '')), data: null };
  }

  const record = /** @type {Record<string, unknown>} */ (detail);
  const level = logLevel(record.level ?? record.type);
  const rawMessage = record.message ?? record.text ?? record;
  const message = truncateLogMessage(
    typeof rawMessage === 'string' ? rawMessage : String(rawMessage),
  );
  let data = record.data ?? null;
  if (record.type !== undefined) {
    const extra = data && typeof data === 'object' && !Array.isArray(data)
      ? /** @type {Record<string, unknown>} */ (data)
      : {};
    data = { type: record.type, ...extra };
  }
  return { level, message, data };
}

/**
 * Install a page-side listener that forwards Strudel log events.
 *
 * Intended to run via `page.addInitScript()` inside the browser, not in Node.
 * Uses a WeakSet to deliver each log event only once, even when it is observed
 * on both `window` and `document`. Forwarding is a no-op until the exposed
 * LOG_BINDING function exists.
 *
 * @returns {void} No value; listeners are registered as a side effect.
 * @private
 */
function installStrudelLogBridge() {
  const bindingName = '__strdlEmitLog';
  const handled = new WeakSet();
  /**
   * Forward one DOM log event to the exposed bridge, exactly once.
   *
   * @param {Event} logEvent - `strudel.log` event carrying a `detail` payload.
   * @returns {void} No value; delivery happens through the page binding.
   * @private
   */
  const forward = (logEvent) => {
    if (!logEvent || handled.has(logEvent)) {
      return;
    }
    handled.add(logEvent);
    const bridge = /** @type {Record<string, unknown>} */ (/** @type {unknown} */ (window))[bindingName];
    if (typeof bridge !== 'function') {
      return;
    }
    const custom = /** @type {{detail?: unknown}} */ (/** @type {unknown} */ (logEvent));
    bridge(custom.detail !== undefined ? custom.detail : '');
  };

  window.addEventListener('strudel.log', forward);
  if (typeof document !== 'undefined') {
    document.addEventListener('strudel.log', forward);
  }
}

/**
 * Attach all page-side event and image bridges for one session.
 *
 * Registers Playwright `console` and `pageerror` listeners, exposes LOG_BINDING
 * and IMAGE_BINDING into the page, and installs the Strudel log init script.
 * Console lines containing data URLs are ignored to avoid duplicating inline
 * images. Images are written synchronously to unpredictable exclusive temp
 * files and emitted as `visual_image` events; replaced frames and teardown
 * remove earlier files. All validation failures are additive no-ops.
 *
 * @param {EventPage} page - Playwright page, or a test double exposing `on`,
 *   `exposeFunction` and `addInitScript`.
 * @param {Callable} emit - Sink receiving protocol event envelopes.
 * @param {string} [session='default'] - Session identifier for emitted events.
 * @param {EventOptions} [options={}] - Test seams; `now` defaults to Date.now.
 * @returns {Promise<Callable>} Async detach function that clears state,
 *   removes listeners and unregisters exposed bindings.
 * @see emitLog
 */
export async function attachPageEvents(page, emit, session = 'default', options = {}) {
  /** @type {Callable[]} */
  const detachments = [];
  /** @type {ImageState} */
  const imageState = {
    last_at: new Map(),
    widgets: new Set(),
    files: new Map(),
    now: typeof options.now === 'function' ? options.now : Date.now,
  };

  if (typeof page?.on === 'function') {
    /**
     * Emit an `info` log for a page console line, skipping empty and data-URL
     * lines.
     *
     * @param {ConsoleMessage} message - Playwright console message with a
     *   `text()` method.
     * @returns {void} No value.
     * @private
     */
    const onConsole = (message) => {
      if (typeof message?.text !== 'function') {
        return;
      }
      const text = message.text();
      if (text.length === 0 || text.includes('data:image/')) {
        return;
      }
      emitLog(emit, session, 'info', text);
    };
    /**
     * Emit an `error` log for an uncaught page exception.
     *
     * @param {Error|unknown} error - Page error object; its `message` is preferred.
     * @returns {void} No value.
     * @private
     */
    const onPageError = (error) => {
      const detail = error instanceof Error ? error.message : String(error);
      emitLog(emit, session, 'error', detail);
    };

    page.on('console', onConsole);
    page.on('pageerror', onPageError);
    detachments.push(() => page.off?.('console', onConsole));
    detachments.push(() => page.off?.('pageerror', onPageError));
  }

  let bindingInstalled = false;
  let lastInlineImageWarn = 0;
  if (typeof page?.exposeFunction === 'function') {
    await page.exposeFunction(LOG_BINDING,
      /**
       * @param {unknown} detail - Structured log detail delivered by the page.
       * @returns {void} No value; the event is emitted through `emit`.
       */
      (detail) => {
        const normalized = normalizeLogDetail(detail);
        emitLog(emit, session, normalized.level, normalized.message, normalized.data);
      });
    await page.exposeFunction(IMAGE_BINDING,
      /**
       * @param {Record<string, unknown>} detail - Inline image payload delivered
       *   by the page.
       * @returns {void} No value; failures are additive no-ops.
       */
      (detail) => {
      try {
        const match = /^data:image\/png;base64,(.+)$/.exec(String(detail?.data_url || ''));
        if (!match) {
          return;
        }
        const bytes = Buffer.from(match[1], 'base64');
        if (bytes.length === 0 || bytes.length > INLINE_IMAGE_LIMITS.max_bytes) {
          return;
        }
        const rawName = String(detail.widget_key || detail.widget_type || 'widget');
        if (rawName.length === 0 || rawName.length > 64) {
          return;
        }
        const name = rawName.replace(/[^a-zA-Z0-9_]/g, '_');
        if (!imageState.widgets.has(name)) {
          if (imageState.widgets.size >= INLINE_IMAGE_LIMITS.max_widgets) {
            return;
          }
          imageState.widgets.add(name);
        }
        /** @type {Record<string, unknown>} */
        const params = {
          path: '',
          widget_type: detail.widget_type,
          widget_key: rawName,
          seq: detail.seq,
          session,
        };
        for (const key of ['width', 'height']) {
          const value = detail[key];
          if (value === undefined) {
            continue;
          }
          if (typeof value !== 'number' || !Number.isInteger(value)
            || value < 1 || value > INLINE_IMAGE_LIMITS.max_dimension) {
            return;
          }
          params[key] = value;
        }
        if (detail?.source !== undefined) {
          if (detail.source !== 'canvas') {
            return;
          }
          params.source = detail.source;
        }
        if (detail?.presentation === 'background') {
          params.presentation = 'background';
        }
        const current = imageState.now();
        const previous = imageState.last_at.get(name);
        if (previous !== undefined && Number.isFinite(previous)
          && current - previous < 1000 / INLINE_IMAGE_LIMITS.max_fps) {
          return;
        }
        imageState.last_at.set(name, current);
        const file = writeTempPng(bytes, {
          prefix: `strdl-inline-${name}`,
          previous: imageState.files.get(name) || null,
        });
        imageState.files.set(name, file);
        params.path = file;
        emit(event('visual_image', params));
      } catch (error) {
        // Image output is additive; a failed local write never affects audio.
        const now = Date.now();
        if (now - lastInlineImageWarn >= 5000) {
          lastInlineImageWarn = now;
          emitLog(emit, session, 'warn',
            `inline image failed: ${error instanceof Error ? error.message : String(error)}`,
            { code: 'inline_image_failed' });
        }
      }
    });
    bindingInstalled = true;
  }

  if (typeof page?.addInitScript === 'function') {
    await page.addInitScript(installStrudelLogBridge);
  }

  return async () => {
    imageState.last_at.clear();
    imageState.widgets.clear();
    for (const file of imageState.files.values()) {
      try {
        unlinkSync(file);
      } catch {
        // Best-effort teardown cleanup.
      }
    }
    imageState.files.clear();
    for (const detach of detachments) {
      detach();
    }
    if (bindingInstalled && typeof page?.removeExposedFunction === 'function') {
      for (const binding of [LOG_BINDING, IMAGE_BINDING]) {
        try {
          await page.removeExposedFunction(binding);
        } catch (error) {
          const detail = error instanceof Error ? error.message : String(error);
          console.error(`strdl helper could not remove ${binding} binding: ${detail}`);
        }
      }
    }
  };
}
