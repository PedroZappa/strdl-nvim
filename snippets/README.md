# Example snippets

These local `.strudel` / `.strdl` files demonstrate the optional metadata read
by `strdl.snippets.available()`:

```js
// @strdl title: ...
// @strdl tags: ...
// @strdl description: ...
```

`-- @strdl` is accepted as a compatibility alias. Metadata affects display and
filtering only; entries use stable `snippet:<workspace-relative>` ids and
picking never evaluates the file. They are not discovered by default. Add this
directory explicitly:

```lua
require('strdl').setup({
  config_version = 1,
  snippets = { dirs = { '<path-to-strdl.nvim>/snippets' } },
})
```

Picking a snippet never evaluates it.
