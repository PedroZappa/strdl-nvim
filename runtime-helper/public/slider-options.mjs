/**
 * Pure slider-call detection and stable id rewriting for the hidden page.
 *
 * Upstream `@strudel/web@1.4.0` transpiles `slider(v, min, max, step)` into
 * `sliderWithID(id, v, min, max)`, which registers `sliderValues[id]` and reads
 * it at query time. Rewriting the generated `evalCode` with buffer-derived ids
 * gives Neovim extmark controls a stable key without mutating the user's
 * buffer. Dependency-free so the deterministic gate can check it without a
 * browser.
 *
 * @module strdl-helper/public/slider-options
 */

import { closingParen, maskNonCode } from './full-window-options.mjs';

/** Prefix for buffer-derived slider ids. */
export const SLIDER_ID_PREFIX = 'slider_buf_';

/** Default minimum for `slider()` when omitted. */
const DEFAULT_MIN = 0;
/** Default maximum for `slider()` when omitted. */
const DEFAULT_MAX = 1;
/** Divisor for the default step when omitted. */
const DEFAULT_STEP_DIVISOR = 1000;
/** Maximum number of slider controls per buffer. */
const MAX_SLIDERS = 128;

/**
 * Build the stable id for one buffer offset.
 *
 * @param {number} offset - Zero-based UTF-16 character offset in the buffer.
 * @returns {string} Stable slider id.
 */
export function sliderId(offset) {
  return `${SLIDER_ID_PREFIX}${Math.max(0, Math.floor(Number(offset) || 0))}`;
}

/**
 * Coerce a value to a finite number or fall back.
 *
 * @param {any} value - Candidate numeric value.
 * @param {number} fallback - Value used when coercion is not finite.
 * @returns {number} Finite number.
 * @private
 */
function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

/**
 * Clamp a number to an inclusive range.
 *
 * @param {number} value - Number to clamp.
 * @param {number} min - Lower bound.
 * @param {number} max - Upper bound.
 * @returns {number} Clamped number.
 * @private
 */
function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

/**
 * Split one top-level comma-separated argument list using a non-code mask.
 *
 * @param {string} args - Raw argument text.
 * @param {string} maskedArgs - Masked argument text of equal length.
 * @returns {string[]} Raw argument substrings.
 * @private
 */
function splitArgs(args, maskedArgs) {
  /** @type {string[]} */
  const parts = [];
  let depth = 0;
  let start = 0;
  for (let index = 0; index < maskedArgs.length; index += 1) {
    const ch = maskedArgs[index];
    if (ch === '(' || ch === '[' || ch === '{') depth += 1;
    else if (ch === ')' || ch === ']' || ch === '}') depth -= 1;
    else if (ch === ',' && depth === 0) {
      parts.push(args.slice(start, index));
      start = index + 1;
    }
  }
  parts.push(args.slice(start));
  return parts;
}

/**
 * Find `slider(...)` calls outside strings and comments in source order.
 *
 * Returns bounded metadata used by both the editor control surface and the
 * hidden-page rewrite. `offset` is the zero-based UTF-16 character offset of
 * the first argument in `code`, matching upstream's `slider_<arg start>` id
 * basis but named with `slider_buf_` so it can be derived from the user's
 * buffer regardless of evaluation rewriting.
 *
 * @param {any} code - Source text.
 * @returns {Array<{id: string, offset: number, from: number, to: number,
 *   args_start: number, args_end: number, args: string[], value: number,
 *   min: number, max: number, step: number}>} Slider call descriptors.
 */
export function findSliderCalls(code) {
  if (typeof code !== 'string' || code.length === 0) {
    return [];
  }
  const masked = maskNonCode(code);
  const pattern = /\bslider\s*\(/g;
  /** @type {Array<{id: string, offset: number, from: number, to: number, args_start: number, args_end: number, args: string[], value: number, min: number, max: number, step: number}>} */
  const found = [];
  for (const match of masked.matchAll(pattern)) {
    const open = match.index + match[0].lastIndexOf('(');
    const end = closingParen(masked, open);
    if (end < 0) continue;
    const argsStart = open + 1;
    const argsEnd = end - 1;
    const args = splitArgs(code.slice(argsStart, argsEnd),
      masked.slice(argsStart, argsEnd)).map((part) => part.trim());
    if (args.length === 0 || args[0] === '') continue;
    const min = finiteOr(args[1], DEFAULT_MIN);
    const max = finiteOr(args[2], DEFAULT_MAX);
    const low = Math.min(min, max);
    const high = Math.max(min, max);
    const span = high - low;
    const step = args[3] !== undefined
      ? Math.max(span / DEFAULT_STEP_DIVISOR, Math.abs(finiteOr(args[3], span / DEFAULT_STEP_DIVISOR)))
      : Math.max(span / DEFAULT_STEP_DIVISOR, 0);
    const offset = argsStart;
    found.push({
      id: sliderId(offset),
      offset,
      from: match.index,
      to: end,
      args_start: argsStart,
      args_end: argsEnd,
      args,
      value: clamp(finiteOr(args[0], low), low, high),
      min: low,
      max: high,
      step,
    });
    if (found.length >= MAX_SLIDERS) break;
  }
  return found;
}

/**
 * Rewrite slider calls in `targetCode` to `sliderWithID` with buffer-derived ids.
 *
 * Calls in `code` (the original user buffer) supply stable ids in source
 * order; calls in `targetCode` (possibly stripped/combined for evaluation) are
 * rewritten at their own offsets. If the two counts differ, the input is
 * returned unchanged rather than guessing an id mapping.
 *
 * @param {string} code - Original user source text.
 * @param {string} [targetCode=code] - Generated code to rewrite.
 * @returns {{code: string, sliders: Array<object>}} Rewritten code and
 *   slider metadata for the editor controls.
 */
export function rewriteSliderCalls(code, targetCode = code) {
  const sliders = findSliderCalls(code);
  const target = findSliderCalls(targetCode);
  if (sliders.length === 0 || target.length !== sliders.length) {
    return { code: targetCode, sliders: [] };
  }
  let out = targetCode;
  for (let index = target.length - 1; index >= 0; index -= 1) {
    const call = target[index];
    const args = call.args.slice(0, 3).join(', ');
    // Numeric key survives Strudel's string-to-Pattern argument conversion;
    // a string literal would be wrapped into a Pattern and stringified to
    // "[object Object]" when used as sliderValues[id].
    const replacement = `sliderWithID(${sliders[index].offset}, ${args})`;
    out = out.slice(0, call.from) + replacement + out.slice(call.to);
  }
  return { code: out, sliders };
}

/**
 * Restore live slider values after a re-evaluation re-registers defaults.
 *
 * Upstream `sliderWithID(id, value, ...)` assigns `sliderValues[id] = value`
 * each time an expression is evaluated, and returns a pattern that reads the
 * map at query time. Re-evaluating a buffer therefore resets live values
 * unless they are reapplied afterwards. Only keys whose slider arguments did
 * not change are restored; edited initial values win.
 *
 * @param {Record<string, unknown>} previousValues - Slider values before evaluation.
 * @param {Array<object>} previousSliders - Slider descriptors before evaluation.
 * @param {Array<object>} nextSliders - Slider descriptors from the new evaluation.
 * @param {Record<string, unknown>} target - The active `sliderValues` map.
 * @returns {void} Mutates `target` in place for unchanged sliders.
 */
export function restoreSliderValues(previousValues, previousSliders, nextSliders, target) {
  /** @type {Map<string, string>} */
  const next = new Map();
  for (const slider of nextSliders) {
    const item = /** @type {any} */ (slider);
    const args = Array.isArray(item.args) ? item.args.slice(0, 3).join(',') : '';
    next.set(item.id, args);
  }
  for (const [key, value] of Object.entries(previousValues || {})) {
    const id = `${SLIDER_ID_PREFIX}${key}`;
    const before = /** @type {any} */ (
      previousSliders.find((slider) => /** @type {any} */ (slider).id === id)
    );
    const beforeArgs = before && Array.isArray(before.args)
      ? before.args.slice(0, 3).join(',') : '';
    if (before && next.get(id) === beforeArgs
      && Object.prototype.hasOwnProperty.call(target, key)) {
      target[key] = value;
    }
  }
}
