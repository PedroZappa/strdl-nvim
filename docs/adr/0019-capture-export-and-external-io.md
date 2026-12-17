# ADR-0019: Capture, export, and external I/O

- **Status:** Accepted
- **Date:** 2026-11-29
- **Implementation:** Completed in WP11. "Planned" below is decision-time
  wording and describes this accepted contract, not outstanding work.

## Context

Performers need a way to keep audio/visual results and to drive external gear.
These features involve large files, device I/O, and state changes in the
engine, so they must be explicit and kept out of the core evaluation path.
They belong to the planned capture/export/OSC/MIDI roadmap package.

## Decision

- WAV (audio), PNG (visual), and event/JSON export are planned as explicit
  local-only operations with bounded output paths and sizes.
- OSC and MIDI output are opt-in and disabled by default; enabling them is a
  separate configuration action, never a side effect of evaluating a buffer.
- Audio knobs (for example gain and latency controls) are planned as explicit
  runtime settings reported by health, not hidden engine tuning.
- Rendering/export is planned to reinitialize the engine afterward so the
  live session returns to a known good state.
- These features are in the experimental stability tier defined by
  [ADR-0013](0013-versioned-helper-protocol.md); frame snapshots share the
  visual API planned in
  [ADR-0016](0016-visual-source-window-and-accessibility-contract.md).

## Consequences

- No recording or external I/O starts implicitly during a set.
- Export output stays on local disk and is size-bounded.
- Reinit after render is observable in status and logs; tests need a fake
  engine to verify it without hardware.
- OSC/MIDI behavior is not required for first-release correctness.

## Alternatives considered

- Always-on recording: rejected for disk, privacy, and performance reasons.
- Implicit engine reuse after render: rejected because state could be stale.
- Built-in OSC/MIDI by default: rejected as surprising and device-dependent.

## Related decisions

- [ADR-0008](0008-hidden-headless-engine.md) — hidden engine boundary.
- [ADR-0009](0009-in-neovim-visual-pipeline.md) — frame/event pipeline.
- [ADR-0013](0013-versioned-helper-protocol.md) — stability tiers.
- [ADR-0016](0016-visual-source-window-and-accessibility-contract.md) —
  snapshots.
