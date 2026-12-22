# R-64 — image-only inline visuals: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** R-64 in
[`ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md);
design authority
[ADR-0041](../../adr/0041-image-only-inline-visuals.md). **Completed
2026-12-09:**
all phases passed their exit criteria; evidence is in
[`TEST_PLAN.md`](../../TEST_PLAN.md) and the archived roadmap record in
[`archive/ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md).

**Historical goal (R-64, pre-ADR-0044):** remove all text/ASCII pattern
rendering and all managed visual windows; keep only inline canvas PNG visuals.
The original `image.nvim` renderer was superseded by `vim.ui.img` (ADR-0044).
If the renderer cannot render, show one notice and render no visual at all;
audio remains unaffected.

## Mapping to the roadmap

| Item | Role | State |
| --- | --- | --- |
| R-64 | Owns this work; phases below refine it | Done (2026-12-09; renderer superseded by ADR-0044) |
| ADR-0041 | Design authority and approval gate | Accepted (renderer superseded by ADR-0044) |
| ADR-0012, ADR-0023 | Audio consent and no implicit install | Unchanged |
| ADR-0009/0010/0033/0034/0035/0036/0038 | Superseded visual decisions | Preserved |
| R-39–R-63 | Completed inline/reference/sidebar work | Not reopened |

## Phase 0 — Approval

1. Accept ADR-0041 and the deletion scope (all ASCII renderers and all managed
   visual windows).
2. Confirm that the `native` helper source is kept only as an event pump.

**Exit:** ADR accepted; no code changed.

## Phase 1 — Helper: real canvas only

**Files:** `runtime-helper/public/index.html`, `events.mjs`, `visuals.mjs`,
`geometry.mjs` (delete), tests under `tests/helper/`.

1. Remove `geometryContext()`, `geometryToPng()`, `emitGeometry()`, and the
   `__strdlEmitGeometry` binding. Delete `geometry.mjs`.
2. In the pattern hook, call each pinned painter directly on a real offscreen
   canvas via `widgetCanvasFrame()` and emit `visual_image` with
   `source='canvas'`.
   Cover `_pianoroll`, `_punchcard`, `_pitchwheel`, `_spiral`, `_scope`,
   `_spectrum`, and `_animate`.
3. Keep `patternEvents()` and the `native` stream as the polling transport that
   drives image emission; stop building text batches that are only used by
   ASCII renderers.
4. Keep the bounded temp-PNG writer and `visual_image` validation unchanged.

**Exit:** no `visual_geometry` events; helper tests assert real-canvas PNG paths
and bounds only.

## Phase 2 — Lua: image-only runtime

**Files:**
`lua/strdl/visual/{runtime,visual,config,init,commands,api,health}.lua`;
delete `native.lua`, `animation.lua`, `inline.lua`, `summary.lua`,
`accessibility.lua`, `backend.lua`, `state.lua`, `stream.lua`, `views.lua`,
`image.lua`, `focus.lua`, `snapshot.lua` as their callers disappear.

1. `visual/runtime.lua`: remove `animate`, `animator`, geometry state, source
   decorations, clock text, and `pattern_events` text handling. Keep widget-row
   descriptors from `widgets.detect` and `visual_image` → `inline_image.render`.
2. On missing/unsupported image backend or failed render: clear any image for
   that widget, emit one structured notice per session, and render nothing. Do
   not create extmarks or fall back to text.
3. `visual.lua`: keep `setup` and `StrdlEvalPost` only to register widget rows
   and ensure the event pump. Remove `show`, `tick`, native branches, summary,
   snapshot, visibility windows, and all managed-window cleanup.
4. `commands.lua` /`api.lua`: keep `:StrdlVisual*` as compatibility no-ops that
   print the image-only guidance; no UI is opened.
5. `config.lua`: remove `visual.sources`, `default_source`, `layout`,
   `eval_inline` rendering semantics, `visual.native.*`,
   `visual.inline.max_lines`,
   `show_header`, `visual.image.backend`, and ASCII/accessibility glyph flags.
   Keep `visual.enable`, `visual.inline.image_backend`, `visual.image.fps`, and
   `visual.image.max_frame_bytes`. Keep `editor.runtime_visual` as the
   image-only
   inline switch, documented as such.
6. `health.lua`: report image.nvim availability and one clear notice when
   unusable; stop reporting `ansi` /`ascii` as visual backends.

**Exit:** no code path writes pattern text extmarks or opens a visual window;
disabled/unavailable image backend produces zero visual output.

## Phase 3 — Tests

1. Delete ASCII/native test files and assertions (`native_spec`,
   `animation_spec`, `inline_spec`, `inline_default_spec`, `accessibility_spec`,
   `inline_contract_spec`, geometry tests, backend fallback tests).
2. Rewrite `tests/visual/runtime_spec.lua` and `inline_image_spec.lua` around:
   successful pixel render, no extmarks, failed render → no visual + notice,
   and per-widget cleanup.
3. Keep and update helper image tests and the opt-in real inline check.

**Exit:** deterministic gate is image-only; no test expects text pattern output.

## Phase 4 — Documentation

Update `SPEC.md`, `docs/PLUGIN_SKELETON.md`, `docs/TEST_PLAN.md`,
`doc/strdl.txt`,
`README.md`, `docs/USER_MANUAL.md`, `docs/COMMANDS.md`, `CHANGELOG.md`, and the
roadmap. Add ADR-0041 to the ADR index. Preserve historical records and archive.

## Phase 5 — Verification and closure

- `NO_COLOR=1 make check`, `NO_COLOR=1 make verify`, helper runner.
- `make real-engine-inline` must still produce real canvas images including
  `_animate`.
- Confirm zero ASCII extmarks in an instrumented eval and a single notice when
  image.nvim is unavailable.
- Only then mark R-64 Done with recorded evidence and archive it.

## Risks and unresolved points

- The `native` stream name stays in `strdl/1` for compatibility despite no
  native renderer; renaming it later needs a protocol decision.
- Removing `visual_geometry` is a breaking change for any third-party consumer
  of this plugin's events; ADR-0041 records that consequence.
- Without terminal-protocol probing, "unsupported" is detected only by module
  availability and failed render calls; the notice must say so plainly.
- Large test/doc deletions must not remove audio consent, export, or reference
  data behavior.
