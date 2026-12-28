# ADR-0085: Upgrade LSP pin to `strudel-lsp-server@1.9.4`

- **Status:** Accepted (2026-12-28). Coordinated LSP-side upgrade following the
  `3.0.2` parser pin in [ADR-0084](0084-upgrade-parser-pin-to-3.0.2.md).
- **Date:** 2026-12-28
- **Supersedes in part:** [ADR-0081](0081-upgrade-lsp-pin-to-1.8.0.md)
  (LSP pin `1.8.0` only; its frozen v1 capability contract remains in force).
- **Relates to:** [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0022](0022-upgrade-package-pins.md),
  [ADR-0029](0029-upgrade-language-tooling-pins.md),
  [ADR-0067](0067-upgrade-lsp-and-parser-pins.md),
  [ADR-0081](0081-upgrade-lsp-pin-to-1.8.0.md),
  [ADR-0084](0084-upgrade-parser-pin-to-3.0.2.md).

## Context

`strudel-lsp-server@1.8.0` bundled `tree-sitter-strudel@2.2.1` and
`strudel-formatter@0.2.0`. Its Tree-sitter parser rejected JavaScript forms that
the `3.0.2` editor parser accepted: `%`, `??`, `&&`, `||`, `?.`, compound
assignment operators, and non-ASCII identifiers. ADR-0084 upgraded the editor
parser to `3.0.2` and kept `lua/strdl/lsp.lua`'s exact-token
`textDocument/publishDiagnostics` filter as a temporary compatibility bridge
for `server-1.8.0` `syntax-error` diagnostics.

`strudel-lsp-server@1.9.4` is published from tag `v1.9.4` with
`tree-sitter-strudel@3.0.2` and `strudel-formatter@0.3.1`. Its parser now closes
the former `%`, `??`, `&&`, `||`, `?.` and non-ASCII identifier gaps; a real
corpus check produced 484 clean parses and 0 parser gaps. The editor and server
grammars therefore agree, and the client-side token suppression is no longer
justified: suppressing exact snippets such as ``Unexpected syntax near `%` ``
would now hide genuine syntax errors emitted by server `1.9.4`.

## Decision

Set `lsp.pin = '1.9.4'` in `lua/strdl/config.lua` defaults and validation
(`lsp.pin must be 1.9.4`) and in `lua/strdl/lsp.lua.M.PIN`. Keep ABI 15,
`parser.pin = '3.0.2'`, `config_version = 1`, protocol `strdl/1`, the frozen v1
capability contract (ADR-0007), conservative capability gating, the three-key
`strudelLsp` settings whitelist, and ADR-0066 runtime pins unchanged.

Remove `GAP_OPERATORS`, `is_grammar_gap_snippet` and `SYNTAX_ERROR_SNIPPET` from
`lua/strdl/lsp.lua`. Keep `M.filter_diagnostics` and the scoped
`textDocument/publishDiagnostics` handler as an identity pass-through so the
wiring and public function surface remain stable. Curated R-117 severity
defaults (`unknown-global` and `unknown-pattern-method` → `hint`) remain for
informational catalog noise and stay fully overridable.

Update current-state pins, troubleshooting rows and diagnostic-filter
descriptions in `AGENTS.md`, `README.md`, `SPEC.md`, `doc/strdl.txt`,
`docs/USER_MANUAL.md`, `docs/RELEASE.md`, `docs/ROADMAP.md`,
`docs/TEST_PLAN.md`, `docs/PLUGIN_SKELETON.md`, `docs/LOCAL_DEVELOPMENT.md`,
`docs/IMPLEMENTATION_PLAN.md` (superseding banner), `docs/COMPLETION_MANUAL.md`,
`docs/COMPLETION_DOC_MANUAL.md`, `docs/FULL_WINDOW_MANUAL.md`,
`lua/strdl/completion.lua`, `tests/harness/fake_lsp.lua`,
`tests/unit/{bootstrap,config,health,lsp,release}_spec.lua` and
`tests/ux/surface_docs_spec.lua`. Update `tests/unit/lsp_spec.lua` expectations
to assert that all diagnostics pass through and add a regression case proving
`syntax-error` diagnostics for `%`, `??`, `&&`, `||`, `?.` and non-ASCII
identifiers are no longer suppressed. Historical ADRs (including ADR-0081 and
ADR-0084), archived roadmaps and dated verification sections keep their original
pins as historical evidence.

Refreshing a locally bootstrapped server to `1.9.4` remains an explicit opt-in
operator action (`:StrdlBootstrap`); `setup()` and the required deterministic
gate never install or download a server (ADR-0023).

## Alternatives

- **Keep `1.8.0` and the exact-token filter** — rejected: leaves server-side
  parsing on `2.2.1` and permanently hides real `syntax-error` diagnostics on
  valid `3.0.2` forms.
- **Narrow the filter to other server gaps** — rejected: no remaining exact-token
  `syntax-error` false positive is established for `1.9.4`; an identity
  pass-through avoids silently hiding genuine errors.
- **Remove `M.filter_diagnostics` and its handler entirely** — rejected for this
  change: the handler wiring and exported function are stable surfaces used by
  tests and consumers; removing them is an unnecessary API change.

## Consequences

- `:checkhealth strdl` and `make health` expect `1.9.4` and emit a
  version-mismatch WARN until the local install is refreshed via the opt-in
  bootstrap. No dependency was installed by this decision.
- All `syntax-error` diagnostics from the server reach the editor unchanged;
  genuine errors on formerly gapped tokens are now visible.
- The doc-comment and spec surface now asserts `1.9.4` in current-state docs,
  with a stale-`1.8.0` guard on the two short surface docs.
- Post-v1 negotiated capabilities remain unconsumed (ADR-0007, R-145).

## Verification

- `NO_COLOR=1 make verify`: 1218 passed, 0 failed (74/74 specs); Lua syntax,
  typed in-code doc coverage (359 files), strict JS types, 80-column Markdown
  width, whitespace and structured health clean. Structured health reports an
  expected WARN for the locally installed `1.8.0` server versus the `1.9.4` pin
  (no install performed).
- `NO_COLOR=1 make check`: 1218 passed, 0 failed; doc, type, width and
  whitespace checks clean.
- `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`: PASS — ABI 15, pinned
  parser `3.0.2`, both official queries parse, 14 highlight captures active.
- Real-server `1.9.4` smoke and local bootstrap refresh remain opt-in operator
  checks once `strudel-lsp-server@1.9.4` is installed locally.
