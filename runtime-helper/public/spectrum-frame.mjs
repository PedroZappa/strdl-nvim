/**
 * Pure helpers for the inline `_spectrum` widget.
 *
 * The hidden page draws its own offscreen canvas frame because upstream
 * spectrum() installs its own requestAnimationFrame loop and publishes no
 * painter that queryArc can fetch. This module renders the pinned fscope
 * frequency bars (reached through @strudel/web) and supplies baseline options;
 * the `_spectrum` scrolling waterfall now lives in `spectrum-waterfall.mjs`
 * (R-131). `min`/`max` here differ from the waterfall painter and stay at
 * -80..0. It is dependency-free so the deterministic gate can check it without
 * a browser, and its geometry and meta feed the fscope visual.
 *
 * @module strdl-helper/public/spectrum-frame
 */

/**
 * Provenance meta attached to spectrum geometry.
 *
 * @typedef {object} SpectrumMeta
 * @property {number} bins - Number of analyser bins inspected.
 * @property {number} bars - Number of painted bars.
 * @property {boolean} baseline - Whether a baseline frame was substituted.
 * @property {string|null} reason - Baseline reason, or null for real bars.
 * @property {string[]} noOps - Option keys retained but never read by fscope.
 */

/**
 * User options accepted by `_spectrum`; values are coerced or type-checked.
 *
 * @typedef {object} SpectrumOptions
 * @property {unknown} [color] - Non-empty fill colour.
 * @property {unknown} [scale] - Bar height scale.
 * @property {unknown} [pos] - Baseline position in [0, 1].
 * @property {unknown} [lean] - Horizontal bar lean in [-1, 1].
 * @property {unknown} [min] - Lower dB bound.
 * @property {unknown} [max] - Upper dB bound.
 * @property {unknown} [width] - Canvas width in pixels.
 * @property {unknown} [height] - Canvas height in pixels.
 */

/**
 * Validated settings used by the spectrum painter.
 *
 * @typedef {object} SpectrumSettings
 * @property {string} color - Fill colour.
 * @property {number} scale - Bar height scale.
 * @property {number} pos - Baseline position in [0, 1].
 * @property {number} lean - Horizontal bar lean in [-1, 1].
 * @property {number} min - Lower dB bound.
 * @property {number} max - Upper dB bound.
 * @property {number} width - Canvas width in pixels.
 * @property {number} height - Canvas height in pixels.
 */

/**
 * Minimal canvas context needed to fill spectrum bars.
 *
 * @typedef {object} SpectrumContext
 * @property {string} fillStyle - Fill colour assigned by paintSpectrum().
 * @property {Callable} fillRect - Fill one bar rectangle.
 */

/**
 * A single normalized frequency bar.
 *
 * @typedef {object} SpectrumBar
 * @property {number} x - Left pixel coordinate.
 * @property {number} y - Top pixel coordinate.
 * @property {number} width - Bar width in pixels, at least one.
 * @property {number} height - Bar height in pixels.
 */

/**
 * Geometry plus provenance meta returned by spectrumGeometry().
 *
 * `meta` records the bin/bar counts, whether a baseline was substituted and
 * why, and which option keys are deliberately no-ops on this path.
 *
 * @typedef {object} SpectrumGeometry
 * @property {number} width - Canvas width in pixels.
 * @property {number} height - Canvas height in pixels.
 * @property {SpectrumBar[]} bars - Bars to fill.
 * @property {SpectrumMeta} meta - Baseline/bins/bars/noOps provenance.
 */
// Pure helpers for the inline _spectrum widget. The hidden page draws its own
// offscreen canvas frame because upstream spectrum() installs its own
// requestAnimationFrame loop and publishes no painter that queryArc can fetch.
// Our inline widget renders the pinned fscope frequency bars
// (vendor/@strudel/webaudio/scope.mjs:58-87, reached through @strudel/web), not
// the scrolling drawSpectrum waterfall. Defaults mirror that painter, except
// min/max which this plugin has always set to -80..0.
// Dependency-free so the deterministic gate can check it without a browser.

/**
 * Default `_spectrum` settings mirrored from the pinned fscope painter.
 *
 * `min`/`max` are the plugin's long-standing -80..0 dB range rather than the
 * painter's own defaults.
 */
export const SPECTRUM_DEFAULTS = Object.freeze({
  color: 'white',
  scale: 0.25,
  pos: 0.75,
  lean: 0.5,
  min: -80,
  max: 0,
});

/**
 * Maximum number of frequency bins converted into bars.
 */
const MAX_BINS = 1024;

// fscope accepts these keys but its painter never reads them. Keep them in the
// normalized options so a deterministic test can prove they stay no-ops.
/**
 * Option keys fscope accepts but its painter never reads.
 *
 * They are retained in normalized options with a finite fallback so a
 * deterministic test can prove they stay no-ops: a fresh canvas has no frame
 * history for `speed` or `smear` to act on.
 */
export const SPECTRUM_NO_OPS = Object.freeze(['thickness', 'speed', 'smear']);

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
 * Clamp a number to an inclusive range.
 *
 * @param {number} value - Number to bound.
 * @param {number} min - Inclusive lower bound.
 * @param {number} max - Inclusive upper bound.
 * @returns {number} `value` clamped into [min, max].
 * @private
 */
function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

/**
 * Accept a finite number only when it lies inside an inclusive range.
 *
 * @param {any} value - Candidate value supplied by the user.
 * @param {number} min - Inclusive lower bound.
 * @param {number} max - Inclusive upper bound.
 * @param {number} fallback - Value used when the candidate is out of range.
 * @returns {number} The coerced number, or `fallback`.
 * @private
 */
function bounded(value, min, max, fallback) {
  const number = Number(value);
  return Number.isFinite(number) && number >= min && number <= max ? number : fallback;
}

/**
 * Normalize and bound `_spectrum` options for the offscreen painter.
 *
 * `color` falls back to SPECTRUM_DEFAULTS.color unless a non-empty string is
 * supplied. `scale`, `pos` and `lean` are accepted only when finite and inside
 * their supported ranges. `min`/`max` are coerced, but a non-positive span
 * (`max <= min`) resets both to SPECTRUM_DEFAULTS. `width` and `height` are
 * floored and at least 1 pixel (defaults 200 each). Every SPECTRUM_NO_OPS key is
 * retained as a finite number with fallback 0 for deterministic inspection.
 *
 * @param {SpectrumOptions} [options={}] - User option table for `_spectrum`.
 * @returns {SpectrumSettings} Fresh normalized settings, including no-op keys.
 */
export function spectrumOptions(options = {}) {
  const source = /** @type {Record<string, unknown>} */ (
    options && typeof options === 'object' ? options : {});
  let min = finiteOr(source.min, SPECTRUM_DEFAULTS.min);
  let max = finiteOr(source.max, SPECTRUM_DEFAULTS.max);
  if (max <= min) {
    min = SPECTRUM_DEFAULTS.min;
    max = SPECTRUM_DEFAULTS.max;
  }
  /** @type {SpectrumSettings} */
  const normalized = {
    color: typeof source.color === 'string' && source.color !== '' ? source.color : SPECTRUM_DEFAULTS.color,
    scale: bounded(source.scale, 0, Number.MAX_VALUE, SPECTRUM_DEFAULTS.scale),
    pos: bounded(source.pos, 0, 1, SPECTRUM_DEFAULTS.pos),
    lean: bounded(source.lean, -1, 1, SPECTRUM_DEFAULTS.lean),
    min,
    max,
    width: Math.max(1, Math.floor(finiteOr(source.width, 200))),
    height: Math.max(1, Math.floor(finiteOr(source.height, 200))),
  };
  /** @type {Record<string, string|number>} */
  const dynamic = normalized;
  for (const key of SPECTRUM_NO_OPS) {
    dynamic[key] = finiteOr(source[key], 0);
  }
  return normalized;
}

// dB floats from getAnalyzerData('frequency', id). A fresh canvas has no
// frame history: speed and smear cannot scroll or fade previous bars here.
// Non-finite bins fall back to min, which paints no bar, rather than poisoning
// the whole geometry with NaN.
/**
 * Build frequency-bar geometry from analyser bins.
 *
 * Accepts array-like samples, including a Float32Array from
 * `getAnalyzerData('frequency', id)`, and converts at most MAX_BINS of them.
 * Options are normalized with spectrumOptions(). Non-finite bins are skipped
 * rather than poisoning the geometry with NaN; a fully non-finite input yields
 * a baseline with reason `'non-finite'`, and empty input yields `'no-samples'`.
 * Each usable dB value is normalized between `min` and `max`, clamped to
 * [0, 1], then scaled by `scale` before positioning with `pos` and `lean`.
 *
 * @param {any} samples - Indexed analyser bins, or another value.
 * @param {SpectrumOptions} [options={}] - User option table for `_spectrum`.
 * @returns {SpectrumGeometry} Geometry and meta for the hidden page to paint.
 */
export function spectrumGeometry(samples, options = {}) {
  const settings = spectrumOptions(options);
  const { width, height, pos, lean, scale, min, max } = settings;
  const values = samples && typeof samples === 'object' && typeof samples.length === 'number'
    ? Array.from(samples).slice(0, MAX_BINS) : [];
  /** @type {SpectrumMeta} */
  const meta = {
    bins: values.length, bars: 0, baseline: true, reason: 'no-samples',
    noOps: [...SPECTRUM_NO_OPS],
  };
  /**
   * Build an empty baseline geometry carrying the shared `meta` object.
   *
   * @returns {SpectrumGeometry} Geometry with the current dimensions and no
   *   bars; `meta` is shared with the caller's result by reference.
   */
  const geometry = () => ({ width, height, bars: [], meta });
  if (values.length === 0) return geometry();

  const bars = [];
  let usable = 0;
  const sliceWidth = width / values.length;
  for (let index = 0; index < values.length; index += 1) {
    const value = Number(values[index]);
    if (!Number.isFinite(value)) continue;
    usable += 1;
    const normalized = clamp((value - min) / (max - min), 0, 1);
    const scaled = normalized * scale;
    bars.push({
      x: index * sliceWidth,
      y: (pos - scaled * lean) * height,
      width: Math.max(sliceWidth, 1),
      height: scaled * height,
    });
  }
  if (usable === 0) {
    meta.reason = 'non-finite';
    return geometry();
  }
  meta.bins = usable;
  meta.bars = bars.length;
  meta.baseline = false;
  meta.reason = null;
  return { width, height, bars, meta };
}

// Only fillStyle/fillRect are needed, so a fake context is enough for the gate.
// The baseline frame is drawn by the hidden page when there are no usable bins.
/**
 * Fill spectrum bars onto a canvas context.
 *
 * Sets `fillStyle` from normalized options and fills each bar with fillRect.
 * Only fillStyle/fillRect are needed, so a fake context suffices in the gate.
 * An empty bar list is a no-op beyond setting the fill colour; the hidden page
 * draws the baseline frame itself when there are no usable bins. The caller
 * retains ownership of both `ctx` and `geometry`.
 *
 * @param {SpectrumContext} ctx - Canvas 2D context (or a compatible fake).
 * @param {SpectrumGeometry} geometry - Geometry produced by spectrumGeometry().
 * @param {SpectrumOptions} [options={}] - User option table; only fill colour
 *   is read.
 * @returns {SpectrumMeta} The geometry's `meta` object, including baseline
 *   reason and no-op keys.
 */
export function paintSpectrum(ctx, geometry, options = {}) {
  const settings = spectrumOptions(options);
  ctx.fillStyle = settings.color;
  for (const bar of geometry.bars) {
    ctx.fillRect(bar.x, bar.y, bar.width, bar.height);
  }
  return geometry.meta;
}
