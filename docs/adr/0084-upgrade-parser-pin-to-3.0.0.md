# ADR-0084: Upgrade Tree-sitter parser pin to `tree-sitter-strudel@3.0.2`

- **Status:** Accepted (2026-12-28). Coordinated upgrade of the editor's
  Tree-sitter parser pin to the `3.0.2` grammar while keeping the published LSP
  pin unchanged.
- **Date:** 2026-12-28
- **Supersedes in part:** [ADR-0067](0067-upgrade-lsp-and-parser-pins.md)
  (parser pin `2.2.1` only; its LSP pin was already superseded by
  [ADR-0081](0081-upgrade-lsp-pin-to-1.8.0.md)).
- **Relates to:** [ADR-0003](0003-abi15-parser-and-query-ownership.md),
  [ADR-0022](0022-upgrade-package-pins.md),
  [ADR-0027](0027-language-tooling-evolution-decisions.md),
  [ADR-0067](0067-upgrade-lsp-and-parser-pins.md),
  [ADR-0081](0081-upgrade-lsp-pin-to-1.8.0.md).

## Context

`tree-sitter-strudel@2.2.1` kept ABI 15, language `strudel` and scope
`source.strdl`, but its grammar left several JavaScript forms that Acorn/krill
accept as parse errors: `%`, `&&`, `||`, `??`, `?.`, compound assignment
operators, and non-ASCII JS identifiers. `lua/strdl/eval.lua` carried a broad
`known_parser_gap` tolerance for those forms, and `lua/strdl/lsp.lua` filtered
the matching `syntax-error` diagnostics from `strudel-lsp-server@1.8.0`.

The `3.0.2` grammar closes those parser gaps and introduces an intentional
breaking CST change:

- `assignment_expression` now exposes an `operator` field.
- Binary expression operators are widened to include `%`, `&&`, `||`, `??`,
  `+=`, `-=`, `*=`, `/=`, `%=`, `&&=`, `||=` and `??=`.
- ABI 15, language `strudel`, scope `source.strdl`, the mini-notation CST
  contract, and the two official query files (`highlights.scm`, `locals.scm`)
  remain the public surface.

The shipped `queries/strudel/highlights.scm` adds the twelve new operator
tokens to `@operator`, keeps the official `3.0.2` method capture
(`property: (identifier) @function.method` with priority `110`) and the local
`template_chars`/`template_string` `@string` addition; `locals.scm` is
unchanged.

`strudel-lsp-server@1.8.0` still depends on `tree-sitter-strudel@2.2.1`, so
server-side parsing and generated language facts remain on the older grammar.
Registry metadata checked on 2026-12-28 reports `2.2.1` as the latest published
`tree-sitter-strudel` version; `3.0.2` is not yet available from npm.

## Decision

Set `parser.pin = '3.0.2'` in `lua/strdl/config.lua` defaults and validation
(`parser.pin must be 3.0.2`) and in `lua/strdl/ts.lua` state defaults and
`setup` fallback. Keep `lsp.pin = '1.8.0'`, ABI 15, `config_version = 1`,
protocol `strdl/1`, the three-key `strudelLsp` settings whitelist, conservative
capability gating, and ADR-0066 runtime pins unchanged.

Narrow `lua/strdl/eval.lua`'s `known_parser_gap` tolerance to remaining regex
literal and mini-notation internals; `%`, `??`, `?.`, `&&`, `||`, `..` and
non-ASCII identifiers no longer need blanket tolerance. Update the synthetic
gap regression test to use `const r = /[)]/; note("c4")`.

Retain `lua/strdl/lsp.lua`'s exact-token `publishDiagnostics` filter as a
documented `strudel-lsp-server@1.8.0` compatibility measure until the LSP pin
itself is upgraded in a separate coordinated change. No test or validation is
weakened.

Update all current-state pins and known-gap descriptions in `AGENTS.md`,
`README.md`, `SPEC.md`, `doc/strdl.txt`, `docs/USER_MANUAL.md`,
`docs/RELEASE.md`, `docs/ROADMAP.md`, `docs/TEST_PLAN.md` (current-state
sections only), `docs/IMPLEMENTATION_PLAN.md` (banner),
`docs/LOCAL_DEVELOPMENT.md`, `docs/PLUGIN_SKELETON.md`,
`tests/unit/release_spec.lua`, `tests/unit/ts_spec.lua`,
`tests/ux/surface_docs_spec.lua` (stale-`2.2.1` guard) and
`tests/integration/abi_check.lua`. Historical ADRs, archived roadmap records,
dated verification sections and past CHANGELOG entries keep their original
pins as historical evidence.

Refreshing a locally bootstrapped parser remains an explicit opt-in operator
action (`:StrdlBootstrap` or `make parser-install`); `setup()` and the required
deterministic gate never install or download a parser (ADR-0023).

## Alternatives

- **Keep `2.2.1`** — rejected: leaves the editor grammar behind the `3.0.2`
  CST and permanent blanket tolerance for already-closed gaps.
- **Upgrade parser and LSP together** — deferred: `strudel-lsp-server@1.8.0`
  is the current published server and still bundles `2.2.1`; no newer server
  release exists to pin. The client-side legacy diagnostic filter bridges the
  mismatch without coupling editor parsing to the server's grammar.
- **Remove the LSP diagnostic filter immediately** — rejected: server `1.8.0`
  would emit false `syntax-error` warnings on valid `3.0.2` syntax until the
  server is upgraded.

## Consequences

- `:checkhealth strdl` and `make health` report the `3.0.2` pin; installs with
  a bootstrapped `2.2.1` parser emit a version-mismatch warning until the
  parser is refreshed, and the new `@operator` tokens do not compile against
  the older parser's node types.
- `highlights.scm` gains coverage for `%`, `&&`, `||`, `??` and the six compound
  assignment tokens; evaluation no longer suppresses genuine errors on forms
  `3.0.2` parses natively.
- `strudel-lsp-server@1.8.0` continues to emit legacy parser-gap diagnostics
  filtered only by exact token, so real syntax errors stay visible.
- The `3.0.2` CST is a breaking syntax-tree API change for downstream
  consumers; downstream queries using the old assignment/binary operator
  structure must be reviewed against `node-types.json`.

## Verification

- `NO_COLOR=1 make verify`: 1217 passed, 0 failed (74/74 specs); Lua syntax,
  typed in-code doc coverage (359 files), strict JS types, 80-column Markdown
  width, whitespace and structured health gate clean.
- Structured health on this machine reports an expected WARN for the installed
  `2.2.1` parser versus the `3.0.2` pin and a query-compile ERROR for the
  new `@operator` tokens against that older parser. The opt-in
  `make parser-install` and
  `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`
  checks remain to be run once `tree-sitter-strudel@3.0.2` is published to npm
  and bootstrapped; no parser was installed or downloaded by this change.
