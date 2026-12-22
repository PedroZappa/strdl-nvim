# ADR-0042: Layered visualization engine

- **Status:** Accepted (2026-12-09). R-65 Phase 1 implementation is authorized;
  renderer-free core work is tracked in
  [`../VISUALIZATION_ENGINE_PLAN.md`](../archive/plans/VISUALIZATION_ENGINE_PLAN.md).
- **Date:** 2026-12-09
- **Decision needed:** whether to add a backend-independent visualization core
  for `@strudel/draw` visualizers, relaxing ADR-0041's image-only restriction.

## Context

ADR-0041 removed all ASCII/native renderers and managed visual windows after
users reported glitchy text output. The current plugin renders only real
`@strudel/draw` canvas PNGs inline through image.nvim. That works, but the
calculation of *what to draw* is still embedded in the hidden page painters and
the helper's PNG transport. There is no normalized Lua event model, timeline,
viewport, coordinate layer, or rendering-backend contract.

[`VISUALIZATION_INTEGRATION.md`](../archive/plans/VISUALIZATION_INTEGRATION.md)
proposes a
layered architecture: visualizers produce backend-independent drawing
instructions; backends decide how they are presented. The user's recommended
order is explicit: establish the event model, timeline calculations, and backend
interface first; then implement piano roll and punchcard, which validate the
architecture before more complex visualizers.

An important upstream distinction must be preserved: **piano roll visualizes the
pattern directly, whereas punchcard incorporates transformations applied after
the punchcard painter is attached and can reuse mini-notation highlighting
data**. Treating them as interchangeable would lose documented behavior.

## Decision

1. Add a visualization core independent of Neovim UI, image.nvim, browser APIs,
   and audio processing. It owns normalized events, timeline/viewport math,
   coordinate transformations, event filtering, color handling, and update
   scheduling.
2. Visualizers consume normalized events and emit drawing instructions. They
   must not open windows, mutate source buffers, or call image.nvim directly.
3. Define a minimal rendering-backend interface derived from the actual needs of
   piano roll and punchcard. image.nvim remains the current production backend.
   Terminal and graphics backends may be investigated and implemented behind
   that interface only after the core is validated; none is mandatory.
4. Keep all runtime transport, consent, and no-telemetry rules unchanged. Do not
   install plugins or system packages implicitly. Do not add a dependency
   without explicit approval.
5. Use `source_map.lua` and editor decorations for source-range and
   mini-notation highlighting. Source parsing stays with the existing parser and
   language intelligence subsystems.
6. Treat scope and spectrum as audio-analyser visualizations, not pattern-event
   visualizations.
7. Prefer compatible reimplementation over copying upstream source. Preserve
   AGPL provenance and notices; behavior compatibility is the goal.
8. ADR-0041 remains a historical record. If this ADR is accepted, its
   image-only/no-alternative-backend rule is superseded for this initiative, but
   its "no glitchy ASCII fallback by default" rationale remains in force.

## Alternatives considered

- **Keep image.nvim-only rendering with painters embedded in the helper:**
  rejected — blocks shared timeline/event calculations and makes visualizers
  hostage to PNG transport.
- **Copy upstream `@strudel/draw` source into Lua:** rejected — browser APIs,
  licensing obligations, and maintenance drift.
- **Reintroduce ASCII as the default renderer:** rejected — ADR-0041 records the
  user's negative experience, and the first implementation milestone is not a
  renderer.
- **Embed CodeMirror/a browser editor:** rejected by ADR-0008/0032/0033.

## Consequences

- New Lua core modules and deterministic calculation tests are required before
  any renderer work.
- The current image backend must be adapted to the new interface, or wrapped by
  a thin compatibility adapter.
- A terminal backend would be optional and explicitly approved; it must not
  silently replace image.nvim.
- This initiative needs a new ADR and roadmap items; no existing completed work
  is reopened.

## Acceptance criteria

- ADR accepted before implementation.
- Verified upstream research deliverable reconciles `@strudel/draw@1.3.0` with
  the current plugin.
- Normalized event, timeline, viewport, coordinate, and backend-interface tests
  pass without any renderer.
- Piano roll and punchcard preserve upstream semantics, including punchcard's
  transformation awareness and mini-notation data reuse.
- No new dependency, network access, visible browser, implicit install, or
  default ASCII fallback.

## Related decisions

- Supersedes, if accepted, the image-only restriction in
  [ADR-0041](0041-image-only-inline-visuals.md).
- Builds on [ADR-0032](0032-strdl-editor-engine.md) (editor decorations),
  [ADR-0037](0037-shared-clock-and-sync-groups.md) (time base), and
  [ADR-0039](0039-offline-strudel-reference-data.md) (source data provenance).
- Research source:
  [`../VISUALIZATION_INTEGRATION.md`](../archive/plans/VISUALIZATION_INTEGRATION.md).
- Roadmap: [`../ROADMAP.md`](../ROADMAP.md) R-65–R-71.
