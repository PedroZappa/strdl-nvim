# ADR-0046: Filled background for the current-note source highlight

- **Status:** Accepted
- **Date:** 2026-12-11
- **Amends:** [ADR-0045](0045-current-note-source-highlight.md) (presentation
  only)

## Context

ADR-0045 made the sounding mini-notation token an editor decoration and chose
bold + underline as an approximation of the REPL's 2px outline, explicitly
rejecting a background fill as the default. The user reported that the extmarks
now render correctly but asked for the token's background to be highlighted
instead, matching the highlighted element in the web REPL.

Neovim extmarks can set a `bg` directly. A solid fill needs a readable
foreground: note colours are often bright, so the inherited foreground would
disappear against them. The vendored REPL also contains a background mark in
its decoration debug path (`background-color: #00CA2880`), though its shipped
highlight is an outline; exact outline parity is not achievable in an extmark.

## Decision

- `visual.source_highlight` fills the current token's background with the hap's
  `color` and keeps the text bold. Hex and CSS colour names are accepted, as in
  ADR-0045.
- Foreground is chosen as black or white by WCAG relative luminance (crossover
  `0.179`), so bright colours get dark text and dark colours get light text.
- Haps without a usable colour use `StrdlVisualSource` with a neutral `#555555`
  background and contrasting text. The group is defined with `default = true`,
  so a user-supplied definition wins.
- Event filtering, exact `source_range` mapping, earliest-onset selection,
  bounded groups/entries, and stop/disconnect cleanup remain exactly as in
  ADR-0045. No new config key is introduced.

## Consequences

- The sounding token is filled rather than underlined, which is more visible
  while playing. Users preferring the old look can override `StrdlVisualSource`
  and the generated per-colour groups in their config.
- Exact hex colours need a true-colour terminal; no cterm approximation is
  synthesized. Neovim does not support alpha in highlight backgrounds, so the
  fill is opaque.
- CSS names are resolved through `nvim_get_color_by_name` for contrast; names
  Neovim cannot resolve fall back to light text.
- `tests/visual/source_highlight_spec.lua` now asserts the background and
  contrast values instead of underline/sp, with cases for bright, dark, and
  named colours.

## Alternatives considered

- **Keep underline + bold:** rejected because the user explicitly asked for a
  filled background.
- **Configurable `style` option (`underline` / `bg` ):** rejected as unnecessary
  configuration; highlight groups are already overridable.
- **Semi-transparent background:** rejected because Neovim highlight groups
  have no alpha channel.
