# Inline visual fixtures (image-only)

These `.strudel` files are manual smoke patterns for the image-only renderer
introduced by ADR-0041. Each file carries the exact plugin command sequence in
comments. They describe no textual/ASCII expected output.

## Using a fixture

1. Open the file in Neovim with this checkout on runtimepath (for example
   `make visual-session` for the bundled demo, or `make dev-nvim <file>`).
2. Run `:StrdlStart`, then `:StrdlVisual on`, then `:StrdlEval`.
3. With image.nvim available, `@strudel/draw` canvas frames render inline below
   graphics calls. Without it, a notice is shown and no visual is rendered;
   audio still works. `:StrdlVisual off` clears the frames.

## Cases

- `pianoroll.strudel` — basic `_pianoroll()`.
- `punchcard.strudel` — basic `_punchcard()`.
- `options.strudel` — `_pianoroll` options.
- `color.strudel` — `.color()` feedback.
- `multiple.strudel` — two widgets anchored on separate source lines.
- `steps-basic.strudel` — negative case: no graphics call means no visual.

The fixtures stay syntax-only: no new Tree-sitter query files are added, and no
fixture requires network access or an image backend to be evaluated.
