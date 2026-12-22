# Inline look parity plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Status:** Historical implementation record, not a proposed next phase. It
extends `INLINE_ANIMATION_PLAN.md` (motion parity) with **look parity**:
matching
what the pinned Strudel REPL actually draws. R-54–R-58 were completed and their
evidence is archived in
[`ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md);
no new dependency was added. The `visual_geometry` feed and text/virtual-line
presentation were retired by
[ADR-0041](../../adr/0041-image-only-inline-visuals.md);
the renderer-free geometry calculations remain under
[ADR-0042](../../adr/0042-layered-visualization-engine.md). Current visuals and
priorities live in [`PLUGIN_SKELETON.md`](../../PLUGIN_SKELETON.md),
[`USER_MANUAL.md`](../../USER_MANUAL.md) §8, and
[`ROADMAP.md`](../../ROADMAP.md).

## 1. What the pinned REPL actually does (verified facts)

Sources are the vendored bundles actually shipped in this repository, not
current upstream docs: `@strudel/repl@1.3.0`, `@strudel/draw@1.2.6`,
`@strudel/web@1.3.0` (`runtime-helper/public/vendor/@strudel/*/package.json`).

- Graphics are **canvas block widgets placed after each graphics call**, not
  glyphs inside the code line. Canvases: 500×60 for `_pianoroll` / `_punchcard`
  / `_scope`, 275×275 for `_spiral`, 200×200 for `_pitchwheel` / `_spectrum`,
  scaled by `devicePixelRatio` (`repl/dist/index-1NNF4L0p.js:46298-46303,
  46347-46387`; widget ids `13876-13883, 14081-14090`).
- Default theme is foreground `#fff`, background `#222`, caret `#ffcc00`;
  painters inherit the CodeMirror theme via `activateTheme()`
  (`index-1NNF4L0p.js:44343-44353, 46232-46245, 6899-6904`). Draw's standalone
  fallback foreground is `#75baff` (`draw/dist/index.mjs:119-131`).
- **Vendored defaults differ from current docs**: `fold = 1`, `overscan = 0`,
  `fill = 1`, `fillActive = 0`, `strokeActive = 1`, spiral `inset = 3`,
  `steady = 1`, `fade = true`, pitchwheel `root = freqToMidi(36)`, `mode =
  'flake'`; docs describe `#FFCA28` /`#7491D2`, `overscan 1`, `fold 0`,
  `fill 0`, `stroke 0`. Code wins for the pinned bundle
  (`draw/dist/index.mjs:356-385, 467-614`;
  https://strudel.cc/learn/visual-feedback/).
- Pianoroll/punchcard: four-cycle window `[-2, 2]`, playhead at 0.5, haps scroll
  left, note ranks on a vertical axis (`fold=1` uses sorted distinct values;
  `fold=0` uses MIDI 10..90), active haps outlined, inactive filled, alpha
  `velocity * gain`, labels from `note` or `s:n` with `activeLabel` override,
  1px gaps and row-height-relative font
  (`draw/dist/index.mjs:334-449`). Punchcard is an `onPaint` painter, so it
  sees transformations applied after the call (e.g. `.color()`), while
  pianoroll does not (`draw/dist/index.mjs:44-49, 450-459`).
- Spiral: Archimedean spiral `angle = 2πt - π/2`, `radius = 55 * t` (widget
  size 275/5, `stretch = 1`); arcs from `begin-time+inset` to
  `endClipped-time+inset-padding`, rotation `steady*time`, fade alpha
  `1 - |begin-time| / 2`, white playhead arc at `inset`; inactive haps use
  gutter colour (`draw/dist/index.mjs:467-558`).
- Pitchwheel: active haps only; phase `0.5 - log2(freq/root) % 1`, root C2,
  points around a circle, `flake` spokes / `hapcircles` / `polygon` modes,
  alpha `velocity * gain` (`draw/dist/index.mjs:562-614`).
- Scope: time-domain analyser polyline, `pos = 0.5`, `scale = 1`, optional
  zero-crossing `trigger`, colour from first visible hap; no analyser gives a
  flat line (`web/dist/index.mjs:9793-9861`).
- Spectrum: frequency analyser, bars shift **left** by `speed` pixels per
  frame, dB range -80..0, log bin index on the y axis, sticky colour per id;
  no analyser gives no bars (`web/dist/index.mjs:9863-9890`).
- REPL highlights playing source with a 2px `outline: solid 2px
  var(--foreground)`, overridable by `.markcss()`
  (`index-1NNF4L0p.js:38267-38330`), not a filled highlight.

Docs were fetched 2026-12-08 but describe newer upstream (e.g. `_print`,
`logSpiral`); they are treated as inspiration only, with the pinned code as the
target. Screenshots in the extracted docs were blank placeholders, so no
visual claim is based on them.

## 2. Can we reuse anything from the Strudel packages?

**Yes — with a licensing caveat and one decision.** All three packages are
already vendored, are AGPL-3.0-or-later (same family as this AGPLv3 project),
and are declared in `runtime-helper/package.json`. No new dependency is needed.

Directly reusable exports / behaviour:

- `@strudel/draw` exports `__pianoroll`, `pitchwheel`, `getPunchcardPainter`,
  `getDrawOptions`, theme helpers, `Drawer` /`Framer`
  (`draw/dist/index.mjs:615-643`).
- `@strudel/web` exports `drawTimeScope`, `drawFrequencyScope`,
  `getAnalyzerData`, `getAnalyserById`, `analysers`, `analysersData`
  (`web/dist/index.mjs:9915-9924`).
- Spiral and punchcard painters are reachable without copying code via
  `pattern.queryArc(0, 0, { painters })` from the pattern prototype
  (`draw/dist/index.mjs:44-49, 559-560`).

**Not reusable:** DOM/CodeMirror block-widget machinery, CSS variable theming,
full-window `getDrawContext`, `requestAnimationFrame` loops, canvas text
metrics, antialiasing, `ImageData` compositing, DPR scaling, WebGL/Hydra. The
helper's `captureFrame()` produces PNG, which inline virtual lines cannot host,
and `findVisualCanvas()` does not tag widget canvases
(`public/index.html:36-77`).

**[Inference, not executed]** A fake 2D context in the hidden page could call
the exported painters and emit compact geometry (rects/lines/arcs/text) instead
of pixels. Required primitives: `clearRect`, `fillRect`, `strokeRect`,
`beginPath`, `moveTo`, `lineTo`, `arc`, `stroke`, `fill`, `fillText`,
`getImageData` /`putImageData`, plus settable `fillStyle`, `strokeStyle`,
`globalAlpha`, `lineWidth`, `lineCap`, `font`, `textBaseline`. This would make
look parity follow upstream formulas instead of duplicating them, but it adds
a new `strdl/1` event and client routing — an architectural decision that must
be accepted in a new ADR before implementation. Suggested shape:
`visual_geometry` with bounded `shapes[]` (`kind`, coordinates, colour, alpha,
text), caps on shape count/string length, and no base64 or raw composition
text.

## 3. Gaps in the current renderer (prioritized)

| P | Gap | Evidence |
| --- | --- | --- |
| P0 | `cycle` comes from a poll counter (`inlineCycle`), while `time` is scheduler time; `queryArc(cycle, cycle+1)` drifts and active detection is unreliable. | `public/index.html:274-278, 318-320`; `clock.lua:54-66` |
| P0 | Pianoroll/punchcard use one glyph per whitespace token, no rank axis, no duration width, no fold/vertical/flip, no labels placement. | `animation.lua:36-54, 218-281` |
| P0 | Alpha `velocity*gain`, outline-vs-fill, `colorizeInactive`, `hideInactive`, `smear` are ignored. | `animation.lua:56-85, 244-279`; draw refs §1.2 |
| P1 | Spiral radius is derived from note, not time; marker is a `>` cell, not an arc; `inset`/fade/steady approximated. | `animation.lua:123-163` |
| P1 | Pitchwheel ignores C2 root, `mode`, `hapcircles`, `circle`, `margin`, alpha; renders digits, not a ring. | `animation.lua:97-121` |
| P1 | Scope ignores `pos`/`scale`/`trigger`; spectrum scrolls vertically, not left; dB mapping is linear. | `animation.lua:165-214` |
| P2 | Accessibility flags (`no_color`, `palette='colorblind'`, `ascii_only`) are not used by the animation renderer; only `reduce_motion` freezes. | `accessibility.lua:15-34, 57-70` |
| P2 | Widgets anchor at call start row; Strudel places block widgets at expression end sorted by `to`. | `widgets.lua:123-137`; repl refs §1.1 |
| P2 | Source highlight uses a filled highlight, not Strudel's 2px outline. | `runtime.lua:114-135` |
| P2 | No `widget_id` / `widget_type` / `options` in events, so shapes cannot be attributed to a widget today. | `stream.lua:209-270` |

## 4. Staged implementation plan

Stages are ordered by dependency. New roadmap IDs R-54–R-58 record them; none
of R-39–R-44 or R-51–R-53 are reopened.

### Stage 0 — Correct the time base (R-54, implemented 2026-12-08)

Emit `cycle = floor(time)` and `phase = time % 1` from scheduler time; query
`pattern.queryArc(floor(time)-2, floor(time)+2)` so sounding haps are in the
window. Additive fields only; `strdl/1` unchanged, older clients tolerate
unknown fields. Exit: a fake batch at `time=3.75` yields phase 0.75 and the
sounding step highlighted; stop/disconnect clears; helper and Lua specs cover
the fields. Regressions: current animation/clock specs must still pass.

### Stage 1 — Faithful pianoroll / punchcard grid (R-55, implemented 2026-12-08)

Fixed four-cycle grid with playhead at 0.5W, rank rows from `fold=1` distinct
values or `fold=0` MIDI 10..90, x from `(begin-time)/4`, width from
`duration/4`; active outlined vs inactive filled; alpha `velocity*gain`;
labels from `activeLabel` /`label`/`note`/`s:n`; options `vertical`,
`flipTime`, `flipValues`, `hideInactive`, `colorizeInactive`, `smear`;
punchcard uses post-transformation colour. Route every colour through
`accessibility.highlight()` and glyphs through `accessibility.glyph()`.
Exit: fixture-driven row/column/label assertions and `no_color` / `ascii_only`
variants.

### Stage 2 — Upstream geometry feed

Implemented 2026-12-08 under R-56 / ADR-0035.

**Requires a new ADR and your explicit acceptance before code.** Add the fake
context emitter in the hidden page, call exported painters, emit bounded
`visual_geometry`, validate/normalise in `visuals.mjs`, preserve in
`stream.lua`, route to `animation.lua`. No PNG, no pixels, no new dependency.
Exit: golden shape tests for the six fixtures; deterministic gates unchanged.
If rejected, Stages 3–5 duplicate the upstream formulas locally instead and
the difference is documented as a parity boundary.

### Stage 3 — Pitchwheel and spiral geometry (R-57, implemented 2026-12-08)

Pitchwheel: `root = freqToMidi(36)`, `phase = 0.5 - log2(freq/root) % 1`,
C2 dots, `flake` /`polygon`/`hapcircles`, alpha `velocity*gain`. Spiral:
`radius = 55*t`, `angle = 2πt - π/2`, `inset = 3`, playhead arc, fade
`1 - |begin-time|/2`, `steady` rotation frozen under `reduce_motion`.
Exit: root/edo mapping tests, active-only pitch classes, marker position,
frozen-motion tests.

### Stage 4 — Scope, spectrum, placement, and gate

Implemented 2026-12-08 under R-58.

Scope with `pos=0.5`, `scale=1`, optional trigger alignment; spectrum as
horizontal log-y bars with left shift, sticky colour and bounded history;
missing analyser gives flat line / empty frame. Anchor block visuals at
expression end (sorted by `to`), and replace the filled source highlight with
a 2px outline-style decoration. Update `expected.json` from `status:'target'`
only as each stage is verified; update `doc/strdl.txt`, `USER_MANUAL.md`,
`CHANGELOG.md`, and `docs/archive/plans/INLINE_ANIMATION_PLAN.md` with the
remaining
quantisation. Run `tests/run.sh`, `make test`, helper tests, and
`NO_COLOR=1 make verify`; real hidden-engine checks remain opt-in.

## 5. Ordering and measurement

```
R-54 time base ──> R-55 grid ──> R-56 geometry decision ──> R-57 shapes ──> R-58 gate
```

Measurement before optimisation (ADR-0028): baseline p50/p95/p99 from helper
batch receipt to extmark update, frames dropped at 12/30/60 fps with 64 events,
Lua time to build/clear extmarks for six widgets × 18 lines, and shape/byte
counts if R-56 is accepted. Only then set any budget. Do not change default
fps without evidence.

## 6. Explicit non-goals

Canvas/WebGL pixel fidelity in virtual lines, visible browser windows, network
fetches, new dependencies without approval, unbounded widget height, and
animation that ignores `reduce_motion` or colourscheme/terminal limits.

## 7. Confidence and limits

Verified: all §1 visual specifics from pinned source. Factual: package exports
and AGPL metadata. **[Inference]**: fake-context geometry emission — plausible
from painter code but not executed, hence decision-gated. **[Unknown]**: exact
`getFrequency` edge cases for non-12-EDO symbolic values. Current upstream docs
are inspiration only; screenshots were unavailable in the fetched text.
