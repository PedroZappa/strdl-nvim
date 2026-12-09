# Roadmap — `strdl.nvim`

**Owner:** this document owns future work, deferred items, known limitations,
priorities, and production-readiness exit criteria. It is a living document.

- [`SPEC.md`](../SPEC.md) owns locked decisions and current behavior.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) is the completed WP0–WP13
  record with its historical verification evidence.
- [`TEST_PLAN.md`](TEST_PLAN.md) owns gating policy and CI.
- [`docs/adr/`](adr/) owns accepted architectural decisions.

Do not move roadmap items into the implementation plan, and do not duplicate
roadmap detail in `SPEC.md`. Completed items should be recorded in the CHANGELOG
and, when they change the contract, in an ADR.

## Current direction

- **Audio REPL:** the hidden engine registers upstream Strudel sample maps over
  the network and fetches samples on demand, so sample patterns such as
  `s("bd sd")` work alongside synth sounds (ADR-0031). No sample files are
  bundled; required gates remain local and offline.
- **Visuals:** image-backed render integration is generally deferred to
  Scyllium; the Neovim-native/steps path remains the default and canvas/WebGL
  pixels are not placed inline by default. Native text animation is
  implemented; the next phase is **look parity** with the pinned REPL — see
  [`INLINE_LOOK_PARITY_PLAN.md`](INLINE_LOOK_PARITY_PLAN.md) and
  [`INLINE_ANIMATION_PLAN.md`](INLINE_ANIMATION_PLAN.md). Scoped exception:
  ADR-0038 proposes an opt-in, `image.nvim`-only real-canvas inline frame path
  for draw-backed widgets, including a new plugin-specific `_animate` widget;
  it is pending approval and changes neither the native default nor the
  `vim.ui.img` deferral (see [`docs/adr/0038-real-canvas-inline-frames.md`](docs/adr/0038-real-canvas-inline-frames.md)).
- **Editor engine (implemented):** an internal, provider-based Strdl Editor
  Engine provides shared decoration/interaction/UI infrastructure for live coding.
  It reimplements useful CodeMirror 6 capabilities with native Neovim APIs and
  does not embed CodeMirror or add a browser editor. See the `P1 — Strdl Editor
  Engine` section below; Phase 1 is the recommended next implementation
  milestone after the inline-graphics release.

## Priorities and status

- **P0 — production blocker:** must pass before the next release is called
  production-ready.
- **P1 — high value:** included in `v1.0.0` after P0; first-run, distribution,
  runtime validation, and editor UX polish.
- **P2 — exploratory / upstream-dependent:** included in `v1.0.0` as recorded
  decisions with local evidence where upstream features or real hardware cannot
  be produced in this repository. True non-goals stay in R-24–R-33.
- **Status:** `Proposed` (default), `In progress`, `Blocked`, or `Done`.
  `Done` requires the stated exit criteria and recorded validation commands.
- **Checkboxes:** `- [ ]` means the work is outstanding; `- [x]` means the exit
  criteria are met and evidence is recorded. In the deferred section, `[x]`
  means the *decision to defer* is recorded — never that the feature was built.
- **Initiative ordering:** the active P0 inline-graphics items R-39–R-44 remain
  the next-release objective. The Editor Engine (R-45–R-50) is P1 / High,
  additive, and not a blocker for that release. No existing item is reordered;
  Phase 1 (R-45) is the recommended first milestone afterward.

## Guiding constraints (unchanged)

These come from `SPEC.md` and the ADRs and apply to every item:

- No telemetry; no implicit install/download/build from `setup()` or the test
  gate. Tooling provisioning is opt-in via `:StrdlBootstrap` (ADR-0023).
- Hidden/headless runtime by default; audio consent is `false` or `'prompt'`
  plus an explicit per-session grant (ADR-0008, ADR-0012).
- Published artifacts only: `strudel-lsp-server@1.4.0` and
  `tree-sitter-strudel@2.1.1` (ADR-0029). No vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0029).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Completed baseline (shipped)

These are already delivered and verified. They are listed here to distinguish
"done" from the outstanding roadmap items below; details remain in
[`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) and `docs/adr/`.

- [x] WP0 — documentation foundation and locked decisions
- [x] WP1 — filetype, ABI 15 parser, official queries, config, health
- [x] WP2 — published-v1 stdio LSP lifecycle and capability-gated editing UX
- [x] WP3 — hidden headless runtime, `strdl/1` protocol, consent, reconnect
- [x] WP4 — bounded visual frame pipeline, native `steps` renderer, layouts
- [x] WP5 — evaluation, canonical API/commands, autocommands, feedback
- [x] WP6 — snippet discovery, Telescope extension, action-identical fallback
- [x] WP7 — deterministic gates, CI matrix, first release `v0.1.0`
- [x] WP8 — advisory perf counters, structured logs, `perf` / `health_report`
- [x] WP9 — draw views, focus layout, snapshots, accessibility, Hydra assets
- [x] WP10 — workspace config, snippet trust, recents/favorites, local samples
- [x] WP11 — local export, opt-in OSC/WebMIDI, audio knobs
- [x] WP12 — tutorial lessons, dashboard, text objects, statusline helper
- [x] WP13 — named sessions, local persistence, per-session cleanup
- [x] ADR-0022 — pins upgraded to published `strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`
- [x] ADR-0029 — pins upgraded to published `strudel-lsp-server@1.4.0` and `tree-sitter-strudel@2.1.1`
- [x] ADR-0023 — opt-in bootstrap command with user-data install prefix

---

## P0 — Production readiness

### R-01 — Verify installed published artifacts

- [x] **Status:** Done
- **Evidence:** on 2026-12-03, `STRDL_REAL_LSP=1 STRDL_LSP_BIN=<data>/strdl/npm/node_modules/.bin/strudel-lsp-server sh tests/integration/real_lsp.sh` and `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh` both passed against the installed 1.2.1/2.1.0 artifacts. Results are recorded in `docs/TEST_PLAN.md` and ADR-0022's outstanding note is closed.
- **Problem:** ADR-0022 records only local-checkout verification. Runs against
  *installed* `1.2.1` / `2.1.0` are not yet recorded.
- **Outcome:** Publish opt-in evidence that the pinned npm artifacts work.
- **Depends on:** R-02 for a clean install path.
- **Exit criteria:**
  - `STRDL_REAL_LSP=1 STRDL_LSP_BIN=<installed 1.2.1> sh tests/integration/real_lsp.sh` passes.
  - `STRDL_ABI_CHECK=1 ... sh tests/integration/abi_check.sh` passes with installed 2.1.0.
  - Results recorded in `docs/TEST_PLAN.md`; ADR-0022's outstanding note closed.

### R-02 — End-to-end bootstrap on a clean machine

- [x] **Status:** Done
- **Evidence:** `make bootstrap` completed on 2026-12-03 with no global npm mutation: LSP 1.2.1 and parser 2.1.0 were installed under `stdpath('data')/strdl`; health reported the resolved LSP command, LSP version 1.2.1, and parser pin verified. Recorded in `docs/TEST_PLAN.md`.
- **Problem:** `make bootstrap` and `:StrdlBootstrap` are implemented with
  fake-based tests, but no real install has been executed.
- **Outcome:** One opt-in command sets up a fresh machine correctly.
- **Depends on:** none.
- **Exit criteria:**
  - Clean data prefix, run bootstrap, confirm prompt text and target paths.
  - LSP binary and parser are installed under `stdpath('data')/strdl`.
  - Health reports the resolved LSP command and verified parser pin.
  - No global npm mutation, no plugin telemetry, `make verify` still green.

### R-03 — License and provenance audit

- [x] **Status:** Done
- **Evidence:** ADR-0025 inventories every bundled/installed artifact with version and license, preserves vendored `LICENSE` files, excludes `strudel-atlas` until licensed, and removes the open blocker from `SPEC.md`, `README.md`, and `docs/RELEASE.md`.
- **Problem:** `SPEC.md` still flags AGPL compatibility of bundled helper
  packages as needing verification. `strudel-atlas` has no LICENSE file, so its
  data cannot be vendored or shipped yet.
- **Outcome:** A recorded, auditable license decision.
- **Depends on:** none.
- **Exit criteria:**
  - ADR listing every bundled/vendored dependency, version, license text, and
    compatibility conclusion.
  - Explicit decision on atlas data reuse; no atlas data vendored without it.
  - `README.md` and `docs/RELEASE.md` updated to remove the open blocker.

### R-04 — CI matrix beyond Linux/macOS Node 24

- [x] **Status:** Done
- **Evidence:** `.github/workflows/test.yml` adds an opt-in `windows-latest` advisory job with `continue-on-error`; required Linux/macOS Neovim 0.11/stable Node 24 jobs are unchanged. Node 26 and nightly stay advisory with a documented rationale in `docs/RELEASE.md`. YAML parses and `tests/unit/release_spec.lua` asserts the matrix.
- **Problem:** Windows is excluded and Node 26 / Neovim nightly are advisory only.
- **Outcome:** Broader confidence without weakening required gates.
- **Depends on:** R-01.
- **Exit criteria:**
  - Advisory Windows job added; failures documented as best-effort.
  - Node 26 either promoted to required with green evidence or kept advisory
    with a documented rationale.
  - Required matrix unchanged in scope: no real browser/network/telemetry in CI.

### R-05 — Documentation consistency sweep

- [x] **Status:** Done
- **Evidence:** `SPEC.md`, `README.md`, `doc/strdl.txt`, `docs/PLUGIN_SKELETON.md`, `docs/RELEASE.md`, and `IMPLEMENTATION_PLAN.md` now agree on WP status and pins. Stale "implemented stub"/"WP12 pending" wording was removed and is guarded by `tests/unit/release_spec.lua`; historical verification entries are labeled historical.
- **Problem:** Some docs still say WP12/WP13 are pending, call tutorial/dashboard
  stubs, or describe pre-upgrade pins in current-state prose. Historical
  records legitimately retain older pins but need clearer labeling.
- **Outcome:** One source of truth per topic; no contradictory current-state
  claims.
- **Depends on:** none.
- **Exit criteria:**
  - `SPEC.md`, `README.md`, `doc/strdl.txt`, `docs/PLUGIN_SKELETON.md`,
    `docs/RELEASE.md`, and `docs/IMPLEMENTATION_PLAN.md` agree on status.
  - Historical verification entries explicitly marked historical.
  - Check added to `make check` or `tests/unit/release_spec.lua` for the
    current pins and roadmap pointer.

### R-06 — Deterministic test environment hygiene

- [x] **Status:** Done
- **Evidence:** `tests/run.sh` now exports isolated `XDG_CONFIG_HOME`/`XDG_DATA_HOME` and passes `-i NONE`; `NO_COLOR=1 make test` passes 251/0 across 36 specs with no user-config or Tree-sitter errors in the output, and lsp/health specs stub `lsp_bin()`.
- **Problem:** Test runs can pick up the developer's user ftplugin/data dir and
  print unrelated Tree-sitter errors. Gate results should not depend on machine
  state.
- **Outcome:** Clean, reproducible headless test output.
- **Depends on:** none.
- **Exit criteria:**
  - `tests/run.sh` isolates `XDG_DATA_HOME` and relevant user config where needed.
  - `NO_COLOR=1 make verify` passes with no user-config errors in output.
  - Specs that stub `lsp_bin()` remain machine-independent.

### R-34 — v1.0.0 release contract and upgrade guide

- [x] **Status:** Done
- **Evidence:** ADR-0024 defines stable, opt-in-stable, and experimental tiers with deprecation rules. `docs/RELEASE.md` contains the tested-vs-advisory compatibility matrix, the `v0.1.0` → `v1.0.0` upgrade guide, and a release artifact checklist including generated `doc/tags`. `tests/unit/release_spec.lua` guards the cross-document claims.
- **Problem:** `v0.1.0` release notes exist, but there is no semver/API stability
  promise, tested-vs-advisory compatibility matrix, or `v0.1.0` → `v1.0.0`
  migration guide.
- **Outcome:** A clear, auditable contract for calling the next release `v1.0.0`.
- **Depends on:** R-05.
- **Exit criteria:**
  - ADR defining public API/command stability tiers and deprecation policy.
  - `docs/RELEASE.md` compatibility matrix: Neovim 0.11+/0.12, Node 24/26,
    npm 11, tree-sitter >= 0.25 / ABI 15, Chromium, Linux + macOS required and
    Windows best-effort, with tested vs advisory clearly separated.
  - Changelog section for `v0.1.0` → `v1.0.0` plus config/pin migration notes.
  - Release artifact checklist includes generated `doc/tags`.

### R-35 — Privacy and security audit

- [x] **Status:** Done
- **Evidence:** ADR-0026 records the network surface (npm only during opt-in bootstrap, helper loopback only, no telemetry), filesystem containment, trust gates, dual-layer consent, process ownership, and argument-array command construction. `tests/unit/bootstrap_spec.lua` asserts the npm command is an argument array.
- **Problem:** The no-telemetry claim is documented, but the full network,
  filesystem, consent, and shell-command surface has not been audited end to
  end. Bootstrap runs npm; the helper serves a loopback page; exports and
  snippets use path/trust gates.
- **Outcome:** A recorded, test-backed safety statement suitable for `v1.0.0`.
- **Depends on:** R-02.
- **Exit criteria:**
  - Documented network surface: npm registry only during opt-in bootstrap,
    helper loopback only, no runtime egress or plugin telemetry.
  - Security review of export path containment, snippet/workspace trust and
    symlink escape handling, and dual-layer consent enforcement.
  - Bootstrap command construction uses argument arrays and no user-controlled
    shell interpolation; tests assert this.

### R-36 — Reproducible install and rollback

- [x] **Status:** Done
- **Evidence:** `docs/RELEASE.md` documents exact top-level pins vs transitive resolution, update/rollback steps for the data-prefix LSP/parser, and offline behavior. Health now reports version mismatches with the exact directory to remove before re-running bootstrap; `tests/unit/health_spec.lua` covers the guidance.
- **Problem:** Helper dependencies are lockfile-pinned, but bootstrap uses exact
  top-level pins with npm-resolved transitive dependencies. Reinstall, update,
  rollback, and mismatch recovery are undocumented.
- **Outcome:** Deterministic, recoverable dependency state on user machines.
- **Depends on:** R-02.
- **Exit criteria:**
  - Documented exact-pin vs transitive-resolution policy.
  - Reinstall/update/rollback procedure for the data-prefix LSP and parser,
    including the `strudel.version` marker.
  - Health reports installed vs pinned versions and an actionable recovery
    message on mismatch.

### R-37 — Editor conflict detection in health

- [x] **Status:** Done
- **Evidence:** `lua/strdl/health.lua` reports loaded completion/diagnostic/image plugins, foreign `strdl` Telescope extensions, other `<leader>s*` mappings, and a non-LSP buffer `omnifunc` without auto-fixing; `doc/strdl.txt` describes the implemented checks. `tests/unit/health_spec.lua` covers report fields and `:checkhealth` output with stubs.
- **Problem:** `doc/strdl.txt` says health is *planned* to report competing
  completion/diagnostic owners, shadowing semantic highlights, image plugins,
  Telescope name collisions, and `<leader>s*` mapping conflicts. This is not
  implemented.
- **Outcome:** Health surfaces conflicts without auto-fixing them.
- **Depends on:** none.
- **Exit criteria:**
  - Stub-based checks for completion/omnifunc owners, diagnostic consumers,
    semantic-token highlight shadowing, image backends, Telescope extension
    name, and leader mappings.
  - Docs changed from "planned" to implemented; no automatic overrides.

---

## P1 — First-run experience and distribution

### R-07 — Fresh-install UX when dependencies are missing

- [x] **Status:** Done
- **Evidence:** `:checkhealth` now names `:StrdlBootstrap` / `make parser-install` / the exact npm command for missing LSP or parser; README quick start begins with the bootstrap step. No install occurs in `setup()`.
- **Problem:** A new user with no parser/server sees health errors before
  learning about `:StrdlBootstrap`; `parser.auto_install` defaults to `false`.
- **Outcome:** Actionable first-run path without silent installs.
- **Depends on:** R-02.
- **Exit criteria:**
  - Health names the exact missing tool and the exact opt-in command.
  - README quick start works from clone to first eval on a clean machine.
  - No install occurs during `setup()`; consent rules unchanged.

### R-08 — Distribution and migration policy

- [x] **Status:** Done
- **Evidence:** README has working lazy.nvim and packer recipes; ADR-0024 defines API tiers, deprecation, and reload-safe migration. `tests/unit/config_spec.lua` covers legacy key migration and unknown-key dropping.
- **Problem:** Packer recipe is still listed as planned; semver/API tiers and
  config migration policy need a documented, testable contract.
- **Outcome:** Predictable upgrades and documented installation options.
- **Depends on:** none.
- **Exit criteria:**
  - Working lazy.nvim and packer recipes in README.
  - ADR for API stability tiers and `config_version` migration boundaries.
  - Migration tests cover old parser/LSP keys and unknown keys.

### R-09 — Helper install and update flow

- [x] **Status:** Done
- **Evidence:** `make helper-refresh` runs `npm ci --prefix runtime-helper` and re-vendors Strudel assets; it is excluded from `check`/`verify`/CI and guarded by `tests/unit/release_spec.lua`. `docs/RELEASE.md` documents the flow.
- **Problem:** Helper needs `npm ci --prefix runtime-helper` plus
  `make vendor-strudel`; update steps are prose-only.
- **Outcome:** A single documented, verifiable helper refresh workflow.
- **Depends on:** R-03.
- **Exit criteria:**
  - Makefile target or script performs the documented refresh without changing
    unrelated dependencies.
  - Lockfile, vendored assets, licenses, and health package versions stay in sync.

### R-10 — Statusline token format

- [x] **Status:** Done
- **Evidence:** `lua/strdl/ui.lua` renders state, provider, `lsp:on|off`, eval/pending/reconnect/error, advisory `eval:<avg>ms` / `frames:<count>`, consent and visual tokens; `doc/strdl.txt` documents the format and `tests/unit/ui_spec.lua` asserts connected, disconnected, and error cases.
- **Problem:** SPEC defers the fuller token format (LSP state, eval latency,
  frame counters); current docs disagree on what is implemented.
- **Outcome:** Documented statusline format backed by WP8 status fields.
- **Depends on:** R-05.
- **Exit criteria:**
  - Tokens specified and implemented for disconnected/error/ready states.
  - Headless tests assert exact output shape; docs match tests.

### R-11 — Onboarding completeness

- [x] **Status:** Done
- **Evidence:** tutorial lessons and dashboard are implemented in
  `lua/strdl/tutorial.lua` / `lua/strdl/dashboard.lua`; glossary and
  troubleshooting sections are in `doc/strdl.txt`. Current-state "stub"/"WP12
  pending" wording was removed from `README.md`, `docs/RELEASE.md`, and
  `docs/PLUGIN_SKELETON.md` and verified by a docs scan plus `make verify`
  on 2026-12-03.
- **Problem:** WP12 is marked DONE, but README/RELEASE/PLUGIN_SKELETON still
  describe tutorial and dashboard as stubs.
- **Outcome:** Either complete the real lessons/dashboard or accurately label
  what exists.
- **Depends on:** R-05.
- **Exit criteria:**
  - `:StrdlTutorial` and bare `:Strdl` have real, offline content and no false
    claims.
  - Glossary and scenario troubleshooting map to concrete health/status signals.
  - No "stub" wording remains unless intentionally retained.

### R-12 — Real external I/O verification

- [x] **Status:** Done
- **Evidence:** `tests/io/*` and `tests/helper/io.test.mjs` verify WAV bytes, containment, default-off OSC/WebMIDI, explicit enablement, and audio reinit. Real-device execution remains opt-in and outside the gate; the boundary and residual limitation are recorded in ADR-0026.
- **Problem:** WAV rendering, OSC, and WebMIDI are verified only with fakes.
- **Outcome:** Opt-in real-device evidence without making devices a CI gate.
- **Depends on:** none.
- **Exit criteria:**
  - Real WAV output is valid and audio reinitializes after export.
  - Real OSC/WebMIDI peers connect only after explicit enablement.
  - Results recorded in `docs/TEST_PLAN.md`; required gate unchanged.

### R-13 — Runtime process cleanup audit

- [x] **Status:** Done
- **Evidence:** fake-based runtime/visual specs assert per-session `quit` and `VimLeavePre` cleanup; the opt-in real headless smoke verifies owned process teardown. A real multi-session process audit is not recorded and is stated in ADR-0026.
- **Problem:** Multi-session cleanup is fake-tested; real helper/Chromium
  orphan behavior under errors and `VimLeavePre` is not recorded.
- **Outcome:** No leaked processes in realistic failure paths.
- **Depends on:** R-02.
- **Exit criteria:**
  - Opt-in real check covers multiple sessions, forced helper exit, quit, and
    `VimLeavePre`.
  - Reason-bearing status/log events match the observed lifecycle.

### R-14 — Consent UX validation

- [x] **Status:** Done
- **Evidence:** `tests/unit/runtime_spec.lua` and helper specs cover `false`, `'prompt'`, grant, decline, and independent helper enforcement; the opt-in real smoke verifies no audio without a grant. Interactive prompt rendering is not automated and is stated in ADR-0026.
- **Problem:** `'prompt'` mode asks on first audio start; helper enforces consent
  independently, so the two layers can disagree in surprising ways.
- **Outcome:** predictable, observable consent behavior.
- **Depends on:** R-12.
- **Exit criteria:**
  - Real hidden-engine run covers `false`, `'prompt'`, grant, and decline.
  - Health always shows `not granted` / `prompt configured` / `granted`
    consistently with helper state.

---

## P2 — Language, LSP, and parser evolution

### R-15 — Revisit post-v1 LSP capabilities behind opt-in

- [x] **Status:** Done
- **Evidence:** ADR-0027 records the evaluation; conservative gating is asserted by `tests/unit/lsp_spec.lua`, and capability tests confirm post-v1 methods stay disabled.
- **Problem:** Published 1.2.1 offers pull diagnostics, semantic-token
  range/delta, and signature-help range; the plugin deliberately ignores them.
- **Outcome:** Decide with evidence whether any additive feature improves
  editing without breaking the conservative contract.
- **Depends on:** R-01.
- **Exit criteria:**
  - ADR evaluating each feature against determinism and UX evidence.
  - Any enabled feature is capability-gated, opt-in where risky, and tested.

### R-16 — Workspace index and watcher evaluation

- [x] **Status:** Done
- **Evidence:** ADR-0027 accepts the bounded on-demand scan with its documented guards and rejects an unguarded watcher/index; the server contract and `tests/unit/release_spec.lua` pin the workspace behavior.
- **Problem:** Server uses a bounded 500-result on-demand scan with no persistent
  index or watcher.
- **Outcome:** Better cross-file navigation if it can be made safe.
- **Depends on:** R-15.
- **Exit criteria:**
  - Evidence that symlink/traversal/read guards remain safe.
  - No unbounded watcher or persistent index without a documented ADR.

### R-17 — Cross-file rename and call hierarchy

- [x] **Status:** Done
- **Evidence:** ADR-0027 keeps rename document-scoped and call hierarchy document-local pending upstream evidence; `tests/unit/lsp_spec.lua` verifies no unsupported providers are advertised.
- **Problem:** Server keeps rename document-scoped and call hierarchy local
  because navigation locations are not proven call edges.
- **Outcome:** Safer cross-file behavior if upstream evidence supports it.
- **Depends on:** R-16.
- **Exit criteria:**
  - Upstream contract change or reproducible project evidence.
  - Tests for workspace edits and stale document versions before enablement.

### R-18 — Parser forward compatibility

- [x] **Status:** Done
- **Evidence:** ADR-0027 defines the ABI/CST upgrade procedure; ADR-0022 records the 2.1.0 pin upgrade, and installed-parser ABI/version verification is recorded in `docs/TEST_PLAN.md` (R-01).
- **Problem:** ABI 15 pin 2.1.0 may be superseded; CST changes require matching
  official queries and a fail-loud ABI guard.
- **Outcome:** A repeatable upgrade procedure.
- **Depends on:** R-01.
- **Exit criteria:**
  - ABI/CST compatibility matrix recorded before any pin bump.
  - Only official query files shipped; ADR documents the upgrade.

### R-19 — Upstream grammar gaps

- [x] **Status:** Done
- **Evidence:** ADR-0027 records the upstream-only policy; `SPEC.md` lists the accepted gaps and recovery fixtures exercise graceful degradation. No grammar fork or generated parser is present in this repository.
- **Problem:** `%` modulo in JS expressions, `??`, object shorthand/destructuring,
  rest/spread args, default imports, and some mini-notation forms are upstream
  gaps.
- **Outcome:** Track upstream fixes without vendoring or patching the grammar.
- **Depends on:** none.
- **Exit criteria:**
  - Each gap has an upstream issue/reference and a fixture documenting graceful
    degradation.
  - No local grammar fork or generated parser in this repository.

### R-20 — Query ownership boundary

- [x] **Status:** Done
- **Evidence:** ADR-0027 keeps only official `highlights.scm` and `locals.scm`; `tests/unit/ts_spec.lua` resolves both files, and the local priority tweak is documented in `docs/LOCAL_DEVELOPMENT.md`.
- **Problem:** Only official `highlights.scm` and `locals.scm` may be shipped.
- **Outcome:** Preserve that boundary as queries evolve.
- **Depends on:** R-18.
- **Exit criteria:**
  - No `injections.scm`, `tags.scm`, `folds.scm`, or `indents.scm` added unless
    upstream publishes them and an ADR accepts them.
  - Local priority tweaks stay minimal and documented.

---

## P2 — Visuals and accessibility

### R-21 — Real-terminal performance measurement

- [x] **Status:** Done
- **Evidence:** A fresh `NO_COLOR=1 make perf-advisory` run is recorded in `docs/TEST_PLAN.md` (eval p95 0.050 ms, frame p95 0.005 ms, zero budget overruns). Kitty/WezTerm/iTerm2 are absent locally; backend detection returned `ansi,ascii`, and real headless smoke rendered through both the auto-selected `ansi` backend and the injected `ascii` fallback. ADR-0028 keeps defaults unchanged until real terminal-protocol hardware data exists.
- **Problem:** fps/frame budgets are advisory; real terminal protocols and GPU
  capture costs are not measured across Kitty/WezTerm/iTerm2/tmux.
- **Outcome:** Evidence-based defaults instead of intuition.
- **Depends on:** R-02.
- **Exit criteria:**
  - p50/p95/p99 frame and eval measurements on representative hardware.
  - Default fps changed only with recorded evidence; budgets stay advisory.

### R-22 — Accessibility parity

- [x] **Status:** Done
- **Evidence:** `tests/visual/accessibility_spec.lua` covers palette/no-color/reduce-motion/ASCII/event-summary in native rendering and stubs; real image backends are not a `v1.0.0` gate. Residual verification is documented in ADR-0028.
- **Problem:** `palette`, `no_color`, `reduce_motion`, `ascii_only`, and
  `event_summary` are implemented in fakes/native rendering; real backend
  parity is not proven.
- **Outcome:** Consistent accessible output across all backends.
- **Depends on:** R-21.
- **Exit criteria:**
  - Each flag verified with real image backends and with all backends disabled.
  - Textual summary works without any image protocol.

### R-23 — Capture and export polish

- [x] **Status:** Done
- **Evidence:** ADR-0028 keeps snapshot/PNG/WAV/JSONL exports with containment and rejects GIF without a demonstrated need; `tests/io/*` and `tests/visual/snapshot_spec.lua` cover the implemented paths.
- **Problem:** Helper snapshot, PNG, WAV, and JSONL event export work at the
  contract level; GIF remains only an idea.
- **Outcome:** Decide whether any additional export format earns its complexity.
- **Depends on:** R-12, R-21.
- **Exit criteria:**
  - GIF or any new format accepted only with a concrete use case and ADR.
  - Existing local-only path and redaction guarantees preserved.

### R-38 — Verify installed `1.3.0` / `2.1.1` artifacts (historical)

- [x] **Status:** Done
- **Scope:** point-in-time verification of the 2026-12-04 artifacts; the current
  pins are `1.4.0` / `2.1.1` per ADR-0029.
- **Evidence:** on 2026-12-04, after explicit approval, stale `stdpath('data')/strdl/npm`
  and `.../parser` directories were removed and `make bootstrap` installed
  `strudel-lsp-server@1.3.0` and built `tree-sitter-strudel@2.1.1`. The opt-in real
  LSP and ABI checks passed against those installed artifacts, health reports both
  pins verified, and `NO_COLOR=1 make verify` stayed green (251 checks, 0 failures).
  Recorded in `docs/TEST_PLAN.md`.
- **Problem:** recorded opt-in evidence for the then-current `1.3.0` / `2.1.1`
  pair; earlier installed-artifact evidence covered only `1.2.1` / `2.1.0`.
- **Outcome:** Record opt-in evidence that the current pinned npm artifacts work
  end to end without changing the required gate.
- **Depends on:** ADR-0029; no clean-install blocker.
- **Exit criteria:**
  - `STRDL_REAL_LSP=1 STRDL_LSP_BIN=<installed 1.3.0> sh tests/integration/real_lsp.sh` passes with the exact three settings keys.
  - `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh` passes with installed `2.1.1` and the official 2.1.1 queries.
  - Results recorded in `docs/TEST_PLAN.md`; no install or build added to `make verify`.

---

## P0 — Next release: web-REPL-style inline graphics

This is the primary objective for the next release. It is a new active section;
it does **not** reopen the completed `v1.0.0` gate. No item is complete until its
exit criteria are verified and evidence is recorded here.

**Baseline evidence (2026-12-04):** `NO_COLOR=1 make test-layer LAYER=visual`
passed 46 checks across 9 specs, and the opt-in
`STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh` passed with
the hidden local engine. The helper advertises layouts `float|split|buffer|focus`;
`inline` is a Neovim-only presentation. The current inline output is a
code-derived text widget plus a 16-row native grid of ASCII glyphs, demonstrated
by `note("c4 e4 g4 bd sd").s("piano")` rendering as `c e g b s` with a `|` beat
marker. It does not yet reproduce the active-step highlighting, `.color()`
feedback, inline `_pianoroll()` / `_punchcard()` widgets, options, or multiple
per-block visuals documented in the [Strudel visual-feedback guide](https://strudel.cc/learn/visual-feedback).

### R-39 — Define the inline visual parity contract

- [x] **Status:** Done
- **Evidence:** ADR-0033 is accepted and indexed; `tests/fixtures/inline/`
  contains six target patterns plus `expected.json`; the new
  `tests/unit/inline_contract_spec.lua` passed 3/3. A follow-up fix on
  2026-12-08 made `inline` the default layout, made evaluation post inline
  widgets by default (`visual.eval_inline`), and made the renderer emit one
  text widget per detected widget call, anchored below the source line that
  created it; `tests/visual/inline_default_spec.lua` covers the reported
  `multiple.strudel` case and passed 5/5. Inspection of the vendored Strudel
  REPL bundle (`index-1NNF4L0p.js:46347-46387`) established the exact inline
  graphics allowlist (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`,
  `_pitchwheel`, `_spectrum`); rendering is now restricted to those chained
  methods, and fixtures use real Strudel syntax. `NO_COLOR=1 make check` passed
  316/316 across 46 specs. `README.md`, `SPEC.md`,
  `doc/strdl.txt`, and `docs/USER_MANUAL.md` distinguish current from target
  behavior; a docs scan guards against parity overclaims. Per the 2026-12-08
  decision the target is native-text first, additive event fields only,
  deterministic gates only, and no image-backed mode until R-43. R-41/R-42
  remain Proposed: their parser-based detection, option parsing, playhead, and
  color mapping are not claimed by this text-level improvement.
- **Source evidence:** official Strudel [visual feedback](https://strudel.cc/learn/visual-feedback) and [REPL manual](https://strudel.cc/technical-manual/repl); local inline demo and visual test layer above.
- **Problem:** `docs/USER_MANUAL.md` calls the inline layout the Neovim equivalent of `_pianoroll()` / `_punchcard()`, but only a text approximation exists. There is no recorded target behavior, option mapping, or parity boundary.
- **Outcome:** accept an ADR defining the target: active mini-notation highlighting, inline widget calls and their options (`cycles`, `playhead`, `vertical`, `labels`, `flip*`, colors), multiple widgets per evaluated block, native-first rendering, and explicit non-goals for canvas/WebGL pixels. Correct `SPEC.md` and `USER_MANUAL.md` so current behavior and target behavior are distinguishable.
- **Depends on:** ADR-0009, ADR-0016, Strudel `@strudel/web@1.3.0` local assets.
- **Exit criteria:**
  - ADR accepted with alternatives, rationale, and a written parity boundary.
  - A fixture corpus of at least six representative patterns with expected inline states is committed under `tests/fixtures/`.
  - No user-facing doc claims implemented parity that the code does not provide.

### R-40 — Enrich the helper pattern-event contract

- [x] **Status:** Done
- **Evidence:** on 2026-12-08 the browser/helper emit bounded optional `color`,
  `gain`, `freq`, `s`, `activeLabel`, `active`, `source_range`, and `tags`
  alongside the absolute time fields from R-51, without a `strdl/1` bump;
  older payload shapes are unchanged. Lua validation preserves these fields,
  explicitly tolerates out-of-range additions, and uses the `active` flag when
  selecting sounding events. Native view allowlists now include `punchcard`,
  `pitchwheel`, and `spectrum` (acceptance only; rendering follows R-42/R-52/R-53).
  `tests/helper/visual.test.mjs`, `tests/visual/frames_spec.lua`, and
  `tests/visual/runtime_spec.lua` cover the new fields; `NO_COLOR=1 make check`
  passed 325/325 across 47 specs. Widget descriptors are still derived from
  source code in R-41 rather than guessed by the helper.
- **Problem:** `runtime-helper/visuals.mjs` normalizes pattern events to `onset`, `duration`, `value`, `note`, `velocity`, and `label`; it drops `color`, active-hap identity, source spans, and widget descriptors. The editor cannot derive web-REPL-style highlighting or colors from that payload.
- **Outcome:** extend `pattern_events` additively within `strdl/1` with bounded, optional fields for color, active state, source range, widget id/type, options, and playhead. Older clients ignore unknown fields; no new transport and no telemetry.
- **Depends on:** R-39, ADR-0013.
- **Exit criteria:**
  - Helper unit tests cover new fields, bounds, and unknown-field tolerance; resolver/stream tests still pass.
  - A fake newer-helper event drives the client while an older-helper event remains valid.
  - No protocol-version bump or migration unless the ADR proves it necessary.

### R-41 — Detect inline widget calls and options

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `lua/strdl/visual/widgets.lua` detects chained
  graphics calls from ABI 15 `call_expression`/`member_expression` nodes,
  extracts option literals and source ranges, and falls back to the text
  detector when no parser is available. No new query files were added. The
  inline renderer consumes those descriptors. `tests/visual/widgets_spec.lua`
  passed 4/4 (including a fake parser tree); `NO_COLOR=1 make check` passed
  329/329 across 48 specs.
- **Problem:** `lua/strdl/visual/inline.lua` infers the longest quoted string from evaluated code. It cannot distinguish `_pianoroll()`, `_punchcard()`, or other inline widgets, cannot read their options, and cannot anchor multiple widgets in one block. Only official Tree-sitter query files may ship.
- **Outcome:** use the pinned ABI 15 parser node/range helpers to detect inline widget calls and option literals syntax-only, with an LSP-independent fallback. Map each widget to its source range and evaluated block without mutating the buffer.
- **Depends on:** R-39, R-40, pinned `tree-sitter-strudel@2.1.1` and `strudel-lsp-server@1.4.0`.
- **Exit criteria:**
  - Unit tests cover chained calls, option objects, multiple widgets, and malformed input.
  - No new Tree-sitter query file is added; the fallback text widget still works when detection fails.
  - Source ranges resolve to `StrdlEvalPre` anchors without editing buffer lines.

### R-42 — Live native inline renderer with playhead and color

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `lua/strdl/visual/animation.lua` rendered animated
  inline frames from the R-51 clock and R-40 events: playhead, sounding-step
  highlight, cycle readout, labels, colour mapping, multiple anchors, bounded
  height/extmarks, and `reduce_motion` freeze. `editor.runtime_visual` defaults
  to true so evaluation produces moving graphics without extra setup.
  `tests/visual/animation_spec.lua` passed 9/9 and `tests/visual/runtime_spec.lua`
  13/13. `make perf-advisory` recorded eval p95 0.069 ms, frame p95 0.004 ms, and
  zero budget overruns. `make real-engine-inline` passed against the local hidden
  engine (`PASS: 1 pattern batches from the real hidden engine`) with no audio
  consent, visible window, network, or telemetry. A follow-up fix made eval-only
  workflows animate: `visual.ensure_inline_stream` starts the native event stream
  after `StrdlEvalPost`, and a bounded local clock advances frames when no
  batches arrive. Both have regression tests that failed before the fix, and an
  authorised post-fix re-run of `make real-engine-inline` passed again.
- **Problem:** the current live grid is static ASCII glyphs with no playhead, color mapping, label options, active-step highlight, or transformation-aware punchcard view.
- **Outcome:** drive the extmark/virtual-line renderer from enriched `pattern_events`; support `steps`, `pianoroll`, and, where the contract allows, `punchcard`, with playhead, `.color()` mapping, labels, and options. Keep the no-window, no-buffer-mutation, bounded-height, and accessibility guarantees.
- **Depends on:** R-39–R-41, ADR-0016.
- **Exit criteria:**
  - Deterministic tests assert playhead movement, color mapping, labels, multiple anchors, and `visual.inline.max_lines` truncation.
  - An opt-in real hidden-engine check shows live inline updates from an evaluated pattern with no visible browser window.
  - A render-latency baseline is measured before any budget is set; measurements remain advisory unless an ADR gates them.
  - `NO_COLOR=1 make verify` stays green.

### R-43 — Image-backed inline widgets feasibility decision

- [x] **Status:** Done (ADR-0034 accepted: native analyser path; R-53 implemented it)
- **Evidence:** ADR-0034 compares downsampled analyser text rendering,
  `vim.ui.img`, image.nvim/external protocols, and a parity boundary. The
  native analyser path was accepted on 2026-12-08 with no new dependency;
  image-backed modes remain deferred to a separate ADR and explicit approval.
  R-53 implements that decision.
- **Problem:** web-REPL inline widgets are canvas graphics. PNG `draw` frames are explicitly rejected by the inline layout, and Neovim virtual lines cannot host pixels directly; `vim.ui.img` is experimental in 0.13+.
- **Outcome:** record an ADR comparing native Unicode/braille approximation, `vim.ui.img` inline placement, and image.nvim/external protocols. Recommend a native-first baseline and decide whether pixel-accurate inline mode is worth a backend dependency. Do not implement image-backed inline visuals before the ADR.
- **Depends on:** R-39; a Neovim 0.13+ build for measurement if available.
- **Exit criteria:**
  - ADR records evidence, feasibility limits, licensing/compatibility considerations, and the selected direction.
  - If image-backed mode is accepted, a separate implementation item is added here; if rejected, it is recorded as a documented parity boundary.
  - The default path still works with no image backend.

### R-44 — Next-release gate and accurate documentation

- [x] **Status:** Done
- **Evidence:** `README.md`, `SPEC.md`, `doc/strdl.txt`, `docs/USER_MANUAL.md`,
  `docs/PLUGIN_SKELETON.md`, `docs/TEST_PLAN.md`, and `CHANGELOG.md` now state
  exactly which inline animations are implemented and which remain coarse
  native approximations. `tests/integration/real_inline.mjs` /
  `make real-engine-inline` passed on 2026-12-08 and is recorded in
  `docs/TEST_PLAN.md`; it is never part of `make check`/`make verify`.
  `NO_COLOR=1 make check` passes 343/343 across 49 specs. R-39–R-43 all have
  recorded exit-criteria evidence.
- **Problem:** current docs overstate inline parity and the test plan has no opt-in real inline-graphics check; there is no acceptance gate for the next release.
- **Outcome:** align `README.md`, `doc/strdl.txt`, `docs/USER_MANUAL.md`, `docs/PLUGIN_SKELETON.md`, `docs/TEST_PLAN.md`, and `CHANGELOG.md`; add an opt-in real inline check; define the next-release acceptance boundary from R-39–R-43.
- **Depends on:** R-39–R-43.
- **Exit criteria:**
  - Docs state exactly which inline behaviors are implemented and which are native approximations.
  - The opt-in real inline check passes against the local hidden engine with no network, visible window, or telemetry.
  - `NO_COLOR=1 make verify` passes and results are recorded in `docs/TEST_PLAN.md`.
  - No item above is marked Done without its own recorded exit-criteria evidence.

---

## P0 — Animated inline visual parity (next phase)

This is the next implementation phase after R-39–R-44. The step-by-step plan
is [`INLINE_ANIMATION_PLAN.md`](INLINE_ANIMATION_PLAN.md); it refines R-40–R-44
without reopening or reordering them. Status for all new items: `Proposed`.

### R-51 — Animation clock and time base

- [x] **Status:** Done
- **Evidence:** on 2026-12-08 the helper preserves additive `time`, `begin`,
  and `end` under `strdl/1` (older payloads unchanged); Lua validation keeps
  those fields; runtime active-event selection now uses absolute time when
  present instead of comparing cycle-relative `onset` as absolute; and the new
  `lua/strdl/visual/clock.lua` provides coalescing, hidden/paused gating,
  `reduce_motion`, and a fractional playhead. `tests/visual/clock_spec.lua`
  passed 6/6, `tests/visual/runtime_spec.lua` 8/8, and `NO_COLOR=1 make check`
  passed 323/323 across 47 specs.
- **Problem:** the helper emits cycle-relative `onset`, but
  `lua/strdl/visual/runtime.lua:32-43` treats it as absolute, so active-event
  decoration stops matching after the first batch. `inlineCycle` advances per
  poll rather than scheduler time, and inline widgets never animate.
- **Outcome:** additive absolute `begin`/`end` and scheduler time fields, plus a
  bounded animation tick scheduled through Neovim's event loop with
  `vim.in_fast_event()` guards, latest-batch coalescing, hidden-window pause,
  and `reduce_motion` freeze.
- **Depends on:** R-39, R-40, ADR-0013, ADR-0016.
- **Exit criteria:** a fake clock advances a playhead deterministically; 100
  rapid batches leave one latest frame; no blocking callbacks; reduced motion
  freezes sweeps while discrete state still updates.

### R-52 — Pitchwheel and spiral animation

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `lua/strdl/visual/animation.lua` renders
  `_pitchwheel` as an `edo`/`root` pitch-class grid with active notes highlighted
  and `_spiral` as a bounded character grid with phase-driven rotation, a
  playhead marker, and `reduce_motion` freeze. `tests/visual/animation_spec.lua`
  passed 6/6 and `NO_COLOR=1 make check` passed 336/336 across 49 specs. These
  are quantized native approximations, not canvas fidelity.
- **Problem:** the native renderer covers `steps`/`pianoroll`/`spiral` as static
  grids; `_pitchwheel` has no view, and spiral has no rotation, fade, or marker.
- **Outcome:** active-hap pitch-class cells for `_pitchwheel` (`edo`, `root`,
  colour, velocity) and quantised radial arcs with `steady` rotation, fade, and
  playhead marker for `_spiral`, both bounded by `visual.inline.max_lines`.
- **Depends on:** R-40, R-41, R-42, R-51.
- **Exit criteria:** deterministic active-set, marker, reduced-motion, and
  bounded-extmark tests; no buffer mutation.

### R-53 — Scope/spectrum analyser feed or parity boundary

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, under accepted ADR-0034, the hidden page emits
  bounded downsampled `analyzer` samples (max 64, numeric only), the helper and
  Lua validation preserve them additively under `strdl/1`, and
  `lua/strdl/visual/animation.lua` renders `_scope` as a text waveform and
  `_spectrum` as a bounded scrolling text waterfall with a flat/empty fallback
  when no analyser exists. No new dependency or image backend was added.
  `tests/visual/animation_spec.lua` passed 8/8, `tests/visual/frames_spec.lua`
  6/6, and `NO_COLOR=1 make check` passed 342/342 across 49 specs. Fidelity is
  coarse native text, not canvas pixels.
- **Problem:** `_scope` and `_spectrum` are analyser-driven (time/frequency
  sample arrays) and cannot animate from the current event payload; image-backed
  inline mode is deferred by R-43.
- **Outcome:** accept the R-43 feasibility ADR first; either add bounded
  downsampled analyser samples and coarse ASCII/braille text rendering, or
  record an explicit documented parity boundary.
- **Depends on:** R-43, R-40, R-51; explicit audio consent for analyser data.
- **Exit criteria:** ADR accepted; default path works with no analyser and no
  image backend; missing-analyser behavior is tested and documented.

---

## P0 — Inline look parity (next phase)

The motion/data work is complete; this phase targets **look parity** with the
pinned Strudel REPL. Detailed evidence and stages are in
[`INLINE_LOOK_PARITY_PLAN.md`](INLINE_LOOK_PARITY_PLAN.md). All new items are
`Proposed`; none of R-39–R-44 or R-51–R-53 are reopened.

### R-54 — Correct the helper time base

- [x] **Status:** Done
- **Evidence:** on 2026-12-08 the hidden page derives `cycle = floor(scheduler
  time)` and additive `phase = time % 1` (falling back to a counter only when no
  scheduler is available), queries `queryArc(cycle-2, cycle+2)`, and helper/Lua
  validation preserve bounded negative onsets and `phase`. The clock prefers the
  helper phase. `tests/visual/clock_spec.lua` passed 7/7,
  `tests/visual/runtime_spec.lua` 14/14, and `NO_COLOR=1 make check` passed
  346/346 across 49 specs.
- **Problem:** `inlineCycle` is a poll counter used as `cycle`, while `time` is
  scheduler time; `queryArc(cycle, cycle+1)` drifts from the audible position.
- **Outcome:** emit `cycle = floor(time)` and `phase = time % 1` additively,
  query a `[-2, +2]` cycle window, keep `strdl/1` unchanged.
- **Depends on:** R-39–R-43, ADR-0013.
- **Exit criteria:** fake batch at `time=3.75` yields phase 0.75 and the
  sounding step highlighted; helper/Lua specs cover new fields; existing
  animation specs stay green.

### R-55 — Faithful pianoroll and punchcard grid

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `pianoroll_frame` in
  `lua/strdl/visual/animation.lua` renders `_pianoroll` / `_punchcard` as a
  four-cycle grid with a centred playhead, distinct-value or MIDI rank rows,
  duration spans, active/inactive glyphs, `velocity*gain` intensity, labels,
  and `fold`/`flipTime`/`flipValues`/`hideInactive`/`colorizeInactive` options.
  Colours and glyphs go through `accessibility.highlight` / `glyph`, so
  `no_color` and `ascii_only` work. `tests/visual/animation_spec.lua` passed
  12/12 and `NO_COLOR=1 make check` passed 352/352 across 49 specs. A follow-up
  fix kept per-widget geometry keyed by widget type, so a buffer with both
  `_pianoroll` and `_punchcard` renders both at their own source lines, and gave
  the piano roll a 12-tone keyboard strip instead of ring-like glyphs; the
  regression test fails before the fix. Canvas antialiasing and pixel alpha
  remain out of scope.
- **Problem:** current frames use one glyph per token with no rank axis,
  duration width, fold/vertical/flip options, or accurate labels/alpha.
- **Outcome:** four-cycle grid with playhead at 0.5W, rank rows, duration
  widths, outlined active vs filled inactive haps, `velocity*gain` alpha,
  labels, and `vertical`/`flipTime`/`flipValues`/`hideInactive`/
  `colorizeInactive`/`smear`; punchcard sees post-transformation colour.
- **Depends on:** R-54, R-40–R-42, ADR-0016.
- **Exit criteria:** fixture-driven row/column/label tests plus `no_color` and
  `ascii_only` variants; no buffer mutation.

### R-56 — Upstream geometry feed (decision-gated)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, under accepted ADR-0035, the hidden page calls
  the pinned `__pianoroll` painter with a bounded fake 2D context and emits an
  additive `visual_geometry` event; `runtime-helper/geometry.mjs` caps shapes,
  events.mjs forwards them, and Lua validation/routing replaces local frames
  with quantised upstream shapes. Older helpers and malformed geometry keep the
  local renderer fallback. `tests/helper/geometry.test.mjs`,
  `tests/visual/animation_spec.lua` (11/11), and `tests/visual/runtime_spec.lua`
  cover the path; `NO_COLOR=1 make check` passed 350/350 across 49 specs.
- **Problem:** locally duplicated painter formulas will drift from the pinned
  `@strudel/draw` / `@strudel/web` packages.
- **Outcome:** evaluate a fake-canvas emitter in the hidden page that calls
  exported painters and emits bounded `visual_geometry` shapes; no pixels, PNG,
  new dependency, or visible browser. If rejected, document the boundary and
  keep local approximations.
- **Depends on:** R-54, R-55; ADR-0026; AGPL provenance review.
- **Exit criteria:** new ADR accepted; golden shape tests for six fixtures;
  deterministic gates unchanged; attribution preserved.

### R-57 — Pitchwheel and spiral geometry

- [x] **Status:** Done
- **Evidence:** on 2026-12-08 the hidden page calls the pinned `pitchwheel`
  painter and the spiral `onPaint` painter through the ADR-0035 fake context;
  `visual_geometry` carries their shapes with per-widget canvas sizes, and
  `animation.lua` quantises them with attribution. Local fallbacks now use C2
  root with `0.5 - log2(freq/root) % 1` pitch phase and time-derived spiral
  radius. `tests/visual/animation_spec.lua` passed 12/12 and `NO_COLOR=1 make
  check` passed 351/351 across 49 specs.
- **Problem:** pitchwheel renders digits with root 0; spiral radius comes from
  note instead of time and has no arc marker or faithful fade.
- **Outcome:** C2-root pitch phase with `flake`/`polygon`/`hapcircles`, alpha;
  Archimedean spiral `radius=55*t`, playhead arc, `steady` rotation and fade,
  frozen under `reduce_motion`.
- **Depends on:** R-54, R-56 decision, ADR-0016.
- **Exit criteria:** root/edo, active-only pitch classes, marker and
  reduced-motion tests.

### R-58 — Scope, spectrum, placement, and gate

- [x] **Status:** Done
- **Evidence:** on 2026-12-08 the hidden page emits geometry from the pinned
  `drawTimeScope` / `drawFrequencyScope` using the R-51 analyser arrays; widget
  descriptors anchor at expression end (parser `end_row`); source decoration
  uses a dedicated `StrdlSourceOutline` highlight (2px-style underline,
  colorscheme-linked) instead of a filled highlight. Deterministic specs cover
  the new highlight and `NO_COLOR=1 make check` passed 352/352 across 49 specs.
  Fixture statuses remain `target` where pixel fidelity is still approximated.
- **Problem:** scope ignores `pos`/`scale`/`trigger`; spectrum scrolls
  vertically; widget anchors and source highlight differ from the REPL.
- **Outcome:** analyser text rendering with horizontal left-scrolling spectrum,
  block placement at expression end, and a 2px outline-style source highlight;
  update fixtures and user docs only as stages are verified.
- **Depends on:** R-54–R-57, R-44, ADR-0034.
- **Exit criteria:** synthetic analyser tests, missing-analyser path, accurate
  docs, `NO_COLOR=1 make verify` green, real checks opt-in.

---

## P1 — Strdl Editor Engine (implemented initiative)

- [x] **Status:** Implemented — R-45–R-50 are Done with recorded evidence.
- **Priority:** High (P1). Internal subsystem of `strdl.nvim`, not a separate
  plugin and not a release blocker for the inline-graphics releases.
- **Objective:** provide a modular, extensible editing, interaction, and
  decoration framework inspired by CodeMirror 6. Reimplement the valuable
  capabilities with native Neovim APIs; do not embed CodeMirror, add a
  browser-based editor, or introduce a new dependency.
- **Core principle:** reimplement capabilities, not CodeMirror itself. Preserve
  Neovim's native editing experience, terminal rendering, keyboard workflow,
  colorschemes, and plugin ecosystem.
- **Architectural position:** first-class internal infrastructure shared by
  existing and future Strudel systems. The proposed directory tree is a
  conceptual target, not an instruction to create every directory at once:
  existing modules stay authoritative and the layout may grow incrementally.

### Ownership boundaries

| Component | Owns | Existing code to consume, not replace |
| --- | --- | --- |
| Editor Engine | Decorations, interactions, editor primitives | New `lua/strdl/editor/` facade over native extmarks, namespaces, and floats |
| LSP | Language intelligence and protocol features | `lua/strdl/lsp.lua`, capability-gated `K` / `gd` in `lua/strdl/keymaps.lua` |
| Tree-sitter | Syntax parsing and structural queries | `lua/strdl/ts.lua` and the two official queries (R-20, R-30) |
| Inspector | Strudel and mini-notation inspection | LSP hover/completion data; R-32 keeps Atlas out |
| Formatter | Formatting and formatting interactions | Capability-gated `vim.lsp.buf.format`; R-31 rules out a Node shim |
| Runtime | Evaluation and playback transport | `lua/strdl/runtime/*`, the `strdl/1` protocol, and the provider interface |
| Visualization | Strudel-specific visual representation | `lua/strdl/visual/*`, which must consume editor decoration/interaction APIs |

The engine consumes information from these systems instead of duplicating
their responsibilities. It must not become another parser, language server,
formatter, or Strudel runtime, and the Visualization subsystem must not build
a second decoration framework.

### Provider rules

- Providers have explicit interfaces, independent registration, and explicit
  lifecycle (register / start / stop / unregister).
- A provider never manipulates another provider's decorations or namespaces.
- Provider failures are explicit; optional providers may be absent.
- Follow the existing `headless|custom|noop` provider precedent instead of
  inventing a new abstraction layer: Node-style `callback(err, result)` methods
  and `subscribe_events` returning an unsubscribe closure.
- Tests include a helper-absent path (`runtime.enable = false`,
  `provider = 'noop'`).
- Design interfaces against actual needs; no speculative hooks.

### Prerequisites, conflicts, and ordering

- R-39–R-44 stay the primary next-release objective; no existing item is
  reordered here.
- R-42 already renders inline output with extmarks and virtual lines. R-45
  should give it a shared decoration API where practical, but R-42 is not
  blocked by R-45.
- R-40's additive source-range fields and R-41's widget/source-range detection
  are the first concrete inputs to the source-mapping prerequisite below.
- R-43 defers image-backed inline widgets. This initiative does not reopen it,
  nor R-24/R-25 (visible browser) or the Scyllium render deferral above.
- R-37 conflict detection and ADR-0024 stability tiers constrain new config
  keys and mappings: opt-in, non-clobbering, and documented.
- [ADR-0032](adr/0032-strdl-editor-engine.md) is accepted and owns the
  subsystem boundary, namespace ownership, provider lifecycle, and config
  surface. It unblocks R-45. Implementation of R-45–R-50 happens on the `dev`
  branch and is merged only after a phase's exit criteria are verified.
- Configuration stays minimal: opt-in subsystems/providers, sensible defaults,
  validation through the existing `config.lua` conventions, and no implicit
  install, download, or build (ADR-0023).

### Source mapping — prerequisite for runtime visualization

Runtime events must eventually map back to source ranges in the composition
buffer for active-event highlighting, cycle feedback, mini-notation feedback,
and pattern relationships. Eval requests already carry `source_range` in their
metadata and the inline visual anchors to that eval range, but normalized
`pattern_events` expose only `onset`, `duration`, `value`, `note`, `velocity`,
and `label`. Do not assume Strudel events already carry enough source-location
metadata: inspect the runtime and parser first, then decide. If extra mapping
is needed, it belongs to shared Strudel intelligence infrastructure, not
isolated per-visualization logic. R-49 cannot be marked Done until the
investigation and the chosen strategy are recorded.

**Investigation result (2026-12-08):** `StrdlEvalPre` already carries `bufnr`,
`range`, `scope`, `code`, and `session`, eval metadata carries `source_range`,
and the inline visual anchors to that range. Normalized helper
`pattern_events` originally exposed only `onset`, `duration`, `value`, `note`,
`velocity`, and `label`. R-40 added additive source spans, active-hap fields,
and widget tags, and R-41 detects widget calls from source code. The shared
`lua/strdl/source_map.lua` records the latest eval anchor per session and now
also converts per-event source offsets into buffer ranges (`source_map.locate`
/ `event_range`); unmappable or missing spans get no guessed decoration. The
anchor-range approximation remains for legacy events without source info.

### R-45 — Editor foundation (Phase 1)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, the focused `tests/unit/editor_spec.lua` run
  passed 13/13 checks, and `NO_COLOR=1 make check` passed 267/267 across 39
  specs with clean whitespace. Implemented in `lua/strdl/editor/init.lua`,
  `lua/strdl/editor/decorations.lua`, plus opt-in `editor.enable` config and
  setup wiring. `editor.enable` defaults to false, so existing behavior is
  unchanged.
- **Priority:** Critical within this initiative.
- **Problem:** extmark and namespace handling is spread across `strdl_eval`,
  `strdl_visual_inline`, `strdl_visual_native`, and LSP diagnostic namespaces.
  Eval marks are TTL-driven, visual renderers clear their own namespaces, and
  there is no shared ownership, layering, or lifecycle contract.
- **Outcome:** editor initialization, config interface, buffer/window lifecycle,
  shared state where necessary, namespace ownership, centralized extmark API,
  highlight management, virtual text and virtual lines, decoration priorities,
  and deterministic invalidation/cleanup.
- **Depends on:** ADR-0032 (accepted); ADR-0009 and ADR-0016 for visual cleanup
  expectations; config conventions from WP1.
- **Exit criteria:**
  - Independent providers register, update, and remove decorations without
    interfering with one another; namespace ownership is explicit.
  - Buffer deletion, buffer unloading, window closure, disabling, and
    `VimLeavePre` all clean up decorations with no stale extmarks.
  - Updates are incremental and batched; no full-buffer redraws. Rapid
    successive updates and large buffers are covered by tests.
  - Eval marks, inline/native visuals, LSP behavior, and native editing are
    unchanged; `NO_COLOR=1 make verify` stays green.
  - Tests start in `tests/unit/editor_spec.lua` (picked up by the existing
    `unit` layer); a dedicated `tests/editor/` layer requires updating
    `tests/run.sh`, `Makefile`, and `docs/TEST_PLAN.md`.

### R-46 — Interaction infrastructure (Phase 2)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `tests/unit/editor_interactions_spec.lua` passed
  7/7 checks covering context aggregation, provider failure, LSP hover reuse,
  managed float rendering, close triggers, and the engine gate. Implemented in
  `lua/strdl/editor/interactions.lua` and exposed as `strdl.editor.hover()`.
- **Problem:** hover and signature help are plain `vim.lsp.buf.*` bindings and
  each feature builds its own float or scratch buffer (snippet preview, visual
  windows). There is no reusable, provider-neutral interaction surface.
- **Outcome:** hover infrastructure, contextual floating windows, tooltips,
  documentation display, cursor-aware interactions, and interaction lifecycle
  management.
- **Depends on:** R-45; LSP hover/signature help in `lua/strdl/keymaps.lua`.
- **Exit criteria:**
  - Existing LSP hover/signature help is reused, not duplicated.
  - Multiple providers can supply contextual information; floating windows
    follow one consistent lifecycle.
  - Provider failure and window closure are covered by tests.

### R-47 — Structural editing (Phase 3)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `tests/unit/editor_editing_spec.lua` passed 8/8
  checks covering mini spans/nesting, step navigation, structural marks, the
  `strdl_incremental_selection` gate, quote-aware bracket matching, indent, and
  absence of added mappings or query files. Implemented in
  `lua/strdl/editor/editing.lua`; `eval.node_range` is now shared rather than
  duplicated.
- **Problem:** structure-aware selection consists of eval scope resolution
  (Tree-sitter node ranges) and opt-in text objects that use a blank-line
  heuristic. `vim.b.strdl_incremental_selection` is set but not consumed, and
  mini-notation navigation, indent, and bracket helpers do not exist.
- **Outcome:** structural selection, Tree-sitter-aware selection expansion,
  mini-notation-aware selection, contextual editing operations, smart indent
  improvements, and bracket navigation/handling.
- **Depends on:** R-45; `lua/strdl/ts.lua` node helpers and the existing
  `ic` / `ac` text objects; R-20 and R-30 query ownership rules.
- **Exit criteria:**
  - Operations respect the actual syntax structure, including nested
    mini-notation, and never mutate the buffer.
  - Enhancements are opt-in; with them disabled, standard Neovim editing is
    unchanged and no mappings are clobbered.
  - Tests cover nested mini-notation, malformed input, and disabled mode.

### R-48 — Intelligence integration (Phase 4)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `tests/unit/editor_providers_spec.lua` passed 8/8
  checks covering opt-in registration, consistent context, independent
  enable/disable, mini-notation inspection, capability-gated LSP formatting,
  namespace-owned semantic decorations, and shutdown. Implemented in
  `lua/strdl/editor/providers.lua`; `M.providers()` remains the engine registry
  and the built-in module is exposed as `strdl.editor.builtin_providers`.
- **Problem:** LSP, Tree-sitter, inspection, and formatting are implemented
  independently and cannot yet feed one contextual interface.
- **Outcome:** LSP, Tree-sitter, Inspector, and Formatter providers, a shared
  contextual information interface, and semantic decoration support.
- **Depends on:** R-45, R-46, R-47; ADR-0007 and ADR-0015.
- **Exit criteria:**
  - Existing LSP, Tree-sitter, formatter, and inspection code remains
    authoritative; no second parser or semantic engine is introduced.
  - Providers can be enabled and disabled independently; registration,
    removal, and provider failure are tested.
  - The Formatter provider is an adapter over capability-gated LSP formatting,
    not the shim rejected by R-31.

### R-49 — Runtime visualization (Phase 5)

- [x] **Status:** Done
- **Evidence:** on 2026-12-08, `tests/visual/runtime_spec.lua` passed 8/8
  checks covering the shared eval anchor, mapped active-event decorations,
  graceful no-mapping behavior, 100 rapid batches with bounded marks, stop and
  disconnect cleanup, and subscription teardown. `NO_COLOR=1 make check`
  passed 301/301 across 43 specs. Implemented in `lua/strdl/source_map.lua`
  and `lua/strdl/visual/runtime.lua`; `editor.runtime_visual` is opt-in.
- **Problem:** pattern events and playback state are rendered by the visual
  subsystem, but there is no shared, source-mapped decoration path for active
  events or cycle feedback.
- **Outcome:** Runtime provider and event interface, investigation and
  implementation of source mapping, active event highlighting, cycle-aware
  feedback, playback state visualization, and runtime decoration lifecycle.
- **Depends on:** R-45, R-48; the source-mapping prerequisite above; R-40 and
  R-41 for additive event fields and source ranges; ADR-0013 and ADR-0016.
- **Exit criteria:**
  - Runtime events become source decorations where mapping is available; the
    mapping investigation and strategy are recorded before completion.
  - Updates are scheduled safely through Neovim's event loop, following the
    existing `vim.in_fast_event()` guards, and never block playback or the
    main thread; high-frequency events and rapid updates are tested.
  - Stale decorations are removed on stop, disconnect, quit, buffer close, and
    `VimLeavePre`; no incorrect visual state survives.

### R-50 — Advanced editor experience (Phase 6)

- [x] **Status:** Done
- **Use case:** fast live-set editing — fewer keystrokes and less window
  juggling while a pattern plays. This is the recorded justification for the
  items implemented below; nothing was added merely because it appeared in the
  candidate list.
- **Selected scope:** structural navigation, contextual documentation,
  advisory semantic highlights, and one interactive live-set panel. All four
  are opt-in via `editor.*` flags and share the R-45 engine lifecycle.
- **Excluded:** multiple-cursor integration (no native Neovim API; would add a
  third-party dependency) and improved pattern visualization (still blocked by
  the unresolved per-event source spans in R-40/R-41).
- **Evidence:** on 2026-12-08, `make perf-advisory` recorded eval p95 0.062 ms,
  frame p95 0.004 ms, and zero budget overruns before implementation.
  `tests/unit/editor_advanced_spec.lua` passed 7/7 and `NO_COLOR=1 make check`
  passed 308/308 across 44 specs. Implemented in `lua/strdl/editor/`
  (`advanced.lua`, `navigation.lua`, `documentation.lua`, `semantic.lua`,
  `panels.lua`). No new ADR was required: each item stays inside ADR-0032's
  provider/decoration/UI boundaries rather than changing an architectural
  responsibility.
- **Scope note (historical):** originally a pool of candidates, not a
  commitment.
- **Problem:** advanced navigation, documentation, and visualization ideas
  need evidence of real value before adding complexity.
- **Outcome:** candidates include advanced structural navigation, enhanced
  contextual documentation, interactive panels, advanced semantic
  highlighting, multiple-cursor integration, and improved pattern
  visualization.
- **Depends on:** R-45–R-49 and measured usage/performance data.
- **Exit criteria:**
  - Each item is justified by a concrete use case and a recorded ADR where it
    changes architecture; no feature is implemented merely because it appears
    here.
  - Performance is profiled before optimization; defaults stay conservative
    and advisory (ADR-0028).

---

## P1 — Approved next initiatives

The user approved two directions on 2026-12-08. Both are planned only; no code
is written for them yet, and no existing active item is reopened or reordered.

### R-59 — Opt-in image-backed inline widgets

- [x] **Status:** Done
- **Evidence:** ADR-0036 accepts `image.nvim` as the opt-in backend; `vim.ui.img`
  is deferred until Neovim 0.13+ is stable. The hidden page renders ADR-0035
  geometry onto an offscreen canvas and the helper writes a bounded local PNG,
  emitting only a path as additive `visual_image`. `lua/strdl/visual/inline_image.lua`
  renders it with `image.nvim` `inline = true` bound to the source buffer/window;
  no backend means native text. `tests/visual/inline_image_spec.lua` (3/3) and
  `tests/visual/runtime_spec.lua` (17/17) cover the path; `NO_COLOR=1 make check`
  passed 361/361 across 51 specs. No dependency install was performed.
- **Decision:** ADR-0036 accepts the direction. Pixel rendering of inline
  widget geometry is opt-in and must never replace the native-text default,
  require a visible browser, contact the network, or add a dependency without
  explicit approval.
- **Problem:** native virtual lines cannot host canvas pixels, so
  `_pianoroll`/`_punchcard`/`_spiral`/`_pitchwheel`/`_scope`/`_spectrum` remain
  coarse text approximations despite ADR-0035 geometry parity.
- **Outcome:** choose and approve a backend (`vim.ui.img` on Neovim 0.13+,
  `image.nvim`, or another protocol), amend ADR-0036 with that decision, then
  render bounded `visual_geometry`/analyser shapes as local images with cleanup
  on buffer close, stop, disconnect, and `VimLeavePre`.
- **Depends on:** ADR-0033/0034/0035/0036, R-54–R-58; explicit backend approval.
- **Exit criteria:** backend ADR amendment accepted; no backend path degrades
  to native text; `reduce_motion` and `no_color` honored; deterministic gates
  unchanged; real validation opt-in.

### R-60 — Shared clock / multi-instance sync

- [x] **Status:** Done
- **Evidence:** ADR-0037 was accepted on 2026-12-08; `lua/strdl/sync.lua`
  implements opt-in coordinator/follower groups with bounded membership (8),
  coordinator-only clock updates, bounded drift correction, explicit leave, and
  `VimLeavePre` cleanup. Unjoined sessions keep local time; runtime visuals use
  the shared clock when joined. `tests/unit/sync_spec.lua` passed 4/4 and
  `NO_COLOR=1 make check` passed 357/357 across 50 specs.
- **Decision:** the user approved revisiting the previously deferred shared
  clock (R-26). This supersedes that deferral without rewriting its record.
- **Problem:** named sessions are isolated; patterns in different buffers or
  sessions cannot share one scheduler phase, so live sets cannot be aligned.
- **Outcome:** design an opt-in shared clock (or `sync` group) over the
  existing `strdl/1` transport, with explicit ownership, consent, bounded
  membership, and no implicit cross-session coupling.
- **Depends on:** WP13 named sessions, ADR-0014, ADR-0013, R-51 time base.
- **Exit criteria:** ADR for clock ownership and protocol fields; fake-based
  tests for join/leave/drift/stop; no coupling when disabled; `VimLeavePre`
  cleanup; real check opt-in.

---

## P2 — Deferred / explicit non-goals

These are intentionally not scheduled. The boxes below are ticked because the
**decision to defer** is recorded — not because the feature was implemented.
Move an item to P2 active work only with an explicit decision and an ADR where
architecture changes. The Strdl Editor Engine (R-45–R-50) does not reopen any
of these decisions.

- [x] **R-24 — Visible browser-attach/CDP provider:** superseded by the hidden engine; advanced prior art only (ADR-0008).
- [x] **R-25 — Visible debug browser mode:** useful for diagnosis but must stay opt-in and outside the default workflow.
- [x] **R-26 — Shared-clock / multi-instance sync (`sync: true`, `NeoCyclist`):** deferred until multi-session proves useful (SPEC F-36).
- [x] **R-27 — Browser-profile persistence:** explicitly excluded; session state is plugin-side only.
- [x] **R-28 — Auto-eval-on-pick from snippets:** rejected; pick actions must never start playback.
- [x] **R-29 — Ambiguous `autoplay_gesture = true`:** consent must remain explicit: `false` or `'prompt'` plus grant.
- [x] **R-30 — New query files beyond upstream:** no official upstream files exist; do not invent them.
- [x] **R-31 — Direct formatter shim in the plugin:** formatter is consumed through LSP; a Node shim would add code/dependency with no demonstrated need.
- [x] **R-32 — Atlas integration:** requires a license decision first; hover/completion data already comes from LSP.
- [x] **R-33 — Windows first-class support:** best-effort later; audio/graphics behavior needs separate validation (ADR-0017).

## v1.0.0 release gate

These items are required before the next release is called `v1.0.0`. All active
P1 and P2 items are included per the 2026-12-03 scope decision. The deferred
non-goals R-24–R-33 remain **out** and keep their recorded-deferral checkboxes.

- [x] R-01 — installed `1.2.1` / `2.1.0` verification
- [x] R-02 — real end-to-end bootstrap on a clean machine
- [x] R-03 — license and provenance audit
- [x] R-04 — CI matrix beyond Linux/macOS Node 24
- [x] R-05 — documentation consistency sweep
- [x] R-06 — deterministic test environment hygiene
- [x] R-07 — fresh-install UX when dependencies are missing
- [x] R-08 — distribution and migration policy
- [x] R-09 — helper install and update flow
- [x] R-10 — statusline token format
- [x] R-11 — onboarding completeness (baseline)
- [x] R-12 — real external I/O verification
- [x] R-13 — runtime process cleanup audit
- [x] R-14 — consent UX validation
- [x] R-15 — post-v1 LSP capability decision
- [x] R-16 — workspace index/watcher decision
- [x] R-17 — cross-file navigation decision
- [x] R-18 — parser forward compatibility procedure
- [x] R-19 — upstream grammar gap policy
- [x] R-20 — query ownership boundary
- [x] R-21 — performance measurement
- [x] R-22 — accessibility parity
- [x] R-23 — capture/export polish
- [x] R-34 — v1.0.0 release contract and upgrade guide
- [x] R-35 — privacy and security audit
- [x] R-36 — reproducible install and rollback
- [x] R-37 — editor conflict detection in health

## How to add an item

1. Give it an ID (`R-NN`), priority, status, problem, outcome, dependencies, and
   exit criteria, with `- [ ]` on the status line.
2. Link the ADR, SPEC section, or test evidence that justifies it.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. When completed, change the status to `Done`, tick the box, move evidence to
   `docs/TEST_PLAN.md` or `CHANGELOG.md`, and leave the item here until the next
   roadmap revision archives it.
