# Roadmap — `strdl.nvim`

**Owner:** this document owns outstanding work, its priorities, and its exit
criteria. It is a living document; completed work is archived.

- [`SPEC.md`](../SPEC.md) owns locked decisions and current behavior.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) is the completed WP0–WP13
  record with its historical verification evidence.
- [`TEST_PLAN.md`](TEST_PLAN.md) owns gating policy and CI.
- [`docs/VERSIONING.md`](VERSIONING.md) owns the semver policy, planned release
  grouping, and the `dev` / `main` branch flow.
- [`docs/adr/`](adr/) owns accepted architectural decisions.
- [`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md) is the
  historical roadmap through 2026-12-09: R-01–R-60, the v1.0.0 gate, and the
  recorded deferrals.
- [`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md) holds
  the completed, superseded and released records from the v1.0.0 readiness
  cycle; [`ROADMAP-2026-12-18.md`](archive/ROADMAP-2026-12-18.md) and
  [`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md),
  [`ROADMAP-2026-12-20.md`](archive/ROADMAP-2026-12-20.md) and
  [`ROADMAP-2026-12-21.md`](archive/ROADMAP-2026-12-21.md) hold records closed
  later in post-v1.0.0 work, including R-115. Nothing in any archive is
  reopened by this document.

Do not move roadmap items into the implementation plan or duplicate roadmap
detail in `SPEC.md`. Completed items go to `CHANGELOG.md` and
`docs/TEST_PLAN.md` and, when they change the contract, to an ADR.

## Status and priorities

- `P0`: release blocker. `P1`: high value. `P2`: exploratory /
  upstream-dependent.
- Status: `Proposed` (default), `In progress`, `Blocked`, or `Done`.
- `- [ ]` means outstanding; `- [x]` means exit criteria are met and evidence
  is recorded.
- `Done` requires recorded validation commands and results; implementation
  alone is not completion.
- Each open item lists the remaining steps as sub-items tagged **Agent**
  (deterministic code, tests, docs, or commands) or **Operator** (a human at
  the terminal, a human verdict, or an explicit approval). An item's box is
  ticked only when its sub-items are met and their evidence is recorded.

## Guiding constraints

These come from `SPEC.md` and the ADRs and apply to every item:

- No telemetry; no implicit install/download/build from `setup()` or the test
  gate; tooling provisioning is opt-in via `:StrdlBootstrap` (ADR-0023).
- Hidden/headless runtime by default; audio consent is `false` or `'prompt'`
  plus an explicit per-session grant (ADR-0008, ADR-0012).
- Published artifacts only: `strudel-lsp-server@1.7.0` and
  `tree-sitter-strudel@2.2.1` (ADR-0067); no vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0049).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Deferred work

These items are explicitly out of scope until an operator reopens them. Their
problem, outcome, dependencies and exit criteria stay with the item so a future
decision can pick them up without rediscovery.

### Explicitly deferred

These remain out of scope and require an explicit decision to reopen:

- Visible browser-attach/CDP provider — superseded by the hidden engine
  ([ADR-0008](adr/0008-hidden-headless-engine.md), non-goal R-24).
- Neo-tree sidebar source — deferred by ADR-0040; needs its own ADR.
- Post-v1 LSP pull diagnostics and semantic-token delta negotiation —
  [ADR-0007](adr/0007-published-lsp-v1-contract.md), ADR-0029.
- Alternate terminal backends (Kitty/Sixel/canvas) and text fallbacks —
  [ADR-0041](adr/0041-image-only-inline-visuals.md), archived R-71. The
  renderer-free core from ADR-0042 has no presentation adapter.
- Vendoring Strudel samples — network sample maps are accepted under
  [ADR-0031](adr/0031-network-sample-maps.md); `strudel-atlas` is
  AGPL-3.0-or-later but remains unvendored
  ([ADR-0025](adr/0025-license-and-provenance-audit.md)).

## Post-v1.0.0 work

These are planned improvements, not release blockers. They do not gate
`v1.0.0` and require an explicit decision to pull forward into the readiness
work above.

### Active items

Items below were identified in the 2026-12-22 documentation, feature-gap and
performance audits and are **not solved in this cycle**. They are steps for the
next minor release unless marked P2/P3 exploratory; none is a current-release
blocker.

#### R-116 — Completion-on-typing without a third-party engine

- [ ] **Status:** Proposed (P1, next minor release).
- **Problem:** Completion uses Neovim's omnifunc (`<C-x><C-o>`) and the server's
  single `.` trigger; completion-on-typing requires the user to install
  `nvim-cmp`/`blink` themselves (`USER_MANUAL.md` §5.2).
- **Outcome:** A first-time user gets responsive completion without extra
  plugins, or a documented, health-validated one-line setup for a completion
  engine without adding a mandatory dependency.
- **Depends on:** `strudel-lsp-server@1.7.0` v1 contract (ADR-0007); health
  conflict detection; no new dependency without explicit approval.
- **Exit criteria:** deterministic spec for the chosen path, health guidance,
  README/help/manual updates, and recorded validation commands.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md) §5.2,
  `lua/strdl/lsp.lua`.
- Remaining sub-items:
  - [ ] **Operator** — Decide between a built-in fuzzy completion adapter and
        documented third-party engine setup.
  - [ ] **Agent** — Implement the approved path, add tests and update docs.

#### R-117 — Local suppression of LSP diagnostic false positives

- [ ] **Status:** Proposed (P1, next minor release).
- **Problem:** `strudel-lsp-server@1.7.0` emits `unknown-global` /
  `unknown-pattern-method` hints on valid code (`setcps`, `S` inside `K(...)`,
  plugin-only `_animate`), and `syntax-error` warnings on known grammar gaps;
  evaluation may refuse those forms with `require_parse_ok = true`.
- **Outcome:** Diagnostic display clearly distinguishes upstream catalog noise
  from real errors, and valid Strudel forms are not silently refused, without
  weakening structural safety (ADR-0023, SPEC §9.5).
- **Depends on:** upstream issues `PedroZappa/strudel-lsp-server#3` and
  `PedroZappa/tree-sitter-strdl#7`; ADR if local diagnostic filtering is added.
- **Exit criteria:** deterministic specs for the filter/tolerance rules,
  regression tests for safety refusals, and updated `USER_MANUAL.md` §5.1.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md) §5.1, §13;
  `lua/strdl/lsp.lua`, `lua/strdl/eval.lua`.

#### R-118 — First-set onboarding and health wording consistency

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** `:checkhealth strdl` still prints "no text fallback and no visual
  windows" although ADR-0060 adds an opt-in Hydra background; the dashboard and
  in-editor cheatsheet do not surface a compact first-set checklist with the
  consent and visual prerequisites.
- **Outcome:** Health, dashboard and tutorial agree on visual presentation and
  guide a new user from install to first audible set and first inline frame.
- **Depends on:** ADR-0060, ADR-0044; existing `:StrdlTutorial` and dashboard
  specs.
- **Exit criteria:** health wording updated, compact first-set guidance in the
  dashboard or tutorial with description assertions in `tests/ux/`, and no
  contradictions with `README.md` or `USER_MANUAL.md`.
- **Evidence/owner:** `lua/strdl/health.lua`, `lua/strdl/dashboard.lua`,
  `lua/strdl/tutorial.lua`, `tests/ux/onboarding_spec.lua`.

#### R-119 — Visual accessibility and terminal fallback decision

- [ ] **Status:** Proposed (P2, exploratory; requires operator decision).
- **Problem:** Visuals require Neovim 0.13+ `vim.ui.img` and a Kitty-protocol
  terminal; 0.11/0.12 and non-Kitty users get one notice and no visual.
- **Outcome:** An explicit decision either confirming this as a permanent
  non-goal with clearer upfront guidance, or approving an opt-in text/ASCII
  fallback or alternate graphics protocol via a new ADR.
- **Depends on:** ADR-0041, ADR-0044, ADR-0042; dependency policy
  (AGENTS.md §6).
- **Exit criteria:** operator decision recorded in a new ADR or `SPEC.md`,
  deterministic tests for whichever behavior is approved, and updated
  requirements in README/help/manual.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md) §8.2,
  [`SPEC.md`](../SPEC.md) §2.

#### R-120 — Additional export formats and local preview

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** Only WAV, PNG and JSONL exports exist; SPEC F-31 notes GIF as a
  future format, and exported frames/audio cannot be previewed in Neovim.
- **Outcome:** Bounded, explicit opt-in GIF/video export and/or local preview
  of exported PNG/WAV while preserving the export gates and no implicit writes.
- **Depends on:** `runtime.io.export` gates, helper frame bounds, licensing of
  any encoder dependency (AGENTS.md §6, §8).
- **Exit criteria:** ADR if a new dependency is needed, deterministic gate and
  opt-in real export checks, and updated `USER_MANUAL.md` §10 and
  `doc/strdl.txt`.
- **Evidence/owner:** [`SPEC.md`](../SPEC.md) F-31,
  [`USER_MANUAL.md`](USER_MANUAL.md) §10, `runtime-helper/`.

#### R-121 — External audio / MIDI / OSC input

- [ ] **Status:** Proposed (P2, upstream-dependent).
- **Problem:** OSC and WebMIDI are output-only; `audioin()` reads the Strudel
  effects chain or calls `getUserMedia()` with fixed constraints, and the
  hidden Chromium has no media permission (`USER_MANUAL.md` §10.3, §10.5).
- **Outcome:** If upstream provides a safe send/receive surface, opt-in input
  bridges with explicit consent and privacy boundaries; otherwise a confirmed
  documented limitation.
- **Depends on:** upstream Strudel capability; ADR-0019; consent model
  (ADR-0008, ADR-0012).
- **Exit criteria:** ADR for any new input surface, deterministic consent and
  redaction specs, opt-in real-device check, and updated manual/help text.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md) §10.3–10.5,
  [`SPEC.md`](../SPEC.md) F-32.

#### R-122 — Multi-session usability, persistence and shared clock

- [ ] **Status:** Proposed (P2, exploratory).
- **Problem:** `strdl.sessions()` is experimental, `session.persist` defaults
  to `false`, and shared-clock / multi-instance sync (SPEC F-36) is deferred.
- **Outcome:** Clear session ownership and opt-in persistence, plus a decided
  path for multi-buffer ensembles without browser-profile state.
- **Depends on:** ADR for session ownership and shared clock; `SPEC.md` F-20,
  F-35, F-36; ADR-0037.
- **Exit criteria:** operator decision, deterministic session specs and
  updated `SPEC.md` / `USER_MANUAL.md`.
- **Evidence/owner:** [`SPEC.md`](../SPEC.md) F-20, F-35, F-36,
  [`docs/adr/0037-shared-clock-and-sync-groups.md`](adr/0037-shared-clock-and-sync-groups.md).

#### R-123 — Remaining scale hot paths

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** `make perf-scale` still shows `widgets.text_detect` at ~4.5 ms
  for 57 KB and ~29 ms for 6780 lines, a synchronous `git status` subprocess
  (~3.7 ms here) per patterns refresh, `eval.lua` full-buffer read for
  `fragment_context = 'none'`, and `source_map.note_eval` O(L×N) line search.
  `_animate` full-screen `toDataURL` cost is an unmeasured hypothesis.
- **Outcome:** Measurable reduction in those tail latencies without changing
  widget-key matching or safety semantics.
- **Depends on:** `tests/advisory/scale.lua`, `tests/advisory/scale-node.mjs`,
  `make visual-engine-baseline`; deterministic visual and sidebar specs.
- **Exit criteria:** before/after median and p95 recorded in `TEST_PLAN.md`,
  no deterministic spec weakened, and `NO_COLOR=1 make verify` green.
- **Evidence/owner:** [`TEST_PLAN.md`](TEST_PLAN.md) scale benchmarks,
  `lua/strdl/visual/widgets.lua`, `lua/strdl/sidebar.lua`, `lua/strdl/eval.lua`.

#### R-124 — Network sample map transparency and offline option

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** Sample patterns such as `s("bd")` load maps from
  `raw.githubusercontent.com` at runtime, which conflicts with the "local-first"
  first impression even though no composition text or telemetry is sent.
- **Outcome:** First-time users see an explicit, non-modal notice or opt-in
  before the first network map fetch, and the docs state the network boundary
  prominently; an offline sample option is evaluated if feasible.
- **Depends on:** ADR-0031 (network sample maps accepted), ADR-0008 (hidden
  runtime), no sample vendoring without approval (AGENTS.md §6, §8).
- **Exit criteria:** deterministic consent/notice spec, opt-in real-engine
  check, and updated README/help/manual wording.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md) §13, README
  Troubleshooting, `runtime-helper/public/index.html`.

#### R-125 — Documentation surface consolidation

- [ ] **Status:** Proposed (P3, next minor release).
- **Problem:** 17 historical plans and 16 opt-in manuals still sit alongside
  the eight current docs in `docs/`; they are now indexed and bannered by
  [`docs/README.md`](docs/README.md), but physical separation and a drift check
  for the single release-status owner remain.
- **Outcome:** Historical plans live under `docs/archive/plans/`, current docs
  are immediately distinguishable at `docs/` root, and a deterministic spec
  checks that README/VERSIONING/help do not contradict `RELEASE.md`.
- **Depends on:** `AGENTS.md` §2 ownership table,
  `tests/ux/surface_docs_spec.lua`.
- **Exit criteria:** links and Makefile/docs references updated, drift check
  green in `NO_COLOR=1 make verify`, and `docs/README.md` kept current.
- **Evidence/owner:** [`docs/README.md`](docs/README.md),
  `tests/ux/surface_docs_spec.lua`.


## Completed records

All completed, superseded and released items from the v1.0.0 readiness cycle
(including R-75 and R-102, archived here on 2026-12-18) and the v1.1.0
installer release are preserved in
[`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md).
Earlier records (R-01–R-60) are in
[`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md).
Post-v1.0.0 records closed on 2026-12-18, including R-103, are in
[`docs/archive/ROADMAP-2026-12-18.md`](archive/ROADMAP-2026-12-18.md); R-79,
R-94, R-97, R-99, R-100, R-101, R-106, R-111 and R-114, closed on
2026-12-19, are in
[`docs/archive/ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md); R-96,
closed on 2026-12-20, is in
[`docs/archive/ROADMAP-2026-12-20.md`](archive/ROADMAP-2026-12-20.md); R-95,
R-108, R-109, R-110, R-112 and R-113, closed on 2026-12-21, are in
[`docs/archive/ROADMAP-2026-12-21.md`](archive/ROADMAP-2026-12-21.md);
R-91, closed by operator decision on 2026-12-22, is in
[`docs/archive/ROADMAP-2026-12-22.md`](archive/ROADMAP-2026-12-22.md).
Nothing in any archive is reopened by this document.

## How to add an item

1. Give it an ID (`R-NN`, after the highest ID in this file or its archives),
   priority, status, problem,
   outcome, dependencies, and exit criteria, with `- [ ]` on the status line.
2. Link the ADR or test evidence that justifies it; keep detail in the owning
   document instead of duplicating it here.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. On completion, move evidence to `docs/TEST_PLAN.md` or `CHANGELOG.md`, mark
   the item `Done`, then move its full record to the current dated archive and
   remove it from this document.
