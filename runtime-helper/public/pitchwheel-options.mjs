/**
 * Pure option helper for the inline `_pitchwheel` widget.
 *
 * Captured per-widget haps carry no REPL tag, so the upstream `id` filter is
 * deliberately dropped just as it is for the other graphics widgets. Numeric
 * settings are bounded and invalid values omitted before reaching the pinned
 * painter so a malformed call cannot produce an unbounded canvas loop. The normalized options feed the
 * hidden page's `_pitchwheel` inline visual; this module is browser-independent
 * so the deterministic gate can check the bounds directly.
 *
 * @module strdl-helper/public/pitchwheel-options
 */
// Pure option helper for `_pitchwheel`. Captured per-widget haps carry no REPL
// tag, so the upstream `id` filter must be dropped just like the other
// graphics widgets. Numeric settings are bounded before reaching the pinned
// painter so a malformed call cannot produce an unbounded canvas loop.
/**
 * Painter modes accepted by `_pitchwheel`.
 *
 * Any other `mode` value is omitted so the pinned painter applies its default.
 */
const MODES = new Set(['flake', 'polygon']);

/**
 * Clamp a finite numeric option into a documented range.
 *
 * `null`, empty strings and booleans are rejected outright even though Number()
 * would coerce them. Other values are coerced with Number(); non-finite results
 * are rejected. Accepted numbers are clamped to the inclusive [min, max] range.
 *
 * @param {any} value - Candidate value supplied by the user.
 * @param {number} min - Inclusive lower bound.
 * @param {number} max - Inclusive upper bound.
 * @returns {number|undefined} Bounded number, or `undefined` when the candidate
 *   is invalid.
 * @private
 */
function numberIn(value, min, max) {
  if (value === null || value === '' || typeof value === 'boolean') {
    return undefined;
  }
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed < min || parsed > max) {
    return undefined;
  }
  return parsed;
}

/**
 * Interpret an explicit boolean-like option.
 *
 * Only the literal boolean `true`, the number `1` and the string `'1'` count as
 * true; every other value is false. Used for options where the pinned painter
 * distinguishes an explicitly false setting from an absent one.
 *
 * @param {any} value - Candidate value supplied by the user.
 * @returns {boolean} True only for `true`, `1` or `'1'`.
 * @private
 */
function flag(value) {
  return value === true || value === 1 || value === '1';
}

/**
 * Build bounded painter options for `_pitchwheel`.
 *
 * Returns a fresh object; the caller's `options` is never mutated. Only
 * supported keys with valid values are included: boolean flags appear only when
 * explicitly false or true, numeric settings are clamped to their documented
 * ranges (`edo` is additionally rounded to an integer), and `mode` is kept only
 * when it is one of MODES. Non-object, array or missing input yields an empty
 * object. The result is handed to the pinned painter for the inline visual.
 *
 * @param {any} options - User option table.
 * @returns {object} A new table containing only supported, valid keys; never the
 *   input object.
 */
export function pitchwheelOptions(options) {
  if (!options || typeof options !== 'object' || Array.isArray(options)) {
    return {};
  }
  const out = {};
  const hapcircles = flag(options.hapcircles);
  if (hapcircles || options.hapcircles === false || options.hapcircles === 0) {
    out.hapcircles = hapcircles;
  }
  const circle = flag(options.circle);
  if (circle || options.circle === false || options.circle === 0) {
    out.circle = circle;
  }
  const edo = numberIn(options.edo, 1, 24);
  if (edo !== undefined) {
    out.edo = Math.round(edo);
  }
  const root = numberIn(options.root, 0, 127);
  if (root !== undefined) {
    out.root = root;
  }
  // The pinned painter uses thickness as a canvas lineWidth with no upper
  // limit; 55 is valid there and in the web REPL. Bound it to the 200px canvas
  // size so absurd values stay finite without changing visible behaviour.
  const thickness = numberIn(options.thickness, 1, 200);
  if (thickness !== undefined) {
    out.thickness = thickness;
  }
  const hapRadius = numberIn(options.hapRadius, 1, 64);
  if (hapRadius !== undefined) {
    out.hapRadius = hapRadius;
  }
  const margin = numberIn(options.margin, 0, 100);
  if (margin !== undefined) {
    out.margin = margin;
  }
  if (MODES.has(options.mode)) {
    out.mode = options.mode;
  }
  return out;
}
