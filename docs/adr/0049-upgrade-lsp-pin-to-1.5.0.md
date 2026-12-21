# ADR-0049: Upgrade the LSP compatibility pin to `strudel-lsp-server@1.5.0`

- **Status:** Accepted
- **Date:** 2026-12-13
- **Relates to:** [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0022](0022-upgrade-package-pins.md),
  [ADR-0027](0027-language-tooling-evolution-decisions.md),
  [ADR-0029](0029-upgrade-language-tooling-pins.md)
- **Supersedes in part:** [ADR-0029](0029-upgrade-language-tooling-pins.md) (LSP
  pin only; parser pin stays `2.1.1`)

## Context

ADR-0029 pinned `strudel-lsp-server@1.4.0` and `tree-sitter-strudel@2.1.1`.
Registry state on 2026-12-13 (`npm view strudel-lsp-server version dist-tags`):

| Package | Previous pin | Published latest |
| --- | --- | --- |
| `strudel-lsp-server` | `1.4.0` | `1.5.0` |
| `tree-sitter-strudel` | `2.1.1` | `2.1.1` (unchanged) |

Upstream's `1.5.0` changelog describes an additive MINOR over published `1.4.0`:
the advertised capability matrix, configuration keys and defaults, diagnostic
codes and severities, protocol fields and supported platform floor are
unchanged.
The release expands the generated language database to the full pinned Strudel
1.2.6 Pattern method inventory across all fifteen method-registering packages,
adds hover documentation for inline visualizer variants, and rebalances
completion internals. The server still declares `tree-sitter-strudel@2.1.1`,
`strudel-formatter@0.1.0`, Node `^24 || ^26`, npm `>=11 <12`, and
AGPL-3.0-or-later; no new runtime dependency enters the plugin.

## Decision

- Set `lsp.pin = '1.5.0'` in config defaults and validation, `M.PIN` in
  `lua/strdl/lsp.lua`, health and release contract tests, user-facing help and
  every current-state document. Keep `parser.pin = '2.1.1'` and the official
  queries unchanged.
- Keep the conservative LSP capability matrix. Pull diagnostics, semantic-token
  range/delta, signature-help `range`, and other post-v1 providers stay unused;
  formatting remains capability-gated through standard LSP methods.
- Keep stdio transport, the three locked `strudelLsp` settings keys, opt-in
  bootstrap, and the no-telemetry policy. No new config key is introduced.
- Do not install, download or vendor any artifact as part of this decision.

## Consequences

- Current-state documents, tests and AGENTS.md name `1.5.0`; historical ADRs
  and verification records retain the versions current when they ran.
- The deterministic gate asserts the new LSP pin. After explicit approval, the
  opt-in bootstrap installed `1.5.0` and rebuilt parser `2.1.1` on 2026-12-13.
  The installed LSP passed the real smoke (exact settings keys and
  `documentSymbol`) and the parser passed the ABI check (ABI 15, both official
  queries, 14 active captures); evidence is in `docs/TEST_PLAN.md`.
- Users with a bootstrapped `1.4.0` install must refresh it, since the version
  guard rejects older pins; this repository's install was refreshed with
  approval on 2026-12-13. Editor behavior is otherwise unchanged, apart from
  the broader completion and hover facts provided by the newer language
  database.

## Alternatives considered

- **Keep `1.4.0` :** rejected because the user asked for the latest published
  server and `1.5.0` preserves the plugin's frozen contract.
- **Enable post-v1 capabilities:** rejected per ADR-0007 and ADR-0027; additive
  negotiated features do not have a stable editor contract here.
- **Install and smoke-test `1.5.0` in this change:** initially deferred pending
  explicit approval. The user approved the opt-in bootstrap afterwards, so the
  install and both opt-in checks were completed on 2026-12-13.
