# ADR-0009: Stream Strudel visuals into Neovim and keep a native fallback

- **Status:** Accepted
- **Date:** 2026-11-29

## Context

The user wants the live visuals the Strudel REPL can render to be displayed
inside Neovim. Strudel exposes two browser-canvas visual sources:
`@strudel/draw` (pianoroll, spiral, scope) and Hydra/WebGL shaders through
`@strudel/hydra`. These outputs are canvas/WebGL pixels, which Neovim cannot
natively render in 0.11/0.12. Neovim 0.13 adds experimental `vim.ui.img` with
PNG/Kitty support.

A browser-only visual display would violate the "everything inside Neovim" goal.
A text-only fallback would not reproduce Hydra.

## Decision

Implement three independent visual targets:

1. **draw frames:** capture `@strudel/draw` canvas output as PNG frames in the
   hidden engine and stream them to Neovim.
2. **hydra frames:** capture Hydra/WebGL output as PNG frames from the same
   hidden page.
3. **native visualizer:** subscribe to scheduler pattern events and render
   `steps` views, pianoroll, or spirals with Neovim highlights/extmarks. This
   path needs no image protocol and is always available. The token `steps` is
   canonical; older planning files used a different hyphenated name.

Frames are base64 PNG messages over the helper JSON-lines protocol, rate-limited
by `visual.image.fps`, bounded by `visual.image.max_frame_bytes`, and paused
when their target is hidden. Failed capture or unsupported WebGL must not affect
audio, evaluation, or the native visualizer. Visual buffers must never mutate
the composition buffer.

## Consequences

- Users get faithful visuals when their terminal/backend supports images and a
  useful visualizer when it does not.
- Canvas capture and PNG transport have real CPU/GPU cost; defaults must stay
  conservative.
- Hydra fidelity depends on GPU/WebGL support and capture timing.
- The native visualizer requires a pattern-event stream from the engine, so the
  helper protocol is richer than a simple eval bridge.
- Tests need a fake frame source and fake event stream; real GPU checks are
  opt-in.

## Alternatives considered

- **Display visuals in a separate browser window:** rejected because it violates
  the no-visible-browser goal.
- **Only ANSI/ASCII output:** rejected because Hydra output would be
  unrecognizable.
- **Only image frames:** rejected because terminals without graphics support
  would have no visuals at all.

## Related decisions

- [ADR-0010](0010-auto-detected-image-backend.md) — backend selection.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) — window
  names, `visual.visibility` records, layouts, and accessibility.
- [ADR-0019](0019-capture-export-and-external-io.md) — snapshot/export boundary.
