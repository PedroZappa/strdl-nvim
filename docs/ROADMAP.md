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
- Published artifacts only: `strudel-lsp-server@1.8.0` and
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

All `v1.8.0` follow-ups from the 2026-12-22/23 security, parity, performance
and upstream-REPL audits (R-126, R-130–R-132, R-134–R-136) are Done, alongside
R-116–R-125 and R-133, and are linked under Completed records. R-126–R-132 were
accidentally dropped by the R-125 archive cleanup in `3ee1410` and restored
here on 2026-12-23 before the `v1.7.0` release.

#### R-137 — Read full Strudel guide docs from MCP (In progress, P2)

- [ ] **Status:** In progress (P2; post-`v1.8.0`). Phase 0 decisions and Phases
  1–2 (`strudel-atlas 0.2.0`, `strudel-mcp` guide resources) were verified on
  2026-12-26; Phase 3 client and `:StrdlMcpDoc` are implemented. Phase 4
  operator end-to-end verdicts are pending.
- **Problem:** `lua/strdl/mcp.lua` only supports `tools/call` for
  `strudel_lookup` and `strudel_inspect`, and `:StrdlMcpLookup` prints bounded
  summaries; full Strudel guide prose and attribution cannot be read in Neovim
  without duplicating Atlas data in Lua.
- **Outcome:** opt-in `resources/list`, `resources/read` and `M.doc(id_or_uri)`
  in `lua/strdl/mcp.lua`, plus `:StrdlMcpDoc <id|uri>` exposed through
  `lua/strdl/api.lua`, rendering bounded prose with source and attribution.
  `editor.mcp` stays disabled by default; LSP `K` hover and the offline
  reference (ADR-0039) stay authoritative.
- **Depends on:** parent
  [`PLAN_GUIDE_DOCS.md`](../PLAN_GUIDE_DOCS.md) Phase 0 operator decisions
  (page scope, distribution route, UI surface, MCP access method) and Phases
  1–2 (`strudel-atlas`, `strudel-mcp`), now verified.
  [`docs/PLAN_MCP_GUIDE_DOCS.md`](PLAN_MCP_GUIDE_DOCS.md) owns the Phase 3
  implementation tasks.
- **Agent:** extend `mcp.lua`, `commands.lua` and `api.lua`; add fake-transport
  specs in `tests/unit/mcp_spec.lua`; update `doc/strdl.txt`,
  `docs/COMMANDS.md`, `docs/MCP_MANUAL.md` and `docs/PLUGIN_SKELETON.md`;
  keep `make docs-check` and `make types-check` green.
- **Operator:** approve Phase 0 decisions and supply the built `strudel-mcp`
  binary path; run `STRDL_MCP_COMMAND=... make mcp-manual` and record human
  verdicts for `:StrdlMcpLookup`, `:StrdlMcpDoc`, `K` hover and
  `:checkhealth strdl`.
- **Exit criteria:** `NO_COLOR=1 make check`, `NO_COLOR=1 make verify`,
  `tests/run.sh` (including new MCP resource specs), `make docs-check` and
  `make types-check` green; Phase 4 operator end-to-end verdicts recorded with
  environment skips separated from failures.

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
