# ADR-0003: Own parser registration and ship official queries

- **Status:** Accepted
- **Date:** 2026-11-29
- **Superseded in part by:** [ADR-0022](0022-upgrade-package-pins.md) (parser
  pin advanced to `2.1.0`), [ADR-0029](0029-upgrade-language-tooling-pins.md)
  (parser pin now `2.1.1`; ABI/query ownership unchanged)

## Context

`tree-sitter-strdl` publishes generated parser sources and official
`highlights.scm` / `locals.scm` queries, but no first-class Neovim installer.
Its `local_install` script only copies queries into a hardcoded `lazy.nvim`
path. The parser emits ABI 15 and requires Tree-sitter ≥ 0.25. The package
manifest is 2.0.3 while the published LSP server pins
`tree-sitter-strudel@2.0.2`.

Upstream provides no `folds.scm`, `indents.scm`, `injections.scm`, or
`tags.scm`. Locals are syntactic: `@local.reference` matches every identifier
and definition coverage is incomplete.

## Decision

- Require a Tree-sitter runtime supporting ABI 15; fail health checks otherwise.
- Use `strudel` as the Tree-sitter language name and Neovim filetype.
- Map `.strdl` to the same filetype; keep scope `source.strdl`.
- The plugin owns parser acquisition/build/registration.
- Ship the two official query files under `queries/strudel/`.
- Pin parser version to `2.0.2` to align with the published server unless CST
  compatibility is verified for a newer version.
- Use core `vim.treesitter.foldexpr`; use LSP only for semantic features.

## Consequences

- Users get a consistent setup without `nvim-treesitter` being mandatory.
- Parser detection is automatic, but building the pinned parser is opt-in
  (`parser.auto_install = true` or `require('strdl.ts').install()`); no network
  or compiler side effect occurs by default.
- No semantic behavior is derived from Tree-sitter locals.
- Known grammar gaps can produce parse errors; eval safety must allow a
  deliberate override.
- Version drift in upstream docs must be handled by treating query files and
  `src/node-types.json` as source of truth.

## Alternatives considered

- Rely on `nvim-treesitter` to install the parser: rejected as a mandatory
  dependency.
- Consume the npm native addon directly: rejected because Neovim needs its own
  compiled parser library.
- Write custom mini-notation queries: rejected because the grammar intentionally
  keeps mini strings opaque.
