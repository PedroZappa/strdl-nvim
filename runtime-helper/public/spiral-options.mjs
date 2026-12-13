/**
 * Pure helpers for the inline `_spiral` widget.
 *
 * The hidden page paints the pinned @strudel/draw spiral painter on its own
 * offscreen canvas. Two wrapper-only behaviours are applied here: the REPL
 * turns `size` into the canvas dimension and passes `size / 5` to the painter,
 * and it tags haps with the widget id. Captured haps are already isolated per
 * widget, so the id filter is deliberately dropped. Bounds prevent degenerate
 * geometry and runaway segment loops. The module is dependency-free so the
 * deterministic gate can check option bounds and geometry without a browser,
 * and its frame feeds the inline `_spiral` visual.
 *
 * @module strdl-helper/public/spiral-options
 */

/**
 * One painted spiral segment, relative to the current playhead time.
 *
 * @typedef {object} SpiralSegment
 * @property {number} from - Segment start in relative time after inset.
 * @property {number} to - Segment end in relative time after inset/padding.
 * @property {string} color - Stroke colour for the segment.
 * @property {number} opacity - Fade opacity clamped to [0, 1].
 */

/**
 * Complete frame description for the hidden page's spiral painter.
 *
 * @typedef {object} SpiralFrame
 * @property {number} size - Canvas size in pixels.
 * @property {number} rotate - Steady time rotation shared by all segments.
 * @property {SpiralSegment[]} segments - Per-hap segments to draw.
 * @property {SpiralSegment} playhead - The playhead marker segment.
 * @property {object} meta - Counts of supplied and usable haps.
 */
// Pure helpers for the inline _spiral widget. The hidden page paints the pinned
// @strudel/draw spiral painter (Ye + me in
// vendor/@strudel/draw/dist/index.mjs:467-561) on its own offscreen canvas.
// Two wrapper-only behaviours matter (vendor/@strudel/repl/dist/
// index-1NNF4L0p.js:46365-46369): the REPL turns `size` into the canvas
// dimension and hands the painter `size / 5`, and it tags haps with the widget
// id. Our captured haps are already isolated per widget, so the id filter is
// deliberately dropped. Dependency-free so the deterministic gate can check
// the option bounds and geometry without a browser.

// The painter's active/inactive colours come from the current theme. Absent
// colour keys are left to upstream; these literal stand-ins are only used by
// the pure geometry helper so its output is deterministic in the gate.
/**
 * Reference painter defaults used when user options are absent or invalid.
 *
 * Colour literals are stand-ins for the current theme; they are only used by
 * the pure geometry helpers so their output is deterministic in the gate.
 */
export const SPIRAL_DEFAULTS = Object.freeze({
  stretch: 1,
  size: 80,
  thickness: 40, // size / 2
  cap: 'butt',
  inset: 3,
  playheadColor: '#ffffff',
  playheadLength: 0.02,
  playheadThickness: 40, // thickness
  padding: 0,
  steady: 1,
  activeColor: '#ffffff',
  inactiveColor: '#888888',
  colorizeInactive: 0,
  fade: true,
});

/**
 * Canvas dimension used when `size` is absent or non-positive.
 *
 * Mirrors the REPL wrapper's `options.size || 275`.
 */
export const SPIRAL_CANVAS_DEFAULT = 275;
/**
 * Upper bound for canvas-derived dimensions and numeric limits.
 */
const MAX_CANVAS = 2000;
/**
 * Line cap values accepted by the pinned painter.
 */
const CAPS = new Set(['butt', 'round', 'square']);

// Bounds prevent degenerate geometry (stretch <= 0 collapses the spiral) and
// runaway segment loops, while leaving normal upstream values untouched.
/**
 * Inclusive [min, max] bounds for numeric painter options.
 *
 * Used by spiralOptions() to reject degenerate geometry such as `stretch <= 0`
 * and to cap values that could drive long canvas loops.
 */
const NUMERIC_LIMITS = Object.freeze({
  stretch: [0.01, 64],
  thickness: [0, MAX_CANVAS],
  inset: [-64, 64],
  playheadLength: [0, 64],
  playheadThickness: [0, MAX_CANVAS],
  padding: [-MAX_CANVAS, MAX_CANVAS],
  steady: [-64, 64],
});
/**
 * Numeric options that must be strictly positive.
 */
const POSITIVE = new Set(['stretch']);
/**
 * Numeric options that must not be negative.
 */
const NON_NEGATIVE = new Set(['thickness', 'playheadLength', 'playheadThickness']);
/**
 * String options forwarded to the painter as colours when non-empty.
 */
const COLOR_KEYS = Object.freeze(['playheadColor', 'activeColor', 'inactiveColor']);
/**
 * Options interpreted as boolean flags, accepting booleans and numeric 0/1.
 */
const FLAG_KEYS = Object.freeze(['fade', 'colorizeInactive']);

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
 * Return a plain options object or an empty one for unusable input.
 *
 * Arrays, primitives and nil values map to `{}`; the returned object is the
 * caller's own object when valid, so callers must not mutate it.
 *
 * @param {any} options - Candidate options value.
 * @returns {object} The input object when usable, otherwise a fresh empty one.
 * @private
 */
function asObject(options) {
  return options && typeof options === 'object' && !Array.isArray(options) ? options : {};
}

// Mirrors the REPL wrapper's `const size = options.size || 275`.
/**
 * Resolve the spiral canvas dimension in pixels.
 *
 * Mirrors the REPL wrapper's `options.size || 275`: a non-finite or non-positive
 * value falls back to SPIRAL_CANVAS_DEFAULT. Finite values are floored and
 * clamped into [1, MAX_CANVAS] so the canvas cannot be degenerate or huge.
 *
 * @param {object} [options={}] - User option table; only `size` is read.
 * @returns {number} Canvas size in pixels, between 1 and MAX_CANVAS.
 */
export function spiralCanvasSize(options = {}) {
  const source = asObject(options);
  const value = finiteOr(source.size, SPIRAL_CANVAS_DEFAULT);
  if (value <= 0) return SPIRAL_CANVAS_DEFAULT;
  return clamp(Math.floor(value), 1, MAX_CANVAS);
}

// Returns only validated painter settings. Invalid or unknown values are
// omitted so the pinned painter applies its own defaults rather than receiving
// a hardcoded theme colour or a zero/degenerate geometry.
/**
 * Normalize `_spiral` options for the pinned painter.
 *
 * Returns only validated painter settings: `size` is the canvas size divided by
 * five, matching the REPL wrapper. Numeric keys listed in NUMERIC_LIMITS are
 * coerced, screened by POSITIVE/NON_NEGATIVE and clamped; invalid, unknown or
 * absent values are omitted so the painter applies its own defaults. `cap` is
 * kept only when one of CAPS. Colour keys are kept only for non-empty strings;
 * theme stand-ins are not injected. FLAG_KEYS accept booleans or finite numbers
 * interpreted via Boolean(). The caller's options object is not mutated.
 *
 * @param {object} [options={}] - User option table for `_spiral`.
 * @returns {object} Fresh normalized settings for the painter.
 */
export function spiralOptions(options = {}) {
  const source = asObject(options);
  const canvas = spiralCanvasSize(source);
  const normalized = { size: canvas / 5 };
  for (const [key, [min, max]] of Object.entries(NUMERIC_LIMITS)) {
    if (source[key] === undefined) continue;
    const value = Number(source[key]);
    if (!Number.isFinite(value)) continue;
    if (POSITIVE.has(key) && value <= 0) continue;
    if (NON_NEGATIVE.has(key) && value < 0) continue;
    normalized[key] = clamp(value, min, max);
  }
  if (typeof source.cap === 'string' && CAPS.has(source.cap)) {
    normalized.cap = source.cap;
  }
  for (const key of COLOR_KEYS) {
    if (typeof source[key] === 'string' && source[key] !== '') {
      normalized[key] = source[key];
    }
  }
  for (const key of FLAG_KEYS) {
    const value = source[key];
    if (typeof value === 'boolean') normalized[key] = value;
    else if (value !== null && value !== undefined) {
      const number = Number(value);
      if (Number.isFinite(number)) normalized[key] = Boolean(number);
    }
  }
  return normalized;
}

// Mirrors Xe/ue in the pinned painter: angle is (rotation + rotate) * stretch
// turns, and radius is the painter size times rotation. `rotate` is already
// steady * time at the call site; it is scaled again by stretch here, matching
// the painter's `n *= c, o *= c, f *= c`.
/**
 * Compute the canvas position of one spiral rotation step.
 *
 * Mirrors the pinned painter: the angle is `(rotation + rotate) * stretch`
 * turns minus a 90-degree offset, and the radius is the painter size times
 * `rotation`. `rotate`, when supplied, is scaled again by `stretch`, matching
 * the painter's repeated multiplication. A non-positive or missing `stretch`
 * falls back to SPIRAL_DEFAULTS.stretch.
 *
 * @param {number} rotation - Rotation step whose position is requested.
 * @param {object} [options={}] - User option table; `size`, `stretch` and
 *   `rotate` are read.
 * @returns {number[]} Two-element `[x, y]` canvas coordinate pair.
 */
export function spiralPoint(rotation, options = {}) {
  const canvas = spiralCanvasSize(options);
  const center = canvas / 2;
  const stretch = finiteOr(spiralOptions(options).stretch, SPIRAL_DEFAULTS.stretch);
  const safeStretch = stretch > 0 ? stretch : SPIRAL_DEFAULTS.stretch;
  const rotate = finiteOr(options.rotate, 0);
  const angle = ((rotation + rotate) * safeStretch * 360 - 90) * Math.PI / 180;
  const radius = (canvas / 5) * rotation;
  return [center + Math.cos(angle) * radius, center + Math.sin(angle) * radius];
}

// Mirrors Ye's per-hap segment setup. `drawTime[0]` is the fade denominator the
// painter receives as its fourth argument (we pass [-2, 2]).
/**
 * Build per-hap spiral segments and the shared playhead marker.
 *
 * Mirrors the pinned painter's per-hap setup. `rotate` is `steady * time`, and
 * `drawTime[0]` supplies the fade denominator (the hidden page passes -2). Each
 * hap contributes a segment only when both `whole.begin` (via valueOf when
 * available) and `endClipped` are finite; haps are marked active when the
 * current time lies in `[begin, end)`. Colour comes from the hap value, the
 * active colour, or the inactive colour depending on `colorizeInactive`. Fade
 * opacity is `1 - |(begin - time) / span|` clamped to [0, 1], or 1 when fading
 * is off. Non-array input yields no hap segments. A playhead segment is always
 * emitted, and meta reports supplied versus usable hap counts.
 *
 * @param {any} haps - Array of captured haps, or another value.
 * @param {object} [options={}] - User option table; normalized with
 *   spiralOptions() plus `time` and `drawTime[0]`.
 * @returns {SpiralFrame} Frame description for the hidden page's painter.
 */
export function spiralSegments(haps, options = {}) {
  const settings = spiralOptions(options);
  const time = finiteOr(options.time, 0);
  const span = Math.abs(finiteOr(options.drawTime?.[0], -2)) || 2;
  const rotate = finiteOr(settings.steady, SPIRAL_DEFAULTS.steady) * time;
  const inset = finiteOr(settings.inset, SPIRAL_DEFAULTS.inset);
  const padding = finiteOr(settings.padding, SPIRAL_DEFAULTS.padding);
  const fade = settings.fade !== undefined ? settings.fade : SPIRAL_DEFAULTS.fade;
  const colorize = settings.colorizeInactive ?? SPIRAL_DEFAULTS.colorizeInactive;
  const activeColor = settings.activeColor || SPIRAL_DEFAULTS.activeColor;
  const inactiveColor = settings.inactiveColor || SPIRAL_DEFAULTS.inactiveColor;
  const list = Array.isArray(haps) ? haps : [];
  const segments = [];
  for (const hap of list) {
    const rawBegin = hap?.whole?.begin;
    const begin = finiteOr(rawBegin?.valueOf ? rawBegin.valueOf() : rawBegin, NaN);
    const end = finiteOr(hap?.endClipped, NaN);
    if (!Number.isFinite(begin) || !Number.isFinite(end)) continue;
    const active = begin <= time && end > time;
    const color = hap?.value?.color || (colorize || active ? activeColor : inactiveColor);
    const opacity = fade ? clamp(1 - Math.abs((begin - time) / span), 0, 1) : 1;
    segments.push({
      from: begin - time + inset,
      to: end - time + inset - padding,
      color,
      opacity,
    });
  }
  const playhead = {
    from: inset - finiteOr(settings.playheadLength, SPIRAL_DEFAULTS.playheadLength),
    to: inset,
    color: settings.playheadColor || SPIRAL_DEFAULTS.playheadColor,
    opacity: 1,
  };
  return {
    size: spiralCanvasSize(options),
    rotate,
    segments,
    playhead,
    meta: { haps: list.length, usable: segments.length },
  };
}
