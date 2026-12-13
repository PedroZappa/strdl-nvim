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

export const SPIRAL_CANVAS_DEFAULT = 275;
const MAX_CANVAS = 2000;
const CAPS = new Set(['butt', 'round', 'square']);

// Bounds prevent degenerate geometry (stretch <= 0 collapses the spiral) and
// runaway segment loops, while leaving normal upstream values untouched.
const NUMERIC_LIMITS = Object.freeze({
  stretch: [0.01, 64],
  thickness: [0, MAX_CANVAS],
  inset: [-64, 64],
  playheadLength: [0, 64],
  playheadThickness: [0, MAX_CANVAS],
  padding: [-MAX_CANVAS, MAX_CANVAS],
  steady: [-64, 64],
});
const POSITIVE = new Set(['stretch']);
const NON_NEGATIVE = new Set(['thickness', 'playheadLength', 'playheadThickness']);
const COLOR_KEYS = Object.freeze(['playheadColor', 'activeColor', 'inactiveColor']);
const FLAG_KEYS = Object.freeze(['fade', 'colorizeInactive']);

function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

function asObject(options) {
  return options && typeof options === 'object' && !Array.isArray(options) ? options : {};
}

// Mirrors the REPL wrapper's `const size = options.size || 275`.
export function spiralCanvasSize(options = {}) {
  const source = asObject(options);
  const value = finiteOr(source.size, SPIRAL_CANVAS_DEFAULT);
  if (value <= 0) return SPIRAL_CANVAS_DEFAULT;
  return clamp(Math.floor(value), 1, MAX_CANVAS);
}

// Returns only validated painter settings. Invalid or unknown values are
// omitted so the pinned painter applies its own defaults rather than receiving
// a hardcoded theme colour or a zero/degenerate geometry.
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
