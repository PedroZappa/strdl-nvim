# Typed JSDoc annotations and JavaScript type-checking plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** proposed roadmap item R-105 (typed JSDoc annotations and explicit
JavaScript type checking). This document owns the phases, dependencies and
exit criteria. `ROADMAP.md` owns priority and status;
`DOCUMENTATION_STYLE.md` remains the source of truth for the annotation
dialect, and this plan records the decisions that change it. `TEST_PLAN.md`
owns the gate policy; `docs/adr/` owns accepted tooling decisions.

**Status (2026-12-17): phases 0–4 complete.** The strict baseline was triaged
from 2283 findings to zero and the operator approved adding `tsc` to
`make check`, `make verify` and the required CI matrix. The advisory job
remains informational. `ADR-0054` records the gating amendment. The recorded
`tsc` counts are local measurements; the CI run is recorded in
`TEST_PLAN.md` once dispatched.

## Goal

Apply to the non-vendored `.js` and `.mjs` files the same two-layer strategy
used for Lua:

1. **Documentation layer (gated, zero dependency):** every file has a module
   doc block, every named function has a contract doc block, and the existing
   `scripts/check-doc-comments.mjs` verifies that JSDoc tags agree with
   signatures. Extend this layer to validate JSDoc type tokens and require
   `@returns`, mirroring the typed Lua rules.
2. **Type-checking layer (advisory first, gating only after approval):** run a
   real TypeScript checker in JS mode over the same files, so JSDoc types are
   inferred and enforced rather than only compared structurally.

Security goal: replace vague JSDoc types (`object`, `any`, `Function`, `*`)
with explicit shapes and strict null checks at trust boundaries — protocol
envelopes, consent state, session transport and helper configuration — so
type checking catches malformed payloads and unchecked `undefined` before a
bug reaches the editor integration. Static types do **not** replace the
runtime validation already required by `docs/PLUGIN_SKELETON.md`; the boundary
stays validated at runtime.

## Decisions proposed

1. **Keep the required gate dependency-free.** Extend
   `check-doc-comments.mjs` for structural JSDoc rules; do not add a
   dependency to `make check`, `make verify` or the required CI matrix without
   approval.
2. **Use TypeScript's `tsc --allowJs --checkJs --noEmit` as the type checker,**
   configured by a checked-in project config. It is the canonical checker for
   JSDoc and needs no source rewrite. Add it as an opt-in advisory job first;
   gate later only after the baseline is triaged to zero and approved.
3. **Prefer `@typedef` shapes over `object` .** Where a JSDoc block says
   `@param {object}`, name the shape with `@typedef` and `@property`. This is
   where most measured errors come from and where the security value is.
4. **No per-file `// @ts-check` comments.** The 96 files already carry module
   doc blocks; a single project config gives one source of truth and avoids
   96 near-identical header edits.
5. **No blanket suppressions.** No `@ts-ignore`, `@ts-expect-error`, `any`
   escape hatches, or disabled diagnostics to make a check pass. Genuine
   findings become defects with regression tests. Exclusions are limited to
   third-party vendored directories, which are never edited.
6. **Waves, core first:** runtime helper contract modules, then scripts and
   test harness, then integration scripts. `make docs-check` stays green
   after every wave.

## Verified starting point (2026-12-17)

Facts established by direct inspection of this tree:

- 96 non-vendored `.js` /`.mjs` files; 477 named function definitions matched
  by the checker's `JS_FUNCTION` pattern. All 96 have a module doc block and
  all 477 have an immediately preceding doc block.
- 397 functions carry `@param` tags; 454 carry `@returns`. 28 file-local
  `@typedef {object}` declarations are in use (`ParityCase`, `IOCase`,
  `MatrixCase`, `ErrorInfo`, `VisualFrame`, `ScopeGeometry`, and others).
- `check-doc-comments.mjs` currently verifies JSDoc `@param` **names** as a
  set, but skips the check when either side is empty. JSDoc type tokens are
  explicitly not validated (`DOCUMENTATION_STYLE.md`, section 2).
- The most frequent JSDoc type tokens are `string` (291), `object` (228),
  `number` (116), `string[]` (72), `Promise<void>` (62), `void` (55),
  `boolean` (35), `Promise<object>` (28), `*` (28), `string|null` (27),
  `any` (24), `Function` (20) and `never` (16).
- There is no `tsconfig.json`, `jsconfig.json`, ESLint config, TypeScript
  dependency or `@types/node` dependency in this repository. CI pins Node
  24 (Node 26 opt-in). Node 26.15.0 is installed locally.

### Local TypeScript measurement (machine-local, not a release pin)

Tool: TypeScript `6.0.3` (Apache-2.0) already installed at
`/home/zedro/.hermes/hermes-agent/node_modules/typescript`, with locally
present `@types/node` `22.20.1` (MIT). No install, download or repo change
was made. Config used `allowJs`, `checkJs`, `noEmit`, `target: ES2022`,
`module/moduleResolution: NodeNext`, `skipLibCheck`, and all 96 non-vendored
files.

| Command configuration | Result |
| --- | --- |
| `strict: true`, with Node types | 2367 errors in 82 files in the first absolute-path measurement; the checked-in `jsconfig.json` reports 2192 errors in 96 files. Top codes `TS2339` 1449, `TS7006` 179, `TS7005` 158, `TS7034` 94, `TS7053` 80, `TS18048` 55. |
| `strict: false`, with Node types | 112 errors in 44 files; top codes `TS2339` 43, `TS2353` 20, `TS2463` 11, `TS4104` 8. |
| `strict: true`, without Node types | 3252 errors; +861 `TS2591` for `process`, `node:fs`, `node:http`, and similar names. |
| `strict: true`, `noImplicitAny: false` | 250 errors. |
| `strict: true`, `strictNullChecks: false` | 2166 errors. |

The 1449 `TS2339` findings are dominated by `@param {object}` /
`@returns {object}` being too vague: the most common missing properties are
`dispatch` (81), `close` (58), `ok` (51), `event` (51), `stdout` (34),
`results` (33), `params` (33), `result` (30) and `calls` (26). Other measured
categories, to be triaged rather than silenced:

- `TS4104` (8): `readonly` case catalogs assigned to mutable `@typedef`
  array parameters in `scripts/*-parity.mjs` and `*-manual.mjs`.
- `TS2353` / literal widening: catalog fields declared as `string` where the
  `@typedef` expects a union such as `'shell' | 'nvim'`, and one
  `VisualFrame` object with an undeclared `encoding` field.
- Browser globals: `Window.strudelMirror` used in `browser.mjs` and
  `engine.mjs` has no ambient declaration; `Event.detail` in `events.mjs`
  needs a narrowed event type.
- Union narrowing: `AddressInfo | string` `.port` in `browser.mjs`.
- A few possible real defects: `Promise<Function>` vs callable function in
  `browser.mjs`, `Buffer.from` overload in `export.mjs`, possibly-undefined
  callback in `index.mjs`.

These counts are local observations from one machine with a machine-local
`@types/node`; only versions printed in CI are release evidence.

## Tooling evaluation

| Candidate | Decision | Reason |
| --- | --- | --- |
| Extend `check-doc-comments.mjs` with JSDoc type tokens, required `@returns`, module-name check | Adopt (Level 1) | Zero dependency, deterministic, closes the same structural gap the Lua phase closed. |
| Project `jsconfig.json`/`tsconfig.json` with `allowJs`, `checkJs`, `noEmit`, `strict` | Adopt proposed (Level 2) | Canonical JSDoc inference; no source rewrite; needs pinned devDependencies and approval. |
| `@typedef` / `@property` shapes replacing `object` | Adopt (Level 3) | Removes the dominant error category and gives real safety at protocol boundaries. |
| Per-file `// @ts-check` | Defer | 96 header edits for the same result as one config; module doc blocks already exist. |
| ESLint | Defer | New dependency and overlapping diagnostics; no lint config today. |
| Formatter (Biome, dprint, Prettier) | Defer | Churn across 96 files with no behavior change; revisit after typing is stable. |
| Node type stripping (`--experimental-strip-types`) | Reject | Strips annotations, does not type-check; behavior varies by Node version. |
| Editor-only `checkJs` | Defer | Useful for contributors but is not evidence that CI checks anything. |

Any adopted tool that adds a dependency requires explicit operator approval
and an ADR covering necessity, licence, compatibility, security posture,
provenance (pinned version and integrity) and maintenance cost before it
enters `make check`, `make verify` or CI.

## Annotation dialect and vocabulary

Use the JSDoc dialect already documented in `DOCUMENTATION_STYLE.md`, with
these additions recorded in the same change:

- Allowed base tokens: `string`, `number`, `boolean`, `bigint`, `symbol`,
  `undefined`, `null`, `void`, `never`, `unknown`, `object`, `any`, plus
  `Buffer`, `Error`, `Date`, `Map`, `Set`, `Promise<T>`, `Array<T>` /`T[]`,
  `Record<K,V>` and unions (`|`). `*` is normalised to `unknown` or `any`;
  `Function` is replaced by an explicit `function(...): ...` type.
- Every named function with parameters documents each parameter with a type;
  every function that returns a value documents `@returns`. Side-effect-only
  functions use `@returns {void}`.
- Named shapes use `@typedef {object} Name` followed by `@property` lines;
  protocol unions use a `kind` /`event` discriminator so exhaustive handling
  can be checked.
- `@module` names match the repository-relative file path, mirroring the Lua
  rule. Vendored files are excluded from all of the above.

## Phase 0 — Dialect and environment lock (blocking)

- Resolve the unresolved JSDoc type-token scope noted in
  `DOCUMENTATION_STYLE.md` and state the single allowed vocabulary above.
- Add a project type-check config covering non-vendored JS only, with
  `allowJs`, `checkJs`, `noEmit`, `skipLibCheck`, `module: NodeNext` and an
  explicit file list or exclude list. No emit step, no runtime change.
- Record the intended TypeScript and `@types/node` pins, their licences
  (Apache-2.0 and MIT) and integrity hashes in `TEST_PLAN.md` and
  `RELEASE.md` once approved; record Node 24 as the checker baseline.
- Add a `make types-check` wrapper that runs the checker in advisory mode,
  but do not add it to `make check` or `make verify` until Phase 4.

**Exit:** `NO_COLOR=1 make verify` green; `git diff --check` clean; no new
dependency in the required gate; dialect and config documented.

## Phase 1 — Enforce typed JSDoc (blocking for the next release)

- Extend `checkJsSource(source, typed)` in
  `scripts/check-doc-comments.mjs` to:
  - compare `@param` names with signatures even when one side is empty, so a
    missing tag is reported rather than skipped;
  - require `@returns` when the function's doc block declares a return;
  - validate JSDoc type tokens against the documented vocabulary;
  - validate `@module` against the file path.
- Add failures-first cases to `tests/helper/doc-comments.test.mjs`: the bad
  fixtures must be accepted by the structural-only check and rejected by the
  typed check, proving the new rules cause the failure.
- Fix findings in waves; `make docs-check` stays green after each wave.
- Keep `tsc` advisory in this phase. Do not weaken any existing check.

**Exit:** stricter `make docs-check` green over all 96 files; failures-first
fixtures reject the bad cases; `NO_COLOR=1 make verify` and
`git diff --check` green.

## Phase 2 — Annotate in waves

Wave 1, contract and runtime (first): `runtime-helper/protocol.mjs`,
`engine.mjs`, `events.mjs`, `export.mjs`, `index.mjs`, `browser.mjs`,
`metrics.mjs`, `midi.mjs`, `osc.mjs`, `visuals.mjs`, `vendor-strudel.mjs`
and `runtime-helper/public/*.mjs`. Replace `object` with `@typedef` shapes,
declare browser globals, narrow Node unions, and clear the non-strict
findings in these files.

Wave 2 (after wave 1): `scripts/*.mjs` plus `tests/harness/osc_peer.mjs`
and `tests/helper/*.mjs`. Fix readonly-catalog and literal-widening
findings; document harness fakes with the contracts they mirror.

Wave 3 (after wave 2): `tests/integration/*.mjs` and
`tests/fixtures/lsp/dev-server/server.js`. The remaining findings are real
test helpers and need the same contract-first treatment, not suppressions.

Each wave updates doc blocks in the same change as any signature change, per
`AGENTS.md`, records the `make docs-check` count and the `tsc` diagnostic
count, and adds regression tests for any behavior fix.

**Exit:** all non-vendored JS typed and gated by `docs-check`; the strict
`tsc` baseline triaged to zero with no new ignores; outstanding items
recorded in `ROADMAP.md` under R-105.

## Phase 3 — Advisory type-check CI job (approval-gated)

- Add an opt-in `workflow_dispatch advisory=true` job with
  `continue-on-error: true`, mirroring the Lua `advisory-types` job: check out
  the repo, install Node 24, install the pinned TypeScript and Node types
  with integrity verification, run `tsc -p` and print the diagnosis count.
- Compare each run against the recorded baselines (112 non-strict / 2367
  strict in this tree), not against an expected-clean result.
- Leave the required matrix, `make check` and `make verify` untouched.

**Exit:** ADR accepted; job dispatched once with its CI run ID and count
recorded in `TEST_PLAN.md`; no telemetry and no dependency in the required
gate.

## Phase 4 — Gating decision (approval-gated)

- Only after the strict baseline is triaged to zero, propose adding
  `make types-check` to `make check` /`make verify` and to the required CI
  matrix, with the pinned tool installed from the lockfile.
- Any finding exposed by gating is fixed with a regression test; no
  diagnostic is disabled and no `any` cast is added to silence it.
- Record a new ADR amendment with the before/after gate definition.

**Exit:** explicit operator approval; `NO_COLOR=1 make verify` green with
the new gate; CI matrix green on Linux and macOS with Node 24.

## Risks and limitations

- A regex-based JSDoc type-token check is structural, not semantic: it can
  reject a valid advanced type form and cannot prove a declared type is true.
  `tsc` is the deeper check; neither replaces runtime validation of helper
  envelopes.
- Node builtin and browser types are needed for a meaningful baseline. The
  local measurement used `@types/node` from a non-project location; that is
  not reproducible from this repository until a pin is approved.
- Several wizards and parity scripts are opt-in and never part of the gate;
  type-checking them still improves correctness, but their verdicts remain
  human-owned.
- Adding `@types/node` can pull transitive types that conflict with the
  vendored Strudel/Hydra assets. Vendored directories stay excluded and
  `skipLibCheck` stays on.
- `@typedef` churn across 96 files is a large diff near a release; waves keep
  each change reviewable and keep the existing gate green throughout.
- Third-party code under `runtime-helper/node_modules/**` and
  `runtime-helper/public/vendor/**` is never edited or type-checked as source.

## Evidence to record

- Commands and results: `node scripts/check-doc-comments.mjs`,
  `STRDL_HELPER_TESTS=doc-comments node tests/helper/run.mjs`,
  `NO_COLOR=1 make verify`, `git diff --check`, the exact `tsc -p` command
  and its count, and any CI run ID.
- Before/after file and function counts from `docs-check`, and the typed
  failures-first fixture output.
- Tool versions, licences and integrity hashes for any adopted dependency.
- The ADR for the advisory job and the amendment for any gating decision.

## Approval gates (operator decisions required)

1. Add `typescript` and `@types/node` as pinned devDependencies, or keep
   type checking entirely advisory and untracked in the repository?
2. Add the opt-in advisory CI job with a verified download, or measure only
   locally for now?
3. Target strict `tsc` as the eventual required gate, or gate only the
   non-strict subset and keep strict advisory?
4. Accept `docs/archive/plans/JS_TYPED_ANNOTATIONS_PLAN.md`, roadmap item
   R-105 and a new
   ADR for JS type tooling as the recorded direction?

All four were approved on 2026-12-17. The accepted tooling decision is
[ADR-0054](../../adr/0054-typed-js-tooling.md) and the roadmap item is R-105.

### Recorded for phases 0–3 (2026-12-17)

- `STRDL_HELPER_TESTS=doc-comments node tests/helper/run.mjs` — 16 passed,
  0 failed. Six new JSDoc cases are accepted by the structural-only check and
  rejected by the typed check.
- `node scripts/check-doc-comments.mjs` — green over 257 non-vendored files
  after 82 typed-JSDoc findings were fixed (type tokens, `@param`, `@returns`
  and `@module` agreement). Nested named helpers are now included in the
  detection pattern; 33 additional doc blocks and four type tokens were fixed
  when that scope was widened.
- `NO_COLOR=1 make test` — 836 passed, 0 failed across 58 specs.
- `node runtime-helper/node_modules/typescript/lib/tsc.js -p jsconfig.json` —
  2192 findings before the vocabulary sweep, 2283 after; advisory only.
- `npm ci --ignore-scripts --omit=optional` in `runtime-helper` installs the
  pinned tools from the lockfile with npm integrity verification; no optional
  Strudel or Playwright package is installed by this step.
- Four triage waves cleared 2283 strict findings: `tests/integration` 496,
  `scripts` 470, `tests/helper` + `tests/harness` 681, `runtime-helper` 636.
  The optional `playwright-core` import is covered by an ambient declaration
  in `types/js-strdl.d.ts`. Final `tsc -p jsconfig.json` exited `0` with zero
  findings; `make types-check` now gates `make verify`.
