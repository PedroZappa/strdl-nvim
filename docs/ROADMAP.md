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
- Published artifacts only: `strudel-lsp-server@1.5.0` and
  `tree-sitter-strudel@2.1.1` (ADR-0049); no vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0049).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Outstanding work — v1.0.0 readiness

All R-01–R-71 are complete and archived; none is reopened here. The items below
are the remaining work before the next release can be called `v1.0.0`. A status
line is ticked only when validation commands and results are recorded in
[`TEST_PLAN.md`](TEST_PLAN.md) or [`CHANGELOG.md`](../CHANGELOG.md).

On 2026-12-16 the operator confirmed that the v1.0.0 opt-in operator checks,
including R-78 and R-86, are complete, and explicitly deferred real external
I/O (R-79; OSC loopback and real MIDI) to post-v1.0.0. The R-78/R-86 closures
are recorded as operator attestations: the per-case JSONL logs are operator-held
and were not all available in the workspace when these items were ticked. The
Kitty/WezTerm/iTerm2 terminal matrix and the release-candidate advisory re-runs
remain recorded limitations rather than claimed evidence.

### Operator checks and widget parity at a glance

The required gate (`make check` / `make verify` / CI) never opens a browser, a
terminal image backend, or an interactive wizard. Opt-in checks are the
operator's responsibility; their results are evidence, not gates. Detail and
run commands live in [`TEST_PLAN.md`](TEST_PLAN.md) and the per-walk manuals.

| Operator check | Recorded state | Owner |
| --- | --- | --- |
| `make real-pianoroll-matrix` | Passed 2026-12-11 (41 settings) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-punchcard-matrix` | Passed 2026-12-11 (28 settings) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-scope-matrix` | Passed 2026-12-11 (13 settings) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-scope-waveform` | Passed 2026-12-11 (two live scopes) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-spectrum-matrix` | Passed 2026-12-11 (15 settings) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-spectrum-bars` | Passed 2026-12-11 (two live spectra) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-spiral-matrix` | Passed 2026-12-12 (18 settings) | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make real-engine-inline` | Passed 2026-12-10; point-in-time | R-77 |
| `make real-native-img` | Passed 2026-12-10 in Ghostty+tmux | R-85 |
| `make real-engine-smoke` / `controls` / `hydra` / `perf` | Re-run 2026-12-13 on Node 26 / Chromium 159; all passed | [`TEST_PLAN.md`](TEST_PLAN.md), R-77, R-81 |
| `make real-pitchwheel-matrix` | Passed 2026-12-13 (15 settings cases, 11 visible changes) | [`TEST_PLAN.md`](TEST_PLAN.md), R-90 |
| `make real-animate-lifecycle` | Passed 2026-12-13 (frames, shared key, cleanup; pixels identical) | [`TEST_PLAN.md`](TEST_PLAN.md), R-91 |
| `make pianoroll-parity` | Passed 2026-12-16 (27 pass, 0 fail, 0 skip, 1 note); P050 event-cap case fixed, focused rerun pending | [`TEST_PLAN.md`](TEST_PLAN.md), R-86 |
| `make punchcard-parity` | Passed 2026-12-11 (27/27 human verdicts) | [`TEST_PLAN.md`](TEST_PLAN.md), R-86 |
| `make scope-parity` | Passed 2026-12-16 (23/23 human verdicts) | [`TEST_PLAN.md`](TEST_PLAN.md), R-86 |
| `make spectrum-parity` | Passed 2026-12-16 (23/23 human verdicts) | [`TEST_PLAN.md`](TEST_PLAN.md), R-88 |
| `make spiral-parity` | Passed 2026-12-16 (22/23 in full run, S053 pass in focused rerun) | [`TEST_PLAN.md`](TEST_PLAN.md), R-89 |
| `make pitchwheel-parity` | Passed 2026-12-16 (22/23 in full run, N032 pass in focused rerun) | [`TEST_PLAN.md`](TEST_PLAN.md), R-90 |
| `make animate-parity` | Deferred for v1.0.0: upstream `Pattern.animate` still under development; do not collect verdicts until stable | [`ANIMATE_PARITY_MANUAL.md`](ANIMATE_PARITY_MANUAL.md), R-91 |
| `make visual-matrix` | Passed 2026-12-16 (12 + 54 human verdicts, 66 cases); one call per source line | [`TEST_PLAN.md`](TEST_PLAN.md), R-78 |
| `make multi-call-wizard` | Passed 2026-12-16 (21/21 human verdicts; M032 focused rerun closed the last failure) | [`MULTI_CALL_MANUAL.md`](MULTI_CALL_MANUAL.md) |
| `make sidebar-manual` | Passed 2026-12-15 (S001–S030 human verdicts) | [`TEST_PLAN.md`](TEST_PLAN.md), R-73, R-84, R-86 |
| `make external-io-manual` | Deferred to post-v1.0.0 by operator decision 2026-12-16; I001–I003 passed 2026-12-15, I004 loopback and I005 real MIDI not required for the tag | [`TEST_PLAN.md`](TEST_PLAN.md), R-79 (post-v1.0.0) |
| `make extmarks-wizard` | Passed 2026-12-15 with 2 notes (30 pass, 2 note); chord cases fixed, focused rerun pending | [`TEST_PLAN.md`](TEST_PLAN.md) |
| `make chord-audio-parity` | Wizard ready (2026-12-15); no human verdicts recorded | [`CHORD_AUDIO_PARITY_MANUAL.md`](CHORD_AUDIO_PARITY_MANUAL.md) |

| Widget | Deterministic coverage | Operator walk | Real settings check | Item |
| --- | --- | --- | --- | --- |
| `_pianoroll` | Pure window helper, contract, options spec | `pianoroll-parity` | `real-pianoroll-matrix` | Verdicts recorded 2026-12-16 (P050 rerun pending) |
| `_scope` | Pure frame helper, contract, catalog spec | `scope-parity` | `real-scope-matrix`, `real-scope-waveform` | Complete (2026-12-16) |
| `_punchcard` | Pure option helper, contract, catalog spec | `punchcard-parity` | `real-punchcard-matrix` | Complete (2026-12-11) |
| `_spectrum` | Pure frame helper, no-op contract, catalog spec | `spectrum-parity` | `real-spectrum-matrix`, `real-spectrum-bars` | Complete (2026-12-16) |
| `_spiral` | Pure options helper, geometry and catalog specs | `spiral-parity` | `real-spiral-matrix` | Complete (2026-12-16) |
| `_pitchwheel` | Pure option helper, contract and catalog specs | `pitchwheel-parity` | `real-pitchwheel-matrix` | Complete (2026-12-16) |
| `_animate` | Pure option helper, contract and catalog specs | deferred: `animate-parity` not for v1.0.0 | `real-animate-lifecycle`, `real-engine-inline` | R-91 (upstream feature under development) |

#### Manual tests still to perform (operator)

This is the current list of human-executed opt-in checks without a complete
recorded verdict. Tick a box only after its JSONL log exists and the
pass/fail/skip/note summary is recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
"No verdicts" means the wizard is deterministic-gated but no operator has
walked it; "partial" means a human walked a subset or a pre-fix build. None of
these commands is added to `make check`, `make verify`, or CI.

**Interactive wizard walks**

- [x] `make visual-matrix` — complete v1.0.0 walk over 62 combinations (six widgets, `_animate` deferred) plus 4 extras, attested by the operator on 2026-12-16 (12 + 54 verdicts across 66 cases; see the summary above and in [`TEST_PLAN.md`](TEST_PLAN.md)). The earlier C005-scope and C001 mark-placement failures were fixed and superseded; use `--ordered` only for a suspected ordering defect. Owner: R-78.
- [x] `make pianoroll-parity` — full walk recorded 2026-12-16 with 27 pass, 0 fail, 0 skip and 1 note (`tests/fixtures/pianoroll-parity/results/2026-12-16T08-08-27-540Z.jsonl`). The P050 note is tracked as a focused rerun below. Owner: R-86.
- [x] `make scope-parity` — clean full walk recorded 2026-12-16 with 23 pass, 0 fail, 0 skip, 0 note (`tests/fixtures/scope-parity/results/2026-12-16T11-25-53-326Z.jsonl`). Earlier flat-waveform, multi-line extmark and same-line analyser failures were fixed and confirmed in this run. Owner: R-86.
- [x] `make spectrum-parity` — clean full walk recorded 2026-12-16 with 23 pass, 0 fail, 0 skip, 0 note (`tests/fixtures/spectrum-parity/results/2026-12-16T11-41-04-465Z.jsonl`), closing the earlier partial pre-fix runs. Owner: R-88.
- [x] `make spiral-parity` — 22/23 cases passed in the 2026-12-16 full walk; S053-option-overload failed from an upstream blank frame (`padding: 1` inverted every arm), was changed to `0.05`, and passed in a focused rerun (`tests/fixtures/spiral-parity/results/2026-12-16T13-13-14-970Z.jsonl`). All 23 cases have passing verdicts. Owner: R-89.
- [x] `make pitchwheel-parity` — 2026-12-16 runs fixed N002 (draw only the sounding note) and N014 (large `thickness: 55` no longer dropped by the option helper); N032 was retracted and passed in a focused rerun (`tests/fixtures/pitchwheel-parity/results/2026-12-16T13-46-16-895Z.jsonl`). All 23 cases have passing verdicts. Owner: R-90.
- [ ] `make animate-parity` — deferred for v1.0.0. Upstream `Pattern.animate` is still under development and not fully testable; do not collect verdicts until it is stable. The byte-identical refresh-only frames question and R-91's visible-change criterion remain open; an agent must not relax that criterion alone. Owner: R-91.
- [ ] `make external-io-manual` — deferred to post-v1.0.0 by explicit operator decision 2026-12-16; `I004-osc-loopback` and `I005-midi-device` are no longer tag criteria. I001–I003 passed on 2026-12-15. Owner: R-79 under [Post-v1.0.0 work](#post-v100-work).

**Focused re-checks after fixes**

- [ ] Walk a 36-note pattern and confirm every note lights up once at a time, with no double marks or stutter (operator reports). Timed batches now drive one token per update at `visual.source_highlight.fps = 30`; no committed wizard case has 36 notes, so use a temporary `.strudel` buffer through `make visual-session` with `STRDL_VISUAL_FILE`.
- [ ] `node scripts/pianoroll-parity.mjs --only P050 --run` — confirm all 18 notes carry source-highlight marks and are visible. The 2026-12-16 walk noted marks stopped after 16 notes; the event and decoration caps were raised to 256 and the 18-note case was kept to prove the fix.
- [ ] `node scripts/extmarks-wizard.mjs --only E021 --run` and `--only E034 --run` — confirm the fixed chord symbols are audible and still marked; the other 30 cases passed on 2026-12-15. Adjacent T3/T4 cases can be walked with `--tier T3` / `--tier T4`.
- [x] `make multi-call-wizard` — full 21-case walk on 2026-12-16 passed 20 cases; M032 failed because declarations were out of scope in isolated captures and variable receivers had no widget anchor. Both were fixed, and the focused rerun passed (`tests/fixtures/multi-call-wizard/results/2026-12-16T18-46-38-529Z.jsonl`). Earlier fixes for M001, M012, M023 and M030 were confirmed in the same walk. All 21 cases now have passing human verdicts. Owner: R-78 adjacent visual coverage.
- [ ] `make chord-audio-parity` — first full walk of the new 11-case sound-and-mark wizard; no human verdict has been recorded for it.

**Human-in-the-loop terminal checks**

- [ ] `make real-native-img` on Kitty, WezTerm and iTerm2. Ghostty+tmux passed on 2026-12-10; those three rows and Neovim 0.11 remain untested rather than assumed. Owner: R-85.
- [ ] Release-candidate opt-in re-runs are still listed in R-86 (`real-pianoroll-matrix`, `real-scope-matrix`, `real-scope-waveform`, `real-engine-inline`, `real-native-img`) and R-81 (`perf-advisory`, `real-engine-perf`). They are command/evidence tasks rather than human-verdict walks; keep them out of the required gate.

Already complete — re-run only if the relevant code changes: `make punchcard-parity` (27/27, 2026-12-11), `make sidebar-manual` (S001–S030, 2026-12-15), `make real-audio-consent` (2026-12-15), the real settings matrices (pianoroll, punchcard, scope, spectrum, spiral, pitchwheel) plus `make real-animate-lifecycle`, and the 2026-12-13 real-engine smoke/controls/hydra/perf pass.

### P0 — release blockers

#### R-85 — Make `vim.ui.img` the first-class inline visual backend

- [x] **Status:** Done (P0, highest priority; ahead of R-72–R-84).
  All four phases of
  [`NATIVE_IMAGE_BACKEND_PLAN.md`](NATIVE_IMAGE_BACKEND_PLAN.md) are complete:
  the `vim.ui.img` renderer, config/health cutover, tmux DCS passthrough with
  pane/title offsets and reserved virtual rows, and the image.nvim sunset.
  On 2026-12-10 `make test` passed 384 checks across 51 specs, `make verify` and
  `NO_COLOR=1 make verify` were green, `make real-native-img` passed inside tmux,
  and the user confirmed in Ghostty+tmux that two piano-roll images render below
  their own lines with animation and no pane drift. Kitty, WezTerm, iTerm2 and
  Neovim 0.11 were not available for the manual matrix; those rows remain
  untested rather than assumed.
- **Problem:** Neovim 0.13 ships `vim.ui.img`, a built-in PNG/Kitty image API
  (`set`/`get`/`del`). ADR-0041 rejected it when the floor was 0.12.6 and made
  `image.nvim` the only renderer. That external backend needs local patches on
  this machine and still has fragile inline extmark/cursor behavior. The premise
  of ADR-0041 has changed.
- **Outcome:** `vim.ui.img` is the sole inline renderer for real `@strudel/draw`
  canvas frames on Neovim 0.13+. `image.nvim` is removed from implementation,
  config, docs, tests and dotfiles. Neovim 0.11/0.12 keep full audio/editing
  support with one non-modal notice and no visuals.
- **Depends on:** Neovim 0.13 `vim.ui.img` (verified present at 0.13.0),
  [ADR-0044](adr/0044-native-image-backend.md); supersedes
  [ADR-0041](adr/0041-image-only-inline-visuals.md) and R-83.
- **Exit criteria:**
  - Native renderer implements the existing renderer contract with fakes in the
    required gate; no real terminal or network is needed for gating tests.
  - Config accepts only `false` or `'vim.ui.img'`; health reports native support
    and terminal capability without blocking startup.
  - Opt-in real 0.13 check records terminal support and image placement; manual
    matrix (Ghostty+tmux, Kitty, WezTerm, iTerm2) recorded in `TEST_PLAN.md`.
  - `image.nvim` code paths, pins, patches and local fork are removed; ADR-0041
    marked superseded; `SPEC.md`, `README.md`, help, and release notes updated.
  - `NO_COLOR=1 make verify` and `git diff --check` green.
- **Evidence/owner:** [`NATIVE_IMAGE_BACKEND_PLAN.md`](NATIVE_IMAGE_BACKEND_PLAN.md),
  [ADR-0044](adr/0044-native-image-backend.md),
  [`tests/visual/`](../tests/visual/).

#### R-72 — Required CI green on Neovim 0.11 and stable 0.13

- [x] **Status:** Done (2026-12-10). Evidence: required CI run `48486240634`
  passed all four jobs at commit `867f376`; local `NO_COLOR=1 make verify`
  passed 371 checks across 51 specs. Recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md) and [`RELEASE.md`](RELEASE.md).
- **Problem (at proposal time):** the required matrix runs Linux/macOS × Neovim
  0.11/stable, but the stable job is now Neovim 0.13 and failed the two LSP
  diagnostics checks on commit `2fd5548`. The cause was an incomplete fake
  client that poisoned `vim.lsp.diagnostic` during module load; it was fixed in
  `867f376`, after which the required matrix was re-run (see evidence).
- **Outcome:** all four required jobs green at the v1.0.0 candidate commit, with
  no opt-in real browser, server, install, or network step added to the gate.
- **Depends on:** the LSP namespace guard and fake-client completion in
  `867f376`.
- **Exit criteria:**
  - Required workflow green for ubuntu/macos × Neovim 0.11/stable, Node 24.
  - `NO_COLOR=1 make verify` green locally; `git diff --check` clean.
  - Run ID, commit SHA, and matrix recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md); `RELEASE.md` blocker list updated.
- **Evidence/owner:** [`.github/workflows/test.yml`](../.github/workflows/test.yml),
  [`tests/unit/lsp_spec.lua`](../tests/unit/lsp_spec.lua).

#### R-73 — Finish the native Strudel resource sidebar

- [x] **Status:** Done (2026-12-15). Code, tests and docs are reconciled with
  ADR-0040/0041/0043, including the Case003 refinements (no redundant detail
  window on `<CR>`, hover cleanup on sidebar close/pattern open, editable
  settings, display-only network sample maps, and `:StrdlVisual` gating). The
  `make sidebar-manual` wizard was walked by an operator; all S001–S030 cases
  now have passing human verdicts recorded in `TEST_PLAN.md`.
- **Problem:** R-63 / [ADR-0040](adr/0040-strudel-resource-sidebar.md) delivered
  the sidebar (originally opt-in, now enabled by default per ADR-0043), but its
  shipped content was not reconciled with
  [ADR-0041](adr/0041-image-only-inline-visuals.md): `lua/strdl/sidebar.lua`
  still lists the retired `:StrdlVisual` command and its image-backend guide
  recommends native text, Kitty/Sixel/ueberzugpp, and tmux unicode
  placeholders. The Live set section shows only state/provider/consent, not the
  planned recent evals. `STRDL_SIDEBAR_PLAN.md` is already marked as a
  historical implementation plan. A manual UX checklist is recorded in
  `TEST_PLAN.md` and was executed on 2026-12-15 with all cases passing.
- **Outcome:** the sidebar matches ADR-0040, ADR-0041, and ADR-0043, keeps
  `reference.sidebar.enable = true` by default with no default mapping, and its
  sections, filter, doc/example actions, and teardown paths are verified.
- **Depends on:** ADR-0040, ADR-0041, archived R-62/R-63; R-80 for the wider doc
  sweep.
- **Exit criteria:**
  - Remove retired visual links/text from `lua/strdl/sidebar.lua` and point to
    the image-only workflow plus `:checkhealth strdl`.
  - Add bounded recent-eval lines to Live set, or explicitly document why they
    are omitted; keep section height and line caps bounded.
  - Reconcile [`STRDL_SIDEBAR_PLAN.md`](STRDL_SIDEBAR_PLAN.md) status and
    mapping with the archived R-63 evidence.
  - Extend [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua) so
    the new assertions fail on pre-change code; keep the default-on behavior,
    right-side placement, no-focus, cleanup, and no-evaluation assertions.
  - Record a manual interaction checklist (open/toggle, `<CR>`, `i`, `/`,
    `follow_cursor`, close/`WinClosed`/stop-state/`VimLeavePre`) in
    [`TEST_PLAN.md`](TEST_PLAN.md).
  - `NO_COLOR=1 make verify` and `git diff --check` green.
- **Evidence/owner:** [`lua/strdl/sidebar.lua`](../lua/strdl/sidebar.lua),
  [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua), ADR-0040.
- Completed sub-items:
  - [x] **Agent** — Reconciled sidebar content, docs and bounded recent-eval lines; `NO_COLOR=1 make verify` and `git diff --check` green at the release candidate.
  - [x] **Operator** — Executed `make sidebar-manual` (S001–S030) and recorded pass/fail/skip/note JSONL in [`TEST_PLAN.md`](TEST_PLAN.md); every case now has a passing verdict.
  - [x] **Agent** — Fixed each reported failure with a failures-first regression, re-ran `NO_COLOR=1 make verify`, and marked R-73 `Done` with the recorded evidence.

#### R-74 — Verify the current tooling pins with real LSP and ABI checks

- [x] **Status:** Done (2026-12-10). On this date the installed
  `strudel-lsp-server@1.4.0` passed the opt-in real LSP smoke (exact settings
  and `documentSymbol`) and the installed `2.1.1` parser passed the ABI check
  (ABI 15, both official queries, 14 active captures). Evidence recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md) and [`RELEASE.md`](RELEASE.md).
- **Problem (at proposal time):** [`RELEASE.md`](RELEASE.md) recorded real
  LSP/ABI evidence only for earlier installed versions (`1.3.0` / `2.1.1`).
  The current pins are `strudel-lsp-server@1.4.0` and
  `tree-sitter-strudel@2.1.1`; the opt-in real checks had not been re-run
  against them.
- **Outcome:** recorded opt-in evidence that the published-v1 contract still
  holds at the pinned artifacts, without changing the pins.
- **Depends on:** archived R-01/R-02; R-19 (parser forward compatibility).
- **Exit criteria:**
  - `STRDL_REAL_LSP=1 ... sh tests/integration/real_lsp.sh` attaches with the
    exact three settings keys and answers `documentSymbol`.
  - `STRDL_ABI_CHECK=1 ... sh tests/integration/abi_check.sh` passes ABI 15,
    pin `2.1.1`, and the shipped official queries.
  - Results and any exceptions recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md); the `RELEASE.md` known-limitation note
    updated.
- **Evidence/owner:** [`tests/integration/`](../tests/integration/),
  [`RELEASE.md`](RELEASE.md).

#### R-75 — Complete the v1.0.0 release artifacts

- [ ] **Status:** In progress (P0, 2026-12-15). The `v1.0.0` changelog section,
  helptag regeneration and local verification are recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md); the required CI matrix at the release commit,
  gate-item closure and tag remain. A tag must not be created before these exist.
- **Problem (at proposal time):** the release artifact checklist in
  [`RELEASE.md`](RELEASE.md) was entirely unchecked, there was no `v1.0.0`
  section in [`CHANGELOG.md`](../CHANGELOG.md), and `doc/tags` generation had
  not been verified for the release artifact.
- **Outcome:** an auditable release commit with every artifact and the green
  evidence required by the published contract.
- **Depends on:** R-72, R-73, R-74.
- **Exit criteria:**
  - `NO_COLOR=1 make verify` green on the release commit.
  - `make docs-tags` and `make clean` run; `doc/tags` generates cleanly but is
    gitignored and not shipped as a tracked release artifact.
  - Required CI matrix green at that commit (R-72).
  - `CHANGELOG.md` has a `v1.0.0` section with pins and known limitations.
  - The `RELEASE.md` checklist is ticked and v1.0.0 gate items here are `Done`
    with evidence.
  - Tag created only after the above; no tag or push is performed without
    explicit approval.
- **Evidence/owner:** [`RELEASE.md`](RELEASE.md), [`Makefile`](../Makefile),
  [`CHANGELOG.md`](../CHANGELOG.md).
- Sub-items:
  - [x] **Agent** — Added a `v1.0.0` section to [`CHANGELOG.md`](../CHANGELOG.md) with pins and known limitations.
  - [x] **Agent** — Ran `make clean` then `make docs-tags`; at that time the tracked `doc/tags` was present and unchanged. On 2026-12-17 it was removed from version control and gitignored; [`RELEASE.md`](RELEASE.md) owns the current artifact contract.
  - [x] **Agent** — Ran `NO_COLOR=1 make verify` (historical count 710/710 checks, 55 specs, docs 229 files, health green) and `git diff --check`; recorded in [`TEST_PLAN.md`](TEST_PLAN.md). The current gate is 836/836 checks across 58 specs.
  - [ ] **Operator** — Ensure the required CI matrix is green at that commit (R-72 evidence); the release commit and push need explicit approval.
  - [ ] **Agent** — Tick the remaining [`RELEASE.md`](RELEASE.md) checklist entries and mark the v1.0.0 gate items here `Done` only after the CI run and operator checks have recorded evidence.
  - [ ] **Operator** — Create the `v1.0.0` tag only after the checklist is complete; no tag or push without explicit per-command approval.

### P1 — high value before the tag

#### R-76 — Verify real audio playback with explicit consent

- [x] **Status:** Done (P1, 2026-12-15). The opt-in `make real-audio-consent`
  check grants unpersisted session audio, starts a short set without an eval
  error and stops cleanly. An operator re-ran it and confirmed audible output;
  evidence is recorded in `TEST_PLAN.md`.
- **Problem:** the opt-in engine checks verify startup, no-autostart eval, frame
  capture, cancellation, panic, and Hydra capture, but not audible playback
  after `:StrdlEnableAudio` / `strdl.grant_autoplay()`.
- **Outcome:** an opt-in local recording that real Web Audio output works after
  an explicit per-session grant, while the default stays `autoplay_gesture =
  false`.
- **Depends on:** R-72; ADR-0012, ADR-0031.
- **Exit criteria:**
  - A local, opt-in script or documented manual check grants consent and
    confirms sound from the hidden Chromium engine.
  - No consent is persisted and the deterministic gate is unchanged.
  - Result recorded in [`TEST_PLAN.md`](TEST_PLAN.md) and the `RELEASE.md`
    known-limitation note updated.
- **Evidence/owner:** [`docs/TEST_PLAN.md`](TEST_PLAN.md), ADR-0012.
- Completed sub-items:
  - [x] **Agent** — Added the opt-in `make real-audio-consent` check; it grants unpersisted session consent, starts a short set and keeps the deterministic gate unchanged.
  - [x] **Operator** — Ran the opt-in audio check, confirmed audible output and recorded the verdict in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Recorded the operator verdict in the [`RELEASE.md`](RELEASE.md) known-limitation note and marked R-76 `Done`.

#### R-77 — Re-run opt-in real-engine checks after the image-only and 0.13 changes

- [x] **Status:** Done (2026-12-13). `make real-engine-smoke`, `real-engine-inline`,
  `real-engine-controls`, `real-engine-hydra` and `real-engine-perf` were re-run
  against the local hidden engine on Node 26 / Chromium 159 with bundled assets
  and all passed. Evidence is in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem:** real inline/smoke/control/Hydra evidence is historical; the
  image-only change, per-widget canvas capture, and Neovim 0.13 compatibility
  fix have not been re-checked against the real hidden engine.
- **Depends on:** R-72; ADR-0041.
- **Outcome:** current real-engine evidence for the shipped visual and control
  paths.
- **Exit criteria:**
  - `make real-engine-smoke`, `make real-engine-inline`,
    `make real-engine-controls`, and `make real-engine-hydra` pass locally with
    bundled assets and no network fetch or visible window.
  - Results recorded in [`TEST_PLAN.md`](TEST_PLAN.md); failures reduced to
    deterministic regressions before being accepted.
- **Evidence/owner:** [`tests/integration/`](../tests/integration/).

#### R-78 — Execute the manual visual widget matrix

- [x] **Status:** Done (P1, 2026-12-16, on operator attestation). The operator
  confirmed the full v1.0.0 walk (12 + 54 human verdicts across 66 cases: 62
  combinations plus 4 extras, six widgets, `_animate` deferred). The verdict
  log is operator-held and was not present in the workspace when this item was
  closed, so this is an attestation rather than an agent-reproduced run; the
  recorded summary is in the table above and in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem (at proposal time):** [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md) and 66
  generated `.strudel` cases exist for the v1.0.0 run (six widgets; `_animate`
  deferred), but only partial human runs of the earlier seven-widget matrix had
  been recorded on 2026-12-15 (C001 passed first, then failed on a later rerun;
  C005-scope failed). Deterministic fakes cannot prove that every real canvas
  frame appears for a given combination of 1–5 graphics calls.
- **Outcome:** recorded human evidence for the six v1.0.0 widgets across the
  62 combinations plus four extras.
- **Depends on:** R-77, R-85; working native `vim.ui.img` backend and local Chromium.
- **Exit criteria:**
  - `make visual-matrix` run through the cases; JSONL result log summarised in
    [`TEST_PLAN.md`](TEST_PLAN.md).
  - Every failure either fixed with a deterministic regression test or
    explicitly documented as an environment limitation.
  - `--ordered` mode used only if an ordering-specific defect is suspected.
- **Evidence/owner:** [`docs/VISUAL_MATRIX.md`](VISUAL_MATRIX.md),
  [`scripts/visual-matrix.mjs`](../scripts/visual-matrix.mjs).
- Completed sub-items:
  - [x] **Agent** — Kept the 66 generated `.strudel` cases (62 combinations plus 4 extras) and `--ordered` mode ready, and verified the catalog structurally in the deterministic gate. `_animate` returns here only after R-91 is reopened upstream.
  - [x] **Operator** — Attested on 2026-12-16 that `make visual-matrix` was walked through the cases with passing verdicts (12 + 54 across 66 cases). The JSONL log is operator-held; no `--ordered` run was claimed.
  - [x] **Agent** — Recorded the attested summary in the recorded-state table above and in [`TEST_PLAN.md`](TEST_PLAN.md), with the earlier C001/C005 failures fixed and superseded, then marked R-78 `Done`.

#### R-80 — Final current-state documentation sweep

- [x] **Status:** Done (P1, 2026-12-14). Reconciled retired `image.nvim`
  current-state claims with ADR-0044 in `SPEC.md`, `docs/COMMANDS.md`,
  `docs/LOCAL_DEVELOPMENT.md`, `docs/RELEASE.md`, `docs/adr/README.md`,
  `docs/BACKEND_CAPABILITIES.md`, and `docs/VISUALIZATION_ENGINE_PLAN.md`;
  removed the stale R-21 pointer; cleared `Proposed` headers from completed plan
  records and the implemented skeleton; recorded the ADR-0029/0042 supersession.
  `STRDL_SIDEBAR_PLAN.md` was already historical. A deterministic text guard in
  `tests/unit/release_spec.lua` prevents regression. Evidence is in
  [`TEST_PLAN.md`](TEST_PLAN.md#documentation-consistency-sweep-r-80).
- **Problem:** the four stale visual docs locations were reconciled in
  current-state references still described the retired `image.nvim` backend as
  active, pointed real-terminal measurement at archived R-21, and left completed
  plan headers saying `Proposed`. Opt-in result counts remain point-in-time.
  Cross-document claims must agree at the release commit.
- **Outcome:** no current-state document contradicts ADR-0041/ADR-0042, the
  current pins, or the release gate.
- **Depends on:** R-73; R-74; archived R-05.
- **Exit criteria:**
  - Sweep `README.md`, `doc/strdl.txt`, `docs/USER_MANUAL.md`,
    `docs/PLUGIN_SKELETON.md`, `docs/RELEASE.md`, `docs/TEST_PLAN.md`,
    `docs/IMPLEMENTATION_PLAN.md`, and all `docs/*PLAN.md` headers for current
    vs historical wording.
  - Add a deterministic guard in
    [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua) for any
    check that can be expressed as text.
  - `NO_COLOR=1 make verify` and `git diff --check` green.
- **Evidence/owner:** [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua),
  [`TEST_PLAN.md`](TEST_PLAN.md#documentation-consistency-sweep-r-80).

#### R-84 — Tabbed native sidebar with five sections

- [x] **Status:** Done (2026-12-15). Design accepted in
  [ADR-0043](adr/0043-tabbed-native-sidebar.md); phases in
  [`SIDEBAR_TABS_PLAN.md`](SIDEBAR_TABS_PLAN.md). Phases 1–5 are implemented and
  covered by the deterministic gate; the operator tab checklist
  (`make sidebar-manual`, S001–S030) was executed with all cases passing.
- **Problem:** R-63 shipped a four-section sidebar (originally opt-in, now
  enabled by default per ADR-0043), but it has no neo-tree-like tab row and
  cannot reach local patterns, a sound bank, a runtime console, or a settings
  view. The user needs those five sections in one right-hand surface without
  new dependencies.
- **Outcome:** `strdl://sidebar` gains clickable top tabs for `patterns`,
  `sounds`, `reference`, `console`, and `settings`, with bounded local data,
  no evaluation on selection, no new dependency, and no config persistence.
  Sounds lists the hidden page's network sample maps as display-only names;
  settings edits an allowlisted set of values through a validated, session-only
  `config.set`. The default-on gate from ADR-0043 stays intact; the ADR amendment
  makes `:StrdlSidebar` focus the sidebar on open while `open()` and the floats
  remain non-focusing. A 2026-12-13 amendment adds the web REPL settings rows:
  live edits for the four reachable/plugin-equivalent knobs, read-only rows with
  Neovim equivalents for browser-only settings, and local `More Settings`,
  `Hide action buttons`, `Zen Mode` and `Reset Settings` controls (see the
  ADR-0043 amendment).
- **Depends on:** ADR-0040, ADR-0043, R-73 (manual checklist to be extended),
  R-74 for console data; archived R-62/R-63 for reference and data accessors.
- **Exit criteria:**
  - Tab row renders and switches with `<Tab>` / `<S-Tab>`, `<` / `>`, `<CR>` on
    a highlighted tab, and `<LeftMouse>`; digits are free for counted `j`/`k`
    motions. `:StrdlSidebar` leaves the cursor in the sidebar on open.
  - Patterns lists trusted workspace/`.strudel` files recursively and opens
    without evaluating; sounds stays fetch-free while showing registered network
    map names; console is read-only; settings writes only allowlisted,
    validated, session-only values.
  - `reference.sidebar.default_section` is validated; `strdl.sidebar.set_section`
    and `strdl.config.set` are exported; failures-first tests cover each section
    and settings edits.
  - `NO_COLOR=1 make verify` and `git diff --check` green; manual tab checklist
    recorded before the item is `Done`.
- **Evidence/owner:** [`docs/SIDEBAR_TABS_PLAN.md`](SIDEBAR_TABS_PLAN.md),
  [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua), ADR-0043.
- Completed sub-items:
  - [x] **Agent** — Kept the failures-first tab, section, settings-edit and web-REPL-row specs in the deterministic gate; `NO_COLOR=1 make verify` and `git diff --check` green at the release candidate.
  - [x] **Operator** — Executed the manual tab checklist via `make sidebar-manual` (S001–S030, including `<Tab>` / `<S-Tab>`, `<CR>`, `<LeftMouse>`, counted `5j`/`3k` motions, and `:StrdlSidebar` leaving the cursor in the sidebar on open) and recorded verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Resolved reported failures with regressions, then marked R-84 `Done` with the recorded verdicts.

#### R-86 — Run and record the operator opt-in checks

- [x] **Status:** Done (P1, 2026-12-16, on operator attestation). The operator
  confirmed the v1.0.0 opt-in checks are complete; the per-walk JSONL logs are
  operator-held and were not all available in the workspace when this item was
  closed. Kitty/WezTerm/iTerm2 terminal rows and the release-candidate advisory
  re-runs remain recorded limitations, not claimed evidence, and real external
  I/O was deferred to post-v1.0.0 under R-79. This closure is an operator
  attestation rather than an agent-reproduced run.
- **Problem (at proposal time):** the required gate cannot prove terminal image
  placement, live audio, or multi-widget visual behavior. `punchcard-parity`,
  `sidebar-manual` and `pianoroll-parity` had complete verdicts (the last on
  2026-12-16 with one note whose P050 fix needed a focused rerun);
  `spectrum-parity` and `scope-parity` each passed 23/23 verdicts on
  2026-12-16, as did `spiral-parity` and `pitchwheel-parity` (S053 and N032
  via focused reruns). `animate-parity`, `visual-matrix`, the new
  `chord-audio-parity` and the focused `extmarks-wizard` rerun had no complete
  recorded walk. Several real-engine checks were historical, and the newest
  scope checks had been run only on the day they were added, not at a release
  candidate.
- **Outcome:** one auditable record of every opt-in check the operator is
  expected to run, with the command, date, commit, and result (or an explicit
  environment skip). No opt-in check becomes part of `make check`, `make verify`,
  or CI.
- **Depends on:** R-77, R-78, R-84, R-85; ADR-0044.
- **Exit criteria:**
  - Run `make pianoroll-parity`, `make scope-parity`, `make visual-matrix`, and
    `make sidebar-manual` and record `pass`/`fail`/`skip`/`note` JSONL summaries
    in [`TEST_PLAN.md`](TEST_PLAN.md).
  - Re-run `make real-pianoroll-matrix`, `make real-scope-matrix`,
    `make real-scope-waveform`, `make real-engine-inline`, and
    `make real-native-img` at the release candidate; record outputs and any
    environment limitations.
  - Re-run `make real-engine-smoke`, `real-engine-controls`,
    `real-engine-hydra`, and `real-engine-perf` if R-77/R-81 are not otherwise
    closed; record the results there and link them here.
  - Every failure is either fixed with a deterministic regression test or
    recorded as an environment limitation; no opt-in command is added to the
    required gate.
  - Every unchecked item in the manual-test checklist above has a verdict log
    and a `TEST_PLAN.md` summary before this item is `Done`.
- **Evidence/owner:** [`TEST_PLAN.md`](TEST_PLAN.md),
  [`PIANOROLL_PARITY_MANUAL.md`](PIANOROLL_PARITY_MANUAL.md),
  [`SCOPE_PARITY_MANUAL.md`](SCOPE_PARITY_MANUAL.md),
  [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md).
- Closed sub-items:
  - [x] **Operator** — Attested on 2026-12-16 that `make pianoroll-parity`, `make scope-parity`, `make visual-matrix` and `make sidebar-manual` were walked with passing verdicts; summaries are recorded in the table above and in [`TEST_PLAN.md`](TEST_PLAN.md). Per-case logs are operator-held.
  - [x] **Operator** — Attested that the v1.0.0 opt-in real checks are complete; release-candidate advisory re-runs (R-81) and the Kitty/WezTerm/iTerm2 matrix are recorded as limitations rather than claimed evidence.
  - [x] **Agent** — R-77/R-81 already cover `real-engine-smoke`, `controls`, `hydra` and `perf`; real external I/O moved to post-v1.0.0 under R-79.
  - [x] **Agent** — Kept every opt-in command out of `make check`, `make verify` and CI, recorded the attestation and limitations in [`TEST_PLAN.md`](TEST_PLAN.md), then marked R-86 `Done`.

#### R-87 — Punchcard option parity and operator walk

- [x] **Status:** Done (P1, 2026-12-11). The runtime fix, pure option helper,
  deterministic specs, operator wizard, and 28-case real matrix are implemented;
  on 2026-12-11 `make real-punchcard-matrix` printed
  `PASS: 28 punchcard settings cases rendered`, and a full `make punchcard-parity`
  walk recorded 27 pass, 0 fail, 0 skip, 0 note in the gitignored log
  `tests/fixtures/punchcard-parity/results/2026-12-11T18-33-58-481Z.jsonl`.
  Evidence is in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem:** `_punchcard` is detected and gets a real canvas through
  `getPunchcardPainter({ fold: 1, ...options })`, but unlike `_pianoroll` there
  is no pure helper for wrapper-only behavior, no systematic proof that each
  documented option reaches the frame, and no operator walk or settings matrix.
  It is covered only by generic detection and multi-widget checks.
- **Outcome:** the same three-layer treatment as piano-roll: a bounded pure
  helper where the raw painter diverges from the wrapper, a deterministic spec
  for it, a progressive operator wizard, and an opt-in hidden-engine settings
  matrix with hash-based option checks.
- **Depends on:** R-85, R-86; ADR-0041, ADR-0044; pinned
  `@strudel/draw@1.2.6` behavior in
  [`INLINE_LOOK_PARITY_PLAN.md`](INLINE_LOOK_PARITY_PLAN.md).
- **Exit criteria:**
  - Documented `_punchcard()` options are forwarded or explicitly declared
    no-ops with a code comment and a deterministic test.
  - `scripts/punchcard-parity.mjs` provides tiered cases (baseline, single
    options, combinations, multiple widgets, edit/lifecycle, stress) with
    `--list/--run/--only/--tier/--resume`, gated structurally by a helper spec.
  - An opt-in `real-punchcard-matrix` evaluates every documented setting and
    requires visible option changes to differ from a baseline PNG.
  - Operator verdicts and real-matrix output are recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md); `NO_COLOR=1 make verify` and
    `git diff --check` stay green.
- **Evidence/owner:** [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [`tests/helper/pianoroll-window.test.mjs`](../tests/helper/pianoroll-window.test.mjs)
  as the pattern to follow, [`TEST_PLAN.md`](TEST_PLAN.md).

#### R-88 — Spectrum analyser parity and operator walk

- [x] **Status:** Done (P1, 2026-12-16). The pure helper, deterministic specs,
  hidden-page wiring, operator wizard, opt-in matrix and live consent check are
  implemented. `make real-spectrum-matrix` printed
  `PASS: 15 spectrum settings cases rendered` and `make real-spectrum-bars`
  printed `PASS: two spectra animate independently`; a clean
  `make spectrum-parity` walk recorded 23 pass, 0 fail, 0 skip, 0 note.
  Evidence is in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem:** `_spectrum` draws upstream frequency bars with
  `drawFrequencyScope` and reads the correct per-occurrence analyser id, but it
  had no pure helper, no deterministic proof of option forwarding, no operator
  walk, and no live real check. Upstream's separate `drawSpectrum()` waterfall
  shifts bars left by `speed` pixels across frames; our fresh per-frame canvas
  cannot accumulate that trace, so the boundary needed to be measured and
  documented rather than assumed.
- **Outcome:** the same treatment as scope: bounded pure geometry/options
  helper, deterministic specs, a progressive operator wizard, an opt-in
  settings matrix, and a live two-widget check showing each spectrum follows
  its own analyser and returns to no bars in silence. The contract is the
  rendered fscope-style bars, not the upstream scrolling waterfall, so
  `thickness`, `speed` and `smear` are explicitly proven no-ops.
- **Depends on:** R-85, R-86; ADR-0041, ADR-0044; verified `scope-frame.mjs`
  pattern in [`runtime-helper/public/`](../runtime-helper/public/).
- **Exit criteria:**
  - A pure helper mirrors the pinned frequency-bar geometry and validates/bounds
    `min`, `max`, `thickness`, `speed`, `color`, and `smear`, with explicit
    no-op proofs and safe fallbacks for non-finite values. *(Implemented.)*
  - `scripts/spectrum-parity.mjs` provides tiered operator cases including
    no-audio silence and two spectra on separate lines; its catalog is gated
    deterministically. *(Implemented.)*
  - An opt-in `real-spectrum-matrix` plus a live consent check require distinct
    widget keys, option-driven PNG differences, and silence producing no bars.
    *(Implemented; results recorded.)*
  - The `speed`/smear accumulation boundary is documented in
    [`USER_MANUAL.md`](USER_MANUAL.md) with measured evidence, not a guess.
    *(Implemented.)*
  - An operator records human verdicts from `make spectrum-parity`. *(Implemented; 23/23 recorded 2026-12-16.)*
- **Evidence/owner:** [`runtime-helper/public/spectrum-frame.mjs`](../runtime-helper/public/spectrum-frame.mjs),
  [`tests/helper/spectrum-frame.test.mjs`](../tests/helper/spectrum-frame.test.mjs),
  [`SPECTRUM_PARITY_MANUAL.md`](SPECTRUM_PARITY_MANUAL.md), [`TEST_PLAN.md`](TEST_PLAN.md).
- Completed sub-items:
  - [x] **Agent** — Kept the pure frame helper, deterministic specs, wizard, matrix and live consent check in the gate; `make check` green with the recorded verdicts.
  - [x] **Operator** — Ran `make spectrum-parity` and recorded 23 pass, 0 fail, 0 skip, 0 note in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Marked R-88 `Done` with the recorded verdicts and results.

### P2 — advisory / exploratory

#### R-81 — Refresh advisory performance evidence

- [x] **Status:** Done (P2, 2026-12-16). `make perf-advisory` and
  `make real-engine-perf` were re-run locally at commit `22ebff7` (Neovim 0.13.0,
  Node v26.15.0): eval median 0.034 ms / p95 0.077 ms, frame median 0.001 ms /
  p95 0.002 ms, 0 overruns, and a real 140-frame burst plus three heavy evals
  with bounded helper metrics. Both passed; results are recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md). No budget or fps default changed.
- **Problem:** `make perf-advisory` and real-engine frame-burst numbers are
  historical and predate the image-only change and Neovim 0.13.
- **Outcome:** current local p50/p95 baselines with no invented budgets.
- **Depends on:** R-77; ADR-0028.
- **Exit criteria:** `make perf-advisory` and `make real-engine-perf` run on the
  release candidate; medians/p95s recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md); no budget or fps default changes without a
  measurement rationale.
- **Evidence/owner:** [`Makefile`](../Makefile),
  [`docs/TEST_PLAN.md`](TEST_PLAN.md).
- Completed sub-items:
  - [x] **Agent** — Re-ran `make perf-advisory` and `make real-engine-perf` at commit `22ebff7`; recorded medians, p95s and real-engine metrics in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Changed no budget or fps default; the recorded figures stay far below the advisory budgets, so R-81 is `Done`.

#### R-82 — Windows best-effort validation

- [x] **Status:** Done (P2, 2026-12-16, as a documented best-effort result).
  Advisory dispatch run `49879615761` at `22ebff7` ran the Windows job, which
  failed before any check because PowerShell cannot parse `NO_COLOR=1 make
  verify`. No Windows behavior was validated; the job stays `continue-on-error`
  and the required matrix is unchanged. The cross-platform env-syntax fix is in
  place: CI calls `node scripts/ci-make.mjs verify` with `shell: bash` on the
  Windows job. Run `49884022309` at `dff6b3a` confirmed that the gate executes on
  Windows (781/791 checks passed); the ten platform-specific failures were fixed
  afterwards. Run `49890215585` at `fe446b4` had all required jobs green and one
  remaining Windows failure, caused by Git Bash paths passed to native Neovim;
  `scripts/nvim-dev.sh` now converts them with `cygpath`. Run `49897561478` at
  `be8283a` had all required jobs green and two advisory failures: a Windows
  symlink fixture missing libuv's `dir` flag, and an empty `VIMRUNTIME` in the
  LuaLS job. Both are fixed. Run `49898874612` at `8bc5e45` had the Windows gate
  green; the LuaLS job then exposed 499 Warning-level findings, all fixed
  locally to zero without suppression. A fresh advisory dispatch remains pending
  operator approval. Evidence is in
  [`TEST_PLAN.md`](TEST_PLAN.md) and [`RELEASE.md`](RELEASE.md).
- **Problem:** Windows is an advisory `continue-on-error` CI job; audio and
  graphics behavior has not been validated enough to gate v1.0.0 (ADR-0017).
- **Outcome:** documented advisory result on `windows-latest`, or a recorded
  decision to keep it best-effort.
- **Depends on:** R-72.
- **Exit criteria:** advisory job run with `workflow_dispatch advisory=true`;
  outcome and limitations recorded in
  [`RELEASE.md`](RELEASE.md); required matrix unchanged.
- **Evidence/owner:** ADR-0017,
  [`.github/workflows/test.yml`](../.github/workflows/test.yml).
- Closed sub-items:
  - [x] **Operator** — Approved and dispatched the advisory job with `workflow_dispatch advisory=true` (run `49879615761`, commit `22ebff7`).
  - [x] **Agent** — Recorded the outcomes and PowerShell limitation in [`RELEASE.md`](RELEASE.md) and [`TEST_PLAN.md`](TEST_PLAN.md) with the required matrix unchanged, then marked R-82 `Done` as a best-effort result. Replaced the inline env assignment with `scripts/ci-make.mjs`, added `shell: bash` to the Windows job, and fixed the path/ESM/export failures from run `49884022309` plus the MSYS-path failure from run `49890215585` and the symlink-fixture/LuaLS-runtime failures from run `49897561478` and the 499 LuaLS Warning findings exposed by run `49898874612`; a fresh dispatch is operator work, not a v1.0.0 gate.

#### R-83 — Evaluate the `vim.ui.img` backend on Neovim 0.13+

- [x] **Status:** Superseded by R-85 (2026-12-10). The user authorized making
  `vim.ui.img` first-class and sunset `image.nvim`; this evaluation item is no
  longer a separate deferral.
- **Problem (at proposal time):** `vim.ui.img` requires Neovim 0.13+, is
  experimental, and had no real terminal protocol measurement; ADR-0041 kept
  `image.nvim` as the only supported backend.
- **Outcome:** an evidence-based decision to keep the deferral or open a new ADR
  with explicit approval.
- **Depends on:** ADR-0041; R-81 for terminal measurement.
- **Exit criteria:** local experimental check recorded; no backend added to the
  required gate or default config without an ADR; decision recorded in
  [`ROADMAP.md`](ROADMAP.md) and ADR-0041 remains authoritative until then.
- **Evidence/owner:** [`RELEASE.md`](RELEASE.md), ADR-0041.

#### R-89 — Spiral painter options and operator walk

- [x] **Status:** Done (P2, 2026-12-16). The pure helper, deterministic specs,
  hidden-page wiring, operator wizard and opt-in matrix are implemented.
  `make real-spiral-matrix` printed `PASS: 18 spiral settings cases rendered`;
  a 2026-12-16 `make spiral-parity` walk passed 22 cases, and S053 passed in a
  focused rerun after its upstream blank-frame value was corrected to
  `padding: 0.05`. All 23 cases have passing human verdicts. See
  [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem:** `_spiral` reaches the upstream painter through
  `widgetPattern.spiral().queryArc(0, 0, { painters })`, but the parsed
  `widgetOptionsForFrame` were not passed to `.spiral()`, so documented settings
  such as `size`, `inset`, `steady`, `fade` and colours were ignored. Evaluating
  the full widget expression also left the REPL's own painter attached, with a
  baked canvas context and tag, so a frame was emitted that could not reflect
  user options. There was no operator walk or settings matrix; the widget
  appeared only in generic multi-widget checks.
- **Outcome:** source options reach the spiral painter, a bounded pure helper
  documents the wrapper's `size`/`size / 5` and tag behavior, and the widget
  gains the same deterministic/operator/real coverage as piano-roll and scope.
- **Depends on:** R-86, R-87 (reuse the parity harness pattern); ADR-0041,
  ADR-0044.
- **Exit criteria:**
  - Each documented option is forwarded or explicitly marked a no-op with a
    failing-then-passing deterministic test. *(Implemented: option bounds,
    polar geometry and segment setup in `spiral-options.test.mjs`.)*
  - An operator wizard covers baseline, single options, combinations, repeated
    calls, edit/lifecycle, and stress; its catalog passes structural checks.
    *(Implemented: 23-case `spiral-parity`.)*
  - An opt-in real matrix asserts a real canvas frame per call and option-driven
    PNG differences from a reference. *(Implemented; `size` changes the canvas
    dimension, and `steady` is documented as clock-only so a refresh snapshot
    is hash-identical.)*
  - Results recorded in [`TEST_PLAN.md`](TEST_PLAN.md). *(Implemented.)*
  - An operator records human verdicts from `make spiral-parity`. *(Implemented; 23/23 recorded 2026-12-16.)*
- **Evidence/owner:** [`runtime-helper/public/spiral-options.mjs`](../runtime-helper/public/spiral-options.mjs),
  [`tests/helper/spiral-options.test.mjs`](../tests/helper/spiral-options.test.mjs),
  [`SPIRAL_PARITY_MANUAL.md`](SPIRAL_PARITY_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md).
- Completed sub-items:
  - [x] **Agent** — Kept the option, geometry and catalog specs in the deterministic gate; `make check` and `make real-spiral-matrix` are green with the recorded results.
  - [x] **Operator** — Ran `make spiral-parity` and the focused S053 rerun; recorded verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Marked R-89 `Done` with the recorded verdicts.

#### R-90 — Pitchwheel painter options and operator walk

- [x] **Status:** Done (P2, 2026-12-16). The pure option helper, deterministic
  specs, hidden-page contract, operator wizard and real settings matrix are
  complete; `hapcircles` is a documented no-op in a refresh-only frame.
  Operator runs found and fixed N002 (draw only the sounding note) and N014
  (large thickness); N032 was retracted and passed in a focused rerun. All 23
  cases have passing human verdicts. See [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem:** `_pitchwheel` calls `drawModule.pitchwheel({ haps, ctx })`, so
  none of the parsed source options reach the painter. Canvas size is fixed at
  200×200, and the widget has only detection and generic frame coverage — no
  option spec, no operator walk, and no real settings matrix.
- **Outcome:** allowlisted options (`mode`, `root`, `size`, `color` where the
  pinned painter supports them) are validated and forwarded; the widget gets a
  dedicated deterministic spec, operator wizard, and real matrix.
- **Depends on:** R-86, R-87; ADR-0041, ADR-0044.
- **Exit criteria:**
  - Options are bounded by a pure helper and forwarded to the raw painter with
    explicit tests for invalid/finite fallbacks.
  - An operator wizard covers baseline, each option, combinations, multiple
    widgets, edit/lifecycle, and stress with deterministic catalog checks.
  - An opt-in real matrix requires one real frame per call and visible changes
    for each supported option; unsupported options are documented as no-ops.
  - Results recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Evidence/owner:** [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [`INLINE_LOOK_PARITY_PLAN.md`](INLINE_LOOK_PARITY_PLAN.md).
- Completed sub-items:
  - [x] **Agent** — Kept the option helper, contract/catalog specs and opt-in `make real-pitchwheel-matrix` green; `hapcircles` stays documented as a no-op in a refresh-only frame.
  - [x] **Operator** — Ran `make pitchwheel-parity` and the focused N032 rerun; recorded verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Recorded results and marked R-90 `Done`.

#### R-91 — Animate lifecycle parity and operator walk

- [ ] **Status:** Deferred for v1.0.0 (P2). Upstream `Pattern.animate` is still
  under development, so the operator wizard and matrix coverage are held until
  it is fully implemented and testable. The pure option helper, deterministic
  specs, wizard catalog and real lifecycle check are complete and passed on
  2026-12-13; frames are emitted and cleaned up with one shared `_animate:0` key.
  The pinned shim still emits byte-identical refresh-only frames (ADR-0038), so
  the visible-change criterion and human parity verdicts remain outstanding.
- **Problem:** `_animate` is plugin-specific and currently verified by a single
  real-inline frame plus generic detection. There is no operator walk for
  animation over time, edits, stop/disconnect cleanup, or several animated
  widgets in one buffer, and no systematic option checks.
- **Outcome:** documented animation contract and operator-grade evidence that
  frames change over time, stay anchored, and are cleaned up without ghosts.
- **Depends on:** R-86; ADR-0041, ADR-0044; archived animate shim evidence.
- **Exit criteria:**
  - A deterministic spec covers helper parsing and lifecycle guards; a
    progressive operator wizard covers baseline, options, multiple widgets,
    edit/lifecycle, and stress.
  - An opt-in real check records frame changes over a bounded window, one frame
    per call, and cleanup on stop/disconnect/quit.
  - Results and any terminal or upstream limitations recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md).
- **Evidence/owner:** [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [`INLINE_ANIMATION_PLAN.md`](INLINE_ANIMATION_PLAN.md).
- Remaining sub-items:
  - [ ] **Agent** — Keep the option-parse and lifecycle spec plus the wizard catalog green in the deterministic gate; re-run `make real-animate-lifecycle` at the release candidate.
  - [ ] **Operator** — Deferred: run `make animate-parity` only after upstream `Pattern.animate` is fully implemented and testable, then record human verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [ ] **Operator** — Decide whether the byte-identical refresh-only frames (ADR-0038) satisfy the visible-change exit criterion or must be recorded as an explicit limitation; an agent must not relax that criterion alone.
  - [ ] **Agent** — Record the decision, results and any terminal/upstream limitation, then mark R-91 `Done` only if the exit criteria are met.

#### R-92 — Neo-tree-like native sidebar: tree, extras, window QoL

- [x] **Status:** Done (2026-12-15). Implementation and deterministic tests were
  completed 2026-12-12; the manual sidebar checklist was executed on 2026-12-15
  with all cases passing, so the item is Done.
- **Problem:** the native sidebar (ADR-0040/0043) is a flat, bounded text surface.
  It lacks expand/collapse, explorer-style extras, and the window polish users
  expect from neo-tree. A neo-tree custom source was rejected twice because it
  needs three dependencies and an adapter.
- **Outcome:** a neo-tree-like native sidebar with hierarchical patterns,
  bounded icons/git/diagnostics/preview extras, reliable focus and resize
  behaviour, and no new dependency.
- **Depends on:** ADR-0047, ADR-0040, ADR-0043; R-73/R-84 sidebar work.
- **Exit criteria:**
  - Tree expansion persists across refresh; file rows open without evaluation;
    all output remains bounded.
  - Git status is one local fakeable call that fails soft; diagnostics cover
    open buffers only and that limit is documented; no network path is added.
  - Focus returns to the origin window on close; `winfixwidth` is set; `<CR>`
    on a file opens in the code window; toggle preserves UI state.
  - Failures-first unit tests, `NO_COLOR=1 make verify`, and `git diff --check`
    are green; manual checklist evidence recorded in `TEST_PLAN.md`.
- **Evidence/owner:** [`SIDEBAR_TREE_PLAN.md`](SIDEBAR_TREE_PLAN.md),
  [`ADR-0047`](adr/0047-neotree-like-native-sidebar.md),
  [`lua/strdl/sidebar.lua`](../lua/strdl/sidebar.lua).
- Completed sub-items:
  - [x] **Agent** — Kept the failures-first tree, extras and window-QoL specs in the gate; `NO_COLOR=1 make verify` and `git diff --check` green at the release candidate.
  - [x] **Operator** — Executed the fresh sidebar checklist via `make sidebar-manual` for S001-open, S003-detail, S006-filter, the S015 note and S024–S030, and recorded verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Resolved every reported failure with a regression and marked R-92 `Done` with clean verdicts.

#### R-93 — Reference entries for the remaining visual methods

- [x] **Status:** Done (P2, 2026-12-16). The four user-facing upstream `draw`
  methods (`pianoroll`, `pitchwheel`, `spiral`, `wordfall`) were added to the
  Visual category from the already-vendored Strudel live REPL docs. The dataset
  has 542 entries (Visual 11); helper and Lua gates passed 5/5 and 416/416, and
  the standalone reference run passed 254/254 including hover. The exact
  inclusion/exclusion rationale is in the ADR-0039 amendment and the evidence
  in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Problem (at proposal time):** the offline reference was generated from
  `core`, `pattern`, `tonal`, `webaudio` and `superdough` entries only. The
  `draw` package was filtered out, so its user-facing methods could not be
  browsed or hover-documented offline. Enabling the whole package blindly would
  also pull in internal and debugging entries without deciding what belongs in
  an editor reference. Several other `visualization`-tagged entries were
  already present in the catalogue, so no work was needed for them.
- **Outcome:** a bounded decision and implementation that adds the user-facing
  `draw` methods to the offline catalogue without changing the runtime,
  protocol or config surface.
- **Depends on:** ADR-0039 (curated Visual category amendment), ADR-0041.
- **Exit criteria:**
  - The exact upstream methods to include are listed with provenance and a
    rationale for every excluded internal or debugging entry.
  - `scripts/build-reference.mjs` and `lua/strdl/data/reference.json` carry
    them with bounded prose, examples and tags; the generated-data gate checks
    the result.
  - The sidebar Reference tab, `:StrdlReference` and the editor reference
    hover resolve the new entries, and `doc/strdl.txt` records the coverage.
  - Deterministic gates stay green with no network access, new dependency or
    protocol change.
- **Evidence/owner:** [`scripts/build-reference.mjs`](../scripts/build-reference.mjs),
  [`reference.json`](../lua/strdl/data/reference.json),
  [`ADR-0039`](adr/0039-offline-strudel-reference-data.md).
- Completed sub-items:
  - [x] **Agent** — Listed the four included methods with `live-docs.json`
    provenance and recorded every excluded internal/debugging/REPL-only entry
    with a rationale in the ADR-0039 amendment.
  - [x] **Agent** — Added `draw` to the generator with a bounded name exclusion
    for `print`, mapped the three draw filenames to the Visual category,
    regenerated the dataset offline, and added failures-first helper/Lua tests
    for data, lookup, sidebar rows and hover.
  - [x] **Agent** — Updated `doc/strdl.txt`, `USER_MANUAL.md`, `CHANGELOG.md`
    and `TEST_PLAN.md`; deterministic gates stay green with no network access,
    new dependency or protocol change.

#### R-102 — `:StrdlMetadata` command and `<leader>sM` shortcut

- [ ] **Status:** In progress (P1). Requested by the operator on 2026-12-17 for
  v1.0.0 readiness. The agent-side implementation and deterministic evidence
  are complete and recorded in [`TEST_PLAN.md`](TEST_PLAN.md#r-102-metadata-command-2026-12-17);
  the operator buffer walk remains. This is an editor command over existing
  data; it does not touch the runtime, protocol, consent or evaluation policy.
- **Problem:** `.strudel` / `.strdl` files can carry the `title`, `tags` and
  `description` keys that `lua/strdl/snippets.lua` already parses from
  `// @strdl key: value` headers, but there is no editor command or shortcut to
  add or update them. Users must know and type the dialect by hand, so songs
  are not self-describing and their metadata is not visible to the snippet
  picker without extra work.
- **Outcome:** `:StrdlMetadata` and `<leader>sM` insert or update a bounded
  `@strdl` header in the current buffer using the exact dialect the snippet
  parser reads. Invocation is explicit and undoable, cancellation is a no-op,
  and no evaluation, dependency, config key or protocol change is introduced.
- **Depends on:** the snippet metadata parser in
  [`lua/strdl/snippets.lua`](../lua/strdl/snippets.lua) (`METADATA_KEYS` and
  `parse_lines`), and the thin-command/keymap contract in
  [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5. No ADR is needed: this is a
  buffer edit behind an explicit command, not a runtime or contract change.
- **Exit criteria:**
  - `:StrdlMetadata` is a thin wrapper over `strdl.metadata(opts)`; `<leader>sM`
    calls the same API and is skipped when already bound, like the other
    `<leader>s*` mappings. No logic is duplicated in the command or keymap.
  - In a Strudel buffer the command inserts a `title` / `tags` / `description`
    header as `// @strdl key: value`; an empty optional value is omitted rather
    than written as `key: `, which the snippet parser rejects. A second run
    updates the existing values in place rather than appending a duplicate
    header. Cancelling input changes nothing.
  - Values are bounded and sanitized (no newlines or code injection); the whole
    edit is one undo step; the cursor and Tree-sitter state are preserved;
    nothing is evaluated. A non-Strudel buffer is refused with a non-modal
    notice.
  - A failures-first spec proves the resulting lines are accepted by the
    snippet parser, and covers insert, update, idempotency, cancel,
    sanitization, undo, an occupied `<leader>sM`, and the non-Strudel refusal.
  - [`COMMANDS.md`](COMMANDS.md), [`USER_MANUAL.md`](USER_MANUAL.md),
    [`doc/strdl.txt`](../doc/strdl.txt) and the command table in
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) record the command and mapping.
  - `NO_COLOR=1 make verify` and `git diff --check` are green; no opt-in real
    browser, server, network or install step enters the required gate.
- **Evidence/owner:** [`lua/strdl/snippets.lua`](../lua/strdl/snippets.lua),
  [`lua/strdl/commands.lua`](../lua/strdl/commands.lua),
  [`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua), [`COMMANDS.md`](COMMANDS.md).
- Sub-items:
  - [x] **Agent** — Added `strdl.metadata(opts)`, the command wrapper, the
    `<leader>sM` mapping (skipped when taken) and failures-first specs. Fixed
    `has_buffer_map` to expand `<leader>` via `maparg` after the occupied-map
    regression failed. Focused gate: 288 checks across 5 specs, 0 failures;
    final `NO_COLOR=1 make verify`: 830/830 checks, 58/58 specs;
    `git diff --check` clean.
  - [x] **Agent** — Updated the command/keymap reference docs and the snippet
    dialect note in the same change; headless enumeration confirms 39 commands.
  - [ ] **Operator** — Confirm in a real `.strudel` buffer that the header is
    inserted, updated in place and undoable, and that cancelling changes
    nothing; record the walk in [`TEST_PLAN.md`](TEST_PLAN.md).

#### R-104 — Command shortcuts own their keys in a Strudel buffer

- [x] **Status:** Done (2026-12-17). Explicit operator decision supersedes the
  "skipped when already bound" wording in R-102 and the `<leader>sG` fallback:
  while a Strudel buffer is active, its command mappings override conflicting
  global and buffer-local mappings.
- **Problem:** a global or buffer-local mapping owned by another plugin could
  take over a Strudel command shortcut, or push the first set to `<leader>sG`,
  so the documented shortcut did not work in the buffer where it matters.
- **Outcome:** `strdl.keymaps.setup` installs each command mapping as a
  buffer-local mapping unconditionally, so it wins over global mappings and
  replaces conflicting buffer-local ones for that buffer only. The first set is
  always `<leader>sg`. Capability-gated LSP mappings stay gated, and opt-in
  `ic`/`ac` text objects keep their non-clobbering policy.
- **Depends on:** the buffer-local keymap contract in
  [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5. No runtime, protocol, consent
  or config change.
- **Exit criteria:** failures-first specs prove an occupied `<leader>sM` and
  `<leader>sg` are replaced, a conflicting global mapping is overridden in the
  buffer, no `<leader>sG` fallback is installed, and text objects still preserve
  existing mappings. Reference docs and the cheatsheet no longer advertise the
  fallback. `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua),
  [`tests/unit/lsp_spec.lua`](../tests/unit/lsp_spec.lua),
  [`tests/unit/metadata_spec.lua`](../tests/unit/metadata_spec.lua),
  [`TEST_PLAN.md`](TEST_PLAN.md).

### Explicitly deferred for v1.0.0

These remain out of scope and require an explicit decision to reopen:

- Visible browser-attach/CDP provider — superseded by the hidden engine
  ([ADR-0008](adr/0008-hidden-headless-engine.md), non-goal R-24).
- Neo-tree sidebar source — deferred by ADR-0040; needs its own ADR.
- Post-v1 LSP pull diagnostics and semantic-token delta negotiation —
  [ADR-0007](adr/0007-published-lsp-v1-contract.md), ADR-0029.
- Alternate terminal backends (Kitty/Sixel/canvas) and text fallbacks —
  [ADR-0041](adr/0041-image-only-inline-visuals.md), archived R-71. The
  renderer-free core from ADR-0042 has no presentation adapter.
- Hydra visual surface in Neovim — hidden-engine-only
  ([ADR-0021](adr/0021-hydra-local-assets.md), ADR-0041). Planned post-v1 as
  [R-95](#r-95--full-hydra-integration-in-neovim); reopening it needs the new
  ADR and explicit decision recorded there.
- Vendoring Strudel samples — network sample maps are accepted under
  [ADR-0031](adr/0031-network-sample-maps.md); `strudel-atlas` stays excluded
  until its license is resolved ([ADR-0025](adr/0025-license-and-provenance-audit.md)).

## Post-v1.0.0 work

These are planned improvements, not release blockers. They do not gate
`v1.0.0` and require an explicit decision to pull forward into the readiness
work above.

#### R-79 — Verify real export and I/O paths

- [ ] **Status:** Deferred to post-v1.0.0 (P2) by explicit operator decision
  2026-12-16; not a release blocker. The opt-in real WAV export and fake-peer
  OSC/MIDI checks are implemented and recorded in `TEST_PLAN.md`, and the
  `make external-io-manual` wizard is prepared. I001–I003 passed on 2026-12-15;
  `I004-osc-loopback` and `I005-midi-device` (or an explicit environment skip)
  remain for a post-v1.0.0 operator walk.
- **Problem:** WAV/PNG/event export and OSC/WebMIDI are covered with fakes; real
  external devices remain opt-in and unverified. Real WAV rendering against
  bundled Strudel assets is already verified.
- **Outcome:** local, opt-in evidence that explicit export and I/O gates work
  end to end, with default-off behavior unchanged.
- **Depends on:** archived R-12/WP11; ADR-0019.
- **Exit criteria:**
  - A local WAV export against bundled Strudel assets produces a valid file.
  - Fake-peer or real-device smoke records OSC/WebMIDI attempts only when
    explicitly enabled.
  - No network service, telemetry, or real device is added to the required gate;
    results recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Evidence/owner:** [`tests/io/`](../tests/io/),
  [`tests/integration/`](../tests/integration/).
- Sub-items:
  - [x] **Agent** — Added `make real-export-wav` against bundled Strudel assets (valid RIFF/WAVE file), `make io-fake-peers` for OSC/MIDI/export gates and the opt-in `make external-io-manual` wizard; none is part of the required gate.
  - [ ] **Operator** — Walk `I004-osc-loopback` and `I005-midi-device` (or record an explicit environment skip) in a post-v1.0.0 operator session.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) with default-off behavior unchanged and mark R-79 `Done` after the operator entry.

#### R-94 — Export tab in the sidebar

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** the tabbed sidebar exposes patterns, sounds, reference, console
  and settings (R-84, ADR-0043), but export is reachable only through
  `:StrdlExportWav`, `:StrdlExportPng`, `:StrdlExportEvents` and the
  `strdl.export` API. A user browsing the sidebar cannot see which export kinds
  are enabled, where files go, or the result of an action without leaving that
  surface.
- **Outcome:** a sixth `export` tab that presents the existing WAV/PNG/event
  export gates as a bounded, local view with explicit actions, reusing the
  current provider commands and config. No new dependency, protocol version,
  network path or implicit write is introduced.
- **Depends on:** R-73, R-84, R-92 (sidebar implementation and manual
  checklist); R-79 (real export/IO verification); ADR-0040, ADR-0043, ADR-0047
  (sidebar), ADR-0019 (I/O gates).
- **Exit criteria:**
  - A sixth `export` section is added to `SECTIONS` in
    `lua/strdl/sidebar.lua`, validated by `reference.sidebar.default_section`,
    reachable through the existing tab navigation (`<Tab>` / `<S-Tab>`, `<` /
    `>`, `<CR>`, `<LeftMouse>`), and shown in the help hints and section docs.
  - The tab shows only bounded local data — enabled kinds from
    `runtime.io.export` and the configured `dir` — with no fetch, no implicit
    export on open/selection and no new persistent config keys.
  - Actions delegate to `api.export_wav` / `api.export_png` /
    `api.export_events`; disabled kinds are shown as unavailable and respect
    the existing consent and capability gates.
  - Failures-first specs in
    [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua) cover the
    new tab, bounded rendering and action delegation; the
    `make sidebar-manual` wizard gains export cases with recorded operator
    verdicts before the item is `Done`.
  - [`doc/strdl.txt`](../doc/strdl.txt) and
    [`USER_MANUAL.md`](USER_MANUAL.md) record the tab and ADR-0043's section
    list is amended; `NO_COLOR=1 make verify` and `git diff --check` stay green.
    No opt-in command enters the required gate.
- **Evidence/owner:** [`lua/strdl/sidebar.lua`](../lua/strdl/sidebar.lua),
  [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua), ADR-0043.

#### R-95 — Full Hydra integration in Neovim

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Hydra runs in the hidden engine with locally vendored AGPL assets
  ([ADR-0021](adr/0021-hydra-local-assets.md)) and the hidden page tags its WebGL
  canvas `data-strdl-source=hydra` / `data-strdl-view=hydra`; the opt-in
  `make real-engine-hydra` check captures a real PNG. But ADR-0041 removed the
  `hydra` visual stream and all managed windows, leaving only inline
  `@strudel/draw` frames rendered by `vim.ui.img` (ADR-0044). There is no Hydra
  visual surface in Neovim: `initHydra` output exists only inside the hidden
  page, which the current docs state explicitly
  ([`USER_MANUAL.md`](USER_MANUAL.md), [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md),
  [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md)).
- **Outcome:** a real, opt-in `hydra` visual source that captures the tagged
  WebGL canvas as bounded `visual_image` PNG frames and renders them inline in
  Neovim through `vim.ui.img`, with source selection, snapshot/export, health
  reporting and cleanup. No new dependency, network fetch, protocol version or
  vendored-asset change; failures (no WebGL, unsupported terminal) are explicit
  and never produce text fallbacks.
- **Depends on:** ADR-0009 (in-Neovim visual pipeline), ADR-0021 (local Hydra
  assets), ADR-0041 and ADR-0044 (image-only, `vim.ui.img`); R-85, R-77 (real
  engine evidence), R-79 (export), R-93 (reference entries). This reopens the
  "Hydra visual surface in Neovim" deferral below and therefore needs a new
  ADR amending the no-Hydra-stream/no-managed-window parts of ADR-0041 plus an
  explicit decision before implementation.
- **Exit criteria:**
  - A new accepted ADR records the reversal and confirms `vim.ui.img` as the
    renderer; the deferral bullet below points at this item, and no completed
    ADR is silently rewritten.
  - The helper emits source-tagged `visual_image` frames from the Hydra canvas
    with bounded dimensions, sequence/timestamp and a local PNG path only; no
    network path and an explicit error when WebGL is unavailable.
  - Neovim exposes a `hydra` source in `visual.show` / `:StrdlVisual`, renders
    those frames inline via `vim.ui.img`, supports local PNG snapshot/export,
    and cleans up frames on stop/disconnect/quit; capture is opt-in and off by
    default with the existing visual gating unchanged.
  - Deterministic fakes cover the helper event schema, source selection,
    bounding, gating and cleanup; no real browser, WebGL, window or network is
    added to `make check`, `make verify` or CI.
  - The opt-in `make real-engine-hydra` check is extended to prove a real Hydra
    frame reaches the Neovim inline rendering path; an operator records a manual
    verdict and results in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [`USER_MANUAL.md`](USER_MANUAL.md), [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md),
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md), [`COMMANDS.md`](COMMANDS.md) and
    [`doc/strdl.txt`](../doc/strdl.txt) describe the new source, health reports
    Hydra/WebGL capability, and `NO_COLOR=1 make verify` and `git diff --check`
    stay green with the pins unchanged.
- **Evidence/owner:** [`lua/strdl/visual.lua`](../lua/strdl/visual.lua),
  [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [ADR-0021](adr/0021-hydra-local-assets.md), [ADR-0041](adr/0041-image-only-inline-visuals.md),
  [ADR-0044](adr/0044-native-image-backend.md).

#### R-96 — Send Strudel audio to a DAW or external input

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Strudel output is Web Audio inside the hidden Chromium; there is
  no "send audio to a DAW" protocol. In practice the path is the system audio
  device: the plugin already exposes an output-device picker and
  `multi_channel_orbits`, and OSC/WebMIDI are opt-in control outputs, but there
  is no documented, verified workflow for routing Strudel into Ableton or any
  other DAW through a virtual/output device (BlackHole or Loopback on macOS,
  JACK or a PulseAudio sink on Linux), and no guidance on per-orbit
  multichannel routing. The operator identified this as the clearly useful
  half of the DAW-audio request.
- **Outcome:** an opt-in, default-off, documented send path from the hidden
  engine to a DAW or other external input using the existing device and orbit
  config, with one recorded operator result. No protocol version, dependency,
  network path or implicit device change is introduced.
- **Depends on:** R-79 (real export/IO verification), R-94 (sidebar export
  view); [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (audio consent);
  the `audio_device_name` and `multi_channel_orbits` config in
  [`SPEC.md`](../SPEC.md).
- **Exit criteria:**
  - [`USER_MANUAL.md`](USER_MANUAL.md) and [`RELEASE.md`](RELEASE.md) document
    a concrete send workflow for Linux and macOS using the existing output
    device picker and `multi_channel_orbits`, including what is default-off
    and that no audio is routed implicitly.
  - A deterministic text guard in
    [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua) keeps the
    documented workflow consistent with the shipped config keys.
  - An opt-in operator check records audible Strudel output reaching a DAW or
    virtual sink on at least one platform, or an explicit environment skip;
    the result is recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
  - `NO_COLOR=1 make verify` and `git diff --check` stay green; no opt-in
    command enters the required gate.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md), ADR-0019, ADR-0008.
- Sub-items:
  - [ ] **Agent** — Document the send workflow and add the failures-first
    deterministic text guard; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Walk the opt-in check with a DAW or virtual sink and
    record the verdict (or an environment skip).
  - [ ] **Agent** — Record the result in [`TEST_PLAN.md`](TEST_PLAN.md) and
    mark R-96 `Done` only after the exit criteria are met.

#### R-97 — Receive external audio from a DAW into Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Receiving is useful but narrower than sending: Strudel's core
  pattern language has no general audio-in, but its Kabelsalat engine accepts
  external audio as a signal — `K(...)` with `audioin()` is documented in the
  shipped offline reference (`lua/strdl/data/reference.json`) and the pinned
  `@strudel/web@1.3.0` bundle implements `AudioIn` with
  `navigator.mediaDevices.getUserMedia()`. That lets a DAW feed Strudel's
  effects and modular graphs rather than replacing DAW mixing or sequencing.
  In our hidden/headless Chromium this is unverified: it would require a
  capture-device permission and a real or virtual input device, which is a new
  permission surface beyond the existing audio-output grant.
- **Outcome:** an evidence-based decision, and, if feasible, an opt-in,
  consent-gated path that feeds DAW/virtual-input audio into Strudel through
  `K(audioin()...)` in the hidden engine, with explicit platform and latency
  limitations. If the headless path is not viable, document that limitation
  rather than claiming support.
- **Depends on:** R-96 (output/device routing), R-79, R-93/ADR-0039
  (offline reference already carries `K`/`audioin`), pinned
  `@strudel/web@1.3.0`; [ADR-0008](adr/0008-hidden-headless-engine.md),
  ADR-0012 (consent). A capture-consent decision needs an explicit operator
  decision and a new ADR; no completed ADR is silently rewritten.
- **Exit criteria:**
  - An evaluation records, with evidence from the pinned bundle and the
    offline reference, exactly which Strudel constructs accept external audio
    and states that the core pattern language has no general audio-in; the
    finding and its usefulness boundary are recorded in
    [`USER_MANUAL.md`](USER_MANUAL.md) or a new ADR.
  - If implemented: capture is opt-in and default-off with an explicit
    per-session grant, never an implicit `getUserMedia()` call; the hidden
    engine is given a capture device only when enabled; deterministic fakes
    cover gating, cleanup and failure, with no real browser, window, capture
    device or network in `make check`, `make verify` or CI.
  - An opt-in operator check records a signal path from a DAW or virtual input
    into `K(audioin()...)` with audible output, or an explicit environment
    skip/limitation; results are recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md).
  - Platform setup (BlackHole/Loopback, JACK) and headless/latency limitations
    are documented with no new dependency or protocol version;
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md),
  [`reference.json`](../lua/strdl/data/reference.json) (`K`/`audioin`),
  [`vendor/@strudel/web/dist/index.mjs`](../runtime-helper/public/vendor/@strudel/web/dist/index.mjs),
  ADR-0008, ADR-0012.
- Sub-items:
  - [ ] **Operator** — Decide whether headless capture consent is in scope;
    accept the new ADR before any implementation.
  - [ ] **Agent** — Record the supported-construct evaluation and limits, then
    implement only the opt-in, default-off, failure-first path with
    deterministic fakes; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Walk the opt-in capture check or record an explicit
    environment skip/limitation.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-97 `Done` only after the exit criteria are met.

#### R-99 — Send MIDI, OSC and other control data from Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** The plugin already has opt-in OSC output (helper WebSocket to a
  local host/port) and WebMIDI output (`:StrdlConfigureOsc`,
  `:StrdlConfigureMidi`), and R-79 owns their real-device verification. But
  Strudel's wider send surface is undocumented and unverified here: upstream
  documents `.midi()` with `midiport`, `midichan`, `midicmd` (MIDI clock and
  transport), `control`/`ccn`/`ccv`, `midimaps`, `progNum`, `sysex`, `midibend`
  and `miditouch`, plus pattern `.osc()` for SuperDirt/OSC peers; several of
  these appear in the shipped offline reference. The two OSC paths (helper
  WebSocket vs Strudel's `.osc()`) are easily confused, and it is not recorded
  which methods actually run in the hidden engine at the pinned versions.
- **Outcome:** a documented, opt-in, default-off send surface that states
  exactly which MIDI/OSC send methods are reachable at the pinned versions and
  why the others are absent, reusing the existing consent and I/O gates. R-79
  stays the real-device verification item; this item does not duplicate it.
- **Depends on:** R-79 (real export/IO verification), R-93/ADR-0039 (offline
  reference coverage), R-101 (evaluation of sources not yet exposed);
  [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  ADR-0008 (hidden engine), ADR-0012 (consent); the pins in
  [`runtime-helper/package.json`](../runtime-helper/package.json).
- **Exit criteria:**
  - [`USER_MANUAL.md`](USER_MANUAL.md), [`doc/strdl.txt`](../doc/strdl.txt)
    and the offline reference distinguish the helper WebSocket OSC path from
    Strudel `.osc()`, and list the MIDI send methods that are reachable at the
    pinned versions; unavailable ones are labelled with the reason
    (browser-only, needs an external OSC server, not vendored) rather than
    documented as working.
  - MIDI clock/transport and CC send, if reachable, are documented as opt-in
    with their target device; no enable persists across sessions and no device
    or network target is contacted unless explicitly configured.
  - Deterministic fakes and a text guard in
    [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua) cover the
    documented claims; no real device, browser or network enters the required
    gate. One opt-in operator check records a real MIDI or OSC send (or an
    environment skip) and links to R-79's results instead of repeating them.
  - `NO_COLOR=1 make verify` and `git diff --check` stay green; no opt-in
    command enters the gate.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md), [`reference.json`](../lua/strdl/data/reference.json),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  ADR-0019.
- Sub-items:
  - [ ] **Agent** — Evaluate each documented send method against the pinned
    bundle and offline reference, then document the supported set and add the
    failures-first deterministic guard; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Record one opt-in real MIDI or OSC send, or an explicit
    environment skip, cross-linking R-79 evidence.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-99 `Done` only after the exit criteria are met.

#### R-100 — Receive MIDI input into Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Strudel can receive MIDI upstream: `midin()` exposes MIDI CC as
  a pattern signal and `midikeys()` exposes notes and velocities, while the
  pinned Kabelsalat bundle provides `midifreq`, `midigate`, `midivel` and
  `midicc` ugens that call `initMidi()` on `Midi*` nodes. The plugin's
  `configureMidi` already calls `navigator.requestMIDIAccess()` but only gates
  output; there is no input config, consent path, offline-reference coverage
  or verification. Hidden-engine feasibility (permission, device enumeration,
  fixed note length for `midikeys`) is unverified.
- **Outcome:** an opt-in, default-off, explicitly granted MIDI input path into
  the hidden engine with documented supported constructs and limits, or a
  recorded limitation if it is not viable. No implicit port is opened.
- **Depends on:** R-99 (shared MIDI send/document surface), R-79, R-93/ADR-0039
  (reference provenance rules), pinned `@strudel/web@1.3.0` and its
  `@strudel/midi@1.3.0` dependency in
  [`runtime-helper/package.json`](../runtime-helper/package.json);
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (consent),
  ADR-0019. New config or protocol keys need an explicit operator decision
  and an ADR; no completed ADR is silently rewritten.
- **Exit criteria:**
  - An evaluation records which input constructs actually run in the hidden
    engine at the pins (`midin`, `midikeys`, Kabelsalat MIDI ugens) and their
    limits (no implicit port open, fixed note length, channel filtering); the
    finding is recorded in [`USER_MANUAL.md`](USER_MANUAL.md) or a new ADR.
  - Enabling MIDI never implicitly opens an input port: capture is opt-in,
    default-off and granted per session, with cleanup on stop/disconnect and
    `VimLeavePre`. Deterministic fakes cover gating, failure and cleanup; no
    real device, browser or window enters `make check`, `make verify` or CI.
  - Curated MIDI input entries with upstream provenance are added to the
    offline reference under R-93's rules; no API is invented or guessed.
  - An opt-in operator check records a controller feeding a pattern (or an
    explicit environment skip) with results in [`TEST_PLAN.md`](TEST_PLAN.md).
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`index.html`](../runtime-helper/public/index.html),
  [`reference.json`](../lua/strdl/data/reference.json),
  [`USER_MANUAL.md`](USER_MANUAL.md), [`TEST_PLAN.md`](TEST_PLAN.md),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  ADR-0008, ADR-0012.
- Sub-items:
  - [ ] **Operator** — Decide the input consent/config shape and accept a new
    ADR before any implementation.
  - [ ] **Agent** — Record the supported-construct evaluation and limits, add
    curated reference entries and failures-first fakes, then implement only
    the opt-in path; keep `NO_COLOR=1 make verify` and `git diff --check`
    green.
  - [ ] **Operator** — Walk the opt-in MIDI input check or record an explicit
    environment skip.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-100 `Done` only after the exit criteria are met.

#### R-101 — Evaluate other live-coding data sources

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** The request covers "any other useful data for live coding", but
  support differs sharply by source and version. Upstream documents gamepads
  (`gamepad()`), device motion and MQTT send-only; Kabelsalat exposes
  `mouseX`/`mouseY` and `clock(bpm)`/`cc` controls; MIDI clock and transport
  are documented as **output** (`midicmd`) with no documented slave mode.
  Crucially, upstream documents no OSC receive path, and the plugin's
  [`osc.mjs`](../runtime-helper/osc.mjs) controller is output-only. An OSC
  input bridge or MQTT input would be a new capability, not a config toggle.
- **Outcome:** an evidence-based decision on which additional sources are
  available at the pinned versions and feasible in the hidden/headless engine;
  implement only approved, opt-in, default-off sources, or record the
  limitation explicitly.
- **Depends on:** R-99 (send surface), R-100 (input consent decision),
  [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (consent);
  pins in [`runtime-helper/package.json`](../runtime-helper/package.json).
- **Exit criteria:**
  - An ADR or evaluation section records, with upstream and pinned-bundle
    evidence, the send/receive status of OSC, MQTT, gamepad, device motion,
    mouse controls and clock sync; it states plainly that OSC receive and MQTT
    receive are not upstream Strudel features and would need a new bridge.
  - Any implemented source is opt-in, default-off, explicitly granted,
    bounded and fakeable, with no new dependency, protocol version, network
    path or real device in the required gate; anything else is recorded as a
    limitation with rationale.
  - The result is reflected in [`USER_MANUAL.md`](USER_MANUAL.md) and
    [`doc/strdl.txt`](../doc/strdl.txt); deterministic checks cover any
    documented catalog or config claim, opt-in evidence for anything
    implemented is recorded in [`TEST_PLAN.md`](TEST_PLAN.md), and
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md), [`osc.mjs`](../runtime-helper/osc.mjs),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  [Strudel Input Devices](https://strudel.cc/learn/input-devices/),
  [Strudel Device Motion](https://strudel.cc/learn/devicemotion/), ADR-0019.
- Sub-items:
  - [ ] **Agent** — Record the source-by-source evaluation and the OSC/MQTT
    receive boundary with evidence from the pinned bundle and upstream docs.
  - [ ] **Operator** — Decide which, if any, sources are in scope and approve
    the ADR for each new bridge or capability.
  - [ ] **Agent** — Implement only approved sources behind opt-in gates with
    failures-first fakes and docs; keep `NO_COLOR=1 make verify` and
    `git diff --check` green, record limits, and mark R-101 `Done` only after
    the exit criteria are met.

#### R-103 — `:StrdlScaffold` song-structure template command

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker). Operator
  decision 2026-12-17: a hybrid `arrange` timeline plus individually evaluable
  sections, a fixed template edited by hand in the buffer, and post-v1 scope.
  This item records the design only; it does not authorize implementation.
- **Problem:** a multi-section composition requires recreating top-level
  pattern declarations and section boundaries by hand. The existing scopes can
  evaluate a chosen section, but fragment eval uses `should_hush = false`, so
  successive manual evals layer rather than replace; a timed sequence of
  sections has to be built from scratch every time.
- **Outcome:** an explicit, undoable buffer edit that inserts a bounded
  scaffold: named top-level sections (`intro`, `verse`, `chorus`, `outro`)
  with placeholder pattern bodies, plus one upstream
  `arrange([cycles, section], ...)` call with editable cycle counts (e.g.
  `arrange([4, intro], [8, verse], [8, chorus], [4, outro])`). One whole-buffer
  eval plays the sections in cycle order; each section stays evaluable on its
  own via `<leader>se` / `:StrdlEval node|line|selection` for live jamming. No
  automatic evaluation, consent grant, config key, dependency or protocol
  change.
- **Depends on:** the `arrange` entry in the pinned offline reference
  (`lua/strdl/data/reference.json`, source `pattern/pattern.mjs`) and the eval
  policy in [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5 (`buffer` →
  `should_hush = true`, fragments → `false` with top-level declarations
  prepended). Follows the R-102 command/keymap shape; deliberately does not
  read or write `@strdl` metadata. No ADR is needed: this inserts valid
  Strudel source and adds no API. A future channel/transition design would
  need an ADR and real-engine evidence.
- **Design boundary (explored and rejected here):** `d1` / `d2` channel
  switching and a `transition` method are not in the pinned offline reference;
  the `Pattern#set` entry is a field-override combinator (`a.set(b)`), not a
  channel setter. A channel-based scaffold is therefore out of scope for this
  item and must not be documented as working.
- **Exit criteria:**
  - `:StrdlScaffold` is a thin wrapper over `strdl.scaffold(opts)`; `<leader>sC`
    calls the same API and is skipped when already bound. Inserting the
    template never evaluates, never requests consent and never starts a set.
  - The command inserts a fixed, bounded template at the cursor in one undo
    step: four named top-level sections with placeholder bodies and an
    `arrange` block whose cycle counts are plain editable numbers. No prompt;
    a non-Strudel buffer is refused with a non-modal notice.
  - A deterministic safety/parse check proves the template is valid, bounded
    Strudel source at the pins. An opt-in real-engine check records that one
    whole-buffer eval schedules the four sections in cycle order; failure is
    recorded as a limitation rather than claimed as support.
  - Docs state the layering boundary: fragment eval keeps `should_hush = false`,
    so evaluating single sections in sequence stacks them and manual switching
    needs `:StrdlHush`; the `arrange` block is the single-eval timeline.
  - Failures-first specs cover insertion, one-step undo, keymap conflict, the
    non-Strudel refusal, template bounds and the absence of evaluation;
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
  - [`COMMANDS.md`](COMMANDS.md), [`USER_MANUAL.md`](USER_MANUAL.md),
    [`doc/strdl.txt`](../doc/strdl.txt) and the command table in
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) record the command and mapping;
    the opt-in result is recorded in [`TEST_PLAN.md`](TEST_PLAN.md). No opt-in
    command enters the required gate.
- **Evidence/owner:** [`reference.json`](../lua/strdl/data/reference.json)
  (`arrange`), [`lua/strdl/eval.lua`](../lua/strdl/eval.lua) (fragment
  composition), [`lua/strdl/commands.lua`](../lua/strdl/commands.lua),
  [`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua), [`TEST_PLAN.md`](TEST_PLAN.md).
- Sub-items:
  - [ ] **Agent** — Record the template shape and its parse/safety proof, then
    add the API, command and `<leader>sC` mapping with failures-first specs;
    keep `NO_COLOR=1 make verify` and `git diff --check` green.
  - [ ] **Agent** — Update the command/keymap docs and the section-layering
    note in the same change; keep the channel/transition rejection explicit.
  - [ ] **Operator** — Run the opt-in real-engine check at the pins and walk
    the scaffold in a real `.strudel` buffer; record the verdict or an explicit
    limitation in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [ ] **Agent** — Mark R-103 `Done` only after that evidence exists.

#### R-105 — Typed JSDoc annotations and advisory JavaScript type checking

- **Status:** Proposed (2026-12-17). **Priority:** P1.
- **Problem:** the 96 non-vendored `.js`/`.mjs` files carry doc blocks but
  JSDoc type tokens were not validated; `object`, `*`, `Function` and bare
  `function` hide shape and nullability errors at the helper protocol and
  consent boundaries. The Lua side already has typed annotations, a
  zero-dependency checker and an advisory type job.
- **Outcome:** typed JSDoc enforced by `make docs-check`, a pinned advisory
  TypeScript checker for JavaScript, and — only after triage — an approved
  strict type gate. Detail and phases live in
  [`JS_TYPED_ANNOTATIONS_PLAN.md`](JS_TYPED_ANNOTATIONS_PLAN.md); the tooling
  decision is [ADR-0054](adr/0054-typed-js-tooling.md).
- **Depends on:** pinned `typescript@6.0.3` and `@types/node@22.20.1` in
  `runtime-helper/package-lock.json`, the `jsconfig.json` project config, and
  operator approval for any required-gate change. No tool may enter
  `make check`, `make verify` or CI without that approval (ADR-0023, ADR-0050).
- **Exit criteria:**
  - [x] **Agent** — Extend `scripts/check-doc-comments.mjs` to validate JSDoc
    type tokens, `@param` presence, `@returns` and `@module` agreement; add
    failures-first fixtures in `tests/helper/doc-comments.test.mjs`.
  - [x] **Agent** — Normalise the non-vendored JS vocabulary (`unknown`,
    `Callable`, `Record`) and document it in
    [`DOCUMENTATION_STYLE.md`](DOCUMENTATION_STYLE.md).
  - [x] **Agent** — Extend `docs-check` to named helpers nested inside other
    functions; only inline anonymous callbacks remain exempt.
  - [x] **Agent** — Pin the two devDependencies, add `jsconfig.json`,
    `types/js-strdl.d.ts` and the advisory `make types-check` target.
  - [x] **Agent** — Add the `advisory-js-types` CI job behind
    `workflow_dispatch advisory=true` with `continue-on-error`; leave the
    required matrix untouched.
  - [ ] **Operator** — Dispatch the advisory job once and record its run ID
    and finding count in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Agent** — Replace advisory `object` tokens with named `@typedef`
    shapes at the protocol, consent and session boundaries and triage the
    strict `tsc` baseline to zero (2283 → 0 across four waves).
  - [x] **Operator** — Approved adding strict `tsc` to `make check`,
    `make verify` and the required CI matrix; recorded in the ADR-0054
    amendment.
- **Evidence/owner:** [`TEST_PLAN.md`](TEST_PLAN.md) records the local baseline
  (2192 findings before the vocabulary sweep, 2283 after) and the gate policy;
  [`JS_TYPED_ANNOTATIONS_PLAN.md`](JS_TYPED_ANNOTATIONS_PLAN.md) owns phases.

## Deferred and completed work

- Recorded non-goals (R-24–R-33), the v1.0.0 release gate, every completed item
  R-01–R-60 and the completed R-61/R-62/R-63/R-64/R-65/R-66/R-67/R-68/R-69/R-70/R-71 records are preserved in
  [`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md). They
  are not reopened here. R-61's phased breakdown remains in
  [`REAL_CANVAS_INLINE_PLAN.md`](REAL_CANVAS_INLINE_PLAN.md), R-62's in
  [`STRUDEL_REFERENCE_PLAN.md`](STRUDEL_REFERENCE_PLAN.md), R-63's in
  [`STRDL_SIDEBAR_PLAN.md`](STRDL_SIDEBAR_PLAN.md), and R-64's in
  [`IMAGE_ONLY_VISUAL_PLAN.md`](IMAGE_ONLY_VISUAL_PLAN.md).
- Windows best-effort support, the `vim.ui.img` migration (superseding the old
  deferral), and advisory-only real-terminal performance data are tracked as
  R-82, R-85, and R-81 in
  [`Outstanding work`](#outstanding-work--v100-readiness) rather than left
  unscheduled. They do not gate v1.0.0 without an explicit decision.
- Recorded non-goals R-24–R-33 and the current deferrals above remain in
  [`RELEASE.md`](RELEASE.md), [`TEST_PLAN.md`](TEST_PLAN.md), and the ADRs.
  Reopen one only with an explicit decision and a new item here.

## How to add an item

1. Give it an ID (`R-NN`, starting after R-71), priority, status, problem,
   outcome, dependencies, and exit criteria, with `- [ ]` on the status line.
2. Link the ADR or test evidence that justifies it; keep detail in the owning
   document instead of duplicating it here.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. On completion, move evidence to `docs/TEST_PLAN.md` or `CHANGELOG.md`, mark
   the item `Done`, and archive it at the next roadmap revision.
