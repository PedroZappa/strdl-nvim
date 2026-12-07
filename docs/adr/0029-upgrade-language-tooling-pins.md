# ADR-0029: Upgrade compatibility pins to `strudel-lsp-server@1.4.0` and `tree-sitter-strudel@2.1.1`

- **Status:** Accepted
- **Date:** 2026-12-07
- **Relates to:** [ADR-0003](0003-abi15-parser-and-query-ownership.md), [ADR-0007](0007-published-lsp-v1-contract.md), [ADR-0022](0022-upgrade-package-pins.md), [ADR-0027](0027-language-tooling-evolution-decisions.md)

## Context

ADR-0022 pinned `strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`.
Registry state on 2026-12-07 (`npm view ... version dist-tags`):

| Package | Previous pin | Published latest |
| --- | --- | --- |
| `strudel-lsp-server` | `1.2.1` | `1.4.0` |
| `tree-sitter-strudel` | `2.1.0` | `2.1.1` |

Upstream release notes and changelogs establish that both increments are
additive and compatible with the plugin's frozen contract:

- `1.3.0` and `1.4.0` are additive MINOR releases. The advertised capability
  matrix, configuration keys and defaults, diagnostic codes and severities,
  runtime/platform floor, and stdio transport are unchanged. `1.3.0` fixes
  spurious `unknown-pattern-method` findings on valid chained calls; `1.4.0`
  adds Hydra/Strudel language facts. Neither adds a setting, capability or
  diagnostic code. The server's own parser dependency moves to `2.1.1`, which
  is a separate npm artifact from the plugin's editor parser.
- `tree-sitter-strudel@2.1.1` retains ABI 15 and the same CST. Its only shipped
  query change is the `@function.method` fix: the capture now targets the
  property identifier instead of the whole member expression, with an explicit
  `(#set! priority 110)`. This subsumes the local priority tweak shipped with
  the 2.1.0 query. `locals.scm` is byte-identical upstream.
- Both packages remain AGPL-3.0-only, so ADR-0025's license finding is
  unchanged.

## Decision

- Set `lsp.pin = '1.4.0'` and `parser.pin = '2.1.1'` in config defaults and
  validation, the LSP/Tree-sitter module constants, health and release contract
  tests, user-facing help, and all current-state documentation.
- Ship the official 2.1.1 `highlights.scm` verbatim. No local query variant
  remains; keep only the official `highlights.scm` and `locals.scm`.
- Keep the conservative LSP capability matrix. Pull diagnostics, semantic-token
  range/delta, signature-help `range`, and other post-v1 providers stay unused.
  Formatting remains capability-gated through standard LSP methods.
- Keep stdio transport, the three locked `strudelLsp` settings keys, opt-in
  bootstrap, and the no-telemetry policy. No new config key is introduced.
- Do not install, download or vendor any artifact as part of this decision.

## Consequences

- Current-state documents, tests and AGENTS.md name `1.4.0` / `2.1.1`.
  Historical ADRs and verification records keep the versions current when they
  ran; their pins are superseded only by this decision.
- The deterministic gate asserts the new pins and the official 2.1.1 query
  form. `git hash-object` on the shipped query files matches the upstream
  `v2.1.1` blobs exactly: `highlights.scm` `ca7afd1f…` and `locals.scm`
  `eb4f7b7a…`. The shipped query also parses against the locally installed
  parser. The opt-in real LSP and ABI checks have not been re-run against the
  new LSP artifact, so installed-server verification remains outstanding.
- An earlier opt-in bootstrap on 2026-12-04 installed `1.3.0` / `2.1.1` and the
  real LSP and ABI checks passed against those artifacts. That evidence is
  recorded in `docs/TEST_PLAN.md` and ROADMAP R-38 and is point-in-time for
  `1.3.0`; `1.4.0` has not been installed or smoke-tested here.
- Users must install the new pins; a bootstrapped `1.2.1` / `2.1.0` or
  `1.3.0` / `2.1.1` pair now fails the version guard and must be refreshed.
  Editor behavior otherwise stays the same, except that valid chained patterns
  no longer produce the false-positive `unknown-pattern-method` finding.

## Alternatives considered

- **Keep `1.2.1` / `2.1.0`:** rejected because the user requested the latest
  published artifacts and the newer LSP releases remove real false positives.
- **Upgrade the LSP only and keep parser `2.1.0`:** rejected by the user; the
  server now bundles `2.1.1` internally, and the shipped official query and
  CST are matched to the editor parser pin.
- **Enable post-v1 LSP capabilities:** rejected per ADR-0027; additive
  negotiated features do not have a stable editor contract here.
- **Keep the local 2.1.0 query tweak:** rejected because upstream 2.1.1 now
  ships the same behavior and this project ships only official queries.
- **Install and smoke-test `1.4.0` / `2.1.1` in this change:** rejected as out
  of scope without explicit approval for dependency installation; recorded as
  outstanding verification above.
