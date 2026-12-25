# Bundled snippets

The snippet picker has two built-in sections:

1. **Curated files** in this directory — `.strudel` / `.strdl` files discovered
   out of the box. They carry `// @strdl` metadata and stable
   `snippet:builtin/<relative-path>` ids.
2. **Offline reference examples** — every distinct example from
   `lua/strdl/data/reference.json` becomes a virtual picker row with a stable
   `snippet:reference/<method>-<index>` id, the method's description, category
   and tags, and prepared source lines. Nothing is written to disk.

Both are plugin data and need no trust grant. Set
`snippets = { builtin = false }` in `require('strdl').setup()` to hide both
sections. Picking never evaluates or fetches anything.

Filters are literal and case-insensitive. They search names, descriptions and
tags, and for reference rows also the example code itself, so
`:StrdlSnippets gain` finds both the `gain` method and patterns using it.

## Curated file provenance

Each file carries a `// Source:` comment naming the page it came from. Strudel
is AGPL-3.0-or-later and Hydra / `hydra-synth` are AGPL-3.0; this repository is
AGPL-3.0, and the original source and attribution are preserved in each file.
Contributed showcase tracks are deliberately not copied. Hydra starters call
`await initHydra({ detectAudio: false })`, so no microphone capture is
requested; audible patterns still require explicit audio consent.

| File group | Official source |
| --- | --- |
| `00`–`06` | [Getting started](https://strudel.cc/learn/getting-started/), [Samples](https://strudel.cc/learn/samples/), [First sounds](https://strudel.cc/workshop/first-sounds/) |
| `07`–`08` | [First notes](https://strudel.cc/workshop/first-notes/) |
| `09`–`11` | [First effects](https://strudel.cc/workshop/first-effects/) |
| `12` | [Pattern effects](https://strudel.cc/workshop/pattern-effects/) |
| `13`–`15` | [Samples](https://strudel.cc/learn/samples/) |
| `16`–`21` | [`docs/VISUAL_MATRIX.md`](../docs/VISUAL_MATRIX.md) |
| `22` | [`examples/visual-demo.strudel`](../examples/visual-demo.strudel) |
| `23`–`30` | [Strudel Hydra docs](https://strudel.cc/learn/hydra/), [Hydra official API](https://hydra.ojack.xyz/api), [Hydra video-synth basics](https://hydra.ojack.xyz/docs/docs/learning/video-synth-basics/src), [Hydra getting started](https://hydra.ojack.xyz/docs/docs/learning/getting-started), and `hydra-synth@1.4.0` GLSL function defaults (compiled into vendored `dist/hydra-synth.js`) |

The `13` and `14` entries load official sample maps from URLs. They are tagged
`network` and their descriptions say so: evaluating those patterns needs
network access. The visual entries need `vim.ui.img` to render frames. All other
entries use preloaded sounds and work offline.

## Reference example provenance

`lua/strdl/data/reference.json` is an offline copy of the Strudel REPL docs
(version 1.2.5, fetched 2026-12-13, source `strudel.cc live REPL docs`,
license AGPL-3.0-or-later). See
[ADR-0039](../docs/adr/0039-offline-strudel-reference-data.md)
for how it is generated and
[ADR-0052](../docs/adr/0052-reference-examples-in-snippet-picker.md)
for why its examples are exposed here. Repeated example text is deduplicated,
and rows are sorted by id for deterministic browsing.

Add your own directories with `snippets.dirs` or
`strdl.snippets.register_dirs(dirs)`; those follow the workspace trust policy
described in `doc/strdl.txt`.
