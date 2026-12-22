# Provenance of `dist/live-docs.json`

`dist/live-docs.json` is the 624-entry Strudel function-documentation dataset
embedded in the live REPL page at `https://strudel.cc/` (the `Repl`
astro-island's `props.docs` object, devalue-decoded verbatim into a JSON
array). It was fetched
on 2026-12-22 and contains the current Strudel 1.3/1.4-era docs, including
`core`, `pattern`, `mini`, `xen`, `edo` and `codemirror` entries; no entry text
was hand-written or altered. Only the generated `*Html` display fields were
dropped to keep the vendored dataset compact.

The earlier 616-entry extract from `https://strudel.cc/_astro/index.NVpmcEpu.js`
(Strudel 1.2.5, fetched 2026-12-13) was used for `v0.1.0` –`v1.6.0`. The same
upstream project publishes `@strudel/reference@1.2.2` as `dist/index.mjs`, kept
here for the original pinned artifact and its license.

Upstream: `https://codeberg.org/uzu/strudel` (AGPL-3.0-or-later; see
`LICENSE`). Strudel is the copyright holder of the generated documentation.

`dist/index.mjs` remains the source described by ADR-0039 for the original
offline dataset. `dist/live-docs.json` is the current docs source used by
`scripts/build-reference.mjs` for the v2 generated dataset, which adds tags,
argument types, return types, and all examples. Regeneration is opt-in via
`node scripts/build-reference.mjs`; nothing fetches this file at runtime.
