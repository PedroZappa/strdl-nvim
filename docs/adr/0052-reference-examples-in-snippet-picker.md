# ADR-0052: Offline reference examples in the snippet picker

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

ADR-0051 made the shipped `snippets/` library available by default, but the
bundled offline Strudel reference (`lua/strdl/data/reference.json`) holds 490
method examples with descriptions, categories and tags that were reachable only
through hover, detail floats and the separate reference picker. Operators asked
for those examples to be browsable and insertable from `:StrdlSnippets` too,
and for the Strudel examples embedded in the repository docs to be included.

Generating hundreds of `.strudel` files would duplicate the dataset, bloat the
repository and need a regeneration workflow. Fetching examples from the web at
picker time would add a network dependency contrary to ADR-0023.

## Decision

- `strdl.snippets_examples` turns each distinct example in the offline dataset
  into a virtual picker row: stable `snippet:reference/<method>-<index>` id,
  method name, description, `reference` /category/method tags and prepared
  source lines. Repeated example text is deduplicated and rows sort by id.
- `strdl.snippets.available()` appends these rows after the curated file rows.
  Virtual rows carry `virtual = true`, so `entry_lines` reads their prepared
  lines without an external-path trust check. No file is created and no network
  request is made.
- The existing `snippets.builtin = false` opt-out hides curated and reference
  rows together. Literal filters search name, id, path, description, tags and
  the example source, so a method name or a call used in code both match.
- Seven curated files carry examples from `docs/VISUAL_MATRIX.md` and
  `examples/visual-demo.strudel`, with `// Source:` provenance comments as in
  ADR-0051.

## Consequences

- The picker offers 500+ deterministic entries out of the box while keeping the
  small curated library first and all user directories after it.
- Recents and favorites can reference virtual ids; they store no file content.
- Some dataset examples are fragments or multi-statement JavaScript rather than
  standalone patterns. Picking only inserts text; evaluation stays explicit and
  is the operator's responsibility.
- The reference dataset is already AGPL-3.0-or-later with source attribution in
  its own metadata (ADR-0039), so no new license question is introduced.

## Alternatives considered

- **Generate one file per example:** rejected as dataset duplication and repo
  bloat with no benefit over prepared in-memory lines.
- **Fetch examples from strudel.cc on picker open:** rejected as a network
  dependency in a performance tool.
- **Keep examples in the separate reference picker only:** rejected because the
  operator wants one snippet workflow for both sources.

## Related decisions

- [ADR-0039](0039-offline-strudel-reference-data.md) — provenance of the
  offline reference dataset.
- [ADR-0051](0051-builtin-official-docs-snippets.md) — built-in snippet files.
- [ADR-0018](0018-project-config-and-snippet-trust.md) — trust model for
  external paths.
