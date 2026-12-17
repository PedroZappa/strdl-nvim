/**
 * Pure option handling for the hidden page's inline `_punchcard` capture.
 *
 * The raw painter reuses the piano-roll painter, so this module applies the
 * wrapper-level differences the hidden page needs: the REPL `id` tag is dropped
 * because captured haps carry no tag, and the pinned timeframe makes
 * `cycles`/`playhead` no-ops. It is dependency-free so the deterministic gate
 * can check the normalization without a browser; its result feeds the inline
 * `_punchcard` visual.
 *
 * @module strdl-helper/public/punchcard-options
 */

/**
 * Loose option table accepted by `_punchcard`; all values are forwarded as-is.
 *
 * @typedef {Record<string, unknown>} PunchcardOptions
 */

// Pure option handling for the hidden page's inline _punchcard capture. The
// raw painter (getPunchcardPainter -> ve -> ee) reuses the piano-roll painter,
// so it supports the same settings. Two differences matter here:
//
// 1. REPL passes the generated widget tag as `id`, and its haps carry that tag.
//    Our captured haps come from an isolated per-line pattern and carry none,
//    so forwarding `id` would filter out every note. Drop it, as the pianoroll
//    path already does.
// 2. The painter derives cycles/playhead from the supplied timeframe, so user
//    `cycles`/`playhead` are no-ops in the pinned wrapper. They are left in the
//    options and documented as such rather than silently rewritten.
//
// Mirrors vendor/@strudel/draw/dist/index.mjs:450-459 and the REPL wrapper at
// vendor/@strudel/repl/dist/index-1NNF4L0p.js:46361-46364.
// Dependency-free so the deterministic gate can check it without a browser.

/**
 * Punchcard option defaults mirrored from the pinned wrapper.
 *
 * `fold` is the only setting the raw painter reads directly here.
 */
export const PUNCHCARD_DEFAULTS = Object.freeze({ fold: 1 });
/**
 * Timeframe passed to the punchcard painter.
 *
 * The painter derives `cycles` and `playhead` from this span, which is why
 * user-supplied values for those keys are no-ops on this path.
 */
export const PUNCHCARD_TIMEFRAME = Object.freeze([-2, 2]);

/**
 * Normalize options for the hidden page's inline `_punchcard` capture.
 *
 * The generated REPL widget tag arrives as `id`; forwarding it to the raw
 * painter would filter out every captured hap, so it is always dropped. All
 * other own keys are preserved, including `cycles` and `playhead`, which the
 * pinned wrapper ignores because the timeframe determines them. `fold` is
 * filled in from PUNCHCARD_DEFAULTS when absent. Non-object, array or missing
 * input is treated as `{}`.
 *
 * @param {PunchcardOptions} [options={}] - User option table for `_punchcard`.
 * @returns {object} A fresh options object without `id`, with a default `fold`.
 */
export function punchcardOptions(options = {}) {
  const source = options && typeof options === 'object' && !Array.isArray(options)
    ? options : {};
  const { id: _tag, ...rest } = source;
  return { fold: PUNCHCARD_DEFAULTS.fold, ...rest };
}
