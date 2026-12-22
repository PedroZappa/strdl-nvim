# R-62 — offline Strudel reference data: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** R-62 in
[`ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md);
design authority
[ADR-0039](../../adr/0039-offline-strudel-reference-data.md). **Historical
implementation plan; all phases completed 2026-12-09 and amended 2026-12-13.**
No package is installed by `setup()` or the test gate.

**Goal:** make the published `@strudel/reference` function catalogue available
to Neovim as opt-in, offline context for hover, without changing the hidden
runtime, the `strdl/1` protocol, or the LSP contract.

**Completed 2026-12-09:** all phases passed their exit criteria; verification
commands and results are in [`TEST_PLAN.md`](../../TEST_PLAN.md), and the
archived
roadmap record is in
[`archive/ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md).

**Amended 2026-12-13:** the user approved refreshing the generated dataset to
v2 from the newer Strudel REPL docs so hover shows tags, argument types, return
types and all documented examples. This phase is historical implementation
record, not a proposed next phase; see the ADR-0039 amendment and
[`TEST_PLAN.md`](../../TEST_PLAN.md) for evidence.

**Non-goals:** no second hover engine replacing LSP, no network access, no
browser-side lookup, no CodeMirror- or superdirt-only entries, no `vim.ui.img`
or visual changes, and no new required dependency in `setup()` or the test gate.

## Mapping to the roadmap

| Item | Role | State |
| --- | --- | --- |
| R-62 | Owns this work; phases below refine it | Done (archived 2026-12-09) |
| ADR-0039 | Design authority and approval gate | Accepted (2026-12-09; amended 2026-12-13) |
| ADR-0024 | Opt-in-stable / experimental API tiers | Accepted dependency |
| ADR-0025 | License and provenance inventory | Accepted; audit complete |
| ADR-0032 | Provider-based editor engine, namespace ownership | Accepted dependency |
| ADR-0013 | `strdl/1` additive contract | Unchanged — no protocol work |
| R-39–R-44, R-54–R-58 | Inline parity baseline | Completed; not reopened |
| R-32 (Atlas) | License resolved as AGPL-3.0-or-later; not vendored | Not reopened |

## Phase 0 — Evidence and approval

1. Record what LSP hover/completion already supplies for a sample of functions
   and which reference fields would add value (params, examples, synonyms).
2. Approve vendoring `@strudel/reference@1.2.2` and accepting ADR-0039.

**Exit:** ADR accepted; vendoring explicitly approved; no source changes yet.

## Phase 1 — Vendor and generate the data artifact

**Files:** `runtime-helper/package.json`, `runtime-helper/vendor-strudel.mjs`,
`scripts/build-reference.mjs`, `Makefile`, new generated data file.

1. Add an exact optional pin `@strudel/reference: 1.2.2` to the helper
   `package.json`; do not run `npm install` in the required gate.
2. Extend `vendor-strudel.mjs` to copy the package `dist`, `package.json`, and
   its AGPL `LICENSE` into `public/vendor/@strudel/reference/`.
3. Add `scripts/build-reference.mjs`: read the vendored `dist/index.mjs`,
   extract its embedded JSON array, and write a filtered dataset under
   `lua/strdl/data/` containing only `core`, `webaudio`, `tonal`, `mini`, and
   `transpiler` entries. Drop CodeMirror-only and `superdirtOnly` entries,
   keep `name`, `longname`, `synonyms`, `description`, `params`, `examples`,
   and `meta.filename`, and record source version and transformation notes.
4. Add an opt-in `make reference-refresh` target that runs the generation;
   keep it out of `check`, `verify`, and CI.

**Exit:** generated artifact is deterministic, bounded, and carries provenance;
vendored `LICENSE` is present; no network or install occurs in gates.

## Phase 2 — Lua reference module and editor provider

**Files:** `lua/strdl/reference.lua`, `lua/strdl/editor/providers.lua`,
`lua/strdl/config.lua`, `lua/strdl/init.lua`.

1. `strdl.reference` lazily decodes the generated JSON once, indexes function
   names and synonyms, and exposes a bounded lookup for the word under cursor.
   Malformed or missing data is an explicit no-op with a diagnostic, not an
   error that breaks editing.
2. Add a built-in `reference` context provider that appends short description,
   parameters, and at most one example to `strdl.editor.hover()` output. LSP
   hover remains authoritative and is never overridden.
3. Gate with `editor.providers.reference = false` (default) and validate the new
   key through the existing config conventions (ADR-0024).

**Exit:** no reference data is read or registered by default; hover output with
the provider disabled is byte-identical to today's behavior.

## Phase 3 — Tests

1. `tests/unit/reference_spec.lua`: lookup by name/synonym, missing/malformed
   data, bounded output, lazy load, and cleanup.
2. `tests/unit/editor_providers_spec.lua`: opt-in registration, independence
   from other providers, hover composition, and shutdown.
3. `tests/unit/config_spec.lua`: new key validation and migration behavior.
4. A data-generation check against a small fixture, plus docs consistency
   checks in `release_spec.lua`.

**Exit:** new tests fail on the pre-change code; every bug fix has a regression
test; `NO_COLOR=1 make check` stays green.

## Phase 4 — Contract and documentation

Update `SPEC.md`, `docs/PLUGIN_SKELETON.md`, `doc/strdl.txt`,
`docs/TEST_PLAN.md`, `CHANGELOG.md`, ADR-0025's inventory, ADR-0039 status, and
R-62 evidence. Record the vendored version, license, transformation, and
opt-in configuration; state that no network or protocol change is involved.

## Phase 5 — Verification and closure

- `NO_COLOR=1 make check`, helper runner, `NO_COLOR=1 make verify`.
- Optional real-LSP comparison (`STRDL_REAL_LSP=1`) recorded as opt-in only.
- Confirm no new mandatory dependency, no new query files, no visible browser,
  and unchanged default hover behavior.
- Only then mark R-62 `Done` with evidence and archive it at the next roadmap
  revision.

## Risks and unresolved points

- The source dataset is 551,695 bytes including CodeMirror/superdirt entries;
  filtering rules must be evidence-based and recorded, not arbitrary.
- Generated data is a derived work of an AGPL package: preserve attribution and
  document the transformation (ADR-0025).
- Hover latency must be measured before any caching claim; load once, lazily.
- Upstream version drift requires an explicit refresh target, not an implicit
  update during `setup()`.
