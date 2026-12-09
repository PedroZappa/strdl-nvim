# Roadmap — `strdl.nvim`

**Owner:** this document owns outstanding work, its priorities, and its exit
criteria. It is a living document; completed work is archived.

- [`SPEC.md`](../SPEC.md) owns locked decisions and current behavior.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) is the completed WP0–WP13
  record with its historical verification evidence.
- [`TEST_PLAN.md`](TEST_PLAN.md) owns gating policy and CI.
- [`docs/adr/`](adr/) owns accepted architectural decisions.
- [`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md) is the
  complete historical roadmap through 2026-12-09: R-01–R-60, the v1.0.0 gate,
  and the recorded deferrals. Nothing there is reopened by this document.

Do not move roadmap items into the implementation plan or duplicate roadmap
detail in `SPEC.md`. Completed items go to `CHANGELOG.md` and
`docs/TEST_PLAN.md` and, when they change the contract, to an ADR.

## Status and priorities

- `P0`: release blocker. `P1`: high value. `P2`: exploratory / upstream-dependent.
- Status: `Proposed` (default), `In progress`, `Blocked`, or `Done`.
- `- [ ]` means outstanding; `- [x]` means exit criteria are met and evidence
  is recorded.
- `Done` requires recorded validation commands and results; implementation
  alone is not completion.

## Guiding constraints

These come from `SPEC.md` and the ADRs and apply to every item:

- No telemetry; no implicit install/download/build from `setup()` or the test
  gate; tooling provisioning is opt-in via `:StrdlBootstrap` (ADR-0023).
- Hidden/headless runtime by default; audio consent is `false` or `'prompt'`
  plus an explicit per-session grant (ADR-0008, ADR-0012).
- Published artifacts only: `strudel-lsp-server@1.4.0` and
  `tree-sitter-strudel@2.1.1` (ADR-0029); no vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0029).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Outstanding work

### R-65 — Visualization engine foundation

- [ ] **Status:** Accepted for implementation (2026-12-09), Phase 1 in progress.
  Research source: [`VISUALIZATION_INTEGRATION.md`](VISUALIZATION_INTEGRATION.md);
  phased plan: [`VISUALIZATION_ENGINE_PLAN.md`](VISUALIZATION_ENGINE_PLAN.md);
  design: [ADR-0042](adr/0042-layered-visualization-engine.md).
- **Priority:** P1.
- **Problem:** inline draw rendering currently consumes helper images directly;
  there is no backend-independent event model, timeline, coordinate layer, or
  backend contract. `@strudel/draw` visualizers cannot be added reliably until
  that foundation exists.
- **Outcome:** establish the normalized event model, timeline/viewport and
  coordinate calculations, painter/event collection, update scheduling, color
  handling, and a minimal rendering-backend interface. Visual calculations must
  not depend on Neovim windows, image.nvim, or browser APIs.
- **Depends on:** ADR-0042 accepted; reconciliation with ADR-0041; no new
  dependency or implicit install.
- **Exit criteria:**
  - Upstream `@strudel/draw@1.3.0` API, event semantics, browser dependencies,
    and licensing are documented in a verified research deliverable.
  - Normalized events expose begin/end/duration/value/note/freq/velocity/gain/
    color/labels/source ranges/tags and analyser samples where available.
  - Timeline, viewport, and coordinate tests pass without any renderer.
  - A minimal backend contract is exercised by the current image backend and a
    fake backend; no visualizer or graphical rendering is implemented in this item.

### R-66 — Piano roll and punchcard visualizers

- [ ] **Status:** Proposed; blocked by R-65.
- **Priority:** P1.
- **Problem:** the two critical `@strudel/draw` visualizers are not implemented
  on a shared, backend-independent foundation.
- **Outcome:** implement backend-independent piano roll and punchcard
  calculations and rendering through the R-65 backend interface. Preserve the
  upstream distinction: **piano roll visualizes the pattern directly, while
  punchcard accounts for transformations applied after the painter is attached
  and can reuse mini-notation highlighting data**. Avoid duplicate event queries
  by sharing normalized event/source-range data.
- **Depends on:** R-65; verified upstream `pianoroll.mjs` and visual feedback
  documentation; source mapping from `source_map.lua`.
- **Exit criteria:**
  - Note/frequency conversion, pitch/time coordinates, duration, active/inactive
    state, playhead, labels, fold and autorange tests pass independently of
    rendering.
  - Punchcard tests demonstrate post-painter transformation behavior and source
    highlighting data reuse; a regression test distinguishes it from piano roll.
  - Both visualizers render through the backend interface with no new global
    animation state and deterministic cleanup.

### R-67 — Spiral and pitchwheel visualizers

- [ ] **Status:** Proposed; blocked by R-65.
- **Priority:** P2.
- **Outcome:** add backend-independent spiral and pitchwheel geometry, including
  polar/pitch-wheel coordinates, active/inactive states, playhead, EDO/root
  support, and documented terminal approximations.
- **Depends on:** R-65; verified upstream `spiral.mjs` / `pitchwheel.mjs`.

### R-68 — Pattern-driven animation

- [ ] **Status:** Proposed; blocked by R-65 and R-66.
- **Priority:** P2 / experimental.
- **Outcome:** adapt documented `@strudel/draw` animation parameters
  (`x`, `y`, `w`, `h`, `angle`, `r`, `fill`, `smear`) into geometric primitives
  with explicit start/stop cleanup; investigate graphical backends separately.
- **Depends on:** R-65; verified upstream `animate.mjs`.

### R-69 — Audio scope and spectrum

- [ ] **Status:** Proposed; blocked by audio analyser integration.
- **Priority:** P2.
- **Outcome:** define an audio-sample interface and add time-domain and
  frequency-domain visualizations from real analyser data, not pattern events.
- **Depends on:** verified upstream locations for scope/spectrum; audio analyser
  availability.

### R-70 — Editor visualization integration

- [ ] **Status:** Proposed; blocked by R-65/R-66.
- **Priority:** P1.
- **Outcome:** integrate visualizers with the Editor Engine and mini-notation
  source highlighting through `source_map.lua` and editor decorations; define
  presentation surfaces only after ADR-0042 resolves ADR-0041's window ban.
- **Depends on:** ADR-0032, ADR-0042, R-65, R-66.

### R-71 — Advanced rendering backends

- [ ] **Status:** Proposed; exploratory.
- **Priority:** P2.
- **Outcome:** investigate Kitty graphics protocol, Sixel, and optional canvas
  backends behind the R-65 interface, with capability detection and graceful
  fallback; no backend becomes mandatory.
- **Depends on:** R-65; explicit approval for any new dependency or protocol work.

## Deferred and completed work

- Recorded non-goals (R-24–R-33), the v1.0.0 release gate, every completed item
  R-01–R-60 and the completed R-61/R-62/R-63/R-64 records are preserved in
  [`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md). They
  are not reopened here. R-61's phased breakdown remains in
  [`REAL_CANVAS_INLINE_PLAN.md`](REAL_CANVAS_INLINE_PLAN.md), R-62's in
  [`STRUDEL_REFERENCE_PLAN.md`](STRUDEL_REFERENCE_PLAN.md), R-63's in
  [`STRDL_SIDEBAR_PLAN.md`](STRDL_SIDEBAR_PLAN.md), and R-64's in
  [`IMAGE_ONLY_VISUAL_PLAN.md`](IMAGE_ONLY_VISUAL_PLAN.md).
- Unscheduled known limitations — Windows best-effort support, the `vim.ui.img`
  deferral, and advisory-only real-terminal performance data — remain recorded
  in `docs/RELEASE.md`, `docs/TEST_PLAN.md`, and the ADRs. Reopen one only with
  an explicit decision and a new item here.

## How to add an item

1. Give it an ID (`R-NN`, starting after R-71), priority, status, problem,
   outcome, dependencies, and exit criteria, with `- [ ]` on the status line.
2. Link the ADR or test evidence that justifies it; keep detail in the owning
   document instead of duplicating it here.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. On completion, move evidence to `docs/TEST_PLAN.md` or `CHANGELOG.md`, mark
   the item `Done`, and archive it at the next roadmap revision.
