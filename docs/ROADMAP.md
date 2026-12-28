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

Opened 2026-12-28 from a cross-project status review of the Strudel
ecosystem. Items are `Proposed` until their evidence is recorded. Earlier
`v1.8.0` follow-ups are Done and listed under Completed records.

#### R-138 — Reconcile R-137 status (P0, Blocked)

- **Problem:** The Completed record below says R-137 is Done (2026-12-26). The
  `v1.8.0` tag commit (`0844381`) adds R-137 as a blocked item. The
  cross-project plan [`PLAN_MCP_GUIDE_DOCS.md`](PLAN_MCP_GUIDE_DOCS.md) says
  Phase 3 is implemented and Phase 4 operator verdicts are pending.
- **Outcome:** One status across this file and the plan, backed by recorded
  operator verdicts.
- **Dependencies:** A `strudel-mcp` binary built from `main` (Atlas `0.2.0`).
- **Exit criteria:**
  - [ ] **Agent:** Correct the Completed wording and the plan status line to
    match the evidence that is actually recorded.
  - [ ] **Operator:** Run the Phase 4 checks in the plan (`make mcp-manual`):
    `:StrdlMcpLookup mini-notation`
    returns `source=strudel-atlas` and the bumped `dataset_version`;
    `:StrdlMcpDoc <guide-id>` shows bounded prose with attribution; `K` hover
    and reference providers are unchanged; `:checkhealth strdl` is clean.
    Record verdicts in the wizard JSONL log.

#### R-139 — Verify and release the muted runtime path (P0, In progress)

- **Problem:** `main` has unreleased work under ADR-0083: the grant commands
  (`:StrdlGrantMcpEval`, `:StrdlRevokeMcpEval`), the dedicated muted listener
  and the audit fixes. The `strudel-mcp` plan
  (`docs/development/RUNTIME_A1_PLAN.md` in that repository) records a
  2026-12-27 end-to-end check against this listener. The manual wizard
  `make mcp-runtime-manual` (5 cases) has no recorded operator verdicts.
  The audit recorded in that plan was internal to the project workflow.
- **Outcome:** Operator-verified behaviour, a recorded residual-risk
  decision, and a release grouping chosen under `docs/VERSIONING.md`.
- **Dependencies:** ADR-0083 (Accepted); `strudel-mcp` D-12 (Accepted).
- **Exit criteria:**
  - [x] **Agent:** `NO_COLOR=1 make verify` passes on the working tree (460
    helper checks and 1212 correctness checks); commit-candidate gate remains
    pending commit authorization. The CHANGELOG `Unreleased` entry matches
    shipped behaviour, and `docs/MCP_RUNTIME_MANUAL.md` matches the wizard.
  - [x] **Agent:** Fixed findings F-1..F-11, F-A1 and F-A2 and residual risk
    are recorded in ADR-0083, not in this roadmap.
  - [x] **Operator:** `make mcp-runtime-manual` recorded 5/5 passing verdicts
    (R001–R005) in `tests/fixtures/mcp-runtime-manual/results/`.
  - [x] **Operator:** Independent security re-review commissioned and
    completed 2026-12-28; no High/Critical issue, F-A1/F-A2 fixed.
  - [ ] **Operator:** Record explicit residual-risk acceptance in
    `strudel-mcp` `RUNTIME_A1_THREAT_MODEL.md` with name and date, choose the
    release grouping, and authorize the tag.

#### R-140 — Verify the live context writer (ADR-0082) (P1, Proposed)

- **Problem:** ADR-0082 is Accepted (2026-12-26) and the
  `editor.mcp.context.{enable,path}` options are validated in
  `lua/strdl/config.lua`. The 2026-12-28 review did not locate the snapshot
  writer module under `lua/`. `strudel-mcp` D-11 expects an allow-listed JSON
  snapshot at `STRUDEL_MCP_CONTEXT_FILE`. Status note (2026-12-28): recent
  commits appear to add an opt-in writer and manual wizard; verify HEAD before
  treating the "did not locate" finding as current.
- **Outcome:** Either the writer is implemented and tested against ADR-0082,
  or the ADR status and configuration are corrected.
- **Dependencies:** `strudel-mcp` D-11 consumer (R-18 in that roadmap).
- **Exit criteria:**
  - [ ] **Agent:** Locate or implement the writer. Add tests for default-off
    behaviour, the allow-list, payload bounds, atomic writes and no snapshot
    when disabled. Document new functions per `DOCUMENTATION_STYLE.md`.
  - [ ] **Operator:** Run `make mcp-context-manual` and record verdicts.

#### R-141 — Reconcile the branch flow (P1, Proposed)

- **Problem:** `main` has 14 commits that `dev` lacks, and `dev` has none that
  `main` lacks. `docs/VERSIONING.md` describes a `dev` → `main` flow.
- **Outcome:** A documented branch flow that matches the git history.
- **Exit criteria:**
  - [ ] **Operator:** Choose between fast-forwarding `dev` to `main` and
    changing the documented flow. Each Git command needs its own approval;
    none has been run.
  - [ ] **Agent:** Update `docs/VERSIONING.md` to the chosen flow.

#### R-142 — Measure live-coding responsiveness (P1, Proposed)

- **Problem:** The docs reviewed contain no p50/p95/p99 record for evaluation,
  auto-evaluation or the muted endpoint. Latency appears only in ADRs and
  archives.
- **Outcome:** A reproducible local baseline, measured before any budget is set
  (per `AGENTS.md` §12.6).
- **Exit criteria:**
  - [ ] **Agent:** Define a harness outside `check`, `verify` and CI. Record
    workloads and hardware.
  - [ ] **Agent:** Record p50/p95/p99 in the evidence owner, which is
    `docs/TEST_PLAN.md` by default.
  - [ ] **Operator:** Run the harness on the target machine. Approve any
    threshold before it gates anything.

#### R-143 — Decide on a minimal muted entrypoint (P2, Blocked)

- **Problem:** The muted browser loads the operator page, with `--mute-audio`,
  `autostart: false`, CSP and post-boot removal of audio globals, rather than a
  minimal HTML entrypoint. The `strudel-mcp` plan lists this as a known
  limitation.
- **Outcome:** A decision on a minimal entrypoint, which would reduce the
  attack surface. It changes the helper runtime, so it needs an ADR first.
- **Exit criteria:**
  - [ ] **Agent:** Write the options and trade-offs as an ADR draft.
  - [ ] **Operator:** Approve or decline.

#### R-144 — Reconcile issue #3 diagnostic hint defaults (P1, Proposed)

- **Problem:** `strudel-lsp-server` published `1.8.0` fixed `setcps`, and
  ADR-201 on its `main` branch fixes the documented Kabelsalat `S` helper.
  This plugin's default `unknown-global` and `unknown-pattern-method` hint
  remap (`lua/strdl/config.lua`) still cites all three names, while
  `docs/USER_MANUAL.md` §5.1 now describes `1.9.4` catalog gaps and links to
  archived R-117 and R-144. Only `strdl.nvim`'s `_animate` marker remains an
  editor-owned exception (server ADR-202); ADR-0085 closed the former parser
  gaps and removed the client-side `syntax-error` filter.
- **Outcome:** updated user manual and diagnostic-default comments reflecting
  what the server now resolves, with `_animate` still remapped by the client.
- **Exit criteria:**
  - [ ] **Agent:** Reconcile `USER_MANUAL.md` and `config.lua` comments
        against server ADR-188/200/201/202.
  - [ ] **Operator:** Decide whether to keep the broad hint remap for other
        runtime-injected names.

#### R-145 — Reconcile post-v1 capability wording (P2, Proposed)

- **Problem:** `SPEC.md:323-327,792-794`, `docs/USER_MANUAL.md:346-348`,
  `docs/ROADMAP.md:71-72` and `tests/harness/fake_lsp.lua:17-48` describe
  pull diagnostics and semantic-token range/delta as post-v1 or unused, but
  those behaviours were published additively in server `1.1.0` (ADR-138)
  and are negotiated only when the client requests them (server ADR-198).
- **Outcome:** conservative wording that states this plugin does not depend on
  the negotiated additions while acknowledging they are published.
- **Exit criteria:**
  - [ ] **Agent:** Update docs and note the fake-LSP capability matrix scope;
        keep negative capability assertions intact.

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

## Completed records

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
