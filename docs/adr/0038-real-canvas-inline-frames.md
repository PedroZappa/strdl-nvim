# ADR-0038: Opt-in real-canvas inline frames and `_animate`

- **Status:** Accepted (2026-12-09). Default changed later the same day by the
  ADR-0036 amendment: `image.nvim` is enabled by default when available, and a
  rendered pixel frame suppresses the ASCII frame for that widget. Supersedes
  only the geometry-only /
  no-canvas-capture constraint of ADR-0036; the ADR-0036 backend decision
  (`image.nvim`) is unchanged. Implementation phases are tracked in
  [`../REAL_CANVAS_INLINE_PLAN.md`](../archive/plans/REAL_CANVAS_INLINE_PLAN.md).
- **Date:** 2026-12-09
- **Decision needed:** whether inline draw-backed widgets may use pixel-accurate
  frames rendered by the pinned `@strudel/draw` painters on real offscreen
  canvases, instead of replaying ADR-0035 geometry on a simulated canvas.

## Context

ADR-0035 made bounded `visual_geometry` the authoritative, dependency-free feed
for the six REPL graphics widgets (`_pianoroll`, `_punchcard`, `_spiral`,
`_scope`, `_pitchwheel`, `_spectrum`). ADR-0036 then approved an opt-in pixel
path that replays those shapes onto an offscreen canvas and emits only a local
PNG path as `visual_image`, using `image.nvim` with `inline = true`. Both ADRs
deliberately excluded capturing DOM widget canvases, and `ROADMAP.md` defers
image-backed render integration to Scyllium.

Two gaps remain:

1. Geometry replay is a lossy reproduction. The replay context in
   `runtime-helper/public/index.html:139-176` fixes text at `10px monospace`,
   drops font/fill/stroke combinations, and cannot reproduce composite drawing.
   Pixel-accurate parity with the pinned REPL requires calling the upstream
   painters with a real 2D context.
2. `Pattern.animate` from the pinned `@strudel/draw@1.2.6` has no equivalent
   REPL block widget and is not in the ADR-0033 allowlist. It is a continuous
   canvas animation driven by `requestAnimationFrame` at display rate, using
   `getDrawContext()` internally, and returns `silence` (vendored
   `@strudel/draw/dist/index.mjs:136-157`). It cannot be expressed as a static
   ADR-0035 shape batch.

The user approved on 2026-12-09: (a) pursuing real-canvas inline frames, (b)
keeping `image.nvim` as the only opt-in backend, and (c) adding `_animate` as
the new draw-backed widget. The locally installed Neovim is 0.12.6 and reports
`vim.ui.img = false`, so a `vim.ui.img` /Kitty backend is not available here and
remains deferred.

**[Inference, not executed]** calling upstream painters on a hidden offscreen
canvas avoids the ADR-0035 objection to `captureFrame()`: no shared fullscreen
DOM canvas is captured, and each widget gets a deterministic, tagged canvas at
its REPL size (500×60, 275×275, 200×200). This must be verified with the opt-in
real hidden-engine check before any parity claim.

## Decision

1. Add a second, strictly opt-in inline rendering source: the hidden page calls
   the pinned painters with a **real offscreen 2D canvas** and emits the
   **existing additive `visual_image` event** with a local PNG path. No pixel
   bytes enter `strdl/1` (ADR-0013/0036), no new protocol version, no network,
   no telemetry, and no visible browser window.
2. Keep `image.nvim` as the sole backend: `visual.inline.image_backend =
   'image.nvim'`, `api.from_file(..., { inline = true })`. `vim.ui.img` stays
   deferred until Neovim 0.13+ is stable. Native text remains the default and
   the fallback whenever the backend or image is unavailable.
3. Keep ADR-0035 geometry emission unchanged. Both feeds may be emitted for
   the same widget: Lua selects pixels only when the opt-in is enabled; the
   native text path keeps working for older helpers, disabled streams, fakes,
   `reduce_motion`, and `no_color`.
4. Add `_animate` as a **plugin-specific inline widget**, not a pinned REPL
   block widget. Its semantics follow upstream `Pattern.animate`: smear colour
   derived from `smear`, `pattern.slow(1000).queryArc(t, t)`, and `rect` /
   `ellipse` shapes with `x`, `y`, `w`, `h`, `r`, `angle`, `fill`. The hidden
   page must drive animation at `visual.image.fps` instead of display rate by
   scoping the rAF hooks, must use a dedicated hidden canvas, and must not
   mutate playback state or the shared Strudel canvas. Because upstream
   `animate` calls module-scoped `getDrawContext()` and returns `silence`, the
   implementation may either invoke it with scoped context/rAF shims or call a
   documented local equivalent; the chosen route must be recorded in the
   implementation notes and verified against the pinned bundle.
5. Bounds remain mandatory: one image per widget per update, bounded PNG size
   and dimensions, fps cap, bounded temp files, teardown on eval/stop/disconnect
   and `VimLeavePre`, and no mutation of buffer lines.
6. `ROADMAP.md` must record this scoped exception to the Scyllium deferral.
   ADR-0036 is amended to state that its geometry-only / no-canvas-capture
   constraint is superseded for this opt-in path only.

## Amendment (2026-12-22): upstream `Pattern.animate` and visible frames

With the `@strudel/draw@1.3.0` runtime refresh (ADR-0066), upstream
`Pattern.animate({ callback, sync, smear })` is fully implemented: it queries
`this.slow(1e3).queryArc(t, t)` on a millisecond clock and paints geometry haps
with smear. The hidden page now drives the captured frame callback with
`performance.now()` (monotonic ms) instead of static pattern time, and supplies
a documented `callback` that maps plain note haps (including scientific pitch
strings such as `c4`) to bars so `_animate` renders changing frames for ordinary
patterns. `tests/integration/real_animate_lifecycle.mjs` hashes PNG bytes at
emission time (the local PNG path is reused per frame) and now asserts distinct
frames over a bounded window: 3 frames, 3 distinct hashes, with cleanup on
stop/disconnect/quit. On 2026-12-22 the operator closed R-91 and removed the
`make animate-parity` wizard because `_animate` is plugin-only and has no
upstream REPL method to compare against; see
[`../archive/ROADMAP-2026-12-22.md`](../archive/ROADMAP-2026-12-22.md).

## Alternatives considered

- **Keep geometry replay only:** no new code and no backend requirement, but
  `animate` is impossible and pixel parity stays incomplete (ADR-0033/0035).
- **Capture Strudel's shared DOM canvas via `captureFrame()` :** rejected as in
  ADR-0035 — it composites all widgets and cannot select one deterministically.
- **`vim.ui.img` / Kitty inline placements:** rejected for now — unavailable on
  the installed Neovim 0.12.6, deferred by ADR-0036, and a separate ADR.
- **Reimplement `@strudel/draw` in Lua:** rejected — duplicates upstream,
  creates unbounded parity drift, and still needs an image backend for pixels.
- **New managed `draw` view with PNG frames:** already supported in Path A;
  does not place pixels inside the code buffer, so it does not meet this goal.

## Consequences

- The default editor experience is unchanged; real-canvas frames are opt-in.
- `runtime-helper/public/index.html`, `runtime-helper/events.mjs`,
  `lua/strdl/visual/runtime.lua`, `lua/strdl/visual/inline_image.lua`,
  `lua/strdl/visual/widgets.lua`, `lua/strdl/visual/animation.lua`, and
  `lua/strdl/visual/views.lua` gain bounded additions.
- The `visual_image` envelope gains optional additive fields (`width`,
  `height`, `source = 'canvas'`); older clients ignore them.
- `docs/PLUGIN_SKELETON.md`, `SPEC.md`, `doc/strdl.txt`, and `ROADMAP.md` must
  document `_animate`, the new source marker, and the opt-in gate.
- Required gates stay local and backend-free; real pixel verification remains
  opt-in with hidden Chromium and vendored assets (ADR-0028).
- Vendored `@strudel/draw` remains AGPL-3.0-or-later and its notices must be
  preserved; no source is copied into Lua.

## Acceptance criteria

- This ADR is accepted before any implementation code is written.
- Helper unit tests cover offscreen canvas bounds, PNG size/dimension caps,
  additive `visual_image` fields, and unchanged geometry emission.
- Lua tests cover `_animate` detection/allowlist, image routing with event
  dimensions, native fallback, teardown, `reduce_motion`, and `no_color`.
- Deterministic gates (`tests/run.sh`, `make test`, helper runner) stay green;
  the opt-in real hidden-engine check is recorded separately, not required in
  CI.
- `NO_COLOR=1 make check` is green and no new dependency is introduced.
- No pixel bytes in `strdl/1`, no visible window, no buffer-line mutation, and
  no change to the default native-text path.

## Related decisions

- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` envelopes.
- [ADR-0028](0028-visual-performance-and-export-decisions.md) — advisory
  budgets.
- [ADR-0033](0033-inline-visual-parity-contract.md) — native-text baseline.
- [ADR-0035](0035-upstream-geometry-feed.md) — bounded geometry feed.
- [ADR-0036](0036-image-backed-inline-widgets.md) — image.nvim opt-in backend.
- [`../INLINE_LOOK_PARITY_PLAN.md`](../archive/plans/INLINE_LOOK_PARITY_PLAN.md)
  — widget
  contract.
