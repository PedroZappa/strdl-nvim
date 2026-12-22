# ADR-0059: Visual configuration and command surface

- **Status:** Accepted (2026-12-18).
- **Date:** 2026-12-18
- **Relates to:** [ADR-0024](0024-v1-api-stability.md) (v1 API stability),
  [ADR-0041](0041-image-only-inline-visuals.md),
  [ADR-0044](0044-native-image-backend.md),
  [ADR-0057](0057-hydra-inline-visual-source.md),
  [ADR-0058](0058-visual-frame-transport-and-image-lifecycle.md),
  [`VISUAL_ENGINE_PHASE0.md`](../archive/plans/VISUAL_ENGINE_PHASE0.md),
  [`PLUGIN_SKELETON.md`](../PLUGIN_SKELETON.md).

## Context

The supplied Visual Engine specification proposes a new `visuals.*` config
namespace (`enabled`, `backend`, `renderer`, `fps`, `resolution`, `position`,
`auto_start`, `cleanup_on_exit`) and new top-level commands
`:StrdlVisualStart`, `:StrdlVisualStop`, `:StrdlVisualRestart`,
`:StrdlVisualRefresh` and `:StrdlVisualStatus`.

The plugin's stable surface already uses `visual.*`, `:StrdlVisual
on|off|toggle`, `strdl.set_visual`, `strdl.toggle_visual` and
`strdl.visual.status()`. `config_version = 1` and the `strdl/1` envelope are
locked. ADR-0044 fixes the renderer to `vim.ui.img`; ADR-0058 fixes transport,
fps and layering defaults pending measurement.

## Decision

- Reuse the existing `visual.*` namespace. Add no `visuals.*` namespace and no
  `renderer`, `resolution`, `position`, `auto_start` or `cleanup_on_exit` key.
- Keep `visual.inline.image_backend` as the only backend selector, accepting
  only `false` or `'vim.ui.img'`. Keep `visual.image.fps` and
  `visual.image.max_frame_bytes` as the only frame knobs; no fps default change
  is part of this decision.
- Keep `:StrdlVisual [on|off|toggle]` as the user-facing switch and
  `strdl.visual.status()` / `strdl.info()` as the status surface. No new
  top-level `Start`, `Stop`, `Restart`, `Refresh` or `Status` command is added.
- Source selection for the opt-in `hydra` stream is exposed by extending the
  existing control path with a source argument or a thin helper API; the exact
  form is an additive, ADR-0024-classified decision recorded in R-95 before
  implementation. It does not add a config key or change `config_version`.
- Keep `config_version = 1` and `strdl/1`. Any future additive config key must
  pass the ADR-0024 stability tiers and be validated, documented and tested in
  the same change.
- Retired visual commands remain guidance-only no-ops, as required by
  ADR-0041/0044.

## Rationale

Two competing namespaces and two command families for the same switch would be
ambiguous and would duplicate validation, documentation and tests. Reusing the
existing surface keeps the feature a natural extension of strdl.nvim, preserves
backward compatibility, and avoids a config-version bump for a presentation
source that is already controlled by the helper.

## Alternatives

- **Adopt `visuals.*` as proposed** — rejected: duplicates `visual.*`, adds
  unimplemented keys and would require a stable-surface change without a
  measured requirement.
- **Add new top-level start/stop/restart commands** — rejected: the existing
  toggle and session-level controls already cover the lifecycle; extra
  commands would need their own ADR-0024 classification and command docs.
- **Make `renderer` /backend configurable** — rejected by ADR-0044: a single
  backend keeps the contract auditable and avoids a fallback chain.
- **Expose `position` /z-index configuration** — rejected: `vim.ui.img` has no
  buffer-relative positioning and its z-index semantics are unsettled upstream.

## Consequences

- R-95 must document source selection using the existing command/API surface.
- `PLUGIN_SKELETON.md`, `COMMANDS.md`, `USER_MANUAL.md` and `doc/strdl.txt`
  describe the Hydra source without introducing a new config namespace.
- Config validation and `types/strdl.lua` need no new keys for ADR-0057.
- Users of `visual.*` keep their settings unchanged after the feature lands.

## Verification

Acceptance requires: config specs confirm no new keys are accepted; command
specs confirm the existing `:StrdlVisual` surface is unchanged apart from an
approved source argument; `git diff --check` and `NO_COLOR=1 make verify` stay
green; and ADR-0024 classification is recorded for any later additive key.
