# ADR-0027: Language tooling evolution decisions for `v1.0.0`

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0003](0003-abi15-parser-and-query-ownership.md),
  [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0022](0022-upgrade-package-pins.md)
- **Superseded in part by:** [ADR-0029](0029-upgrade-language-tooling-pins.md)
  (R-18/R-20 pins advanced to `1.4.0` / `2.1.1`),
  [ADR-0049](0049-upgrade-lsp-pin-to-1.5.0.md) (LSP pin `1.5.0`),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md) (LSP pin now `1.6.0`; parser
  `2.1.1`; capability decisions unchanged)

## Context

ROADMAP R-15–R-20 ask whether to adopt newer LSP features, a workspace index,
cross-file navigation, a future parser ABI, upstream grammar fixes, or extra
query files. Each would change the stable editor contract or depend on upstream
work that is not controlled here. `v1.0.0` needs a recorded decision for each
rather than silent deferral.

## Decision

- **R-15 — post-v1 LSP capabilities:** keep the conservative capability matrix.
  Pull diagnostics, semantic-token range/delta, and signature-help `range` are
  offered by published `1.2.1` but remain disabled until an ADR records UX and
  determinism evidence. Formatter-backed formatting is used only through
  standard capability-gated methods.
- **R-16 — workspace index/watcher:** retain the server's bounded on-demand
  `.strudel` scan (500-result cap, symlink/traversal/read guards). No persistent
  index or watcher is added; either requires a new ADR with safety evidence.
- **R-17 — cross-file rename/call hierarchy:** keep rename document-scoped and
  call hierarchy document-local. Navigation locations are not proven call edges;
  a future upstream contract change or reproducible project evidence is required
  before workspace edits are enabled.
- **R-18 — parser forward compatibility:** keep exact pin
  `tree-sitter-strudel@2.1.0`
  with ABI 15 and the fail-loud guard. Any future bump requires an ABI/CST
  compatibility matrix, matching official queries, and an ADR. No parser source
  or binary is vendored.
- **R-19 — upstream grammar gaps:** track `%` modulo in JS expressions, `??`,
  object shorthand/destructuring, rest/spread args, default imports, and mini
  notation gaps upstream. Graceful degradation is documented in `SPEC.md` and
  exercised by recovery fixtures. No local grammar fork or patched parser.
- **R-20 — query ownership:** ship only official `highlights.scm` and
  `locals.scm`. The local `@function.method` priority tweak stays minimal and
  documented. Extra query files require upstream publication and an ADR.

## Consequences

- Language behavior for `v1.0.0` is stable and independent of optional
  negotiated server features.
- Improving cross-file navigation or grammar coverage requires upstream work
  plus a new decision; it cannot be slipped into a patch release.
- The pinned parser and its official queries remain a matched pair; health fails
  loudly on ABI or version mismatch.

## Alternatives considered

- **Enable every advertised server capability:** rejected because additive
  negotiated features can change editor behavior without a stable contract.
- **Add a workspace watcher immediately:** rejected due to unbounded filesystem
  and privacy surface.
- **Vendor a patched grammar:** rejected by ADR-0003 and the project dependency
  policy.
- **Invent extra query files:** rejected because upstream provides only two.
