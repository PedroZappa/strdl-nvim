# Provenance of `dist/live-docs.json`

`dist/live-docs.json` is the 616-entry Strudel function-documentation dataset
embedded in the live REPL bundle at
`https://strudel.cc/_astro/index.NVpmcEpu.js` (array `dS`, assigned to
`jp.docs`). It was fetched on 2026-12-13 and extracted verbatim into JSON; no
entry text was hand-written or altered. The bundle reports Strudel version
`1.2.5`. The same upstream project publishes `@strudel/reference@1.2.2` as
`dist/index.mjs`, which is kept here for the original pinned artifact and its
license.

Upstream: `https://codeberg.org/uzu/strudel` (AGPL-3.0-or-later; see
`LICENSE`). Strudel is the copyright holder of the generated documentation.

`dist/index.mjs` remains the source described by ADR-0039 for the original
offline dataset. `dist/live-docs.json` is the newer docs source used by
`scripts/build-reference.mjs` for the v2 generated dataset, which adds tags,
argument types, return types, and all examples. Regeneration is opt-in via
`node scripts/build-reference.mjs`; nothing fetches this file at runtime.
