# ADR-0081: Upgrade LSP pin to `strudel-lsp-server@1.8.0`

- **Status:** Accepted (2026-12-25). Explicit operator request to pin the
  project to the newly published `strudel-lsp-server` release.
- **Date:** 2026-12-25
- **Supersedes in part:** [ADR-0067](0067-upgrade-lsp-and-parser-pins.md)
  (LSP pin only; parser pin `2.2.1` is unchanged).
- **Relates to:** [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0067](0067-upgrade-lsp-and-parser-pins.md),
  [ADR-0024](0024-v1-api-stability.md).

## Context

Registry metadata checked on 2026-12-25:

| Package | Previous pin | Latest published | License | `dist.integrity` |
| --- | --- | --- | --- | --- |
| `strudel-lsp-server` | `1.7.0` | `1.8.0` | AGPL-3.0-or-later | `sha512-hopMUTjgLQOTTXsv0/wKuKadFXJRjbXYIDRiMmTicZ5dQXMqRyjppGhRL6ZA7E35Pb5DO4RGsgcn+e/Grx90hQ==` |

`strudel-lsp-server@1.8.0` was published on 2026-12-25. `npm view` reports
unchanged engines (`node ^24 || ^26`, `npm >=11 <12`) and unchanged runtime
dependencies (`tree-sitter-strudel@2.2.1`, `strudel-formatter@0.2.0`,
`vscode-languageserver@11.0.1`).

Direct comparison of the published `1.8.0` tarball against installed `1.7.0`:

- `initialize` capability matrix is identical (completion `['.']` with resolve,
  hover, signature help `['(', ',']`, definitions, references, symbols, code
  actions, formatting, folds, selection ranges, inlay hints, semantic tokens,
  call hierarchy, document highlights; conditional pull diagnostics and
  semantic-token delta remain negotiate-only).
- The `strudelLsp` configuration keys and diagnostic code set are unchanged;
  the plugin's exact-three-key settings whitelist and curated severity table
  remain valid.
- `1.8.0` is an additive MINOR: expanded generated language database
  (`sampleNames`, `strudelSamples`, `strudelUpstream`), updated completion,
  hover and mini-notation candidates, and a bounded stdio helper
  (`lsp/boundedStdio.js`).

The frozen v1 contract (ADR-0007) therefore needs no change; post-v1
negotiated capabilities remain unconsumed.

## Decision

Set `lsp.pin = '1.8.0'` in `lua/strdl/config.lua` defaults and validation and
`lua/strdl/lsp.lua.M.PIN`; update current-state documentation, manual
prerequisites and deterministic pin assertions. Keep `parser.pin = '2.2.1'`,
ABI 15, `config_version = 1`, protocol `strdl/1`, the three forwarded
`strudelLsp` settings keys and ADR-0066 runtime pins unchanged. Historical
provenance in `scripts/data/lsp-api-facts.json`,
`lua/strdl/data/reference.json` and `scripts/build-reference.mjs` stays at
`strudel-lsp-server@1.7.0`, the version those generated facts came from.

Refreshing the locally bootstrapped server to `1.8.0` remains an explicit
opt-in operator action (`:StrdlBootstrap` or `npm install --prefix
stdpath('data')/strdl/npm strudel-lsp-server@1.8.0`). Nothing is installed by
`setup()` or the required deterministic gate (ADR-0023).

## Alternatives

- **Keep `1.7.0`** — rejected by explicit operator request for the new release;
  misses upstream language facts and bounded stdio handling.
- **Consume post-v1 pull diagnostics / semantic-token delta** — rejected;
  outside this pin migration and ADR-0007's conservative capability contract.

## Consequences

- `:checkhealth strdl` and `make health` expect `1.8.0` and report a
  version-mismatch warning until the local install is refreshed; the
  deterministic gate does not install or require a local server.
- `strdl-lsp-server@1.7.0` provenance in offline reference data is preserved
  as a dated fact source, not rewritten to claim `1.8.0` generation.
- Historical ADRs, archived roadmap records and past verification logs keep
  their original pins as historical evidence.

## Verification

- `NO_COLOR=1 make verify` (Lua syntax, deterministic specs, doc coverage,
  strict JS types, 80-column Markdown, whitespace, structured health).
- `STRDL_LSP_BIN=<installed 1.8.0> STRDL_REAL_LSP=1 sh
  tests/integration/real_lsp.sh` after an approved local bootstrap.
- `:checkhealth strdl` reports `1.8.0` with no version-mismatch warning once
  the local install is refreshed.
