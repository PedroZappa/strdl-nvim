# ADR-0053: Unified sample picker sources

- **Status:** Accepted
- **Date:** 2026-12-17

## Context

`:StrdlSamples` listed only audio files under `workspace.sample_root`, which is
empty in a fresh checkout, so the picker showed little or nothing. Useful sample
material already existed elsewhere: the hidden runtime pre-registers seven
network sample maps that the sidebar displays as insertable `samples(url)`
calls, the shipped snippet library has sample-focused patterns, and the offline
Strudel reference has sample-tagged method examples. Operators asked for those
to be browsable from the same picker.

Fetching sample maps or audio while browsing would violate the no-network gate
and performance rules (ADR-0023). Duplicating the map URL list in two modules
would drift.

## Decision

- `strdl.sample_maps.NETWORK` is the single source for the seven map URLs and
  names. The sidebar and the samples picker both read it; neither fetches.
- `strdl.samples.available_all(opts)` combines, in order: trusted local files,
  virtual rows for the network maps, shipped snippet rows tagged as
  sample-related, and sample-tagged offline reference examples. Repeated source
  text is dropped and literal filters search names, ids, descriptions, tags and
  source lines.
- Virtual rows carry `virtual = true` and prepared lines, so
  `samples.preview_lines` uses them without an external-path trust check. Their
  `path` values are `strdl://` URIs, so a pick cannot overwrite a shipped file.
- `'all:'` is the default picker source for `:StrdlSamples` and the Telescope
  samples export. `'local:'` and `strdl.samples_available(opts)` keep the
  original local-files-only contract for scripts and existing callers.
- Nothing is fetched or evaluated on pick. Evaluating an inserted `samples(url)`
  call may fetch audio and is an explicit user action.

## Consequences

- The sample picker is useful without a local `samples/` directory, with ~190
  deterministic entries in a fresh checkout.
- Trust policy is unchanged for real files; virtual plugin data needs no grant.
- The network maps remain display/insertion data only, with provenance in
  ADR-0031 and URLs owned by one module.
- A fresh picker emits the existing non-modal notice when the configured local
  sample directory is missing; virtual sources are still shown.

## Alternatives considered

- **Fetch sample maps on picker open:** rejected as a network dependency and
  possible performance hit during a performance.
- **Duplicate the map table in the picker:** rejected as a drift risk.
- **Keep local-only default:** the operator chose all sources by default.

## Related decisions

- [ADR-0031](0031-network-sample-maps.md) — hidden runtime sample maps.
- [ADR-0018](0018-project-config-and-snippet-trust.md) — external path trust.
- [ADR-0052](0052-reference-examples-in-snippet-picker.md) — virtual reference
  rows in the snippet picker.
