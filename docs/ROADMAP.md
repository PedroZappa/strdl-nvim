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


#### R-126 — Chromium launch escape-hatch and CDP port policy

- [ ] **Status:** Proposed (P2, next minor release; operator/ADR decision).
- **Problem:** `runtime-helper/browser.mjs:297-308` forwards operator
  `launch_args`, `url` and `chromium` verbatim, so
  `--remote-debugging-port=9222` opens a local CDP TCP listener and `url` can
  load an external page with the `window.strudelMirror` bridge attached.
  `runtime.engine.cdp_port` is inert, implying control that does not exist.
- **Outcome:** A documented policy plus enforcement: reject or strip dangerous
  Chromium flags and non-loopback `url` hosts, and either wire `cdp_port`
  explicitly to loopback-only opt-in or remove the field.
- **Depends on:** ADR-0008 (hidden headless engine), ADR-0026; project
  `.strdl/config.json` already cannot set these keys
  (`lua/strdl/workspace.lua`).
- **Exit criteria:** helper spec proving default launch opens no TCP debugging
  port and dangerous flags are refused, plus updated `USER_MANUAL.md` §11.
- **Evidence/owner:** `runtime-helper/browser.mjs`, `runtime-helper/index.mjs`,
  `lua/strdl/config.lua`, `docs/adr/0008-hidden-headless-engine.md`.

#### R-127 — Bound log and stdio line buffers

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** `lua/strdl/runtime/headless.lua:80-95` accumulates helper stdout
  without a cap and `runtime-helper/index.mjs:1692` uses `readline` with no
  line-length limit, allowing local memory growth from oversized log lines.
- **Outcome:** Per-line and accumulator caps with a structured warning and safe
  reset, matching the plugin's other bounded queues.
- **Depends on:** `lua/strdl/log.lua` redaction, `runtime-helper/metrics.mjs`.
- **Exit criteria:** helper and Lua tests with oversized lines/messages, no
  unbounded buffering, and `NO_COLOR=1 make verify` green.
- **Evidence/owner:** `lua/strdl/runtime/headless.lua`,
  `runtime-helper/index.mjs`, `runtime-helper/events.mjs`.

#### R-128 — Health report redaction and security-doc reconciliation

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** `lua/strdl/health.lua:385` includes raw `eval_error.message`
  (which may contain user JS error text) in `health_report()` JSON without
  `strdl.log` redaction. ADR-0026 says "no CDN fetch" while ADR-0031 accepts
  seven GitHub sample-map fetches; ADR-0008 says "ephemeral CDP port" while
  the implementation uses Playwright pipe transport.
- **Outcome:** Redact or explicitly classify `runtime.last_error` in exported
  health reports, amend ADR-0026 and ADR-0008 wording to match implementation,
  and document what `strdl.health_report()` may contain.
- **Depends on:** ADR-0026, ADR-0031, ADR-0008; `lua/strdl/log.lua` redaction.
- **Exit criteria:** deterministic redaction test, ADR amendments, and updated
  `USER_MANUAL.md` §13 privacy warning.
- **Evidence/owner:** `lua/strdl/health.lua`, `lua/strdl/health_report.lua`,
  `docs/adr/0026-privacy-and-security-boundaries.md`.

#### R-129 — Pin playwright-core exactly in package.json

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** `runtime-helper/package.json:23` declares a floating
  `">=1.50.0 <2"` range while `package-lock.json` pins `1.65.1`; `npm ci`
  honors the lockfile, but browser.mjs and vendor-strudel.mjs suggest
  `npm install`, which can resolve a different 1.x.
- **Outcome:** Exact `playwright-core` pin in `package.json` matching the
  lockfile, with no install script and unchanged CI behavior.
- **Depends on:** `runtime-helper/package-lock.json`, ADR-0023.
- **Exit criteria:** `npm ci --prefix runtime-helper` succeeds locally, exact
  version asserted in a deterministic check, `NO_COLOR=1 make verify` green.
- **Evidence/owner:** `runtime-helper/package.json`,
  `runtime-helper/package-lock.json`.

#### R-130 — Upstream REPL initialization and audio-device hook parity

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** The hidden page calls `initStrudel()` with no options
  (`runtime-helper/public/index.html:463`), so upstream prebake
  `registerSoundfonts` is missing; `web.getAudioDevices()` is not bridged and
  the sidebar device picker relies on `pactl`/`aplay`/`system_profiler`;
  `setLogger` and `evalScope` are unused; `initHydra` never enables
  `feedStrudel` (`vendor/@strudel/hydra/dist/index.mjs:8,22-25`).
- **Outcome:** Opt-in parity for soundfonts and `feedStrudel`, plus evaluation
  of `getAudioDevices()` and `initStrudel` hooks without weakening consent,
  loopback-only serving, or the hidden-page boundary.
- **Depends on:** ADR-0008, ADR-0012, ADR-0057/0060; `web.getAudioDevices()`
  in `@strudel/web@1.4.0`.
- **Exit criteria:** real-engine checks for soundfont and Hydra feed behavior,
  deterministic source/gate tests, updated `USER_MANUAL.md` §8 and §10.
- **Evidence/owner:** `runtime-helper/public/index.html`,
  `lua/strdl/audio_devices.lua`, `vendor/@strudel/repl` prebake.

#### R-131 — Widget option fidelity with upstream @strudel/draw

- [ ] **Status:** Proposed (P2, next minor release).
- **Problem:** Upstream widget options are documented no-ops in the plugin
  (`id`, `_pianoroll` `smear`, `_punchcard` `cycles`/`playhead`, `_spiral`
  `steady` in refresh-only, `_spectrum` `thickness`/`speed`/`smear`), and
  `_spectrum` renders frequency bars instead of the scrolling waterfall.
- **Outcome:** Reduce visible divergence from the web REPL where the pinned
  `@strudel/draw` painters and bounded `vim.ui.img` frames allow it, or record
  exact per-option limitations.
- **Depends on:** ADR-0038, ADR-0041, ADR-0044; `make visual-engine-baseline`
  and widget parity checks.
- **Exit criteria:** per-option deterministic or opt-in real evidence,
  updated `USER_MANUAL.md` §8.3, and no frame-budget regression.
- **Evidence/owner:** `runtime-helper/public/index.html`,
  `docs/USER_MANUAL.md` §8.3, `docs/VISUAL_MATRIX.md`.

#### R-132 — `_print` and step/debug UI parity decision

- [ ] **Status:** Proposed (P2, exploratory; requires ADR amendment).
- **Problem:** `@strudel/repl@1.4.0` registers seven widgets including `_print`
  (`index-BLT7Ytir.js:42078-42082`), plus `slider`/`markcss` and a console
  drawer, while the plugin excludes them (ADR-0039 R-93, ADR-0041) and
  ADR-0033's six-widget count is stale at the 1.4.0 pin.
- **Outcome:** An explicit operator decision to keep the exclusions (and
  refresh ADR-0033's count) or approve an image-only `_print` /
  step-debug presentation under a new ADR.
- **Depends on:** ADR-0033, ADR-0039, ADR-0041; image-only visual boundary.
- **Exit criteria:** operator decision recorded in an ADR or `SPEC.md`,
  updated reference build and `doc/strdl.txt`, and deterministic specs for
  whichever behavior is approved.
- **Evidence/owner:** `docs/adr/0039-offline-strudel-reference-data.md`,
  `scripts/build-reference.mjs`, `lua/strdl/visual/widgets.lua`.

#### R-133 — Real WAV export AudioContext state at the pinned runtime

- [ ] **Status:** Proposed (P1, next minor release).
- **Problem:** `make real-export-wav` fails locally on 2026-12-22 with
  `page.evaluate: InvalidStateError: Cannot close a closed AudioContext`
  inside the vendored `@strudel/web@1.4.0` `renderPatternAudio` path. The
  failure was observed before and after the helper consent-gate fix and is
  independent of consent, so it is a pre-existing pin/environment issue.
- **Outcome:** A real local WAV export that reliably produces a RIFF/WAVE file
  without closing an already-closed AudioContext, or a documented pin-level
  limitation with a verified workaround.
- **Depends on:** `@strudel/web@1.4.0` vendored bundle, ADR-0019,
  `runtime-helper/public/index.html:1216-1261`.
- **Exit criteria:** `make real-export-wav` PASS with valid RIFF bytes,
  deterministic export specs green, and `NO_COLOR=1 make verify` green.
- **Evidence/owner:** `tests/integration/real_export_wav.mjs`,
  `runtime-helper/export.mjs`, `runtime-helper/public/index.html`.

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
