# ADR-0043: Tabbed native Strudel sidebar

- **Status:** Accepted (2026-12-10). Amends the section/navigation contract of
  [ADR-0040](0040-strudel-resource-sidebar.md); phases are tracked in
  [`../SIDEBAR_TABS_PLAN.md`](../SIDEBAR_TABS_PLAN.md).
- **Date:** 2026-12-10.
- **Decision needed:** whether the sidebar should become a neo-tree-like tabbed
  surface with patterns, sounds, reference, console, and settings sections, how
  each section obtains data without new dependencies, and whether the feature
  should be enabled by default.

## Context

ADR-0040 delivered a native right-hand `strdl://sidebar` with Current,
Reference, Resources, and Live set sections, originally opt-in via
`reference.sidebar.enable = false`, with no third-party dependency. A neo-tree
custom source was explicitly deferred there because it would require neo-tree,
plenary, and nui plus an adapter. The current sidebar already has a line-index
click model (`entry_at`/`resource_at` + `<CR>`) and bounded section rendering,
but no tab row, mouse mappings, or tree widget.

Available local data was audited:

- `strdl.reference` exposes 451 offline entries and five categories.
- `status.lua`, `logs.lua`, `perf.lua`, `events.lua`, and `health.lua` expose
  runtime/debug data, but no single console buffer aggregates them.
- `workspace.lua` supplies roots, trust gates, and sample-root resolution;
  `snippets.lua` scans only configured roots, non-recursively.
- `samples.lua` lists local sample files only; the seven sample maps in
  ADR-0031 are network URLs, and there is no local sound-name catalogue.
- `config.lua` is fully readable but has no generic `config.set` writer.

## Decision

1. Keep the native `strdl://sidebar` scratch buffer, filetype `strdl-sidebar`,
   and right-side non-focusing placement. `reference.sidebar.enable` now
   defaults to `true` (2026-12-10 authorization), superseding ADR-0040's
   off-by-default decision; it can still be disabled explicitly in `setup()`.
   It opens as a normal right-hand vertical split so
   `:vertical resize`, `<C-w>>`/`<C-w><`, and mouse drags work; `+`/`-` also
   resize it. Method rows show only names; descriptions appear in an LSP-style
   hover that opens immediately on cursor movement or `K` and is placed to the
   left of the split, not on top of it. No third-party plugin is added.
2. Add a top tab row with five sections: **patterns**, **sounds**,
   **reference**, **console**, **settings**. Selection works with keys `1`–`5`,
   `<Tab>`, `<CR>` on a tab line, and a native `<LeftMouse>` mapping on the tab
   row. The active section is module state; the default is
   `reference.sidebar.default_section = 'reference'`.
3. `patterns` recursively discovers `.strudel`/`.strdl` files under the
   workspace root plus configured snippet roots, reusing `workspace` trust
   gates and bounded output. Selecting a row opens that file in a new buffer
   and never evaluates it.
4. `sounds` lists local sample files from `workspace.sample_root`, a small
   curated set of offline synth names (`sine`, `saw`, `triangle`, `square`),
   and the seven network sample maps from ADR-0031 as **display-only names**
   registered by the hidden page. The sidebar never fetches, caches, or
   registers them itself; no new consent or network path is introduced.
5. `console` is a read-only aggregate of status, bounded recent logs, advisory
   perf counters, and event-schema names, refreshed with `R`.
6. `settings` shows `config.get()` plus validated editable settings through a
   session-only `config.set(path, value)` writer. Boolean rows toggle on
   `<CR>`; other rows prompt for a value; width and `visual.enable` apply
   immediately; every edit is validated like `setup()` and none writes a
   config file or mutates project config. Existing safe actions (`mute`,
   `toggle_auto_eval`, audio consent) remain listed separately.
7. `:StrdlSidebar` toggles the full sidebar; `<section>` opens it and switches
   tabs, and `<word>` shows only a compact bottom-right `reference.detail()`
   popup. `strdl.sidebar.pin(word)` is the explicit way to pin Current.
   `:StrdlReference [filter]` is a separate command that searches the offline
   reference catalogue with the shared Telescope/fallback picker: the preview
   shows method detail and `<C-i>` inserts the first example. The public API
   gains `strdl.sidebar.set_section()`, `strdl.sidebar.show_word()`, and
   `strdl.reference_pick()`.

## Alternatives considered

- **neo-tree.nvim custom source:** richer tree UI and mouse behavior, but three
  new dependencies, a license audit, and an ADR superseding ADR-0040's
  no-dependency decision. Rejected without explicit approval.
- **Editable settings (accepted same day):** a session-only validated
  `config.set` writer was added after the initial read-only increment, with a
  fixed allowlist of safe paths and no persistence. Persistence still belongs
  to `setup()` and `.strdl/config.json`.
- **Network sample maps in sounds (accepted same day):** display-only names are
  listed because the hidden page already registers them under ADR-0031; the
  sidebar still performs no fetch or cache.
- **Retired visual commands:** `:StrdlVisual` was repurposed after this ADR to
  enable/disable/toggle inline frames so `:StrdlEval` is audio-only while
  visuals are off; ADR-0041 owns that visual contract.

## Consequences

- New config key `reference.sidebar.default_section`, validated like the other
  sidebar keys; `enable`, `width`, and `follow_cursor` are unchanged.
- New API `strdl.sidebar.set_section(name)`, `status().section`, and
  `strdl.config.set(path, value)` (allowlisted, validated, session-only).
  `:StrdlVisual on|off|toggle` now gates inline frames; `:StrdlEval` is
  audio-only while they are off.
- `tests/unit/sidebar_spec.lua`, `tests/unit/config_spec.lua`, and
  `tests/unit/api_spec.lua` gain failures-first coverage for tab switching,
  each section's bounded output, settings edits, and visual gating.
- `docs/USER_MANUAL.md`, `doc/strdl.txt`, `docs/TEST_PLAN.md`, `CHANGELOG.md`,
  and roadmap R-84 record the new surface; the R-73 manual checklist gains tab
  cases.
- No new dependency, install, network call, telemetry, protocol change, or
  default mapping.

## Acceptance criteria

- ADR accepted before implementation; no plugin install occurs.
- All five tabs render from local data with bounded output; switching keeps the
  window on the right and never steals focus from the code buffer.
- Patterns selections open buffers without evaluating; sounds stays fetch-free;
  settings edits are allowlisted, validated, and session-only.
- `NO_COLOR=1 make verify` stays green and inline visuals remain off until
  `:StrdlVisual on`.
- Manual checklist results are recorded before R-84 is marked Done.

## Related decisions

- [ADR-0040](0040-strudel-resource-sidebar.md) — native sidebar is retained;
  its neo-tree deferral is unchanged.
- [ADR-0031](0031-network-sample-maps.md) — network sample maps remain
  out of scope for the sounds section.
- [ADR-0024](0024-v1-api-stability.md) — additive API/config keys.
- [`../SIDEBAR_TABS_PLAN.md`](../SIDEBAR_TABS_PLAN.md) — implementation phases.
