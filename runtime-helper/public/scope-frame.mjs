/**
 * Pure helpers for the inline `_scope` widget.
 *
 * The hidden page draws its own offscreen canvas frame instead of relying on
 * Pattern.prototype.draw's requestAnimationFrame loop, which never publishes a
 * painter that queryArc can fetch. Defaults mirror the pinned REPL wrapper and
 * geometry mirrors its time-scope painter; this module also rewrites analyser
 * ids so each widget in a buffer reads its own analyser. It is dependency-free
 * apart from logical-source.mjs so the deterministic gate can check it without
 * a browser, and its geometry and meta feed the inline `_scope` visual.
 *
 * @module strdl-helper/public/scope-frame
 */

/**
 * One time-domain waveform point.
 *
 * @typedef {object} ScopePoint
 * @property {number} x - Horizontal pixel coordinate.
 * @property {number} y - Vertical pixel coordinate.
 */

/**
 * Provenance meta attached to scope geometry.
 *
 * `paintScope()` returns it unchanged so the hidden page can describe the frame.
 *
 * @typedef {object} ScopeMeta
 * @property {number} samples - Number of analyser samples converted.
 * @property {number} segments - Number of stroked line segments.
 * @property {number} start - Sample index where drawing begins.
 * @property {boolean} baseline - Whether a flat baseline was substituted.
 * @property {string|null} reason - Baseline reason, or null for real samples.
 */

/**
 * Geometry plus provenance meta returned by scopeGeometry().
 *
 * The `meta` object reports whether a baseline frame was substituted and why.
 *
 * @typedef {object} ScopeGeometry
 * @property {number} width - Canvas width in pixels.
 * @property {number} height - Canvas height in pixels.
 * @property {number} start - Sample index where drawing begins.
 * @property {ScopePoint[]} points - Points to connect with stroked lines.
 * @property {ScopeMeta} meta - Baseline/segments/reason provenance.
 */

/**
 * User options accepted by `_scope`; values are coerced or type-checked.
 *
 * @typedef {object} ScopeOptions
 * @property {unknown} [align] - Disable explicit alignment only when false.
 * @property {unknown} [color] - Non-empty stroke colour.
 * @property {unknown} [thickness] - Stroke width, at least one.
 * @property {unknown} [scale] - Vertical scale, at least zero.
 * @property {unknown} [pos] - Baseline position in [0, 1].
 * @property {unknown} [trigger] - Falling-crossing threshold.
 * @property {unknown} [width] - Canvas width in pixels.
 * @property {unknown} [height] - Canvas height in pixels.
 */

/**
 * Validated settings used by the scope painter.
 *
 * @typedef {object} ScopeSettings
 * @property {boolean} align - Whether alignment is enabled.
 * @property {string} color - Stroke colour.
 * @property {number} thickness - Stroke width in pixels.
 * @property {number} scale - Vertical scale.
 * @property {number} pos - Baseline position in [0, 1].
 * @property {number} trigger - Falling-crossing threshold.
 * @property {number} width - Canvas width in pixels.
 * @property {number} height - Canvas height in pixels.
 */

/**
 * Minimal canvas context needed to stroke scope geometry.
 *
 * @typedef {object} StrokeContext
 * @property {number} lineWidth - Stroke width assigned by paintScope().
 * @property {string} strokeStyle - Stroke colour assigned by paintScope().
 * @property {Callable} beginPath - Start a new path.
 * @property {Callable} moveTo - Move the pen to a point.
 * @property {Callable} lineTo - Draw a segment to a point.
 * @property {Callable} stroke - Stroke the current path.
 */
// Pure helpers for the inline _scope widget. The hidden page draws its own
// offscreen canvas frame instead of relying on Pattern.prototype.draw's
// requestAnimationFrame loop, which never publishes painters via queryArc.
// Defaults mirror the pinned REPL widget wrapper
// (vendor/@strudel/repl/dist/index-1NNF4L0p.js:46371-46375), and geometry
// mirrors its time-scope painter (vendor/@strudel/web/dist/index.mjs:9793-9823).
// Dependency-free so the deterministic gate can check it without a browser.

import { findCalls } from './logical-source.mjs';

/**
 * Default `_scope` painter settings mirrored from the pinned REPL wrapper.
 *
 * `trigger: 0` disables explicit alignment unless a non-zero trigger is given.
 */
export const SCOPE_DEFAULTS = Object.freeze({
  align: true,
  color: 'white',
  thickness: 3,
  scale: 1,
  pos: 0.5,
  trigger: 0,
});

/**
 * Maximum number of analyser samples converted into geometry.
 */
const MAX_SAMPLES = 1024;
/**
 * Widget methods whose analyser ids are rewritten together in source order.
 *
 * Both `_scope` and `_spectrum` share the upstream `options.id ?? 1` default,
 * so they are numbered per method to keep each widget on its own analyser.
 */
const ANALYSER_METHODS = ['_scope', '_spectrum'];

// `web.initStrudel()` evaluates with the web REPL transpiler, which does not
// generate widget tags: upstream scope()/spectrum() simply use `options.id ?? 1`.
// Without this rewrite every analyser widget in a buffer reads analyser 1.
// Assign a numeric id per method occurrence in both the playing and captured
// patterns. The REPL wrapper takes (id, options), so an options-only call is
// rewritten to that two-argument form; a numeric first argument or an explicit
// object id is the user's choice and is honoured. Quote-aware scanning avoids
// rewriting text inside strings.
/**
 * Assign a distinct numeric analyser id to every `_scope`/`_spectrum` call.
 *
 * `web.initStrudel()` evaluates with the web REPL transpiler, which generates
 * no widget tags, so upstream falls back to `options.id ?? 1` and every
 * analyser widget in a buffer would read analyser 1. Calls are numbered per
 * method starting at 1 in source order, in both the playing and captured
 * patterns. An options-only call is rewritten to the two-argument
 * `(id, options)` form the REPL wrapper expects; a numeric first argument or an
 * explicit object `id` is preserved as the user's choice. Rewrites are applied
 * from the end so earlier offsets remain valid. Invalid or unmatched calls are
 * left untouched.
 *
 * @param {any} code - Source text, or a nil/non-string value.
 * @returns {string} Source with analyser id rewrites applied; input is first
 *   coerced with `String(code || '')`.
 * @see findCalls
 */
export function assignAnalyserIds(code) {
  /** @type {Record<string, number>} */
  const counts = {};
  const edits = findCalls(code, ANALYSER_METHODS).map((call) => {
    const index = counts[call.name] || 0;
    counts[call.name] = index + 1;
    return { call, id: index + 1 };
  });
  let result = String(code || '');
  // Apply from the end so earlier offsets stay valid after each rewrite.
  for (const { call, id } of edits.reverse()) {
    const args = call.args.trim();
    let replacement = null;
    if (args === '') {
      replacement = String(id);
    } else {
      const objectOpen = call.args.indexOf('{');
      if (objectOpen >= 0) {
        const prefix = call.args.slice(0, objectOpen).trim();
        const objectText = call.args.slice(objectOpen);
        const explicit = objectText.match(/\bid\s*:\s*(\d+)/);
        if (prefix === '') {
          // The REPL widget wrapper reads argument one as the analyser id and
          // argument two as options. Injecting id into an options-only call
          // leaves the object in slot one, which upstream uses as the id and
          // attaches no analyser. Pass a numeric id explicitly instead.
          replacement = `${explicit ? Number(explicit[1]) : id}, ${args}`;
        } else if (!/^-?\d+$/.test(prefix) && !explicit) {
          // A non-object first argument is not an id; keep the object usable.
          replacement = call.args.slice(0, objectOpen + 1)
            + ` id: ${id},` + call.args.slice(objectOpen + 1);
        }
        // A numeric first argument already supplies the id; leave it alone.
      }
    }
    if (replacement === null) continue;
    const argEnd = call.end - 1;
    const argStart = argEnd - call.args.length;
    result = result.slice(0, argStart) + replacement + result.slice(argEnd);
  }
  return result;
}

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

// Bound user settings the same way the native scope visualizer does, so a
// malformed call can never produce NaN canvas coordinates.
/**
 * Normalize and bound `_scope` options for the offscreen painter.
 *
 * `align` defaults to true and is only disabled by an explicit false. `color`
 * falls back to SCOPE_DEFAULTS.color unless a non-empty string is supplied.
 * `thickness` and `scale` have lower bounds of 1 and 0, `pos` is clamped to
 * [0, 1], and `trigger` is left unbounded. `width` and `height` are floored and
 * bounded to at least 1 pixel (defaults 500 and 60). Invalid numeric values
 * fall back to SCOPE_DEFAULTS via finiteOr().
 *
 * @param {ScopeOptions} [options={}] - User option table for `_scope`.
 * @returns {ScopeSettings} Fresh normalized settings including `width` and
 *   `height`.
 */
export function scopeOptions(options = {}) {
  const source = options && typeof options === 'object' ? options : {};
  return {
    align: source.align !== false,
    color: typeof source.color === 'string' && source.color !== '' ? source.color : SCOPE_DEFAULTS.color,
    thickness: Math.max(1, finiteOr(source.thickness, SCOPE_DEFAULTS.thickness)),
    scale: Math.max(0, finiteOr(source.scale, SCOPE_DEFAULTS.scale)),
    pos: clamp(finiteOr(source.pos, SCOPE_DEFAULTS.pos), 0, 1),
    trigger: finiteOr(source.trigger, SCOPE_DEFAULTS.trigger),
    width: Math.max(1, Math.floor(finiteOr(source.width, 500))),
    height: Math.max(1, Math.floor(finiteOr(source.height, 60))),
  };
}

// Upstream aligns on the first falling crossing of -trigger and falls back to
// sample zero. Index zero is a no-crossing fallback, like upstream's Math.max.
/**
 * Find the first falling crossing of `-trigger` in a sample series.
 *
 * A crossing is a transition from a value greater than `-trigger` to one less
 * than or equal to it, matching upstream's alignment. Alignment is skipped
 * when `align` is falsy and when fewer than two samples are available; both
 * cases return index 0, which is the no-crossing fallback. Non-finite sample
 * pairs never count as crossings.
 *
 * @param {any} samples - Indexed sample values, or a string/missing value.
 * @param {number} trigger - Trigger threshold, negated before comparison.
 * @param {boolean} align - Whether to look for a crossing at all.
 * @returns {number} Zero-based index of the first crossing, or 0 when none or
 *   alignment is disabled.
 */
export function triggerIndex(samples, trigger, align) {
  if (!align || !samples || typeof samples === 'string'
    || typeof samples.length !== 'number' || samples.length < 2) {
    return 0;
  }
  for (let index = 1; index < samples.length; index++) {
    const previous = Number(samples[index - 1]);
    const current = Number(samples[index]);
    if (Number.isFinite(previous) && Number.isFinite(current)
      && previous > -trigger && current <= -trigger) {
      return index;
    }
  }
  return 0;
}

// Time-domain waveform coordinates. Without finite analyser samples upstream
// draws a flat baseline instead of inventing data; keep that explicit in meta.
/**
 * Build time-domain waveform geometry from analyser samples.
 *
 * Accepts array-like samples, including a Float32Array from `getAnalyzerData`
 * (which Array.isArray rejects), and converts at most MAX_SAMPLES of them.
 * Options are normalized with scopeOptions(). When there are no samples, any
 * sample is non-finite, or fewer than two plottable points remain, a two-point
 * flat baseline at `pos * height` is returned instead of inventing data; meta
 * reports the reason. Otherwise points are spaced across `width` starting at
 * the trigger index, filling the full width so a moving trigger never leaves a
 * flickering empty gap at the right edge.
 *
 * @param {any} samples - Indexed analyser samples, or another value.
 * @param {ScopeOptions} [options={}] - User option table for `_scope`.
 * @returns {ScopeGeometry} Geometry and meta for the hidden page to paint.
 */
export function scopeGeometry(samples, options = {}) {
  const settings = scopeOptions(options);
  const { width, height, pos, scale, trigger, align } = settings;
  // getAnalyzerData returns a Float32Array, which Array.isArray rejects.
  const values = samples && typeof samples === 'object' && typeof samples.length === 'number'
    ? Array.from(samples).slice(0, MAX_SAMPLES) : [];
  /**
   * Build a two-point flat baseline and tag its meta with the given reason.
   *
   * @param {string} reason - Machine-readable reason for substituting a
   *   baseline, stored in `meta.reason`.
   * @returns {ScopeGeometry} Baseline geometry with one stroked segment.
   */
  const baseline = (reason) => ({
    width, height, start: 0,
    points: [{ x: 0, y: pos * height }, { x: width, y: pos * height }],
    meta: { samples: values.length, segments: 1, start: 0, baseline: true, reason },
  });
  if (values.length === 0) {
    return baseline('no-samples');
  }
  if (!values.every((value) => Number.isFinite(Number(value)))) {
    return baseline('non-finite');
  }
  const start = triggerIndex(values, trigger, align);
  const span = Math.max(1, values.length - start);
  const points = [];
  for (let index = start; index < values.length; index++) {
    points.push({
      x: (index - start) * width / span,
      y: (pos - scale * Number(values[index])) * height,
    });
  }
  if (points.length < 2) {
    return baseline('too-few-samples');
  }
  return {
    width, height, start,
    points,
    meta: {
      samples: values.length, segments: points.length - 1,
      start, baseline: false, reason: null,
    },
  };
}

// Canvas-side painter. The ctx only needs beginPath/moveTo/lineTo/stroke and
// strokeStyle/lineWidth, so a fake context is enough in the deterministic gate.
/**
 * Stroke scope geometry onto a canvas context.
 *
 * Sets `lineWidth` and `strokeStyle` from normalized options, traces the
 * geometry points with moveTo/lineTo, strokes the path and returns the
 * geometry's meta unchanged. Only beginPath/moveTo/lineTo/stroke plus
 * strokeStyle/lineWidth are needed, so a fake context suffices in the gate.
 * The caller retains ownership of both `ctx` and `geometry`.
 *
 * @param {StrokeContext} ctx - Canvas 2D context (or a compatible fake).
 * @param {ScopeGeometry} geometry - Geometry produced by scopeGeometry().
 * @param {ScopeOptions} [options={}] - User option table; only stroke style and
 *   thickness are read.
 * @returns {ScopeMeta} The geometry's `meta` object, including baseline reason.
 */
export function paintScope(ctx, geometry, options = {}) {
  const settings = scopeOptions(options);
  ctx.lineWidth = settings.thickness;
  ctx.strokeStyle = settings.color;
  ctx.beginPath();
  geometry.points.forEach((point, index) => {
    if (index === 0) ctx.moveTo(point.x, point.y);
    else ctx.lineTo(point.x, point.y);
  });
  ctx.stroke();
  return geometry.meta;
}
