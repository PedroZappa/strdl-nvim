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
- Published artifacts only: `strudel-lsp-server@1.9.4` (ADR-0085) and
  `tree-sitter-strudel@3.0.2` (ADR-0084); no vendored grammar or parser binary.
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
- LSP pull diagnostics and semantic-token delta negotiation — published
  additively by `strudel-lsp-server@1.1.0` (server ADR-138/198) but not
  requested or depended on by this plugin;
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

Opened 2026-12-28 from a cross-project status review of the Strudel
ecosystem. Items are `Proposed` until their evidence is recorded. Earlier
`v1.8.0` follow-ups are Done and listed under Completed records.

#### R-146 — Server release pin coordination (P2, Proposed)

- **Problem:** This plugin pins `strudel-lsp-server@1.9.4` (ADR-0085), which
  upgraded the bundled grammar to `tree-sitter-strudel@3.0.2` and formatter to
  `strudel-formatter@0.3.1`. Server `main` may carry further A-1 narrow
  formatting edits (ADR-196), A-2/A-5 hardening and CI, and issue #3's
  Kabelsalat `S` fact (ADR-201); verify which are included in `1.9.4` before
  treating any as unreleased.
- **Outcome:** a pin-bump decision only after a separate server release
  authorization, plus verification of narrow `TextEdit` cursor/undo behaviour
  and `S` hover/completion in this client.
- **Exit criteria:**
  - [ ] **Operator:** Approve a future server release and the resulting pin
        bump here.
  - [ ] **Agent:** Exercise formatting and `K(...)` diagnostics after the bump.

#### R-147 — Global mixer preset with per-instrument sends (P2, Proposed)

- **Problem:** `:StrdlEffect` appends one vetted effect suffix to one
  instrument ([ADR-0089](adr/0089-formatted-effect-preview.md),
  `lua/strdl/effects.lua`, `lua/strdl/effects_apply.lua`). That is a
  per-instrument insert chain, not a DAW-style mixer: there is no named global
  preset, no shared effect bus, and no way to send several instruments to the
  same chain at different levels without duplicating effect code per binding.
- **Outcome:** an opt-in, extensible global mixer preset that declares named
  global effect-chain buses (for example delay, hall, saturation) and assigns
  each instrument an independent send level per bus, including zero (dry).
  One preset must drive multiple instruments at different send degrees on the
  same bus, while the current single-instrument chain workflow stays intact.
  User extension stays bounded to vetted chains, never arbitrary user code.
- **Dependencies / decisions:** pinned Strudel and hidden-runtime evidence for
  shared Web Audio bus routing versus parallel stem composition (no invented
  upstream send API); an ADR choosing the bus model, preset storage and
  extension format, and `config_version = 1` compatibility
  ([`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md), ADR-0008, ADR-0012, ADR-0023);
  opt-in wizard coverage in [`MIXER_MANUAL.md`](MIXER_MANUAL.md).
- **Exit criteria:**
  - [x] **Operator:** Approve the mixer architecture ADR (bus model, preset
        extension format, config contract) before implementation (ADR-0094,
        2026-12-30).
  - [x] **Agent:** Record authoritative pinned-runtime evidence and the bus
        choice in that ADR; verify no speculative Strudel send API is exposed.
  - [x] **Agent:** Implement the preset and per-instrument sends with vetted
        chains only, adding deterministic specs, the opt-in real-engine check
        and opt-in human wizard cases via `scripts/menu.mjs`.
  - [x] **Agent:** Verify no regression in `:StrdlEffect`, slider sync, audio
        consent gating and `NO_COLOR=1 make verify`; record exact commands and
        results (1317/1317 checks, `make real-mixer` 6/6).
  - [ ] **Operator:** Walk `make mixer-wizard` (6 cases) and record verdicts
        before closing R-147.

## Completed records

- R-142 — Measure live-coding responsiveness (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r142.md`](archive/ROADMAP-2026-12-29-r142.md).
- R-143 — Decide on a minimal muted entrypoint (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r143.md`](archive/ROADMAP-2026-12-29-r143.md).
- R-139 — Verify and release the muted runtime path (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r139.md`](archive/ROADMAP-2026-12-29-r139.md).
- R-145 — Reconcile post-v1 capability wording (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r145.md`](archive/ROADMAP-2026-12-29-r145.md).
- R-144 — Reconcile issue #3 diagnostic hint defaults (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r144.md`](archive/ROADMAP-2026-12-29-r144.md).
- R-141 — Reconcile the branch flow (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r141.md`](archive/ROADMAP-2026-12-29-r141.md).
- R-140 — Verify the live context writer (ADR-0082) (Done 2026-12-28):
  [`ROADMAP-2026-12-28-r140.md`](archive/ROADMAP-2026-12-28-r140.md).
- R-138 — Reconcile R-137 status (Done 2026-12-28):
  [`ROADMAP-2026-12-28-r138.md`](archive/ROADMAP-2026-12-28-r138.md).
- R-137 — Read full Strudel guide docs from MCP (Done 2026-12-26):
  [`docs/archive/ROADMAP-2026-12-26-r137.md`](archive/ROADMAP-2026-12-26-r137.md).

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
R-126, closed 2026-12-23, is in
[`docs/archive/ROADMAP-2026-12-23-r126.md`](archive/ROADMAP-2026-12-23-r126.md);
R-130, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r130.md`](archive/ROADMAP-2026-12-24-r130.md);
R-131, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r131.md`](archive/ROADMAP-2026-12-24-r131.md);
R-132, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r132.md`](archive/ROADMAP-2026-12-24-r132.md);
R-134, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r134.md`](archive/ROADMAP-2026-12-24-r134.md);
R-135, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r135.md`](archive/ROADMAP-2026-12-24-r135.md);
R-136, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r136.md`](archive/ROADMAP-2026-12-24-r136.md);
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
