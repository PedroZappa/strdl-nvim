/**
 * Query-window math for the hidden page's inline pianoroll capture.
 *
 * The hidden page calls the raw @strudel/draw painter (__pianoroll) instead of
 * Pattern.prototype.pianoroll, so wrapper-level options have to be applied
 * here. The math mirrors the pinned painter and its REPL wrapper; this module
 * is pure and dependency-free so the deterministic gate can check it without a
 * browser. Its window bounds feed the query sent to the engine and the hap
 * filter feeds the inline `pianoroll` visual.
 *
 * @module strdl-helper/public/pianoroll-window
 */

/**
 * User options accepted by the raw pianoroll painter wrapper.
 *
 * All values are coerced with Number(), so unknown inputs are permitted.
 *
 * @typedef {object} PianorollOptions
 * @property {unknown} [cycles] - Total cycles in the query window.
 * @property {unknown} [playhead] - Playhead fraction within `cycles`.
 * @property {unknown} [overscan] - Extra cycles added to both ends.
 * @property {unknown} [hideNegative] - Drop haps with a negative begin.
 */

// The hidden page calls the raw @strudel/draw painter (__pianoroll) instead of
// Pattern.prototype.pianoroll, so wrapper-level options have to be applied here.
// Mirrors runtime-helper/public/vendor/@strudel/draw/dist/index.mjs:334-352.
// Pure and dependency-free so the deterministic gate can check the math without
// a browser.

/**
 * Pianoroll window bounds accepted by the raw painter.
 *
 * Mirrors the pinned wrapper. `playhead` is a fraction in [0, 1] of `cycles`.
 */
const DEFAULTS = Object.freeze({ cycles: 4, playhead: 0.5, overscan: 0 });
/**
 * Absolute cap applied to both ends of the query window.
 *
 * Prevents an oversized `cycles` or `overscan` from producing an unbounded arc
 * query.
 */
const MAX_SPAN = 512;

/**
 * Coerce a value to a finite number or fall back.
 *
 * @param {any} value - Candidate value supplied by the user.
 * @param {number} fallback - Value used when coercion is not finite.
 * @returns {number} The finite number, or `fallback`.
 * @private
 */
function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

/**
 * Clamp a window boundary to the maximum supported query span.
 *
 * @param {number} value - Boundary value, usually negative for lookbehind.
 * @returns {number} Value clamped to the inclusive [-MAX_SPAN, MAX_SPAN] range.
 * @private
 */
function bound(value) {
  return Math.min(MAX_SPAN, Math.max(-MAX_SPAN, value));
}

// The wrapper queries [time + lookbehind, time + lookahead] and keeps haps in
// near past within |lookbehind|. overscan widens both ends.
/**
 * Compute the [time + lookbehind, time + lookahead] query window.
 *
 * The wrapper asks for `cycles` total cycles with `playhead` marking the
 * current position, and `overscan` widens both ends. Each numeric option is
 * coerced with finiteOr() and each resulting boundary is clamped with bound().
 * Missing or non-finite options fall back to DEFAULTS; the caller is not
 * mutated. The bounds are passed to the engine to query the haps drawn by the
 * inline pianoroll visual.
 *
 * @param {PianorollOptions} [options={}] - User options: `cycles`, `playhead`,
 *   `overscan`.
 * @returns {{lookbehind: number, lookahead: number}} Bounded window ends;
 *   `lookbehind` is negative or zero.
 */
export function pianorollWindow(options = {}) {
  const cycles = finiteOr(options.cycles, DEFAULTS.cycles);
  const playhead = finiteOr(options.playhead, DEFAULTS.playhead);
  const overscan = finiteOr(options.overscan, DEFAULTS.overscan);
  return {
    lookbehind: bound(-cycles * playhead - overscan),
    lookahead: bound(cycles * (1 - playhead) + overscan),
  };
}

// The wrapper drops haps whose absolute whole.begin is negative when
// hideNegative is set. The raw painter ignores that option entirely.
/**
 * Drop haps whose absolute `whole.begin` is negative when requested.
 *
 * The raw painter ignores `hideNegative`, so this filter restores the wrapper
 * behaviour on the hidden page. Haps without a usable begin value are kept.
 * When the option is absent or falsy, or `haps` is not an array, the input is
 * returned unchanged (no clone). Begin values may be Fraction-like objects; a
 * `valueOf()` result is used when available.
 *
 * @param {any} haps - Array of captured haps, or another value.
 * @param {PianorollOptions} [options={}] - User options; only `hideNegative`
 *   is read.
 * @returns {any} The filtered array when hiding is requested with array input;
 *   otherwise the original `haps` value.
 */
export function hideNegativeHaps(haps, options = {}) {
  if (!options.hideNegative || !Array.isArray(haps)) {
    return haps;
  }
  return haps.filter((hap) => {
    const begin = hap?.whole?.begin;
    if (begin === undefined || begin === null) {
      return true;
    }
    const value = typeof begin.valueOf === 'function' ? begin.valueOf() : begin;
    return Number(value) >= 0;
  });
}
