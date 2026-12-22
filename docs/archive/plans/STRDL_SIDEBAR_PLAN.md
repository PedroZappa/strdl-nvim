# R-63 — native Strudel resource sidebar: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** archived R-63 (Done 2026-12-09) in
[`archive/ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md); design
authority [ADR-0040](../../adr/0040-strudel-resource-sidebar.md) (Accepted
2026-12-09). This is a historical implementation plan; all phases below were
completed. Release-readiness follow-up is R-73 in
[`ROADMAP.md`](../../ROADMAP.md).

**Goal:** give live coders a web-REPL-like right sidebar for Strudel references
and resources, optimised for fast recall of syntax and examples.

**Completed 2026-12-09:** all phases passed their exit criteria; verification
commands and results are in [`TEST_PLAN.md`](../../TEST_PLAN.md), and the
archived
roadmap record is in
[`archive/ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md).

**Non-goals:** no third-party sidebar/tree dependency, no visible browser, no
network, no `strdl/1` change, no default mapping, no auto-evaluation, and no
change to the editor engine boundaries from ADR-0032.

## Mapping to the roadmap

| Item | Role | State |
| --- | --- | --- |
| R-63 | Owned this work; phases below refine it | Done (archived 2026-12-09) |
| R-73 | Release-readiness follow-up for sidebar content and UX | Done (2026-12-15) |
| ADR-0040 | Design authority and approval gate | Accepted 2026-12-09 |
| ADR-0032 | Editor engine boundaries remain unchanged | Accepted dependency |
| ADR-0039 | Reference dataset source | Accepted dependency |
| R-39–R-44, R-54–R-59 | Visual/inline parity baseline | Completed; not reopened |
| R-62 | Reference provider and dataset | Completed; reused |

## Phase 0 — Approval

1. Accept ADR-0040 and approve the new config keys and command.
2. Confirm that neo-tree integration is deferred, not part of R-63.

**Exit:** ADR accepted; no code changed.

## Phase 1 — Data and reference API

**Files:** `scripts/build-reference.mjs`, `lua/strdl/data/reference.json`,
`lua/strdl/reference.lua`, `tests/helper/reference.test.mjs`,
`tests/unit/reference_spec.lua`.

1. Add a `category` field to generated entries, derived from the upstream
   filename (`controls.mjs` → Controls, `pattern.mjs` → Pattern,
   `signal.mjs` → Signal, `tonal.mjs` → Tonal, `webaudio.mjs` → Web Audio).
2. Regenerate the dataset with the existing opt-in make target.
3. Add `M.entries()` and `M.categories()` to `strdl.reference` — bounded,
   read-only accessors; no change to `lookup` /`context`.

**Exit:** data regeneration is deterministic; helper and Lua tests cover the
new field and accessors.

## Phase 2 — Sidebar window and sections

**Files:** new `lua/strdl/sidebar.lua`, `lua/strdl/config.lua`,
`lua/strdl/init.lua`, `lua/strdl/commands.lua`.

1. Named scratch buffer `strdl://sidebar`, filetype `strdl-sidebar`,
   `buftype=nofile`, non-modifiable, `bufhidden=wipe`.
2. Open as a right-hand window without taking focus; configurable width;
   cleanup on close, `WinClosed`, disconnect, and `VimLeavePre`; no buffer-line
   mutation of the composition buffer.
3. Render four sections from live data: Current, Reference (grouped by
   category, with counts), Resources (thin command wrappers), and Live set
   (status/recent evals). Cap section height and wrap description lines.
4. Config `reference.sidebar = {enable = false, width = 40,
   follow_cursor = false }` (original R-63 decision); ADR-0043 supersedes the
   default to `enable = true` on 2026-12-10. Validate through existing config
   conventions. Add `:StrdlReference [word]` as the only user-facing entry
   point.

**Exit (historical R-63):** disabled by default; opens right, never steals
focus, and tears down cleanly with no new dependency. Current default is
governed by ADR-0043.

## Phase 3 — Interactions

1. `<CR>` on a function line opens its full doc in a bounded managed window.
2. `i` copies the function's first example into a new scratch buffer; it never
   evaluates and never writes to the composition buffer.
3. `/` filters the Reference section by name/synonym via `vim.ui.input` (or
   the existing picker fallback); results are bounded.
4. Optional `follow_cursor` updates the Current section on a debounce, only
   when the cursor word resolves to a known function.
5. Resources lines call existing commands via thin wrappers; no new logic.

**Exit:** all interactions work on fake buffers/sections; no auto-evaluation
and no default mapping.

## Phase 4 — Tests and documentation

- `tests/unit/sidebar_spec.lua`: section rendering, category grouping, pinning,
  filter, doc/example actions, cleanup, disabled mode, and resize safety.
- Extend `config_spec.lua` and `reference_spec.lua` for new keys/accessors.
- Update `SPEC.md`, `docs/PLUGIN_SKELETON.md`, `doc/strdl.txt`,
  `docs/TEST_PLAN.md`, `CHANGELOG.md`, and the roadmap record with the command,
  config, sections, and no-evaluation rule.

**Exit:** new tests fail on pre-change code; docs checks pass.

## Phase 5 — Verification and closure

- `NO_COLOR=1 make check`, `NO_COLOR=1 make verify`, helper runner.
- Confirm no new mandatory dependency, network, browser, protocol change, or
  default mapping.
- Mark R-62-style evidence in `TEST_PLAN.md`; only then mark R-63 Done and
  archive it at the next roadmap revision.

## Risks and unresolved points

- A persistent right window can collide with visual/focus layouts; restrict
  placement and document the interaction rather than adding a layout manager.
- Cursor-follow can be distracting during a set; default it off and debounce.
- Category derivation is evidence-based from upstream filenames, but remapping
  future filenames needs an explicit refresh, not an implicit update.
- An optional neo-tree source remains a separate ADR and may duplicate the
  native renderer; do not begin it as part of R-63.
