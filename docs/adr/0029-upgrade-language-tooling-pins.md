# ADR-0029: Upgrade language-tooling pins to `1.3.0` / `2.1.1`

- **Status:** Accepted
- **Date:** 2026-12-04
- **Relates to:** [ADR-0003](0003-abi15-parser-and-query-ownership.md), [ADR-0007](0007-published-lsp-v1-contract.md), [ADR-0022](0022-upgrade-package-pins.md), [ADR-0027](0027-language-tooling-evolution-decisions.md)

## Context

ADR-0022 pinned `strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`.
On 2026-12-04 the npm `latest` dist-tags are `strudel-lsp-server@1.3.0` and
`tree-sitter-strudel@2.1.1`, both published by PedroZappa:

- <https://registry.npmjs.org/strudel-lsp-server> — `dist-tags.latest = 1.3.0`;
  `1.3.0` declares `tree-sitter-strudel@2.1.1` as a runtime dependency and keeps
  the same Node/npm engine range.
- <https://registry.npmjs.org/tree-sitter-strudel> — `dist-tags.latest = 2.1.1`.
- [LSP changelog](https://github.com/PedroZappa/strudel-lsp-server/blob/main/CHANGELOG.md)
  and [v1.3.0 release notes](https://github.com/PedroZappa/strudel-lsp-server/releases/tag/v1.3.0):
  `1.3.0` is additive. It indexes runtime-registered Strudel functions as
  Pattern methods and removes false `unknown-pattern-method` findings on complete
  chained calls. Advertised capabilities, configuration keys and defaults,
  diagnostic codes/severities, and the platform floor are unchanged.
- [Parser changelog](https://github.com/PedroZappa/tree-sitter-strdl/blob/main/CHANGELOG.md):
  `2.1.1` fixes the `@function.method` capture so it covers only the property
  identifier of a method callee and keeps priority 110 over generic `@property`.
  The generated parser diff is the metadata patch version only; `locals.scm` is
  unchanged. The shipped `queries/strudel/highlights.scm` already matches the
  official 2.1.1 query byte for byte.

## Decision

- Advance `lsp.pin` and `lsp.M.PIN` to `1.3.0`, and `parser.pin` and the Tree-sitter
  state defaults to `2.1.1`, including validation messages and health reporting.
- Keep ABI 15, language `strudel`, scope `source.strdl`, the official
  `highlights.scm` / `locals.scm` pair, the three forwarded settings keys, and the
  conservative LSP capability matrix from ADR-0007 / ADR-0027.
- Keep installation opt-in through `:StrdlBootstrap` / `make bootstrap`; nothing
  is installed, downloaded, or built by `setup()` or the required test gate.
- Update current-state documentation, tests, and the ADR index; historical
  verification records keep the pins that were current when they ran.

## Alternatives considered

- **Stay on `1.2.1` / `2.1.0`:** rejected. The user asked for the current
  published integrations, and the newer artifacts fix real false diagnostics and
  highlight overlap without changing the client contract.
- **Track GitHub `main` snapshots instead of npm releases:** rejected. ADR-0022
  requires published artifacts only; no grammar, parser binary, or server source
  is vendored.
- **Enable pull diagnostics or semantic-token delta negotiation while upgrading:**
  rejected. ADR-0027 R-15 keeps those additive features disabled pending UX and
  determinism evidence.

## Consequences

- Fresh installs and bootstraps use the current published artifacts. Existing
  data-prefix installs must be refreshed explicitly; see `docs/RELEASE.md`.
- Config validation now rejects the older pins with a clear error, so a stale
  user config fails loudly instead of silently claiming compatibility.
- Deterministic tests assert the new pins. On 2026-12-04, after explicit approval
  to remove the stale data-prefix artifacts, `make bootstrap` installed `1.3.0`
  and built `2.1.1`; the opt-in real LSP and ABI checks passed, health verified
  both pins, and `NO_COLOR=1 make verify` remained green (251 checks, 0 failures).
  Evidence is in `docs/TEST_PLAN.md` and [ROADMAP R-38](../ROADMAP.md). Nothing
  was installed or built by `setup()` or the required gate.
- No telemetry, runtime dependency, transport, protocol version, or consent
  behavior changes.
