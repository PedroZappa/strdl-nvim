# ADR-0067: Upgrade LSP and Tree-sitter parser pins

- **Status:** Accepted (2026-12-22). Explicit operator request to upgrade to the
  latest published `strudel-lsp-server` and `tree-sitter-strudel` versions.
- **Date:** 2026-12-22
- **Supersedes in part:** [ADR-0049](0049-upgrade-lsp-pin-to-1.5.0.md),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md) (pins).
- **Relates to:** [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0029](0029-upgrade-language-tooling-pins.md),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md),
  [ADR-0066](0066-refresh-strudel-runtime-pins.md).

## Context

Registry metadata checked on 2026-12-22:

| Package | Previous pin | Latest published | License | `dist.integrity` |
| --- | --- | --- | --- | --- |
| `strudel-lsp-server` | `1.6.0` | `1.7.0` | AGPL-3.0-or-later | `sha512-Et82XDdRUgdXsv94AyT/VeqKlYDUHk9niMzW+zG5/2du8kKZu/t7aF4MfdiNXagZJBqBMPVm6cAWvEOmb4mlvg==` |
| `tree-sitter-strudel` | `2.1.1` | `2.2.1` | AGPL-3.0-or-later | `sha512-t1GhgoyQPShLK0emqig5SdhCXmnWBccZ1Zwuhh5Ol8k+B2i80oBmlzwcSfLVVEQAAf+uss2soo6y+0qbCvwTWA==` |

`strudel-lsp-server@1.7.0` depends on `tree-sitter-strudel@2.2.1`, so the two
latest pins align. Comparison of the published `1.7.0` package against installed
`1.6.0` shows the compiled `dist/` tree is byte-identical: the capability
matrix, the exact three `strudelLsp` settings keys, semantic-token legend and
generated language facts (`strudel-1.3.0`) are unchanged. Only `package.json`
(version and parser dependency) and README differ. Pull diagnostics and
semantic-token delta remain opt-in and unconsumed, preserving the frozen v1
contract (ADR-0007).

`tree-sitter-strudel@2.2.1` keeps ABI 15, language `strudel`, scope
`source.strdl`, and ships byte-identical official `highlights.scm` and
`locals.scm`. Its grammar removes six conflict rules, changing `node-types.json`
and `parser.c`; a direct node-binding comparison confirms it fixes the
negative-step Euclidean syntax `note("c(3, -8)").dec(0.5)` while `c!` /`c!!`,
`%`, `??`, `?.` and non-ASCII JS identifiers remain upstream grammar gaps
(tolerated by evaluation in `lua/strdl/eval.lua`). It also corrects the grammar
license header from `AGPL-3.0-only` to `AGPL-3.0-or-later`.

## Decision

Set `lsp.pin = '1.7.0'` and `parser.pin = '2.2.1'` in config defaults,
validation, `lua/strdl/lsp.lua.M.PIN`, `lua/strdl/ts.lua` defaults and
current-state
documents and pin assertions. Keep ABI 15, `config_version = 1`, protocol
`strdl/1`, the three forwarded settings keys, conservative capability gating,
and ADR-0066's runtime pins unchanged. Upgrade the locally bootstrapped LSP
(`~/.local/share/nvim/strdl/npm`) to `1.7.0` and rebuild the local ABI 15
parser from `2.2.1` via the existing opt-in path. Nothing is installed from
`setup()` or the required deterministic gate.

## Alternatives

- **Keep `1.6.0` / `2.1.1` ** — rejected: misses the upstream parser fix and
  leaves the editor parser out of sync with the server's own parser dependency.
- **Update only the parser** — rejected: `1.6.0` bundles `2.1.1`; upgrading
  both keeps editor and LSP grammars aligned.

## Consequences

- `:checkhealth strdl` and `make health` report `1.7.0` and `2.2.1` once the
  local installs are refreshed.
- `lua/strdl/eval.lua` 's `known_parser_gap` tolerance is retained for syntax
  still unsupported by `2.2.1`; `c(3, -8)` now parses natively.
- Historical ADRs, archived roadmap records and past verification logs keep
  their original pins as historical evidence.

## Verification

- `NO_COLOR=1 make verify` (deterministic gate, doc/type/width checks, health).
- `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh` against installed `1.7.0`.
- `make parser-install` / `make bootstrap` rebuild with `2.2.1` (ABI 15 check).
- Opt-in real-engine checks from ADR-0066 remain green.

## Verification (2026-12-22)

- `npm install --prefix ~/.local/share/nvim/strdl/npm strudel-lsp-server@1.7.0`
  and `make parser-install` rebuilt the local installs;
  `make health` reports parser `2.2.1` and LSP `1.7.0` with no warnings.
- `NO_COLOR=1 make verify`: 1002 passed, 0 failed (63/63 specs); doc coverage,
  strict JS types, Markdown width, whitespace and structured health clean.
- `STRDL_LSP_BIN=... STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`: PASS.
- `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`: PASS (ABI 15, pinned
  parser `2.2.1`, both official queries parse, 14 highlight captures active).
- Direct node-binding test: `note("c(3, -8)").dec(0.5)` now parses without
  ERROR on `2.2.1`; `c!` /`c!!`, `%`, `??`, `?.` and non-ASCII identifiers
  remain known upstream gaps tolerated by `lua/strdl/eval.lua`.
- Opt-in real-engine checks from ADR-0066 (`real-engine-smoke`,
  `real-engine-controls`, `real-engine-inline`, `real-engine-hydra`,
  `visual-engine-baseline`) remain green.
