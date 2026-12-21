# ADR-0061: Mini-notation node evaluation scope

- **Status:** Accepted (2026-12-21). Authorizes the R-110 additive eval scope.
- **Date:** 2026-12-21
- **Relates to:** [ADR-0024](0024-v1-api-stability.md),
  [ADR-0003](0003-abi15-parser-and-query-ownership.md),
  [`PLUGIN_SKELETON.md`](../PLUGIN_SKELETON.md) §5,
  [`ROADMAP.md`](../ROADMAP.md) R-110.

## Context

Evaluation already targets a buffer, line, node, selection, or the `auto`
combination. The pinned `tree-sitter-strudel@2.1.1` grammar exposes
`mini_step`, `mini_subsequence` and `mini_euclidean` nodes inside mini-notation
strings, but no eval path uses them. Users cannot currently target one step or
one subsequence without creating a visual selection, and the existing editor
step navigation is text-based rather than syntax-node-based.

## Decision

- Add an opt-in `mini` value to the existing eval scope set and an optional
  `opts.mini = { kind = 'step'|'subsequence'|'euclidean'|'any', index = n,
  row = r, col = c }` selector. `:StrdlEval mini` remains a thin wrapper over
  the same API.
- Add `strdl.eval.mini_range(opts)` as a read-only helper returning the
  selected node's range and text. It mutates no buffer content and adds no
  mapping or top-level command.
- `strdl.mini` is pure: it walks Tree-sitter nodes already parsed for the
  buffer, with no new `queries/strudel/*.scm` file, no dependency and no custom
  grammar copy.
- A malformed selector fails with `mini_invalid`; an absent node fails with
  `mini_unavailable`. Neither falls back to line or buffer evaluation. The
  `should_hush = false` fragment policy and audio consent gates are unchanged.
- No config key, protocol version, Tree-sitter query file or consent behavior
  changes.

### ADR-0024 classification

- The new scope value and selector are **stable when opted into**: their
  defaults, error codes and read-only behavior are contractual.
- The internal selector implementation and exact traversal depth are
  experimental and may change with a changelog note.
- Existing scope defaults (`buffer`) and `<leader>se`'s `auto` behavior are
  unchanged, so no major version or migration is required.

## Rationale

Using the pinned grammar's own nodes avoids a text approximation that would
mis-handle nested subsequences or euclidean mini syntax. A pure selector keeps
the required gate deterministic with fake nodes, and the additive scope keeps
the existing command surface stable.

## Alternatives

- **New `:StrdlEvalMini` command** — rejected: it would add a top-level command
  for behavior already expressible through `:StrdlEval mini`.
- **New `queries/strudel/mini.scm` file** — rejected by R-110 and ADR-0003:
  the official query set is not extended.
- **Text-only step splitting** — rejected: it duplicates grammar rules and
  misreads nested mini constructs.
- **Silent fallback to line evaluation** — rejected: callers must be told when
  a requested mini node is absent or malformed.

## Consequences

- `PLUGIN_SKELETON.md`, user docs and the eval spec must describe the new
  scope, selector and error codes.
- Headless tests use fake syntax nodes; real parser behavior is checked only by
  the opt-in real checks.
