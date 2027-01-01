# ADR-0101: Anchored live console float and deduplicated Settings status

- **Status:** Accepted (2026-12-31)
- **Relates to:** [ADR-0088](0088-section-hud-and-slider-mouse.md),
  [ADR-0074](0074-print-and-log-bridge.md)

## Context

The sidebar's `console` tab mixed two unrelated concerns: a live stream of
structured runtime log entries (`print()` / `.log()` output, page console
lines and errors) and static-ish runtime status, advisory counters and event
schemas. Reading live output required leaving the code buffer's view, and the
config rows already displayed in Settings overlapped with the console's Live
Set (provider, visuals, auto-eval mode).

## Decision

1. Remove the `console` section from the sidebar entirely: `SECTIONS`,
   `:StrdlSidebar <section>`, `reference.sidebar.default_section` validation,
   picker choices and hover metadata no longer accept `console`.
2. Add `lua/strdl/console_float.lua` and `:StrdlConsole` (`strdl.console()`),
   an anchored bottom-right, non-focusable, mouse-transparent float modeled on
   the arrange section HUD (ADR-0088). It snapshots
   `strdl.logs.entries({ limit = 8 })` on open and refreshes on `User StrdlLog`
   events, formatting each entry through `strdl.logs.format_entry` so live
   console output has one formatter across `:StrdlLogs` and the float.
3. Move the remaining console-tab information (live state, consent, session,
   attachment, evaluation flags, mute, recent evaluations, advisory counters
   and event schemas) into Settings under `Runtime Status`, `Advisory Counters`
   and `Event Schemas`. Omit values that already have a configuration row in
   Settings (`runtime.provider`, `visual.enable`, `runtime.eval.auto_eval_mode`)
   so no information is duplicated.
4. Record the planned Settings pane redesign as R-151 in `docs/ROADMAP.md`.

## Alternatives

- Keep the sidebar console tab and add a second log view: rejected because it
  duplicates live output and keeps the sidebar tab count at six.
- Move the whole console tab into the float: rejected because status and schema
  rows are reference material, not a live stream, and belong in Settings.

## Consequences

- `:StrdlConsole` toggles the float without taking focus; it follows splits,
  sidebar toggles and terminal resizes, and closes on `VimLeavePre`.
- Settings becomes longer and mixes configuration with live status until the
  R-151 redesign splits or reorganises it.
- `StrdlConsoleKey` remains the shared key-label highlight group used by
  Settings, reference and guide floats; it is not renamed.

## Verification

- Deterministic specs: `tests/visual/console_float_spec.lua` (placement,
  bounds, live `StrdlLog` refresh, level highlighting, Neovim 0.11
  reconfiguration) and updated `tests/unit/sidebar_spec.lua`,
  `tests/unit/api_spec.lua`, `tests/ux/surface_docs_spec.lua` and
  `tests/ux/onboarding_spec.lua` (five sidebar tabs, command surface).
