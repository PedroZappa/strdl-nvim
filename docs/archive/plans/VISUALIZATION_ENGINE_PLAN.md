# Visualization engine — phased implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** roadmap items [`R-65`–`R-71`](../../ROADMAP.md); research source
[`VISUALIZATION_INTEGRATION.md`](VISUALIZATION_INTEGRATION.md); design
[ADR-0042](../../adr/0042-layered-visualization-engine.md) (Accepted
2026-12-09).

**Status:** ADR-0042 accepted 2026-12-09. Phase 0 research, the full R-65
renderer-free foundation, R-66 piano roll/punchcard, R-67 spiral/pitchwheel
geometry, R-68 pattern-driven animation, R-69 analyser-driven scope/spectrum,
R-70 editor/source-range integration, and R-71 backend capability investigation
are implemented. No renderer or visual window is implemented in the
visualization core;
presentation is `vim.ui.img` inline frames (ADR-0044). Evidence:
`NO_COLOR=1 make test-layer LAYER=visualization` passed 45 checks across 10
specs,
and `NO_COLOR=1 make check` passed 345 checks across 50 specs.

**Backend boundary:** R-71 added advisory capability detection only. Verified
findings are in [`BACKEND_CAPABILITIES.md`](BACKEND_CAPABILITIES.md). No Kitty
or
Sixel encoder, canvas backend, external command, or dependency was added; a
protocol implementation needs separate explicit approval and an ADR.

**Analyser availability:** the helper already attaches bounded time/frequency
samples to `pattern_events` from `web.getAnalyzerData`, so R-69 needed no new
protocol event or dependency. The spectrum visualizer implements the upstream
`drawFrequencyScope` bar geometry; `drawSpectrum` 's scrolling frame buffer is a
presentation concern and is deliberately not emulated.

**Documented interpretation:** upstream `zoomIn(f)` composes `rescale(f)` with
`.move(d, d)` where `d = (1 - f) / 2`. The published 1.3.0 packages do not
expose
that `.move` helper, so the Lua `zoom_in` applies the equivalent normalized
center offset to the `x` /`y` parameters.

## 0. Reconciliation with the current plugin

Verified current state (2026-12-09):

- ADR-0041 removed all ASCII/native renderers, managed visual windows,
  `visual_geometry` events, and ANSI/ASCII backends. Only inline `vim.ui.img`
  rendering remains (ADR-0044).
- `lua/strdl/visual/native_img.lua` is the sole renderer; `visual/runtime.lua`
  routes `visual_image { path, width, height, source='canvas' }` events to it
  and defers helper stdout callbacks before touching buffers.
- `lua/strdl/visual/widgets.lua` detects graphics call names and option
  literals,
  but only uses them to place PNGs under source lines.
- `runtime-helper/public/index.html` `patternEvents()` already builds a
  normalized-ish event batch from `queryArc(cycle-2, cycle+2)` with
  `onset`, `begin`, `end`, `duration`, `note`, `velocity`, `label`, `color`,
  `gain`, `freq`, `s`, `activeLabel`, `active`, `source_range`, and `tags`, plus
  bounded `analyzer` time/frequency samples. Lua currently ignores this batch
  after the image-only change.
- `lua/strdl/source_map.lua` converts Strudel source offsets to buffer ranges.
  `lua/strdl/editor/decorations.lua` owns extmarks/namespaces.
- Helper `visuals.mjs` still uses `source='native'` as an event pump and
  advertises layouts; these are transport details, not renderers.
- Config is minimal: `visual.enable`, `visual.inline.image_backend`,
  `visual.image.fps`, `visual.image.max_frame_bytes`.

The first implementation milestone is therefore **not a renderer**. It is the
event model, timeline/viewport/coordinate calculations, and backend interface.

## 1. Phase mapping to roadmap items

| Research phase | Roadmap item | Scope |
| --- | --- | --- |
| Phase 0 — upstream research and compatibility audit | R-65 precondition | Verify `@strudel/draw@1.3.0`, core events, codemirror source mapping, scope/spectrum locations, license. |
| Phase 1 — visualization foundation | R-65 | Event model, timeline, viewport, coordinates, colors, scheduler, backend interface, lifecycle. |
| Phase 2 — shared event/drawing infrastructure | R-65 | Bounded event history, lookahead/lookbehind, painter registration, update invalidation, cleanup. |
| Phase 3 — piano roll | R-66 | Musical value extraction, coordinates, duration, active/inactive, playhead, options. |
| Phase 4 — punchcard | R-66 | Painter semantics, post-painter transformations, mini-notation data reuse. |
| Phase 5 — spiral and pitchwheel | R-67 | Polar/pitch geometry and terminal approximations. |
| Phase 6 — pattern animation | R-68 | Geometric primitives from `x/y/w/h/angle/r/fill/smear`. |
| Phase 7 — audio visualizations | R-69 | Scope/spectrum from real analyser data. |
| Phase 8 — editor integration | R-70 | Mini-notation/source highlighting, presentation surfaces, per-buffer config. |
| Phase 9 — advanced backends | R-71 | Kitty/Sixel/canvas exploration behind the interface, never mandatory. |

## 2. Phase 0 — upstream research and compatibility audit

**Phase 0 research is complete (2026-12-09).** Findings were verified against
npm registry metadata, unpkg published files, Codeberg source, and strudel.cc
documentation. No implementation code was written.

### Verified package inventory

- `@strudel/draw` latest is **1.3.0** (published 2026-12-04), license
  **AGPL-3.0-or-later**, runtime dependency `@strudel/core@1.3.0`, dev
  dependency
  `vite ^6.0.11`, 13 files, 97,934 bytes unpacked.
- The repo still vendors 1.2.6; its `dist/index.mjs` has the same 27 named
  exports as 1.3.0. 1.3.0 adds only `print.mjs` / `Pattern.prototype.print`.
- Files: `index.mjs`, `draw.mjs`, `pianoroll.mjs`, `animate.mjs`, `spiral.mjs`,
  `pitchwheel.mjs`, `color.mjs`, `print.mjs`, `dist/index.mjs`, `package.json`,
  `LICENSE`, `README.md`, `vite.config.js`.

### Verified public API

- `draw.mjs`: `getDrawContext`, `cleanupDraw`, `Framer`, `Drawer`,
  `getComputedPropertyValue`, `getTheme`, `setTheme`; prototype methods
  `Pattern.draw`, `Pattern.onPaint`, `Pattern.getPainters`.
- `pianoroll.mjs`: `pianoroll`, `__pianoroll`, `getDrawOptions`,
  `getPunchcardPainter`, `drawPianoroll`; prototype `.pianoroll`, `.punchcard`,
  `.wordfall`.
- `animate.mjs`: `x`, `y`, `w`, `h`, `angle`, `r`, `fill`, `smear`, `rescale`,
  `moveXY`, `zoomIn`; prototype `.animate`.
- `pitchwheel.mjs`: `pitchwheel`; `spiral.mjs` and `print.mjs` have no named
  exports, only prototype methods `.spiral` / `.print`.
- `color.mjs`: `colorMap`, `convertColorToNumber`, `convertHexToNumber`.

### Verified event/drawing semantics

- `Pattern.draw`: returns `this` with no `window`; seeds `memory[id]` from
  `queryArc(t0, t0+lookahead)`, prunes with `isInNearPast`, catches up at most
  100 ms, then calls `fn(memory[id], _t, t, this)` per `requestAnimationFrame`.
- `Drawer`: `phase = scheduler.now() + lookahead`; first frame only records
  `lastFrame`; queries `queryArc(max(lastFrame, phase-1/10), phase)`; filters
  visible haps by `h.whole && h.endClipped >= phase - lookbehind - lookahead`;
  `invalidate()` resets `painters` and queries with `{ painters }`.
- `onPaint` stores painters in `state.controls.painters`; `getPainters()` fills
  an array via `queryArc(0,0,{painters})`.
- `Hap` fields: `whole`, `part`, `value`, `context`; getters `duration`,
  `endClipped`; methods `isActive`, `isInNearPast`, `isInFuture`, `hasOnset`,
  `hasTag`, `isWithinTime`. `context.locations` are absolute character offsets
  from mini-notation; `context.tags` is a string list.
- The local helper hook already emits a close equivalent: `onset`, `begin`,
  `end`, `duration`, `note`, `velocity`, `label`, `color`, `gain`, `freq`, `s`,
  `activeLabel`, `active`, `source_range`, `tags`, plus analyser samples.

### Verified pianoroll vs punchcard distinction

Official docs state: *"pianoroll will render the pattern directly, while
punchcard will also take the transformations into account that occur afterwards
… punchcard is less resource intensive because it uses the same data as used
for the mini notation highlighting."*

Mechanism: `punchcard` is `this.onPaint(getPunchcardPainter(options))`; painters
run against the final pattern's Drawer haps, whose `context.locations` also feed
mini-notation highlighting. `pianoroll` uses `this.draw(...)` at the call site,
so later transformations are outside its queries. INFERENCE (well-supported):
this is why a `.color()` chained after `_punchcard` appears in the visual but
not after `_pianoroll`. This distinction is mandatory in R-66.

### Verified external modules and browser dependencies

- Scope/spectrum are **not** in `@strudel/draw`; they live in
  `@strudel/webaudio` (`scope.mjs`, `spectrum.mjs`) and require real analyser
  data (`getAnalyzerData('time'|'frequency')` from superdough).
- `@strudel/codemirror` maps `hap.context.locations` to `Decoration.mark`
  ranges; it does not re-derive source ranges. Forwarding `source_range` is
  sufficient for strdl-nvim.
- Browser-only APIs to replace: `window.devicePixelRatio`, `innerWidth/Height`,
  resize listener, `requestAnimationFrame`, DOM canvas creation/styles,
  Canvas2D (`fillRect`, `strokeRect`, `ellipse`, `fillText`, `getImageData`, …),
  `getComputedStyle`, and Web Audio analyser APIs. `colorMap` is pure JS and
  portable.
- Licensing: all inspected upstream packages are AGPL-3.0-or-later with
  Strudel contributor notices. Reimplementation is preferred; any copied code
  must preserve notices and provenance. No conflict with this AGPLv3 project.

Exit: Phase 0 completed with these verified facts; no code changes.

## 3. Phase 1/2 — foundation and shared infrastructure (R-65)

Build, in this order:

1. `visualization/core/events.lua` — normalized event fields, bounds, and
   conversion from helper `pattern_events` batches. Keep helper payloads
   additive and deterministic; no browser objects.
2. `visualization/core/timeline.lua` — scheduler time, cycle/phase, lookbehind
   and lookahead windows, active-event calculation.
3. `visualization/core/viewport.lua` and `coordinates.lua` — visible cycle
   range, value range, MIDI/pitch mapping, horizontal/vertical transforms.
4. `visualization/core/colors.lua` — upstream color formats mapped to Neovim
   highlights; terminal fallback; no true-color assumption.
5. `visualization/core/scheduler.lua` — update loop with explicit start/stop,
   duplicate prevention, fast-event guards, deterministic cleanup.
6. `visualization/backends/interface.lua` — minimal drawing operations derived
   from piano roll/punchcard needs (frame begin/clear/end, rect, line, text,
   color/opacity, resize, cleanup). No large graphics framework.
7. Adapter from the existing `inline_image.lua` backend to the interface, or a
   thin compatibility wrapper; real frame rendering remains image.nvim-only
   until a different backend is explicitly approved.

Acceptance: core tests run without any renderer, backend tests use a fake, and
no visualizer/window/image code is required. This deliberately precedes any
graphical rendering.

## 4. Phase 3/4 — piano roll and punchcard (R-66)

### Piano roll

- Extract `note`, `n`, `freq`, `s`, velocity, gain, color, duration, begin,
  clipped end, and non-pitched values into normalized events.
- Implement `noteToMidi` /`freqToMidi` equivalents as pure calculations.
- Time/pitch coordinates, fold, min/max MIDI, autorange, duration spans,
  active/inactive states, playhead, labels, horizontal/vertical options.
- Render through the R-65 backend interface; tests validate calculations
  independently of any backend.

### Punchcard — required distinction

Preserve documented upstream behavior:

- Piano roll visualizes the pattern directly.
- Punchcard uses `getPunchcardPainter` and `Pattern.prototype.punchcard` via
  `onPaint`; it **accounts for transformations applied after the painter is
  attached**.
- It can reuse the same data as mini-notation highlighting, avoiding duplicate
  event queries.
- It must not be implemented as a mere alias of piano roll.

Acceptance: regression tests compare a transformed pattern through both
visualizers and prove that punchcard reflects the post-painter transformation
while piano roll does not. Source-range data flows through `source_map.lua`.

## 5. Later phases

- R-67: spiral and pitchwheel geometry from verified upstream modules; terminal
  representation is an approximation unless a graphics backend is approved.
- R-68: pattern animation primitives and explicit cancellation.
- R-69: scope/spectrum only from analyser samples, gated on audio integration.
- R-70: editor decorations/mini-notation highlighting via the Editor Engine;
  any window/panel presentation needs an explicit decision because ADR-0041
  removed visual windows.
- R-71: optional advanced backends with capability detection and no mandatory
  dependency.

## 6. Testing and validation policy

- Unit tests for conversions, coordinates, event activity, viewport math,
  color mapping, and geometry with no renderer.
- Integration tests for helper event ingestion, scheduler time, painter
  lifecycle, cleanup on stop/disconnect, and multiple visualizers sharing data.
- Deterministic gates remain local; real browser/network checks stay opt-in.
- Measure update latency and rendering cost before optimizing; no invented
  thresholds.
- Every bug fix adds a failing regression test first.

## 7. Licensing and provenance

`@strudel/draw` is AGPL-3.0-or-later, compatible with this AGPL-3.0 project, but
compatibility is not permission to copy source blindly. Prefer behavior
compatibility and clean-room Lua implementations; preserve any reused notice
and record provenance. Keep upstream attribution separate from API
compatibility.

## 8. Decision and approval gate

ADR-0042 must be accepted before R-65 Phase 1 implementation. Acceptance must
explicitly confirm that ADR-0041's image-only rule is superseded for this
initiative while its rejection of default ASCII fallback remains in force.
