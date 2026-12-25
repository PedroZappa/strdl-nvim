# ADR-0073: Widget option fidelity with pinned upstream painters

- **Status:** Accepted
- **Date:** 2026-12-24
- **Relates to:** [ADR-0038](0038-real-canvas-inline-frames.md),
  [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0044](0044-native-image-backend.md), [ROADMAP R-131](../ROADMAP.md)

## Context

The six inline widgets exposed several options as documented no-ops. Auditing
the pinned `@strudel/web@1.4.0` and `@strudel/draw@1.3.0` painters showed two
distinct causes:

- **Bridge gaps we could close:** `_spectrum` rendered fscope-style frequency
  bars on a fresh canvas instead of upstream `Pattern.prototype.spectrum`'s
  scrolling waterfall (`Kx`: shift previous canvas left by `speed`, paint one
  logarithmic frequency column at the right edge with `min`/`max` dB alpha and
  `color`); full-window `fscope` ignored `smear` (upstream `O3` fades with
  `rgba(0,0,0,1-smear)`).
- **Upstream or architectural limitations:** `_punchcard` `cycles`/`playhead`
  are overridden by the painter's `[-2, 2]` timeframe just as in the web REPL;
  `_spectrum` `thickness` sets `ctx.lineWidth` but is never stroked, and
  `smear` is not read by `Kx`; `_spiral` `steady` needs a live clock and cannot
  change a refresh-only static snapshot; `id` is dropped because each widget
  already captures its own isolated pattern.

## Decision

- Add `runtime-helper/public/spectrum-waterfall.mjs` to compute pure waterfall
  geometry and `paintWaterfall()` in the hidden page for `_spectrum` inline
  frames and full-window `spectrum`. Add explicit `persist: true` to
  `widgetCanvasFrame()` so waterfall history survives across frames without
  abusing the user `smear` option; clear history on each evaluation alongside
  `smearCanvases`. Silent frames draw the configured baseline only before the
  first signal frame, matching the prior opening-refresh behavior.
- For full-window `fscope`, apply the upstream `O3` fade
  `rgba(0,0,0,1-smear)` when `smear > 0`.
- Keep `_pianoroll` `smear > 0` using the existing persistent canvas per widget
  key (upstream `ne` suppresses `clearRect`).
- Record the remaining `id`, `_punchcard` `cycles`/`playhead`, `_spectrum`
  `thickness`/`smear` and `_spiral` `steady` boundaries as exact pinned upstream
  or static-snapshot limitations in `USER_MANUAL.md` §8.3 and
  `docs/VISUAL_MATRIX.md`; do not rewrite upstream options or fake history.

## Consequences

- `_spectrum` matches the pinned upstream waterfall for `speed`, `min`/`max`
  and `color`; deterministic specs cover the geometry and opt-in real checks
  cover live option divergence.
- Composite full-window backgrounds render only the current spectrum column
  per layer because composite layers are fresh canvases; single-method
  `spectrum` backgrounds keep scrolling history.
- No extra dependencies, no network access, and no frame-budget regression
  (`make perf-advisory`, `make real-engine-perf` PASS).

## Alternatives considered

- **Capture upstream DOM widget canvases directly:** rejected; violates the
  image-only local-PNG boundary (ADR-0041/0044).
- **Rewrite user `cycles`/`playhead` for `_punchcard`:** rejected; would diverge
  from the pinned web REPL painter.
