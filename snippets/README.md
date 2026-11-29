# Example snippets

These local `.strudel` / `.strdl` files demonstrate the optional metadata read
by `strdl.snippets.available()`:

```lua
-- @strdl title: ...
-- @strdl tags: ...
-- @strdl description: ...
```

They are not discovered by default. Add this directory explicitly:

```lua
require('strdl').setup({
  config_version = 1,
  snippets = { dirs = { '<path-to-strdl.nvim>/snippets' } },
})
```

Picking a snippet never evaluates it.
