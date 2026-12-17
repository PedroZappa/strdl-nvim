# Bundled snippets

These `.strudel` / `.strdl` files are plugin data. They are discovered by
`:StrdlSnippets` out of the box, so the picker is useful without configuring any
directories. Set `snippets = { builtin = false }` in `require('strdl').setup()`
to hide them.

Each file uses the optional display metadata:

```js
// @strdl title: ...
// @strdl tags: ...
// @strdl description: ...
```

`-- @strdl` is accepted as a compatibility alias. Metadata affects display and
filtering only; entries use stable `snippet:builtin/<relative-path>` ids and
picking never evaluates a file.

## Provenance

The patterns are short examples adapted from the official Strudel documentation
at <https://strudel.cc/>. Each file carries a `// Source:` comment with the page
it came from. Strudel is AGPL-3.0-or-later; this repository is AGPL-3.0, and the
original source and attribution are preserved in each file. Contributed
showcase tracks are deliberately not copied.

| File group | Official source |
| --- | --- |
| `00`–`06` | [Getting started](https://strudel.cc/learn/getting-started/), [Samples](https://strudel.cc/learn/samples/), [First sounds](https://strudel.cc/workshop/first-sounds/) |
| `07`–`08` | [First notes](https://strudel.cc/workshop/first-notes/) |
| `09`–`11` | [First effects](https://strudel.cc/workshop/first-effects/) |
| `12` | [Pattern effects](https://strudel.cc/workshop/pattern-effects/) |
| `13`–`15` | [Samples](https://strudel.cc/learn/samples/) |

The `13` and `14` entries load official sample maps from URLs. They are tagged
`network` and their descriptions say so: **picking does not fetch or evaluate
anything**, but evaluating those patterns needs network access. All other
entries use preloaded sounds and work offline.

Add your own directories with `snippets.dirs` or
`strdl.snippets.register_dirs(dirs)`; those follow the workspace trust policy
described in `doc/strdl.txt`.
