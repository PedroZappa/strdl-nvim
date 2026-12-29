/**
 * Minimal muted evaluation entrypoint for ADR-0083 / ADR-0087.
 *
 * Loads only the pinned `@strudel/web` evaluator (booted by `muted.html`)
 * with a suspended AudioContext under `--mute-audio` and the ADR-0083
 * `MUTED_PAGE_INIT` resume stub. No editor UI, CodeMirror, visual/Hydra
 * canvas, slider, websocket or print machinery is present here, and the muted
 * asset server does not serve those modules. Arbitrary request `source` is
 * still compiled by the Strudel REPL, so containment continues to rely on
 * the muted Chromium flags, CSP, browser-enforced egress denial and
 * process-group kill.
 *
 * @module strdl-helper/public/muted-entrypoint
 */

const MAX_SOURCE_BYTES = 65536;

/** Bounded evaluation mirror consumed by `runtime-helper/mcp_runtime.mjs`. */
/** @type {any} */ (window).strudelMirror = {
  unavailable: true,
  /**
   * Evaluate one bounded muted source and publish the resulting pattern.
   *
   * @param {{code?: unknown, meta?: object}} payload Muted evaluation payload.
   * @returns {Promise<{ok: boolean, eval_error?: string}>} Evaluation outcome.
   */
  async evaluate(payload = {}) {
    const code = typeof payload.code === 'string' ? payload.code : '';
    if (!repl) {
      return { ok: false, eval_error: 'muted entrypoint unavailable' };
    }
    if (code.length > MAX_SOURCE_BYTES) {
      return { ok: false, eval_error: 'muted source exceeds byte cap' };
    }
    try {
      const pattern = await repl.evaluate(code, false, false);
      /** @type {any} */ (globalThis).__strdlPattern =
        pattern || repl.state?.pattern || null;
      return { ok: true };
    } catch (error) {
      return {
        ok: false,
        eval_error: String(/** @type {any} */ (error)?.message ?? error).slice(0, 256),
      };
    }
  },
};

/** @type {{evaluate: Callable, state?: {pattern?: unknown}}|null} */
let repl = null;

/**
 * Boot the pinned evaluator using the same suspended-context path as the
 * operator REPL, with a bounded wait so failures are explicit.
 *
 * @returns {Promise<void>} Resolves once `strudelMirror.unavailable` is false.
 */
async function boot() {
  const win = /** @type {any} */ (window);
  const AudioCtor = win.AudioContext || win.webkitAudioContext;
  if (typeof AudioCtor !== 'function') {
    throw new Error('AudioContext unavailable');
  }
  const audioContext = new AudioCtor();
  await audioContext.suspend();
  if (typeof win.initStrudel !== 'function') {
    throw new Error('pinned @strudel/web evaluator did not boot');
  }
  repl = await Promise.race([
    win.initStrudel({ audioContext, miniAllStrings: true }),
    new Promise((_, reject) => setTimeout(
      () => reject(new Error('muted entrypoint boot timeout')), 15000,
    )),
  ]);
  win.strudelMirror.unavailable = false;
}

boot().catch((error) => {
  /** @type {any} */ (window).strudelMirror.evalError =
    String(/** @type {any} */ (error)?.message ?? error).slice(0, 256);
});
