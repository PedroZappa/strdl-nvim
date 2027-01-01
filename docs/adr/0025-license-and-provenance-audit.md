# ADR-0025: License and provenance audit for `v1.0.0`

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0020](0020-local-strudel-assets.md),
  [ADR-0021](0021-hydra-local-assets.md),
  [ADR-0022](0022-upgrade-package-pins.md)
- **Superseded in part by:** [ADR-0029](0029-upgrade-language-tooling-pins.md)
  (pins advanced to `1.4.0` / `2.1.1`),
  [ADR-0049](0049-upgrade-lsp-pin-to-1.5.0.md) (LSP pin `1.5.0`),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md) (LSP pin now `1.6.0`; parser
  `2.1.1`; both keep AGPL-3.0-or-later per npm metadata, so license provenance
  is unchanged)

## Context

`SPEC.md` carried an open blocker: AGPL compatibility of bundled helper packages
still needed verification. Before calling the next release `v1.0.0`, every
vendored or installed artifact must have a known license, preserve its license
text, and be compatible with this project's AGPL-3.0-or-later license.
`strudel-atlas` is declared AGPL-3.0-or-later; its data is still not vendored
into this repository.

## Decision

The audited inventory is:

| Artifact | Version | License | Distribution |
| --- | --- | --- | --- |
| `strdl.nvim` | `v0.1.0` baseline | AGPL-3.0 (`LICENSE`) | This repository |
| `@strudel/web` | 1.3.0 | AGPL-3.0-or-later | Vendored ESM + `LICENSE` |
| `@strudel/repl` | 1.3.0 | AGPL-3.0-or-later | Vendored ESM + `LICENSE` |
| `@strudel/draw` | 1.2.6 | AGPL-3.0-or-later | Vendored ESM + `LICENSE` |
| `@strudel/reference` | 1.2.2 | AGPL-3.0-or-later | Vendored ESM + `LICENSE`, retained as the pinned published artifact |
| Strudel live REPL docs | 1.2.5 (fetched 2026-12-13) | AGPL-3.0-or-later | `dist/live-docs.json` extracted from the public `strudel.cc` REPL bundle; `PROVENANCE.md` records the source; filtered offline JSON under `lua/strdl/data/reference.json` |
| `@strudel/hydra` | 1.2.6 | AGPL-3.0-or-later | Vendored ESM + `LICENSE` |
| `hydra-synth` | 1.4.0 | AGPL-3.0 (`LICENSE` text) | Vendored dist + `LICENSE` |
| `playwright-core` | 1.65.1 from lockfile | Apache-2.0 | Optional npm dependency, not vendored into `public/vendor` |
| `strudel-lsp-server` | 1.2.1 | AGPL-3.0-or-later | npm artifact; separate stdio process; not vendored |
| `tree-sitter-strudel` | 2.1.0 | AGPL-3.0-or-later | npm artifact; locally built parser; grammar not vendored |
| `strudel-formatter` | 0.1.0 | AGPL-3.0-or-later | Transitive npm dependency of the server |
| `strudel-atlas` | 0.1.0 local | AGPL-3.0-or-later | Not vendored; no atlas data in this repository |

Compatibility conclusion: the vendored AGPL packages and AGPL-3.0 project are
compatible when upstream copyright and license texts are preserved, which the
vendoring script already does. Apache-2.0 `playwright-core` is an optional
dependency used to drive a local browser and is not bundled as vendored source;
its license remains in `node_modules`. No license conflict blocks `v1.0.0`.

The reference JSON under `lua/strdl/data/reference.json` is version 2: a
filtered derivative of the newer Strudel REPL docs dataset. It keeps the
upstream AGPL-3.0-or-later license, records the source and transformation in the
file itself, and is regenerated only by the opt-in `node
scripts/build-reference.mjs` (ADR-0039). The original published
`@strudel/reference@1.2.2` ESM artifact and its `LICENSE` remain vendored. No
source is copied into Lua.

`strudel-atlas` is AGPL-3.0-or-later, but no atlas data is copied into this
repository; hover/completion continue to come from the LSP. The earlier
"no license declaration" blocker is therefore resolved without vendoring.

`lua/strdl/data/sound-voices.json` is version 1: a name-only derivative of the
pinned `strudel-lsp-server@1.9.4` snapshot `strudel-samples-2026-12-25`
(1,059 handles, 7 map sources). It records the upstream packages, source
repository/commit/path/digest and each source's `licenseNote` verbatim,
including the note that most sample-map repositories declare no repository
license and carry mixed per-sample licenses. No map JSON, waveform data or
audio is vendored. The opt-in `node scripts/build-sound-voices.mjs` regenerates
it only on an LSP pin change with rechecked upstream license notes (ADR-0103).

## Consequences

- The release artifact checklist must verify the presence of every vendored
  `LICENSE` file.
- Any version bump of a vendored package requires its license metadata and
  license file to be rechecked and this ADR updated.
- `SPEC.md`, `README.md`, and `docs/RELEASE.md` no longer describe the license
  audit as open; the remaining atlas decision is tracked as a non-goal.
- No change to the project's AGPL-3.0 license is made.

## Alternatives considered

- **Dual-license the plugin:** rejected; requires explicit user approval and is
  unnecessary.
- **Vendor the LSP server or parser:** rejected for licensing, platform, and ABI
  reasons; both remain published artifacts.
- **Vendor atlas data without a license:** rejected; redistribution rights are
  unresolved.
