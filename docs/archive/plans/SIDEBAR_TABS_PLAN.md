# R-84 — tabbed native sidebar: implementation plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:** roadmap R-84; design authority
[ADR-0043](../../adr/0043-tabbed-native-sidebar.md), which amends the
section/navigation
contract of [ADR-0040](../../adr/0040-strudel-resource-sidebar.md). No new
dependency
is authorized.

**Status:** In progress (2026-12-10). Phases below state dependencies and exit
criteria; a phase is not complete until its checks are recorded in
[`TEST_PLAN.md`](../../TEST_PLAN.md).

## Phase 0 — Governance (exit: ADR + roadmap item exist)

- ADR-0043 accepted and indexed; R-84 added with problem, outcome, dependencies,
  and exit criteria.
- No install, network call, or protocol change.

## Phase 1 — Tab row and section dispatch (depends on Phase 0)

**Files:** `lua/strdl/sidebar.lua`, `lua/strdl/config.lua`,
`lua/strdl/commands.lua`, `lua/strdl/api.lua`.

1. Render a top tab line in `strdl://sidebar` with five sections:
   `patterns`, `sounds`, `reference`, `console`, `settings`.
2. Add `reference.sidebar.default_section` (default `reference`) with
   validation; preserve `enable = true`, `width`, and `follow_cursor`.
   `:StrdlSidebar` owns the sidebar and `:StrdlReference` is the separate
   reference picker (see Phase 5).
3. Add `sidebar.set_section(name)` and expose it as `strdl.sidebar.set_section`.
   `:StrdlSidebar <arg>` switches tabs when the arg names a section, else shows
   a compact word popup.
4. Support `<Tab>` / `<S-Tab>`, `<` / `>`, `<CR>` on a tab, and `<LeftMouse>` on
   the tab row; digits stay free for counted `j` /`k` motions. `:StrdlSidebar`
   leaves the cursor in the sidebar on open (ADR-0043
   amendment), while `sidebar.open()` still keeps focus in the calling window.
   The sidebar is a normal right-hand split, resizable with `:vertical resize`,
   `<C-w>>`, mouse drags, and `+` /`-`; reference rows are name-only and
   descriptions appear in `K` / `CursorHold` hover.

**Exit:** deterministic tests fail on pre-change code for tab rendering,
dispatch, config validation, and command focus behavior.

## Phase 2 — Patterns section (depends on Phase 1)

**Files:** `lua/strdl/sidebar.lua`, possibly a small helper in
`lua/strdl/workspace.lua`.

1. Recursively list `.strudel` /`.strdl` under `workspace.root()` and configured
   snippet roots, reusing `workspace.is_trusted()` / `ensure_readable()`.
2. Bound the file list and render paths relative to the workspace root.
3. `<CR>` on a file opens it in a new buffer with filetype detection; no eval.

**Exit:** tests cover trusted/untrusted paths, bounded output, and no
evaluation.

## Phase 3 — Sounds section (depends on Phase 1)

1. List local sample files from `workspace.sample_root` via
   `strdl.samples.available()`.
2. Add a small curated offline synth-name list (`sine`, `saw`, `triangle`,
   `square`)
   with a source note in code.
3. List the seven network sample maps registered by the hidden page (ADR-0031)
   as display-only names; the sidebar must not fetch, cache, or register them.
4. Render all groups with bounded counts and `StrdlConsoleKey` highlights on
   names. Local/synth rows insert a ready-to-evaluate snippet in the code window
   with `q` back; network map rows open only a non-focusing float with the
   `samples('<url>')` call. A bounded session-only custom-map list is addable
   from a row below the built-ins; nothing is fetched, registered, evaluated, or
   written to config.

**Exit:** tests cover local/offline rendering, display-only network map names,
and absence of network/consent calls.

## Phase 4 — Console and settings sections (depends on Phase 1)

1. Console: aggregate `strdl.status()`, bounded `logs.entries()`,
   `perf.snapshot()`
   counters, and event-schema names; `R` refreshes.
2. Settings: `config.get()` values plus validated editable settings through a
   session-only `config.set(path, value)` writer (allowlisted paths, boolean
   toggle or prompted value, no persistence), plus existing actions
   (`mute`, `toggle_auto_eval`, audio consent).

**Exit:** tests cover bounded console lines and that settings edits are
validated, allowlisted, and session-only (no config file write).

## Phase 5 — Verification and documentation (depends on Phases 1–4)

- `tests/unit/sidebar_spec.lua`, `tests/unit/api_spec.lua`,
  `tests/unit/config_spec.lua` extended with failures-first assertions.
- Update `tests/fixtures/sidebar/checklist.strudel`,
  `scripts/sidebar-manual.mjs`,
  `docs/TEST_PLAN.md`, `docs/USER_MANUAL.md`, `doc/strdl.txt`, `CHANGELOG.md`,
  and `docs/ROADMAP.md` (R-84).
- `NO_COLOR=1 make verify`, `git diff --check`, and a headless session smoke.
- Manual tab checklist executed and recorded on 2026-12-15; R-84 marked Done.

## Non-goals

- neo-tree/plenary/nui dependency or custom source (ADR-0043 alternatives).
- Fetching, caching, or registering network sample maps in the sounds section;
  only display of names the hidden page already registered is allowed.
- Config persistence or project-config mutation; settings edits are
  session-only.
- New protocol fields, telemetry, visible browser, or default mapping.
