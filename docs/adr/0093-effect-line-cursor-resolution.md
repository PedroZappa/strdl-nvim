# ADR-0093: Resolve the instrument when the cursor sits on an effect line

- **Status:** Accepted (2026-12-30, operator decision following the effects
  wizard walk).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0089](0089-formatted-effect-preview.md)
  (formatted effect preview), `docs/EFFECTS_MANUAL.md`.

## Context

The operator's effects wizard walk failed two cases:

- **FX002 (toggle-off):** after applying a chain, invoking `:StrdlEffect` again
  with the cursor left on the `intro = intro...` effect line created a new
  `fx_<n>` variable and stacked another chain onto the chain instead of
  toggling the original off.
- **FX022 (comment-reapply):** after commenting the effect line and leaving the
  cursor there, `:StrdlEffect acid static` returned
  `no instrument expression under the cursor`.

Both came from `resolve_target` treating an effect reassignment line (active
or commented) as either a generic Strudel expression or a comment with no
target.

## Options

1. **Require the operator to move the cursor back to a voice constant.**
   **Rejected:** the wizard steps do not require that, and the natural workflow
   leaves the cursor on the line just edited.
2. **Detect `<var> = <var><registered effect>` lines and redirect to the
   variable's declaration.** Chosen. Applies to both active and `//`-commented
   effect lines.
3. **Store cursor positions in a plugin-side map.** **Rejected:** fragile
   across edits and undo.

## Decision and implementation

- `resolve_target` in `lua/strdl/effects_apply.lua` now recognises active and
  commented self-reassignment lines carrying a registered effect suffix (or a
  slot-map match) and resolves the underlying `const`/`let` or `stack` target
  through `declaration_row` and `target_from_row`.
- `slot_key` is forward-declared so both `resolve_target` and `M.refresh_tags`
  share the same slot-normalisation logic.
- Deterministic coverage in `tests/unit/effects_spec.lua` reproduces FX002
  (toggle off from the effect row, no `fx_` variable or residual tag) and
  FX022 (comment the effect row, keep the cursor there, apply a different chain
  and leave exactly one active effect line).
