// Pure helpers for the inline _scope widget. The hidden page draws its own
// offscreen canvas frame instead of relying on Pattern.prototype.draw's
// requestAnimationFrame loop, which never publishes painters via queryArc.
// Defaults mirror the pinned REPL widget wrapper
// (vendor/@strudel/repl/dist/index-1NNF4L0p.js:46371-46375), and geometry
// mirrors its time-scope painter (vendor/@strudel/web/dist/index.mjs:9793-9823).
// Dependency-free so the deterministic gate can check it without a browser.

export const SCOPE_DEFAULTS = Object.freeze({
  align: true,
  color: 'white',
  thickness: 3,
  scale: 1,
  pos: 0.5,
  trigger: 0,
});

const MAX_SAMPLES = 1024;
const ANALYSER_METHODS = ['_scope', '_spectrum'];

// `web.initStrudel()` evaluates with the web REPL transpiler, which does not
// generate widget tags: upstream scope()/spectrum() simply use `options.id ?? 1`.
// Without this rewrite every analyser widget in a buffer reads analyser 1.
// Assign a numeric id per method occurrence in both the playing and captured
// patterns; an explicit `id` is the user's choice and is left alone. Quote-aware
// scanning avoids rewriting text inside strings.
export function assignAnalyserIds(code) {
  const counts = {};
  return String(code || '').split('\n').map((line) => {
    const trimmed = line.trim();
    if (trimmed === '' || trimmed.startsWith('//') || trimmed.startsWith('--')) {
      return line;
    }
    let output = '';
    let cursor = 0;
    while (cursor < line.length) {
      const found = ANALYSER_METHODS
        .map((method) => ({ method, at: line.indexOf('.' + method, cursor) }))
        .filter((item) => item.at >= 0)
        .sort((a, b) => a.at - b.at)[0];
      if (!found) {
        output += line.slice(cursor);
        break;
      }
      const open = line.indexOf('(', found.at + found.method.length + 1);
      if (open < 0) {
        output += line.slice(cursor);
        break;
      }
      let depth = 0;
      let quote = null;
      let close = -1;
      for (let index = open; index < line.length; index++) {
        const ch = line[index];
        if (quote) {
          if (ch === '\\') index++;
          else if (ch === quote) quote = null;
        } else if (ch === '"' || ch === "'") {
          quote = ch;
        } else if (ch === '(') {
          depth++;
        } else if (ch === ')') {
          depth--;
          if (depth === 0) {
            close = index;
            break;
          }
        }
      }
      if (close < 0) {
        output += line.slice(cursor);
        break;
      }
      const args = line.slice(open + 1, close);
      const index = counts[found.method] || 0;
      counts[found.method] = index + 1;
      let replacement = null;
      if (args.trim() === '') {
        replacement = String(index + 1);
      } else {
        const objectOpen = args.indexOf('{');
        if (objectOpen >= 0 && !/\bid\s*:/.test(args.slice(objectOpen))) {
          replacement = args.slice(0, objectOpen + 1) + ` id: ${index + 1},` + args.slice(objectOpen + 1);
        }
      }
      output += line.slice(cursor, open + 1);
      output += replacement === null ? args : replacement;
      output += ')';
      cursor = close + 1;
    }
    return output;
  }).join('\n');
}

function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

// Bound user settings the same way the native scope visualizer does, so a
// malformed call can never produce NaN canvas coordinates.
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
export function scopeGeometry(samples, options = {}) {
  const settings = scopeOptions(options);
  const { width, height, pos, scale, trigger, align } = settings;
  // getAnalyzerData returns a Float32Array, which Array.isArray rejects.
  const values = samples && typeof samples === 'object' && typeof samples.length === 'number'
    ? Array.from(samples).slice(0, MAX_SAMPLES) : [];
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
  const points = [];
  for (let index = start; index < values.length; index++) {
    points.push({
      x: (index - start) * width / values.length,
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
