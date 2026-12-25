# ADR-0022: Upgrade compatibility pins to the latest published Strudel tooling

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0003](0003-abi15-parser-and-query-ownership.md),
  [ADR-0007](0007-published-lsp-v1-contract.md)
- **Superseded in part by:** [ADR-0029](0029-upgrade-language-tooling-pins.md)
  (pins advanced to `1.4.0` / `2.1.1`),
  [ADR-0049](0049-upgrade-lsp-pin-to-1.5.0.md) (LSP pin `1.5.0`),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md) (LSP pin `1.6.0`; parser
  `2.1.1`),
  [ADR-0067](0067-upgrade-lsp-and-parser-pins.md) (pins `1.7.0` / `2.2.1`;
  capability matrix unchanged),
  [ADR-0081](0081-upgrade-lsp-pin-to-1.8.0.md) (current LSP pin `1.8.0`,
  parser `2.2.1`; capability matrix unchanged)

## Context

ADR-0003 and ADR-0007 locked `tree-sitter-strudel@2.0.2` and
`strudel-lsp-server@1.0.0` to the artifacts current at the first release. The
sibling package checkouts and the public registry have since moved on. Registry
state on 2026-12-03:

| Package | Published latest | Notes |
| --- | --- | --- |
| `strudel-lsp-server` | `1.2.1` | Documentation-only patch over `1.2.0`; no capability, configuration-key, diagnostic-code, dependency, platform, or Strudel-snapshot change. `1.2.0` added formatter-backed formatting and the `2.1.0` parser pin. |
| `tree-sitter-strudel` | `2.1.0` | ABI 15 retained; adds mini-notation CST nodes and seven new `@mini.*` captures plus `(mini_number)`. |
| `strudel-formatter` | `0.1.0` | Library only; consumed indirectly through the LSP server. |
| `strudel-atlas` | unpublished (`0.1.0` locally) | Rust crate and exported JSON; not on npm or crates.io. Its upstream license is AGPL-3.0-or-later (ADR-0025); no atlas data is vendored. |

The plugin has no direct code path to the formatter or atlas. Keeping the old
pins would leave the plugin on artifacts that no longer match the available
parser queries and server behavior.

## Decision

- Set `lsp.pin = '1.2.1'` and `parser.pin = '2.1.0'` in config validation,
  client constants, documentation, and release contract tests.
- Keep the conservative LSP capability matrix. Do not add pull diagnostics,
  semantic-token range/delta, signature-help `range`, or any post-v1 provider.
  Standard formatting stays capability-gated; the server's formatter-backed
  output is not a new plugin feature.
- Ship the official `2.1.0` `highlights.scm`, preserving the local
  `@function.method` priority tweak. `locals.scm` was already byte-identical
  upstream.
- Record `strudel-formatter@0.1.0` and `strudel-atlas@0.1.0` as related versions
  in documentation only. Do not add config keys or vendored data for packages
  the plugin does not consume.
- Preserve the published-artifact policy: install from npm, no local source
  paths and no vendored grammar in the product configuration. Local checkouts
  remain a development-only override documented in `docs/LOCAL_DEVELOPMENT.md`.

## Consequences

- Installation instructions, help text, SPEC, plan, skeleton, release notes,
  test plan, and AGENTS.md now name `1.2.1` / `2.1.0`. Historical verification
  entries keep the versions that were current when they ran.
- ADR-0003 and ADR-0007 remain as historical records; their version pins are
  superseded only by this decision.
- The opt-in ABI check and real LSP smoke first passed against local checkouts,
  then passed on 2026-12-03 against the **installed**
  `tree-sitter-strudel@2.1.0`
  parser and `strudel-lsp-server@1.2.1` binary produced by `make bootstrap`. The
  installed runs verified ABI 15, pinned versions, both queries, exact settings
  keys, and a `documentSymbol` response; evidence is in `docs/TEST_PLAN.md`.
- No dependency was installed, no grammar or parser was vendored, and no new
  config key was introduced.

## Alternatives considered

- **Keep `1.0.0` / `2.0.2` :** rejected because the published artifacts and
  official queries have moved on and the user authorized the upgrade.
- **Pin the local working-tree versions (`1.2.0` server):** rejected because
  npm already publishes `1.2.1` with the same contract, and a local path is not
  a reproducible user install.
- **Enable post-v1 LSP capabilities:** rejected to keep editor behavior
  independent of additive negotiated features.
- **Add explicit formatter/atlas config pins:** rejected because the plugin has
  no direct integration with either package; their versions are documentation
  facts, not compatibility gates.
- **Keep the 2.0.2-era queries with the 2.1.0 parser:** rejected because the new
  mini-notation nodes would never be highlighted.
