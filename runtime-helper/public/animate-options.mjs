/**
 * Pure option helpers for the plugin-side `_animate` widget marker.
 *
 * Upstream `Pattern.animate` owns a full-screen canvas and a requestAnimationFrame
 * loop; the hidden page captures one frame on an offscreen canvas instead.
 * These helpers parse the marker's options and strip the marker from the source
 * handed to the engine, so option parsing stays testable without a browser and
 * the captured frame feeds the inline `_animate` visual.
 *
 * @module strdl-helper/public/animate-options
 */
// Pure helpers for the plugin-side `_animate` widget marker. Upstream
// Pattern.animate owns a full-screen canvas and rAF loop; the hidden page
// captures one frame on an offscreen canvas. Keeping option parsing separate
// makes the contract testable without a browser.
/**
 * Smear used when `_animate` omits or supplies an invalid smear option.
 *
 * The hidden page captures a single frame, so this only affects the captured
 * frame rather than a continuously animated canvas.
 */
export const DEFAULT_SMEAR = 0.5;
/**
 * Captured-frame canvas width in pixels.
 */
export const ANIMATE_WIDTH = 500;
/**
 * Captured-frame canvas height in pixels.
 */
export const ANIMATE_HEIGHT = 60;

/**
 * Parse and clamp the `_animate` smear option from source code.
 *
 * Looks for a `smear:` key inside the first `_animate({...})` call found in the
 * text. Only a finite numeric literal is accepted; a missing call, missing key
 * or non-finite value falls back to DEFAULT_SMEAR. The parsed number is clamped
 * to the inclusive [0, 1] range before reaching the painter.
 *
 * @param {any} code - Source text, or a non-string/nil value.
 * @returns {number} Smear in [0, 1]; DEFAULT_SMEAR when absent or invalid.
 * @note The regex stops at the first `}`, so nested object literals are not
 *   inspected.
 */
export function parseSmear(code) {
  if (typeof code !== 'string') {
    return DEFAULT_SMEAR;
  }
  const match = /_animate\s*\(\s*\{[^}]*smear\s*:\s*(-?[\d.]+)/.exec(code);
  if (!match) {
    return DEFAULT_SMEAR;
  }
  const value = Number(match[1]);
  if (!Number.isFinite(value)) {
    return DEFAULT_SMEAR;
  }
  return Math.min(1, Math.max(0, value));
}

/**
 * Remove plugin-only `_animate` markers from Strudel source.
 *
 * Both the chained `._animate(...)` form and the standalone `_animate(...)`
 * statement form are removed; arguments must not contain nested parentheses.
 * Non-string input is returned unchanged. The cleaned text is what the hidden
 * page evaluates, so the engine never sees the plugin-only marker.
 *
 * @param {any} code - Source text, or a non-string/nil value.
 * @returns {any} The input unchanged for non-strings; otherwise source text
 *   with only the `_animate` markers removed.
 * @note Only the marker is removed; any other content is preserved verbatim,
 *   including line breaks.
 */
export function stripAnimateCalls(code) {
  if (typeof code !== 'string') {
    return code;
  }
  return code
    .replace(/\._animate\s*\(([^()]*)\)/g, '')
    .replace(/(^|[\s;])_animate\s*\(([^()]*)\)\s*;?/g, '$1');
}
