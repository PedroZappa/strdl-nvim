/**
 * Pure geometry for the upstream `@strudel/web@1.4.0` spectrum waterfall.
 *
 * Upstream `Pattern.prototype.spectrum` (`@strudel/web/dist/index.mjs:8725`)
 * shifts the previous canvas left by `speed` pixels and paints a vertical
 * column of frequency bars at the right edge using logarithmic pitch spacing,
 * `thickness` / `speed`, `min` / `max` dB bounds and `color`. This module is
 * dependency-free so the deterministic gate can check the waterfall contract
 * without a browser.
 *
 * @module strdl-helper/public/spectrum-waterfall
 */

/** Default upstream waterfall line thickness in pixels. */
const DEFAULT_THICKNESS = 3;
/** Default upstream horizontal scroll speed in pixels per frame. */
const DEFAULT_SPEED = 1;
/** Default lower dB bound. */
const DEFAULT_MIN = -80;
/** Default upper dB bound. */
const DEFAULT_MAX = 0;
/** Height of each painted frequency bar in pixels (upstream `Kx`). */
export const BAR_HEIGHT = 2;
/** Maximum shift applied in one frame. */
const MAX_SHIFT = 64;

/**
 * Loose option table accepted by `_spectrum` / `spectrum`.
 *
 * @typedef {Record<string, unknown>} WaterfallOptions
 */

/**
 * Coerce a value to a finite number or fall back.
 *
 * @param {any} value - Candidate numeric value.
 * @param {number} fallback - Fallback when coercion is not finite.
 * @returns {number} Finite number.
 * @private
 */
function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

/**
 * Normalize upstream waterfall options.
 *
 * @param {WaterfallOptions} [options={}] - User option table.
 * @returns {{thickness: number, speed: number, min: number, max: number,
 *   color: string}} Normalized settings.
 */
export function waterfallOptions(options = {}) {
  const source = options && typeof options === 'object' ? options : {};
  const min = finiteOr(source.min, DEFAULT_MIN);
  const max = finiteOr(source.max, DEFAULT_MAX);
  return {
    thickness: Math.max(1, Math.min(MAX_SHIFT, finiteOr(source.thickness, DEFAULT_THICKNESS))),
    speed: Math.max(1, Math.min(MAX_SHIFT, finiteOr(source.speed, DEFAULT_SPEED))),
    min: Math.min(min, max),
    max: Math.max(min, max),
    color: typeof source.color === 'string' && source.color !== '' ? source.color : 'white',
  };
}

/**
 * Build the right-edge frequency column for one waterfall frame.
 *
 * @param {any} samples - Float32Array or array-like frequency dB values.
 * @param {WaterfallOptions} [options={}] - User option table.
 * @returns {{shift: number, width: number, height: number, color: string,
 *   bars: Array<{x: number, y: number, width: number, height: number,
 *   alpha: number}>}} Geometry for one frame; `bars` is empty without samples.
 */
export function waterfallFrame(samples, options = {}) {
  const settings = waterfallOptions(options);
  const values = samples && typeof samples === 'object' && typeof samples.length === 'number'
    ? Array.from(samples).slice(0, 2048) : [];
  const count = values.length;
  if (count === 0) {
    return {
      shift: settings.speed, width: settings.speed, height: 200,
      color: settings.color, bars: [],
    };
  }
  const denominator = Math.log(count);
  const span = settings.max - settings.min;
  /** @type {Array<{x: number, y: number, width: number, height: number, alpha: number}>} */
  const bars = [];
  for (let index = 0; index < count; index += 1) {
    const alpha = span > 0
      ? Math.max(0, Math.min(1, (Number(values[index]) - settings.min) / span)) : 0;
    const height = denominator > 0 ? Math.log(index + 1) / denominator * 200 : 0;
    bars.push({
      x: 0,
      y: 200 - height,
      width: settings.speed,
      height: BAR_HEIGHT,
      alpha,
    });
  }
  return {
    shift: settings.speed, width: settings.speed, height: 200,
    color: settings.color, bars,
  };
}
