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

Open follow-ups planned for `v1.8.0` from the 2026-12-22/23 security, parity,
performance and upstream-REPL audits (R-126, R-130–R-132, R-134–R-136).
R-116–R-125 and R-133 were completed or closed by operator decision and are
linked under Completed records. R-126–R-132 were accidentally dropped by the
R-125 archive cleanup in `3ee1410` and restored here on 2026-12-23 before the
`v1.7.0` release.

#### R-126 — Chromium launch escape-hatch and CDP port policy

- [ ] **Status:** Proposed (P2, v1.8.0; operator/ADR decision).
- **Problem:** `runtime-helper/browser.mjs:303-310` forwards operator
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

#### R-130 — Upstream REPL initialization and audio-device hook parity

- [ ] **Status:** Proposed (P2, v1.8.0).
- **Problem:** The hidden page calls `web.initStrudel({ audioContext })` with
  one suspended context (`runtime-helper/public/index.html:639`), so upstream
  prebake `registerSoundfonts` is still missing; `web.getAudioDevices()` is not
  bridged and
  the sidebar device picker relies on `pactl`/`aplay`/`system_profiler`;
  `setLogger` and `evalScope` are unused; `initHydra` never enables
  `feedStrudel` (`vendor/@strudel/hydra/dist/index.mjs:8,22-25`).
- **Outcome:** Opt-in parity for soundfonts and `feedStrudel`, plus evaluation
  of `initStrudel` hooks without weakening consent, loopback-only serving, or
  the hidden-page boundary. Note: vendored `web.getAudioDevices()` calls
  `getUserMedia({ audio: true })` (`@strudel/web/dist/index.mjs:6995-7007`), so
  bridging it requires an explicit capture-consent decision.
- **Depends on:** ADR-0008, ADR-0012, ADR-0057/0060; `web.getAudioDevices()`
  in `@strudel/web@1.4.0`.
- **Exit criteria:** real-engine checks for soundfont and Hydra feed behavior,
  deterministic source/gate tests, updated `USER_MANUAL.md` §8 and §10.
- **Evidence/owner:** `runtime-helper/public/index.html`,
  `lua/strdl/audio_devices.lua`, `vendor/@strudel/repl` prebake.

#### R-131 — Widget option fidelity with upstream @strudel/draw

- [ ] **Status:** Proposed (P2, v1.8.0).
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

- [ ] **Status:** Proposed (P2, v1.8.0; requires ADR amendment).
- **Problem:** `@strudel/repl@1.4.0` registers seven widgets including `_print`
  (`index-BLT7Ytir.js:42078-42082`), plus `slider`/`markcss`, while the plugin
  excludes them (ADR-0039 R-93, ADR-0041) and ADR-0033's six-widget count was
  stale at the 1.4.0 pin (now refreshed). Live `slider()` controls were
  implemented as extmark controls with `slider.set` (ADR-0070). `_print`,
  `markcss` per-event CSS highlight, and the step/debug UI remain open. The
  console drawer and preset browser are **not** in the pinned `@strudel/*`
  packages (strudel.cc website UI consuming `strudel.log`), so there is no
  upstream console drawer to port. `_print` has a no-`el` logger path
  (`@strudel/draw/dist/index.mjs:649-665`) usable in Neovim's `:StrdlLogs`.
- **Outcome:** An explicit operator decision to keep the exclusions or approve
  `_print`-to-`:StrdlLogs` and `markcss`-to-Neovim-highlight presentation under
  a new ADR, with no managed window or text canvas renderer.
- **Depends on:** ADR-0033, ADR-0039, ADR-0041; image-only visual boundary.
- **Exit criteria:** operator decision recorded in an ADR or `SPEC.md`,
  updated reference build and `doc/strdl.txt`, and deterministic specs for
  whichever behavior is approved.
- **Evidence/owner:** `docs/adr/0039-offline-strudel-reference-data.md`,
  `scripts/build-reference.mjs`, `lua/strdl/visual/widgets.lua`.

#### R-134 — Slider control refinements

- [ ] **Status:** Proposed (P2, v1.8.0).
- **Problem:** ADR-0070 sliders refresh on `StrdlEvalPost` only (not
  `TextChanged`), `M.adjust` picks the first tracked slider on a cursor row via
  unordered `pairs` (ambiguous when several sliders share a line), and mouse
  dragging is deferred (`lua/strdl/slider.lua:347-358,422-429`).
- **Outcome:** Refresh sliders on text changes, choose the nearest slider
  column on a shared line, and optionally support mouse dragging without
  mutating buffer contents or weakening `slider.set` validation.
- **Depends on:** ADR-0070, ADR-0024; `docs/SLIDER_MANUAL.md` and
  `make slider-wizard`.
- **Exit criteria:** deterministic specs for text refresh, multi-slider line
  selection and any mouse path; operator `make slider-wizard` verdicts; no
  performance or consent regression.
- **Evidence/owner:** `lua/strdl/slider.lua`, `scripts/slider-wizard.mjs`,
  `runtime-helper/public/slider-options.mjs`.

#### R-135 — Upstream `websocket(url)` external data source decision

- [ ] **Status:** Proposed (P2, v1.8.0; requires ADR/security decision).
- **Problem:** `@strudel/repl@1.4.0` prebake includes a `websocket(url)` source
  (`dist/index.js:437`, `index-BLT7Ytir.js:176`) that opens a live WebSocket to
  arbitrary hosts; the hidden engine does not bridge or expose it.
- **Outcome:** Explicitly decide to keep it excluded (default, matching the
  local-first/no-telemetry boundary) or approve a loopback-only opt-in with
  auditable host validation.
- **Depends on:** ADR-0026 (privacy and security boundaries), ADR-0031.
- **Exit criteria:** operator decision recorded in an ADR or `SPEC.md`, plus
  deterministic specs if an opt-in surface is approved.
- **Evidence/owner:** `docs/adr/0026-privacy-and-security-boundaries.md`,
  `runtime-helper/public/index.html`.

#### R-136 — Full-window composite layer reuse

- [ ] **Status:** Proposed (P3, v1.8.0; performance follow-up).
- **Problem:** Multi-method full-window compositing allocates one fresh
  `960×540` layer canvas per painter per frame, adding ~1.7–1.9 ms median per
  extra painter (3-painter p99 15.3 ms); this remains within the 12 fps cadence
  and ADR-0068 bounds but approaches the 60 fps per-key cap.
- **Outcome:** Reuse bounded layer canvases across frames when safe, with a
  measured before/after benchmark and no frame-budget regression.
- **Depends on:** ADR-0068, `make perf-scale`, `make real-engine-perf`.
- **Exit criteria:** controlled benchmark showing reduced median/p95 composite
  paint time, deterministic specs unchanged, and updated `TEST_PLAN.md`.
- **Evidence/owner:** `runtime-helper/public/index.html`,
  `docs/TEST_PLAN.md` (final audit performance section).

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
[`docs/archive/ROADMAP-2026-12-22.md`](archive/ROADMAP-2026-12-22.md);
R-116 through R-125, completed or closed by operator decision on 2026-12-22,
are in
[`docs/archive/ROADMAP-2026-12-22-r116.md`](archive/ROADMAP-2026-12-22-r116.md),
[`docs/archive/ROADMAP-2026-12-22-r117.md`](archive/ROADMAP-2026-12-22-r117.md),
[`docs/archive/ROADMAP-2026-12-22-r118.md`](archive/ROADMAP-2026-12-22-r118.md),
[`docs/archive/ROADMAP-2026-12-22-r119.md`](archive/ROADMAP-2026-12-22-r119.md),
[`docs/archive/ROADMAP-2026-12-22-r120.md`](archive/ROADMAP-2026-12-22-r120.md),
[`docs/archive/ROADMAP-2026-12-22-r121.md`](archive/ROADMAP-2026-12-22-r121.md),
[`docs/archive/ROADMAP-2026-12-22-r122.md`](archive/ROADMAP-2026-12-22-r122.md),
[`docs/archive/ROADMAP-2026-12-22-r123.md`](archive/ROADMAP-2026-12-22-r123.md),
[`docs/archive/ROADMAP-2026-12-22-r124.md`](archive/ROADMAP-2026-12-22-r124.md)
and
[`docs/archive/ROADMAP-2026-12-22-r125.md`](archive/ROADMAP-2026-12-22-r125.md)
and
[`docs/archive/ROADMAP-2026-12-22-r133.md`](archive/ROADMAP-2026-12-22-r133.md);
R-127, R-128 and R-129, closed 2026-12-23, are in
[`docs/archive/ROADMAP-2026-12-23-r127-r129.md`](archive/ROADMAP-2026-12-23-r127-r129.md).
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
