# ADR-0007: Target the published LSP v1 contract

- **Status:** Accepted
- **Date:** 2026-11-29
- **Superseded in part by:** [ADR-0022](0022-upgrade-package-pins.md) (published
  pin advanced to `1.2.1`), [ADR-0029](0029-upgrade-language-tooling-pins.md)
  (published pin advanced to `1.4.0`),
  [ADR-0049](0049-upgrade-lsp-pin-to-1.5.0.md) (pin `1.5.0`),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md) (published pin now `1.6.0`;
  conservative capability matrix unchanged)

## Context

The `strudel-lsp-server` checkout contains post-v1 additions such as pull
diagnostics, semantic-token range/delta negotiation, and an additive
signature-help `range` response. These are not part of the published
`strudel-lsp-server@1.0.0` artifact. The frozen v1 contract has a precise
capability matrix and only three custom settings keys.

## Decision

- Target published `strudel-lsp-server@1.0.0`.
- Treat stdio as the only transport.
- Support only `strudelLsp.diagnostics.enabled`,
  `strudelLsp.diagnostics.severity`, and `strudelLsp.inlayHints.enabled`.
- Do not depend on pull diagnostics, range/delta semantic tokens, code lens,
  declaration/implementation/type definition, document links, colors, linked
  editing, inline values, monikers, or LSP eval commands.
- Gate all mappings on `client:supports_method()`.
- Revisit newer capabilities only when a new server version makes them
  contractual.

## Consequences

- Behavior is reproducible for users installing from npm.
- Tests can pin the exact capability matrix and settings shape.
- Some modern client features remain unavailable until a future server release.
- Docs must not promise deprecation as a semantic token modifier; v1 exposes it
  in completion/hover metadata.

## Alternatives considered

- Target the working-tree server: rejected due to reproducibility risk.
- Feature-detect every possible capability with no pinned baseline: rejected
  because hidden drift would make tests and docs unreliable.

## Related decisions

- [ADR-0013](0013-versioned-helper-protocol.md) — versioning for the separate
  helper protocol; the LSP pin remains `1.0.0`.
- [ADR-0017](0017-linux-macos-first-release-platforms.md) — Node 24 CI baseline.
