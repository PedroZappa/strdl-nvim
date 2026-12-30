# ADR-0092: Dim the effect tag when its line is commented out

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0089](0089-formatted-effect-preview.md)
  (formatted effect preview), `docs/EFFECTS_MANUAL.md`.

## Context

Commenting out an effect reassignment line (`// intro = intro.lpf(...)`)
silences the chain without touching `arrange(...)`. The EOL `◀ <name>` tag
extmark stayed on that line with the bright `StrdlVisualArrange` background,
so the commented-out line still looked active. The operator asked for the
virtual-text background to change colour when the line is commented.

## Options

1. **Delete the tag on comment.** **Rejected:** hides which chain is parked on
   the line and requires reapplying to restore the label.
2. **Switch the tag to a dimmed highlight group on comment.** Chosen. The tag
   text stays so the parked chain remains identifiable, while its background
   changes from `StrdlVisualArrange` to `StrdlEffectInactive`.
3. **Use the built-in `Comment` group.** **Rejected:** typically foreground-only
   in themes, so the virtual-text background would not visibly change.

## Decision and implementation

- `lua/strdl/effects_apply.lua` defines `M.COMMENT_HIGHLIGHT =
  'StrdlEffectInactive'` with a muted `#2f3540` background and `#8d97a6`
  foreground (`default = true`, user-overridable).
- `M.refresh_tags(bufnr)` rebuilds the namespace's extmarks from current buffer
  text, tagging commented effect rows with `M.COMMENT_HIGHLIGHT` and active
  rows with `M.HIGHLIGHT`. `M.setup()` installs `TextChanged`, `TextChangedI`,
  `BufEnter` and `BufWipeout`/`BufDelete` autocmds for `.strudel` buffers and
  is called from `init.lua`; `M.apply` also calls `refresh_tags` immediately.
  Buffer text is never mutated by the refresh.
- Deterministic coverage in `tests/unit/effects_spec.lua` asserts active,
  commented and uncommented tag highlight groups, preserved tag text, and a
  defined background for `StrdlEffectInactive`.
