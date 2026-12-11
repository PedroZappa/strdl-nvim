// Pure helpers for the inline _spectrum widget. The hidden page draws its own
// offscreen canvas frame because upstream spectrum() installs its own
// requestAnimationFrame loop and publishes no painter that queryArc can fetch.
// Our inline widget renders the pinned fscope frequency bars
// (vendor/@strudel/webaudio/scope.mjs:58-87, reached through @strudel/web), not
// the scrolling drawSpectrum waterfall. Defaults mirror that painter, except
// min/max which this plugin has always set to -80..0.
// Dependency-free so the deterministic gate can check it without a browser.

export const SPECTRUM_DEFAULTS = Object.freeze({
  color: 'white',
  scale: 0.25,
  pos: 0.75,
  lean: 0.5,
  min: -80,
  max: 0,
});

const MAX_BINS = 1024;

// fscope accepts these keys but its painter never reads them. Keep them in the
// normalized options so a deterministic test can prove they stay no-ops.
export const SPECTRUM_NO_OPS = Object.freeze(['thickness', 'speed', 'smear']);

function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

function bounded(value, min, max, fallback) {
  const number = Number(value);
  return Number.isFinite(number) && number >= min && number <= max ? number : fallback;
}

export function spectrumOptions(options = {}) {
  const source = options && typeof options === 'object' ? options : {};
  let min = finiteOr(source.min, SPECTRUM_DEFAULTS.min);
  let max = finiteOr(source.max, SPECTRUM_DEFAULTS.max);
  if (max <= min) {
    min = SPECTRUM_DEFAULTS.min;
    max = SPECTRUM_DEFAULTS.max;
  }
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
  for (const key of SPECTRUM_NO_OPS) {
    normalized[key] = finiteOr(source[key], 0);
  }
  return normalized;
}

// dB floats from getAnalyzerData('frequency', id). A fresh canvas has no
// frame history: speed and smear cannot scroll or fade previous bars here.
// Non-finite bins fall back to min, which paints no bar, rather than poisoning
// the whole geometry with NaN.
export function spectrumGeometry(samples, options = {}) {
  const settings = spectrumOptions(options);
  const { width, height, pos, lean, scale, min, max } = settings;
  const values = samples && typeof samples === 'object' && typeof samples.length === 'number'
    ? Array.from(samples).slice(0, MAX_BINS) : [];
  const meta = {
    bins: values.length, bars: 0, baseline: true, reason: 'no-samples',
    noOps: [...SPECTRUM_NO_OPS],
  };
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
export function paintSpectrum(ctx, geometry, options = {}) {
  const settings = spectrumOptions(options);
  ctx.fillStyle = settings.color;
  for (const bar of geometry.bars) {
    ctx.fillRect(bar.x, bar.y, bar.width, bar.height);
  }
  return geometry.meta;
}
