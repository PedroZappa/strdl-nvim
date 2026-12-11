// Pure option handling for the hidden page's inline _punchcard capture. The
// raw painter (getPunchcardPainter -> ve -> ee) reuses the piano-roll painter,
// so it supports the same settings. Two differences matter here:
//
// 1. REPL passes the generated widget tag as `id`, and its haps carry that tag.
//    Our captured haps come from an isolated per-line pattern and carry none,
//    so forwarding `id` would filter out every note. Drop it, as the pianoroll
//    path already does.
// 2. The painter derives cycles/playhead from the supplied timeframe, so user
//    `cycles`/`playhead` are no-ops in the pinned wrapper. They are left in the
//    options and documented as such rather than silently rewritten.
//
// Mirrors vendor/@strudel/draw/dist/index.mjs:450-459 and the REPL wrapper at
// vendor/@strudel/repl/dist/index-1NNF4L0p.js:46361-46364.
// Dependency-free so the deterministic gate can check it without a browser.

export const PUNCHCARD_DEFAULTS = Object.freeze({ fold: 1 });
export const PUNCHCARD_TIMEFRAME = Object.freeze([-2, 2]);

export function punchcardOptions(options = {}) {
  const source = options && typeof options === 'object' && !Array.isArray(options)
    ? options : {};
  const { id: _tag, ...rest } = source;
  return { fold: PUNCHCARD_DEFAULTS.fold, ...rest };
}
