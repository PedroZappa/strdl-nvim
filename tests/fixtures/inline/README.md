# Inline visual parity fixtures

These patterns and `expected.json` are the acceptance corpus owned by ADR-0033
and roadmap item R-39. They describe **target** states for the inline layout;
they are not claims about the current renderer. R-41/R-42 will drive tests from
this corpus.

## Format

- One `.strudel` file per representative case.
- `expected.json` maps each file to its target widget, step count, option
  literals, playhead/color flags, and number of source anchors per evaluated
  block. Its `graphics_methods` list is the authoritative inline set from the
  vendored Strudel REPL: `_pianoroll`, `_punchcard`, `_spiral`, `_scope`,
  `_pitchwheel`, `_spectrum`.
- Graphics widgets are chained pattern methods (`note(...)._pianoroll()`).
  `steps-basic.strudel` is a deliberate negative case: no graphics method means
  no inline graphic.
- `status: "target"` is deliberate: no fixture claims implemented parity.

The corpus stays syntax-only. No new Tree-sitter query files are added, and no
fixture requires a browser, network access, or an image backend.
