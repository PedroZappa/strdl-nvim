# ADR-0086: Canonical offline reference from `strudel-atlas`

- **Status:** Accepted (2026-12-29, operator-approved cross-project decision).
- **Date:** 2026-12-29
- **Supersedes in part:** [ADR-0039](0039-offline-strudel-reference-data.md)
  (only its choice of a vendored `live-docs.json` as the offline prose source;
  its lazy loading, bounded opt-in `editor.providers.reference`, and LSP-hover
  authority remain in force).
- **Relates to:** [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0039](0039-offline-strudel-reference-data.md),
  [ADR-0064](0064-opt-in-mcp-intelligence-client.md),
  [ADR-0074](0074-print-log-bridge.md),
  [ADR-0076](0076-bounded-websocket-parity.md),
  [`../../PLAN_GUIDE_DOCS.md`](../../PLAN_GUIDE_DOCS.md),
  [`../../strudel-atlas/AGENTS.md`](../../strudel-atlas/AGENTS.md) §1.2/§14.

## Context

Three parallel stores of Strudel reference knowledge existed:
`strdl-nvim/lua/strdl/data/reference.json` (633 entries generated from a
vendored `live-docs.json` plus copied LSP and mini-notation facts),
`strudel-lsp-server/src/languageDatabase/generated.ts` (`strudel-1.3.0`), and
`strudel-atlas/generated/dataset.json` (`0.2.0`, 979 entities including 327
official guide records). `scripts/build-reference.mjs` also duplicated the
HTML-to-plain-text normalization in
`strudel-atlas/src/ingestion/live_docs.rs`, and copied prose from
`strudel-lsp-server@1.5.0`/`@1.7.0` fact documents.

`strudel-atlas/AGENTS.md` §1.2/§14 designates Atlas as the single canonical
knowledge source and states that Neovim should consume Atlas rather than
maintain its own reference database. ADR-0039 had explicitly rejected Atlas
vendoring when it was written and chose `@strudel/reference@1.2.2`; later
amendments grew that dataset into a third knowledge store.

`strudel-atlas` now exports `generated/live-docs-normalized.json` from its
pinned `sources/strudel-docs-current.json` through the single Atlas prose
normalizer, with no new dependency and deterministic parity on the core
function prose (`fm`, `note`, `s`, `transpose`).

## Decision

1. `strdl-nvim/scripts/build-reference.mjs` derives upstream prose, parameters,
   examples, synonyms, tags and return types from
   `../strudel-atlas/generated/live-docs-normalized.json`, and canonical
   identifiers, aliases and mini-notation operator records from
   `../strudel-atlas/generated/dataset.json`. It no longer reads the vendored
   `live-docs.json` or reimplements HTML normalization.
2. Delete `plain()`, `code()`, `tag_names()`, `LSP_FACT_ENTRIES`,
   `MINI_NOTATION_ROWS`, `LSP_API_FACTS` and
   `scripts/data/lsp-api-facts.json`. `strdl.nvim` keeps only its own
   plugin-specific material: `_` inline visual widget entries, `_animate`,
   pinned send-surface notes for unavailable `.midi()`/`.osc()`, and the
   editor-specific prose overrides for `websocket` and `print` from ADR-0076
   and ADR-0074.
3. Keep ADR-0039's runtime contract unchanged: the generated Lua JSON is lazy,
   bounded, opt-in via `editor.providers.reference`, AGPL-3.0-or-later
   attributed, and never requires a `strudel-mcp` binary or network access.
   LSP `K` hover remains authoritative; `:StrdlMcpDoc` remains the opt-in
   reader for Atlas guide prose.
4. Regeneration is an explicit developer operation (`make reference-refresh`)
   against a sibling `strudel-atlas` checkout; it is never invoked from
   `setup()` or the required test gate.

## Alternatives

- **Keep three datasets (rejected):** preserves the status quo but leaves
  duplicated prose, mini-notation operators and LSP facts free to drift.
- **Retire `reference.json` and route hover/sidebar through LSP/MCP
  (rejected):** removes the duplicate dataset but breaks ADR-0039/0064's
  offline-without-MCP guarantee and forces an MCP process for ordinary hover.

## Consequences

- Upstream prose and mini-notation operator knowledge have one owner
  (`strudel-atlas`); `strdl.nvim` remains responsible for editor UI, visual
  widget contracts and runtime-specific notes.
- Regenerating `reference.json` requires a sibling `strudel-atlas` checkout,
  but running the plugin and the deterministic gate remain fully offline and
  independent of Atlas and MCP.
- Deterministic reference specs are updated to assert Atlas provenance and the
  plugin-curated overlay; editor-specific prose overrides stay pinned here.
- `strudel-atlas` A-13/A-14/A-16 data decisions and any future LSP fact
  additions must land in Atlas before the next reference refresh. Atlas now
  owns the canonical Kabelsalat `S` fact (`function.kabelsalat-s`); `strdl.nvim`
  does not mirror it into its case-insensitive offline reference index because
  `s` and `S` are distinct Strudel names that would collide there. LSP `1.9.4`
  (ADR-201) remains authoritative for `S` hover.
