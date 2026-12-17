# ADR-0011: Optional Telescope snippets extension

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The user wants Telescope available as a utility file viewer for saved Strudel
snippets. Telescope is a popular Neovim plugin but not universally installed,
and an earlier decision established that no other Neovim plugin is a hard
runtime dependency. Snippet browsing must also not trigger evaluation
accidentally during a performance.

## Decision

- `telescope.nvim` is optional. The plugin registers a Telescope extension named
  `strdl` only when Telescope is available, exposing
  `:Telescope strdl snippets`.
- Without Telescope, `:StrdlSnippets` uses `vim.ui.select` over the same
  discovered file list.
- Snippet directories are configurable via `snippets.dirs`; only `.strudel` /
  `.strdl` files are listed by default.
- The preview uses the canonical `strudel` filetype so Tree-sitter highlighting
  applies.
- Pick actions, shared by Telescope and the `vim.ui.select` fallback:
  - default / `new_buffer`: load the snippet into a new `.strudel` buffer with
    Tree-sitter and LSP; Telescope key `<CR>`.
  - insert / `insert_at_cursor`: insert snippet contents at the cursor;
    Telescope key `<C-i>`.
  - preview / `preview_only`: view the snippet without changing the current
    buffer; Telescope key `<C-p>`.
  - The Telescope keys are local to the `strdl` picker and shadow Telescope's
    movement keys only there. The fallback first selects an action from
    `{ 'new_buffer', 'insert_at_cursor', 'preview_only' }`, then a snippet.
  - Both paths route through `strdl.snippets.pick({ action = '...' })`.
- Picking a snippet never evaluates it.
- Paths are resolved and validated before reading.

## Consequences

- Telescope users get a familiar picker; non-Telescope users keep a working
  fallback.
- The plugin must tolerate Telescope API drift and keep the extension small.
- Snippet actions are explicit, reducing the chance of accidental performance
  changes.
- Tests need both a stub Telescope API and a fallback-path test.

## Alternatives considered

- **Require Telescope:** rejected because it breaks the no-mandatory-plugin
  policy.
- **No Telescope integration:** rejected because the user explicitly requested
  it.
- **Evaluate on pick:** rejected as musically unsafe and not requested.

## Amendment (2026-12-13)

`:StrdlReference` now uses a built-in incremental fuzzy float picker when
Telescope is absent, instead of `vim.ui.select` 's numbered list. It keeps the
same source (`reference.available`/`reference.matches`), preview (method
detail, not Strudel code), and `<CR>` / `<C-i>` actions; typing a query narrows
results as they change. Snippet and sample pickers keep the `vim.ui.select`
fallback. No dependency is added and Telescope remains preferred when present.

## Related decisions

- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — canonical API/command
  parity and no implicit evaluation.
- [ADR-0018](0018-project-config-and-snippet-trust.md) — snippet metadata,
  trust warnings, undoable insertion, and local sample roots.
