# ADR-0016: Visual source, window, and accessibility contract

- **Status:** Accepted
- **Date:** 2026-11-29
- **Implementation:** Historical. "Planned" below is decision-time wording, not
  outstanding work. The visual windows, layouts, and native-text fallback
  described here were removed by [ADR-0041](0041-image-only-inline-visuals.md);
  visuals are now real canvas frames placed inline by `vim.ui.img` under
  [ADR-0044](0044-native-image-backend.md). The source-naming and non-blocking
  error-reporting parts remain relevant as transport internals.

## Context

Visual naming drifted between a hyphenated name in older planning files and
`steps` in configuration sketches. Window ownership, visibility reporting, and
accessibility were also underspecified, which would make cleanup and
text-only use unreliable. The native visualizer must remain useful without an
image protocol.

## Decision

- `source` stays the canonical visual selector: `draw`, `hydra`, `native`, or
  `all`.
- The token `steps` is used everywhere for the grid-style native view;
  older hyphenated wording is not part of this contract.
- Planned window names are `strdl://visual/draw`, `strdl://visual/hydra`, and
  `strdl://visual/native`, all with filetype `strdl-visual`.
- Visual windows and capture are cleaned up on disconnect, explicit stop,
  Quit, and `VimLeavePre`.
- `strdl.visual.status()` reports `visual.visibility` records of the form
  `{ source, visible, window }`.
- Layouts are `float`, `split`, `buffer`, and `focus`; `focus` gives the visual
  window focus while keyboard return to the composition buffer stays explicit.
- The visual API is planned as `show`, `stop`, `status`, `summary`, and
  `snapshot`, with `:StrdlVisualSummary` and `:StrdlVisualSnapshot [path]`
  as command counterparts.
- Text equivalents are planned through summary/snapshot, labeled state in
  the steps view, highlights inherited from core Neovim groups, keyboard-only
  controls, and pausable animation. Information is never conveyed by color
  alone.

## Consequences

- Documentation, config, and protocol messages share one token, `steps`.
- Window names and filetype make conflict checks and cleanup deterministic.
- The native visualizer remains the portable, accessible fallback when
  graphics or WebGL are unavailable.
- Older skeleton examples using a hyphenated name must be read as legacy;
  they are not changed by this ADR.

## Alternatives considered

- Keep the older hyphenated token as canonical: rejected because config
  already used `steps` and two names would drift.
- One generic untitled visual window: rejected because per-source lifecycle
  and conflict checks become ambiguous.
- Image-only visuals: rejected because accessibility and terminal support
  require a text path.

## Related decisions

- [ADR-0009](0009-in-neovim-visual-pipeline.md) — visual pipeline baseline.
- [ADR-0010](0010-auto-detected-image-backend.md) — backend selection.
- [ADR-0014](0014-session-lifecycle-and-cleanup.md) — disconnect/Quit cleanup.
- [ADR-0015](0015-evaluation-policy-and-api-parity.md) — API parity.
- [ADR-0019](0019-capture-export-and-external-io.md) — snapshot/export boundary.
