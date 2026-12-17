# Inline visual fixtures (image-only)

These `.strudel` files are manual smoke patterns for the image-only renderer
introduced by ADR-0041. Each file carries the exact plugin command sequence in
comments. They describe no textual/ASCII expected output.

## Using a fixture

1. Open the file in Neovim with this checkout on runtimepath (for example
   `make visual-session` for the bundled demo, or `make dev-nvim <file>`).
2. Run `:StrdlStart`, then `:StrdlVisual on`, then `:StrdlEval`.
3. With Neovim 0.13+ and terminal image support, `@strudel/draw` canvas frames
   render inline below
   graphics calls. Without it, a notice is shown and no visual is rendered;
   audio still works. `:StrdlVisual off` clears the frames.

## Cases

- `pianoroll.strudel` — basic `_pianoroll()`.
- `punchcard.strudel` — basic `_punchcard()`.
- `options.strudel` — `_pianoroll` options.
- `color.strudel` — `.color()` feedback.
- `multiple.strudel` — mixed piano-roll and punchcard calls on separate source
  lines.
- `pianoroll-two.strudel` — two piano-roll calls on separate lines; each
  reserves its own rows.
- `same-line-two.strudel` — two calls on one line; per-occurrence keys keep them
  separate.
- `mixed-heights.strudel` — animated and static widgets with different cell
  heights.
- `spaced-lines.strudel` — widgets separated by blank lines and comments.
- `pianoroll-options-geometry.strudel` — cycles, playhead, overscan, folds,
  flips.
- `pianoroll-options-style.strudel` — colors, fill, stroke, labels, smear, font.
- `pianoroll-options-range.strudel` — MIDI range, autorange, tag id, timeframe.
- `pianoroll-options-interactions.strudel` — combined settings and quoted-value
  edges.
- `pianoroll-options-many.strudel` — all 25 documented settings in one call.
- `steps-basic.strudel` — negative case: no graphics call means no visual.

### Widget cases

The `widgets/` directory holds a curated set for manual widget checks:

- `widget-*.strudel` — one case per graphics method, covering all seven widgets.
- `combo-two.strudel`, `combo-three.strudel` — simple combinations on separate
  rows.
- `stress-five.strudel`, `stress-seven.strudel` — several different widgets
  together.
- `stress-repeats.strudel` — repeated widget calls that exercise per-occurrence
  keys.

Open any of them with `make dev-nvim <path>` or `make visual-session` after
setting
`STRDL_VISUAL_FILE`. The visual session grants audio consent by default and its
opening evaluation is refresh-only, so scope and spectrum cases first render a
baseline frame; run `:StrdlEval` to start a set for live analyser data. Set
`STRDL_VISUAL_AUDIO=0` to opt out of consent.

The fixtures stay syntax-only: no new Tree-sitter query files are added, and no
fixture requires network access or an image backend to be evaluated.
