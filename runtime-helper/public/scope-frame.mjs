// Pure helpers for the inline _scope widget. The hidden page draws its own
// offscreen canvas frame instead of relying on Pattern.prototype.draw's
// requestAnimationFrame loop, which never publishes painters via queryArc.
// Defaults mirror the pinned REPL widget wrapper
// (vendor/@strudel/repl/dist/index-1NNF4L0p.js:46371-46375), and geometry
// mirrors its time-scope painter (vendor/@strudel/web/dist/index.mjs:9793-9823).
// Dependency-free so the deterministic gate can check it without a browser.

import { findCalls } from './logical-source.mjs';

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
// patterns. The REPL wrapper takes (id, options), so an options-only call is
// rewritten to that two-argument form; a numeric first argument or an explicit
// object id is the user's choice and is honoured. Quote-aware scanning avoids
// rewriting text inside strings.
export function assignAnalyserIds(code) {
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
