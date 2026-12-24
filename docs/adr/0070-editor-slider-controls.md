# ADR-0070: Editor-side live slider controls

- **Status:** Accepted
- **Date:** 2026-12-23
- **Relates to:** [ADR-0024](0024-v1-api-stability.md),
  [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0059](0059-visual-config-and-command-surface.md),
  [ROADMAP R-132](../ROADMAP.md)

## Context

Upstream `@strudel/repl@1.4.0` supports `slider(value, min, max, step)` as a
CodeMirror widget: it mutates the CodeMirror document on drag and posts
`cm-slider` messages into the page's `sliderValues` map. Our plugin has no
CodeMirror and must not mutate user buffer contents (AGENTS.md §3), so R-132
excluded sliders.

The pinned `@strudel/web@1.4.0` hidden engine already contains the transpiler
rewrite `slider(...) → sliderWithID("slider_<pos>", ...)` and exposes
`sliderWithID` and `sliderValues`. Live verification showed that setting
`sliderValues[id]` changes queried hap values (for example `gain(slider(0.5,
0, 1))` responds from `0.1` to `0.9`) without re-evaluation. The engine-side
value mechanism therefore works; only an editor control surface and a value
update path are missing.

## Decision

- Rewrite each `slider(v, min, max, step)` call in the generated `evalCode` to
  `sliderWithID("slider_buf_<offset>", v, min, max)` using the shared non-code
  mask, where `<offset>` is the character offset in the user's buffer. This
  gives stable, buffer-derived ids independent of `stack(...)` composition or
  full-window call stripping, and leaves the user's buffer untouched.
- Render slider controls as Neovim extmark virtual text on the source line
  (for example `[━━━●────] 0.50`), with `StrdlSlider*` highlight groups. No
  text fallback for canvas visuals is introduced; this is an editor control
  widget, not a visual-frame renderer.
- Add one additive `strdl/1` control, `slider.set`, carrying `{ id, value }`.
  The helper validates the bounded id and finite value and calls
  `strudelMirror.setSlider(id, value)`, which updates an already-registered
  `sliderValues[id]`. No re-evaluation occurs; the live pattern reads the new
  value at query time.
- Cursor-on-slider-line mappings (`<Left>`/`<Right>` for one step,
  `<C-Left>`/`<C-Right>` for ten steps) and `:StrdlSlider` toggle the control
  surface. Each change clamps to `[min, max]`, updates the extmark and sends
  `slider.set` to the active session.
- Slider controls are opt-in via `visual.slider.enable = false` to disable;
  default enabled when the runtime is enabled.

## Consequences

- Live parameter control works like the web REPL without a CodeMirror
  dependency, without buffer mutation, and without restarting a set.
- The `strdl/1` envelope version stays `strdl/1` with one additive control
  method (minor under ADR-0024); unknown protocol versions remain rejected.
- Slider UI is terminal-agnostic virtual text; mouse dragging and multi-line
  slider widgets are deferred follow-ups.

## Alternatives considered

- **Re-evaluate the buffer with a substituted value on every change:** simpler
  and needs no protocol change, but restarts the pattern and interrupts audio
  during dragging.
- **Embed `<input type="range">` in the hidden page and forward clicks:** would
  require a managed window or browser-side UI, violating the image-only /
  hidden-engine boundary (ADR-0041).

## Amendment (2026-12-24)

Operator walk case SL007 showed two gaps in the original implementation:

- Full-window widget patterns were captured from `visualCode` before slider id
  rewriting, so they read fixed initial values while the audio pattern read
  `sliderValues`. Captures now use `sliderRewrite.code`, so both audio and
  visuals query the same live map.
- Upstream `sliderWithID` assigns `sliderValues[id] = value` whenever an
  expression is evaluated, resetting live values on re-evaluation. The hidden
  page now calls `restoreSliderValues()` after evaluation to reapply live
  values for unchanged slider calls; an edited initial value in the buffer wins.

`restoreSliderValues()` is a pure helper in `slider-options.mjs` covered by
`tests/helper/slider-options.test.mjs`.

ADR-0079 supersedes the later ADR-0078 save-rewrite experiment: source slider
arguments stay fixed and the extmark bar is kept in sync with `sliderValues`
across refreshes and re-evaluation.
