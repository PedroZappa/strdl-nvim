# ADR-0028: Visual performance and export decisions for `v1.0.0`

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0010](0010-auto-detected-image-backend.md),
  [ADR-0016](0016-visual-source-window-and-accessibility-contract.md),
  [ADR-0019](0019-capture-export-and-external-io.md),
  [ADR-0021](0021-hydra-local-assets.md)

## Context

ROADMAP R-21–R-23 ask for real-terminal performance measurement, accessibility
parity across backends, and whether additional export formats earn their cost.
Only ANSI/ASCII backends are available locally; real GPU/WebGL and terminal
protocol behavior cannot be reproduced in CI without weakening the deterministic
gate.

## Decision

- **R-21 — performance measurement:** keep frame/eval budgets advisory. A fresh
  synthetic `make perf-advisory` run is recorded in `docs/TEST_PLAN.md`; it
  shows
  no budget overruns locally. No default fps change is made without real Kitty,
  WezTerm, iTerm2, or tmux measurements on representative hardware.
- **R-22 — accessibility parity:** `palette`, `no_color`, `reduce_motion`,
  `ascii_only`, and `event_summary` remain verified through native rendering and
  stubs. Real image backends are not required for `v1.0.0`; the textual
  `visual.summary` / `:StrdlVisualSummary` path works with all backends
  disabled.
  A 2026-12-03 headless smoke in a tmux session with no Kitty/WezTerm/iTerm2 and
  no `vim.ui.img` rendered through the detected `ansi` backend and the injected
  `ascii` fallback. Residual real-backend verification is documented, not
  claimed.
- **R-23 — capture/export polish:** keep the implemented helper snapshot, PNG,
  WAV, and JSONL event exports with local path containment. GIF and any other
  format remain rejected unless a concrete use case and a new ADR justify the
  added complexity. Existing local-only and redaction guarantees are unchanged.

## Consequences

- `v1.0.0` does not promise measured frame rates on specific terminal protocols;
  it promises bounded, droppable frame transport with advisory counters.
- Accessibility features are guaranteed in the native/text path and best-effort
  with experimental image backends whose APIs can change.
- No new export format is added in `v1.0.0`.

## Alternatives considered

- **Raise default fps without hardware data:** rejected; budgets are advisory
  and
  measurements must precede changes.
- **Require real image backends in CI:** rejected; it would make the gate
  machine
  dependent.
- **Add GIF export:** rejected for lack of a demonstrated need.
