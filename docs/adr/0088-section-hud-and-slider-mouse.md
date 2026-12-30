# ADR-0088: Anchored section HUD and default-on slider mouse drag

- **Status:** Accepted (2026-12-30, operator decision).
- **Date:** 2026-12-30
- **Relates to:** [ADR-0045](0045-current-note-source-highlight.md)
  (current-note source highlight), ADR-0075 (slider refinements),
  [ADR-0079](0079-slider-visual-audio-sync.md) (slider visual/audio sync).

## Context

`visual.source_highlight.arrange_announce = 'both'` rendered an end-of-line
`◀ <section>` virtual-text cue beside the `arrange(...)` section name plus a
non-modal notice on forward section changes. The operator reported that the
virtual text crowds the source while the existing `StrdlVisualArrange` range
extmark is sufficient and cleaner, and asked for a hover-style info float at
the upper-right of the buffer showing the live section. The float must keep
the same distance from the right edge of the code buffer when the native
right-hand sidebar is closed, moving to the same position it held before the
sidebar was introduced.

Separately, mouse dragging of slider bars did not work in the operator's
config because `visual.slider.mouse` defaulted to `false` (ADR-0075), even
though the drag implementation and its deterministic tests were in place.

## Options

1. **Remove arrange virtual text and show a buffer-anchored HUD float; enable
   slider mouse by default.** Keep the `StrdlVisualArrange` extmark as the
   sole in-buffer section decoration. Add a non-focusable, mouse-transparent
   float anchored to the code buffer window's right edge with a fixed one-column
   inset, showing the section name and cycle progress. Flip
   `visual.slider.mouse` to `true` by default while leaving the boolean
   override and the `STRDL_SESSION_SLIDER_MOUSE=1` wizard seam intact.
2. **Keep the virtual-text cue and add the float.** **Rejected:** the operator
   explicitly found the virtual text excessive.
3. **Anchor the float to the screen rather than the buffer.** **Rejected:**
   closing the sidebar would leave the float at the wrong distance from the
   buffer's right edge.

## Trade-offs

- **Clarity:** source lines keep only the range extmark; section context moves
  to a compact HUD that does not shift columns or obscure text.
- **Focus and mouse safety:** `focusable = false` and `mouse = false` keep the
  HUD from stealing keyboard focus or blocking clicks on slider bars beneath
  it. Window-layout autocmds reposition the float on resize, split and tab
  changes.
- **Compatibility:** `arrange_announce` accepts `'float'` and still accepts
  the legacy `'virt_text'` as an alias for the float mode, so existing configs
  keep validating. `visual.slider.mouse = false` remains available for
  operators who prefer keyboard-only adjustment; the historical opt-in
  default recorded in ADR-0075 is superseded here.

## Decision and implementation

- `lua/strdl/visual/section_float.lua` owns the HUD buffer, its two display
  lines (`◀ <section>` and `<cycle>/<cycles> cycles`), and geometry computed
  from `win_screenpos(win)` and `nvim_win_get_width(win)` of the window
  displaying the code buffer. The float's right border stays one column
  inside that window's right edge in both sidebar states.
- `lua/strdl/visual/source_highlight.lua` drops `virt_text` and
  `virt_text_pos` from `arrange_spec`, drives the HUD from `announce_section`,
  accepts `float` / legacy `virt_text` modes, and closes the HUD on shutdown,
  stop states or inactive sections. `init.lua` now forwards
  `arrange_announce` from config.
- `config.lua` defaults `visual.slider.mouse` to `true`, validates
  `arrange_announce`, and `slider.setup()` matches the `mouse = true` default.

**Verification:** deterministic specs in `tests/visual/section_float_spec.lua`
(sidebar open/closed inset equality, top placement, content updates, close),
`tests/visual/source_highlight_spec.lua` (extmark-only arrange spec, HUD
update/close modes), `tests/unit/config_spec.lua` (defaults and validation)
and `tests/unit/slider_spec.lua` (default mouse mappings and drag). Full
`NO_COLOR=1 make verify` gate.
