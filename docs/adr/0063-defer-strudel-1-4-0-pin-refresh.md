# ADR-0063: Defer the Strudel 1.4.0 pin refresh

- **Status:** Accepted (2026-12-21). Records the R-113 decision; it authorizes
  no install, vendoring or pin change.
- **Date:** 2026-12-21
- **Relates to:** [ADR-0021](0021-hydra-local-assets.md),
  [ADR-0023](0023-opt-in-tooling-bootstrap.md),
  [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0029](0029-upgrade-language-tooling-pins.md),
  [`../STRUDEL_1_4_0_PIN_STUDY.md`](../archive/plans/STRUDEL_1_4_0_PIN_STUDY.md).

## Context

The published Strudel package set has advanced to `@strudel/web@1.4.0`,
`@strudel/repl@1.4.0`, `@strudel/draw@1.3.0` and `@strudel/hydra@1.3.0`, with
new packages such as `@strudel/edo`, `@strudel/xen`, `@strudel/csound`,
`@strudel/sampler`, `@strudel/gamepad` and `@strudel/motion`. The plugin pins
the earlier 1.3.0 / 1.2.6 helper packages. R-113 gathered registry metadata
and an impact matrix; `docs/archive/plans/STRUDEL_1_4_0_PIN_STUDY.md` owns the
evidence.

## Decision

Keep the current helper pins. Do not install, vendor or pin the 1.4.0 set as
part of R-113. Reopening requires a separate operator-approved ADR naming the
exact versions (including `hydra-synth`, which the plugin pins independently),
an opt-in proof of concept outside the required gate, and a full real-engine
and deterministic-gate revalidation. `setup()` and required CI never install
or fetch these packages.

## Rationale

Licenses are compatible for the packages checked, but the published behavioral
delta is unverified from primary sources and the dependency graph changes span
web, repl, draw and hydra plus new packages. A silent refresh would mix an
already-documented docs/runtime skew with new unvalidated REPL globals and
visual-painter behavior.

## Alternatives

- **Refresh all four helper pins now** — rejected: no verified behavioral
  evidence and no operator-approved ADR.
- **Refresh only draw/hydra** — rejected: repl 1.4.0 would still pull the
  newer dependencies; partial refresh increases version skew.
- **Add the new packages speculatively** — rejected: none is imported by the
  plugin and csound's browser dependency license was not checked.

## Consequences

- `RELEASE.md`, `runtime-helper/package.json` and the lockfile stay unchanged.
- The study remains the authoritative source for the 1.4.0 delta; future work
  must link it rather than rediscover the metadata.
- R-113 can be closed as research without a pin change.
