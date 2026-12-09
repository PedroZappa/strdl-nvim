# ADR-0039: Offline Strudel reference data for editor context

- **Status:** Accepted (2026-12-09). Vendoring of
  `@strudel/reference@1.2.2` was explicitly approved; phases are tracked in
  [`../STRUDEL_REFERENCE_PLAN.md`](../STRUDEL_REFERENCE_PLAN.md).
- **Date:** 2026-12-09
- **Decision needed:** whether to use the published `@strudel/reference`
  function catalogue as opt-in, offline editor context, and how to distribute
  and attribute it.

## Context

The plugin's editor offers LSP-backed `K` hover and completion through
`vim.lsp`, plus provider-based context hooks in `lua/strdl/editor/interactions.lua`
(ADR-0032). The LSP server is consumed at published v1 and the plugin deliberately
avoids post-v1 capabilities (ADR-0029). `@strudel/reference@1.2.2` is a static,
headless dataset of Strudel functions with descriptions, parameters, synonyms,
examples, and source locations. It is AGPL-3.0-or-later and ships a `LICENSE`.
Unlike `strudel-atlas`, its redistribution rights are documented (ADR-0025).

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

## Alternatives considered

- **Rely on LSP hover alone:** no new data, but examples/synonyms may remain
  missing; rejected as the user selected this module for investigation.
- **Fetch documentation at runtime:** rejected — violates the no-network and
  deterministic-gate constraints.
- **Look up data in the hidden page over `strdl/1`:** rejected — adds protocol
  surface and hover latency for static data.
- **Hand-write docs in Lua:** rejected — drifts from upstream formulas and
  duplicates an authoritative published dataset.
- **Vendor `strudel-atlas` instead:** rejected — no license declaration
  (ADR-0025, R-32).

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
- [`../STRUDEL_REFERENCE_PLAN.md`](../STRUDEL_REFERENCE_PLAN.md) — phases.
