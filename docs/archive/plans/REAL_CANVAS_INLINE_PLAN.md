# R-61 — real-canvas inline frames: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** R-61 in
[`ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md);
design authority
[ADR-0038](../../adr/0038-real-canvas-inline-frames.md). Accepted for
development on
2026-12-09. Phases are sequential: do not start a phase until the previous
phase's exit criteria are verified and recorded.

**Completed 2026-12-09:** all phases passed their exit criteria; verification
commands and results are in [`TEST_PLAN.md`](../../TEST_PLAN.md), and the
archived
roadmap record is in
[`archive/ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md).

**Historical (pre-ADR-0044):** the `image.nvim` references below describe the
R-61 design at the time; the current renderer is `vim.ui.img`.

**Non-goals:** no visible browser, no new dependency, no pixel bytes in
`strdl/1`, no change to the native-text default, no `vim.ui.img` /Kitty backend
(ADR-0036 deferral), and no change to the managed `draw` window path.

## Mapping to the roadmap

| Item | Role in R-61 | State |
| --- | --- | --- |
| R-61 | Owns this work; all phases below refine it | Accepted for development |
| ADR-0038 | Design authority (offscreen real canvas, `_animate`, bounds) | Accepted |
| ADR-0013 | Additive `strdl/1` events, no version bump | Accepted dependency |
| ADR-0033, ADR-0035, ADR-0036, ADR-0037 | Native baseline, geometry feed, `image.nvim` backend, shared clock | Accepted dependencies |
| R-40 | Additive pattern-event fields (time, color, tags) | Done; reused, not reopened |
| R-41 | Widget and option detection from source | Done; extended in Phase 3 |
| R-51, R-54 | Scheduler time base and phase | Done; reused for frame timing |
| R-56–R-58 | Pinned painters reached through hidden page | Done; reused in Phase 1 |
| R-59 | Opt-in `image.nvim` inline backend | Done; reused in Phase 2 |
| R-24/R-25, R-43/R-34, Scyllium deferral | Explicit non-goals / deferrals | Not reopened |

## Phase 0 — Record the gate

1. Mark ADR-0038 accepted and remove R-61's ADR-approval blocker; link this
   plan.

**Exit:** status records updated; no implementation code written.

## Phase 1 — Helper: real offscreen canvas frames

**Files:** `runtime-helper/public/index.html`, `runtime-helper/events.mjs`,
`runtime-helper/geometry.mjs` if a new bound is needed.

1. Add a `widgetCanvas(width, height, paint)` helper: a hidden canvas with a
   real `getContext('2d')`, sized to the pinned widget dimensions; invoke the
   painter; return `canvas.toDataURL('image/png')`. Do not capture Strudel's
   shared DOM canvas (`captureFrame()` remains untouched).
2. In `emitGeometry`, keep the ADR-0035 `visual_geometry` emission unchanged and
   add a parallel real-canvas emission through the existing
   `__strdlEmitInlineImage` binding. Emit additively for all widgets; Lua, not
   the helper, decides whether pixels are used (ADR-0036 precedent).
3. Additive `visual_image` fields: `width`, `height`, `source = 'canvas'`. Keep
   the envelope path-only — no base64/pixel bytes in `strdl/1`, no version bump.
4. Bound dimensions, PNG bytes, frames per second, and widget count; overwrite
   one temp PNG per widget instead of accumulating files.

**Exit:** `tests/helper/{events,geometry,visual}.test.mjs` pass, including caps
and older-event tolerance; geometry output is byte-for-byte unaffected; no
protocol change.

## Phase 2 — Lua: route images at event dimensions

**Files:** `lua/strdl/visual/runtime.lua`, `lua/strdl/visual/inline_image.lua`.
No new config keys: reuse `visual.inline.image_backend` and `visual.image.fps`.

1. `render_image` reads additive `width` /`height`/`source` and passes them to
   `inline_image.render`, with aspect handling and the existing caps.
2. Keep `image.nvim api.from_file(..., { inline = true })` bound to the source
   buffer/window; clear and replace per buffer; no buffer-line mutation.
3. Preserve native text as the fallback when the backend or image is absent;
   honor `reduce_motion` and `no_color`; clear on eval/stop/disconnect/
   `VimLeavePre`.

**Exit:** `tests/visual/{runtime,inline_image}_spec.lua` pass; opt-in backend
required; `NO_COLOR=1 make check` stays green.

## Phase 3 — `_animate` widget

**Files:** `lua/strdl/visual/widgets.lua`, `lua/strdl/visual/animation.lua`,
`runtime-helper/public/index.html`. No new entry in `views.lua` — this is
inline-only, not a managed draw view.

1. Add `_animate` to `M.GRAPHIC_METHODS`; extend detection to accept an
   option-only call (no quoted pattern) while still producing a descriptor with
   label, options (notably `smear`), and `source_range`.
2. In the hidden page, scope `document.querySelector('#test-canvas')` and
   `requestAnimationFrame` /`cancelAnimationFrame` while invoking the pinned
   `Pattern.animate`. Capture its frame callback instead of scheduling it; use
   a dedicated hidden canvas; drive the callback at `visual.image.fps` with
   `t = Math.round(time * 1000)` from the R-54 scheduler time so
   `slow(1000).queryArc(t, t)` advances with the audible pattern; preserve
   smear by reusing the canvas; restore all globals afterwards. Never touch
   playback state or the shared Strudel canvas.
3. Add a bounded native `_animate` frame in `animation.lua` derived from
   `x` /`y`/`w`/`h`/`angle`/`fill` event fields so the no-backend and
   `reduce_motion` paths still render something; do not claim pixel fidelity.
4. Clear the canvas and image on eval, stop, disconnect, and `VimLeavePre`.

**Exit:** `tests/visual/{widgets,animation,runtime}_spec.lua` and helper event
tests pass; no playback mutation; reduced motion freezes the sweep; the shim
behaviour is verified against the pinned `@strudel/draw@1.2.6` bundle before
any parity claim.

## Phase 4 — Contract and documentation

**Files:** `SPEC.md`, `docs/PLUGIN_SKELETON.md`, `doc/strdl.txt`,
`docs/TEST_PLAN.md`, `CHANGELOG.md`, `docs/ROADMAP.md`.

1. Document `_animate`, the `source = 'canvas'` marker, additive dimensions,
   the opt-in gate, and the native fallback; state that pixels are never sent
   over `strdl/1`.
2. Record verification commands and results; leave R-61 unchecked until all
   exit criteria are met.

**Exit:** `tests/unit/release_spec.lua` docs checks pass; no current-state
document claims unimplemented parity.

## Phase 5 — Verification and closure

1. Deterministic: `NO_COLOR=1 make check`, helper runner
   (`tests/helper/run.mjs`).
2. Opt-in only: `make real-engine-inline` /
   `STRDL_REAL_ENGINE=1 node tests/integration/real_inline.mjs` against local
   hidden Chromium and vendored assets; record the result in
   `docs/TEST_PLAN.md`. Never add it to `check` /`verify`/CI.
3. Advisory: `make perf-advisory` before changing any fps or budget; keep
   budgets advisory (ADR-0028, ADR-0035).
4. Preserve vendored AGPL notices; no source copied into Lua.

**Exit:** all commands recorded with results; only then mark R-61 `- [x]` /
Done with evidence and archive it at the next roadmap revision.

## Risks and unresolved points

- The upstream `animate` shim is inferred from the minified pinned bundle;
  Phase 3 must verify it, not assume it.
- `clientWidth` is zero for a detached canvas; the hidden canvas needs explicit
  CSS width/height or a hidden DOM placement before calling upstream.
- `window.frame` is a global in upstream; the shim must restore it so sessions
  do not interfere.
- Multiple widgets write temp PNGs by name; per-session/per-widget naming must
  avoid collisions and unbounded files.
