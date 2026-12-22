# ADR-0054: Use TypeScript JSDoc checking with an advisory CI job

- **Status:** Accepted (2026-12-17); amended 2026-12-17 to add strict `tsc` to
  the required gate after the baseline reached zero
- **Date:** 2026-12-17
- **Relates to:** [ADR-0023](0023-opt-in-tooling-bootstrap.md) (opt-in tooling),
  [ADR-0026](0026-privacy-and-security-boundaries.md) (no telemetry),
  [ADR-0050](0050-typed-lua-tooling.md) (Lua equivalent),
  [`JS_TYPED_ANNOTATIONS_PLAN.md`](../archive/plans/JS_TYPED_ANNOTATIONS_PLAN.md),
  [`DOCUMENTATION_STYLE.md`](../DOCUMENTATION_STYLE.md)

## Context

Every non-vendored Lua file carries typed LuaLS annotations, and the Lua
side uses a zero-dependency checker plus an advisory LuaLS job. The 96
non-vendored `.js` /`.mjs` files already have module and function doc blocks,
but JSDoc type tokens were not validated and common tokens such as `object`,
`*`, `Function` and bare `function` carry little type information. Static
typing at the protocol and consent boundaries is valuable because those
values cross between Neovim, the JSON-lines helper transport and the browser
engine.

The engineering rules prefer typed code and require explicit approval before
adding a dependency. This ADR records the decision to use TypeScript in
check-only JS mode, with a pinned dependency and an advisory job, while
leaving `make check`, `make verify` and the required CI matrix untouched.

### Evidence gathered (2026-12-17)

| Tool | Version / source | Licence | Integrity (npm `dist.integrity`) |
| --- | --- | --- | --- |
| TypeScript | `6.0.3`, npm registry | Apache-2.0 | `sha512-y2TvuxSZPDyQakkFRPZHKFm+KKVqIisdg9/CZwm9ftvKXLP8NRWj38/ODjNbr43SsoXqNuAisEf1GdCxqWcdBw==` |
| Node type definitions | `@types/node@22.20.1`, npm registry | MIT | `sha512-EANqOCF9QFyra+4pfxUcX9STKJpCLjMbObVzljIJomAWSnuSIEAvyzEU53GaajbXJEgdh0iEcPL+DGvpUd4k1Q==` |

`jsconfig.json` sets `allowJs`, `checkJs`, `noEmit`, `strict`, `NodeNext`
resolution and an explicit include list; vendored directories are excluded.
The shared `Callable` alias lives in `types/js-strdl.d.ts`. Local
`tsc -p jsconfig.json` measurement on this tree reported 2192 findings in 96
files before the annotation sweep and 2283 after it; the increase follows the
deliberate change from `*` (`any` in JSDoc) to `unknown` at the
annotation level. `make docs-check` is green over 257 non-vendored files and
the deterministic suite passes 836 checks.

## Decision

- Extend the zero-dependency `scripts/check-doc-comments.mjs` to enforce typed
  JSDoc: parameter names and presence, `@returns`, type tokens from the
  documented vocabulary and `@module` agreement with the file path. Add
  failures-first fixtures in `tests/helper/doc-comments.test.mjs`.
- Add pinned `typescript` and `@types/node` as devDependencies of
  `runtime-helper`, recorded in `runtime-helper/package-lock.json`.
- Add `jsconfig.json` and the advisory `make types-check` target. Neither is
  part of `make check`, `make verify` or the required CI matrix.
- Add an `advisory-js-types` job behind `workflow_dispatch advisory=true` with
  `continue-on-error`. It installs from the lockfile with
  `npm ci --ignore-scripts --omit=optional` (integrity verified by npm), runs
  `tsc -p ../jsconfig.json`, and prints the finding count. No telemetry.
- Do not gate on `tsc` until its baseline is triaged to zero and the operator
  explicitly approves a gate change. Genuine findings are fixed with
  regression tests; no diagnostic is disabled and no `any` cast is added to
  silence one.

## Rationale

TypeScript is the canonical checker for JSDoc and needs no source rewrite or
second documentation language. Pinning both packages and verifying npm
integrity keeps provenance auditable. A zero-dependency structural gate keeps
the current gate deterministic and local, while the advisory job measures the
real diagnostic count before any gate change. `unknown` is stricter than the
old `*` token, which increases advisory findings but surfaces unchecked values
at trust boundaries instead of hiding them.

## Consequences

- Contributors can run `make types-check` after installing helper dev
  dependencies; editor `checkJs` uses the same `jsconfig.json`.
- The required gate is unchanged. Any later gating decision needs a new
  approval and an ADR amendment.
- `npm ci` in the advisory job downloads two pinned packages from the npm
  registry; the required gate performs no install or download.
- Vendored code stays excluded and unmodified.

## Alternatives considered

- **Gate on `tsc` immediately:** rejected because the 2283-finding baseline is
  dominated by `object` -shaped test doubles and inference artifacts; an
  untriaged gate risks rushed suppressions.
- **Per-file `// @ts-check` :** rejected in favour of one project config, which
  avoids 96 near-identical header edits.
- **ESLint or a formatter:** deferred; new dependencies and overlapping or
  cosmetic churn with no correctness gain at this stage.
- **Node type stripping:** rejected because it strips annotations rather than
  checking them, and its behavior varies by Node version.

## Open items

- Dispatch `advisory-js-types` once with `advisory=true` and record the CI run
  and finding count in `docs/TEST_PLAN.md`; the job has not been dispatched
  here.
- Replace remaining advisory `object` tokens with named `@typedef` shapes,
  focusing on protocol envelopes, consent state and session transport.
- ~~Triaging the strict baseline to zero and gating `tsc` requires explicit
  operator approval and an amendment to this ADR.~~ Done in the amendment below.

## Amendment — required gate (2026-12-17)

The operator approved gating after the strict baseline reached zero.

- Four waves of annotation work removed all 2283 findings from editable source:
  `tests/integration` (496), `scripts` (470), `tests/helper` + `tests/harness`
  (681) and `runtime-helper` (636). The last finding was the optional
  `playwright-core` import, resolved with an ambient declaration in
  `types/js-strdl.d.ts` rather than by installing optional browser tooling.
- `tsc -p jsconfig.json` now exits `0` with **zero findings** across all 96
  non-vendored JavaScript files.
- `make types-check` is a prerequisite of `make check`, which `make verify` and
  `scripts/ci-make.mjs verify` already run. The required CI job installs the
  pinned devDependencies from `runtime-helper/package-lock.json` with
  `npm ci --ignore-scripts --omit=optional`; npm verifies the recorded
  integrity hashes, no optional Strudel or browser package is installed, and
  no telemetry is sent. This is an explicit, approved exception to the
  "no install in the required gate" default for this toolchain only.
- The `advisory-js-types` job remains as an informational CI entry point and no
  longer changes the required result.
- No diagnostic is disabled, no `any` cast was added to silence a finding, and
  no runtime behavior changed. Regression coverage is the existing deterministic
  suite plus the checker's failures-first fixtures.

### Consequences of the amendment

- A fresh checkout must install helper devDependencies before `make verify`;
  the target prints the exact command when the tool is missing.
- `jsconfig.json` and `types/js-strdl.d.ts` are now build inputs, not just
  editor conveniences; changes to either must keep `make types-check` green.
- Vendored code under `runtime-helper/node_modules/**` and
  `runtime-helper/public/vendor/**` remains excluded and unmodified.
