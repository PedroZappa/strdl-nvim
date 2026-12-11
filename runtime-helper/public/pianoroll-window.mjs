// The hidden page calls the raw @strudel/draw painter (__pianoroll) instead of
// Pattern.prototype.pianoroll, so wrapper-level options have to be applied here.
// Mirrors runtime-helper/public/vendor/@strudel/draw/dist/index.mjs:334-352.
// Pure and dependency-free so the deterministic gate can check the math without
// a browser.

const DEFAULTS = Object.freeze({ cycles: 4, playhead: 0.5, overscan: 0 });
const MAX_SPAN = 512;

function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function bound(value) {
  return Math.min(MAX_SPAN, Math.max(-MAX_SPAN, value));
}

// The wrapper queries [time + lookbehind, time + lookahead] and keeps haps in
// near past within |lookbehind|. overscan widens both ends.
export function pianorollWindow(options = {}) {
  const cycles = finiteOr(options.cycles, DEFAULTS.cycles);
  const playhead = finiteOr(options.playhead, DEFAULTS.playhead);
  const overscan = finiteOr(options.overscan, DEFAULTS.overscan);
  return {
    lookbehind: bound(-cycles * playhead - overscan),
    lookahead: bound(cycles * (1 - playhead) + overscan),
  };
}

// The wrapper drops haps whose absolute whole.begin is negative when
// hideNegative is set. The raw painter ignores that option entirely.
export function hideNegativeHaps(haps, options = {}) {
  if (!options.hideNegative || !Array.isArray(haps)) {
    return haps;
  }
  return haps.filter((hap) => {
    const begin = hap?.whole?.begin;
    if (begin === undefined || begin === null) {
      return true;
    }
    const value = typeof begin.valueOf === 'function' ? begin.valueOf() : begin;
    return Number(value) >= 0;
  });
}
