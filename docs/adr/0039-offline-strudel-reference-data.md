# ADR-0039: Offline Strudel reference data for editor context

- **Status:** Accepted (2026-12-09). Vendoring of
  `@strudel/reference@1.2.2` was explicitly approved; phases are tracked in
  [`../STRUDEL_REFERENCE_PLAN.md`](../archive/plans/STRUDEL_REFERENCE_PLAN.md).
  Amended 2026-12-13: the user approved refreshing the generated dataset from
  the newer Strudel REPL docs; the published 1.2.2 artifact stays vendored.
- **Date:** 2026-12-09
- **Decision needed:** whether to use the published `@strudel/reference`
  function catalogue as opt-in, offline editor context, and how to distribute
  and attribute it.

## Context

The plugin's editor offers LSP-backed `K` hover and completion through
`vim.lsp`, plus provider-based context hooks in
`lua/strdl/editor/interactions.lua`
(ADR-0032). The LSP server is consumed at published v1 and the plugin
deliberately
avoids post-v1 capabilities (ADR-0029). `@strudel/reference@1.2.2` is a static,
headless dataset of Strudel functions with descriptions, parameters, synonyms,
examples, and source locations. It is AGPL-3.0-or-later and ships a `LICENSE`.
Both this dataset and `strudel-atlas` have documented AGPL-3.0-or-later
licenses (ADR-0025); the atlas is still not vendored.

The dataset mixes entries from several packages, including CodeMirror-only
functions and `superdirtOnly` controls. It is 551,695 bytes in the published
`dist/index.mjs`. Raw use would add irrelevant or misleading hover content.

## Decision

1. Vendor `@strudel/reference@1.2.2` with its `LICENSE` into the helper's
   existing `public/vendor/@strudel/` tree, using the same preservation rules
   as other vendored packages.
2. Generate a compact, deterministic Lua-readable dataset from the vendored
   file at explicit opt-in refresh time (`make reference-refresh`), filtering
   to `core`, `webaudio`, `tonal`, `mini`, and `transpiler` entries and dropping
   CodeMirror-only and `superdirtOnly` functions. Record the version and the
   transformation in the generated artifact and in ADR-0025's inventory.
3. Expose the data through a lazily loaded `strdl.reference` module and a new
   opt-in built-in editor provider `editor.providers.reference = false`. The
   provider appends bounded context to `strdl.editor.hover()` output; LSP hover
   remains authoritative and is never replaced or overridden.
4. Do not change `strdl/1`, launch a browser, contact the network, add a new
   Tree-sitter query, or add a mandatory dependency to `setup()` or required
   gates. Existing hover behavior with the provider disabled is unchanged.
5. Update the license/provenance ADR, user docs, and tests before marking the
   owning roadmap item complete.

## Amendment — richer docs dataset (2026-12-13)

The v1 generated dataset came from `@strudel/reference@1.2.2` and dropped tags,
argument types, return types and all but one example. The live web REPL shows
those fields, so the user approved a data refresh. The newer 616-entry docs
array embedded in the public `strudel.cc` REPL bundle (Strudel 1.2.5) was
extracted verbatim into
`runtime-helper/public/vendor/@strudel/reference/dist/live-docs.json`, with the
source URL, fetch date and license recorded in `PROVENANCE.md` beside it.

`scripts/build-reference.mjs` now generates dataset **version 2** from that
file. It keeps `core`, `pattern`, `tonal`, `webaudio` and `superdough` entries,
still removes CodeMirror-only and superdirt-only entries, and bounds tags,
types, returns and examples. `strdl.reference` accepts versions 1 and 2 and
rejects unknown versions; its v1 layout is unchanged so older fixtures and
consumers still work. Hover now renders tags, `Synonyms`, argument types,
returns and all examples, with a taller editor-relative float.

No runtime fetch, install, new protocol method or mandatory dependency is
introduced. Regeneration remains opt-in and deterministic.

## Amendment — curated inline visual widget entries (2026-12-14)

The seven chained visual calls that strdl.nvim detects and paints inline
(`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_spectrum`, `_pitchwheel` and
the plugin-only `_animate`) are absent from the upstream `live-docs.json`
dataset. They are registered by the pinned Strudel REPL, or added by
strdl.nvim for `_animate`, but are not part of the vendored prose. The sidebar
Reference tab, `:StrdlReference` picker and editor reference hover therefore
reported `no offline reference entry` for them.

`scripts/build-reference.mjs` now appends a small curated, deterministic set of
entries for these methods under a new `Visual` category after the upstream
filtering pass. They carry `source = 'strdl/visual.mjs'` to mark them as
plugin-curated rather than vendored, and their descriptions record the pinned
painter/analyser contract and the `:StrdlVisual` gate. This is a deliberate,
bounded exception to the "no hand-written docs" alternative: upstream prose
for these calls does not exist to derive from. No other upstream package is
enabled, no protocol or config key changes, and regeneration stays opt-in.

The remaining upstream visual methods (the `draw` package and the
`visualization` -tagged core entries) were intentionally out of scope here and
tracked as R-93 in `docs/ROADMAP.md`.

## Amendment — upstream draw visual methods (2026-12-16, R-93)

R-93 adds four user-facing `draw` methods to the Visual category from the
already-vendored `live-docs.json` (Strudel 1.2.5 docs,
`@strudel/reference@1.2.2`,
AGPL-3.0-or-later; see `PROVENANCE.md`): `pianoroll` (`pianoroll.mjs`, synonym
`punchcard`), `pitchwheel` (`pitchwheel.mjs`), `spiral` (`spiral.mjs`) and
`wordfall` (`pianoroll.mjs`, no documented example). Names, prose, params,
examples, synonyms, tags and returns are taken verbatim from that local source
and pass through the existing bounds; no entry text is hand-written and no new
package, network fetch, protocol method or config key is introduced. The
`draw/…` source string records provenance. `pianoroll`, `pitchwheel` and
`spiral`
describe upstream full-screen/background REPL visuals, not the `_` -prefixed
inline widgets strdl.nvim paints; the user docs state that distinction.

Excluded entries and rationale: `print` (`draw/print.mjs`) is console debugging
whose documented example uses `_print`, which strdl.nvim does not detect or
paint; advertising it would misrepresent support. `markcss` and `slider`
(`codemirror`) remain excluded as REPL editor widgets. `drawLine` is tagged
`internal` and describes a debugging aid; `log`, `logValues` and `Hap` are
console/internal helpers already present in earlier packages and are left
unchanged rather than pruned by this amendment. The other `visualization`
-tagged
entries (`color`, `hsl`, `hsla`, `label`, `fscope`, `scope`, `spectrum`) were
already present in the catalogue. Non-visual packages (`midi`, `motion`, `osc`,
`csound`, and others) remain excluded. Version skew is explicit: the docs are
Strudel 1.2.5 while the pinned runtime `@strudel/draw` is 1.2.6, so no runtime
parity is claimed.

## Amendment — LSP fact entries (2026-12-21, R-109)

The published `strudel-lsp-server@1.5.0` ships provenance-tagged runtime and
Hydra facts that are absent from the vendored Strudel docs.
`scripts/build-reference.mjs` now appends deterministic entries for
`initHydra`, `clearHydra`, `H`, `o0` –`o3`,
`setCps` and `s_polymeter` from `languageDatabase/hydra.js` and
`languageDatabase/strudelRuntime.js`. Descriptions and signature text are copied
from those fact documents; each entry's `source` records the LSP document and
its upstream package/line. `_scope` and `_spectrum` already have curated Visual
entries and are not duplicated. No LSP binary is invoked during generation, no
network access is used, and no config key, protocol field or dependency is
added. User docs state that these names have no `gd` definition target.

## Alternatives considered

- **Rely on LSP hover alone:** no new data, but examples/synonyms may remain
  missing; rejected as the user selected this module for investigation.
- **Fetch documentation at runtime:** rejected — violates the no-network and
  deterministic-gate constraints.
- **Look up data in the hidden page over `strdl/1` :** rejected — adds protocol
  surface and hover latency for static data.
- **Hand-write docs in Lua:** rejected — drifts from upstream formulas and
  duplicates an authoritative published dataset.
- **Vendor `strudel-atlas` instead:** rejected — it is licensed
  AGPL-3.0-or-later but is still not vendored; the published
  `@strudel/reference` dataset is the canonical offline source (ADR-0025, R-32).

## Consequences

- A new exact optional helper pin, a vendored `LICENSE`, and a generated data
  artifact are added; ADR-0025's inventory must be extended.
- A new `editor.providers.reference` config key is opt-in and validated under
  the existing config conventions (ADR-0024).
- Required gates remain deterministic and backend-free; real-LSP comparison is
  opt-in evidence only.
- Upstream version drift needs an explicit refresh, not an implicit update.

## Acceptance criteria

- Explicit approval to vendor `@strudel/reference@1.2.2` before any code.
- Generated data is bounded, deterministic, attributed, and free of
  CodeMirror/superdirt-only entries.
- Provider is opt-in; disabled behavior is byte-identical to current hover;
  malformed data never breaks editing.
- Unit tests for lookup, config, provider composition, and docs checks pass;
  `NO_COLOR=1 make check` and `NO_COLOR=1 make verify` are green.
- No new mandatory dependency, protocol change, network access, visible
  browser, or new Tree-sitter query file.

## Related decisions

- [ADR-0013](0013-versioned-helper-protocol.md) — `strdl/1` stays unchanged.
- [ADR-0024](0024-v1-api-stability.md) — opt-in tiers.
- [ADR-0025](0025-license-and-provenance-audit.md) — license inventory.
- [ADR-0029](0029-upgrade-language-tooling-pins.md) — conservative LSP gating.
- [ADR-0032](0032-strdl-editor-engine.md) — provider-based editor engine.
- [`../STRUDEL_REFERENCE_PLAN.md`](../archive/plans/STRUDEL_REFERENCE_PLAN.md) —
  phases.

## Amendment (2026-12-22): prose and API-fact refresh

The vendored `dist/live-docs.json` was refreshed from the current `strudel.cc`
REPL page (624 entries, Strudel 1.3/1.4 era; provenance in
`vendor/@strudel/reference/PROVENANCE.md`), replacing the 1.2.5 extract while
keeping the same AGPL-3.0-or-later upstream and filter rules.
`scripts/build-reference.mjs` also appends 13 provenance-tagged 1.3/1.4 API
facts curated from
`strudel-lsp-server@1.7.0` `languageDatabase/generated.js` (stored in
`scripts/data/lsp-api-facts.json` so regeneration stays deterministic) and
keeps the 16 curated mini-notation operator entries. `reference.lookup` now
prefers an exact spelling over a case-insensitive collision (for example
Hydra's `H` over the mini helper `h`). The generated dataset has 629 entries;
`NO_COLOR=1 make verify` passed 1005 checks across 64 specs.
