# ADR-0043: Tabbed native Strudel sidebar

- **Status:** Accepted (2026-12-10). Amends the section/navigation contract of
  [ADR-0040](0040-strudel-resource-sidebar.md); phases are tracked in
  [`../SIDEBAR_TABS_PLAN.md`](../archive/plans/SIDEBAR_TABS_PLAN.md).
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
   `:vertical resize`, `<C-w>>` /`<C-w><`, and mouse drags work; `+` /`-` also
   resize it. Method rows show only names; descriptions appear in an LSP-style
   hover that opens immediately on cursor movement or `K` and is placed to the
   left of the split, not on top of it. No third-party plugin is added. On
   2026-12-13 `p` /`P` were added for a non-focusing file preview on pattern
   rows
   that follows arrow-key cursor movement; it opens no file and evaluates
   nothing.
2. Add a top tab row with five sections: **patterns**, **sounds**,
   **reference**, **console**, **settings**. Selection works with keys `1` –`5`,
   `<Tab>`, `<CR>` on a tab line, and a native `<LeftMouse>` mapping on the tab
   row. The active section is module state; the default is
   `reference.sidebar.default_section = 'reference'`.
3. `patterns` recursively discovers `.strudel` /`.strdl` files under the
   workspace root plus configured snippet roots, reusing `workspace` trust
   gates and bounded output. Selecting a row opens that file in a new buffer
   and never evaluates it.
4. `sounds` lists local sample files from `workspace.sample_root`, a small
   curated set of offline synth names (`sine`, `saw`, `triangle`, `square`),
   and the seven network sample maps from ADR-0031 as **display-only names**
   registered by the hidden page. The sidebar never fetches, caches, or
   registers them itself; no new consent or network path is introduced.
   `<CR>` on a local sample or synth opens a `strdl://sidebar/sound` snippet in
   the code window (not over the sidebar) with a `q` mapping back and a playable
   pattern. Hovering, `K` or `<CR>` on a network map opens a focusable float
   beside the sidebar showing the map's `samples('<url>')` call. It does not
   take focus when opened, but the mouse can click into it to select and copy
   its text; `y` copies the call to the clipboard, `q` /`<Esc>` closes it, and
   moving off the row closes the cursor-driven instance. Nothing is fetched or
   evaluated automatically. Offline synth rows use the same focusable, copyable
   float on hover or `K`, showing the oscillator waveform, alias, a playable
   example and references to the bundled `s`, `note`, `partials` and `phases`
   docs. The content is curated from the pinned `@strudel/web`
   `registerSynthSounds` list, not the bundled reference entries for `sine`,
   `saw` and `square`, which document signal functions of the same names.
   `<CR>` still inserts a playable synth snippet in the code window, and `i`
   on any sound row inserts the map `samples('<url>')` call or the synth/local
   snippet at the cursor of the code window the sidebar was opened from. Both
   floats use an `## Example` heading so their code lines receive the same
   pinned Strudel Tree-sitter highlighting as reference example floats.
   A `Custom sample maps (session-only)` group and an
   `Add custom sample map` row prompt for a URL and optional display name.
   Custom maps are display-only, bounded by `MAX_CUSTOM_MAPS`, and cleared by
   `shutdown()`: no config file is written and no protocol/runtime path changes.
   The settings value prompt and both custom-map prompts use a sidebar-owned
   `strdl://sidebar/input` one-line float with `<CR>` to confirm and `<Esc>` or
   `<C-c>` to cancel, so dismissal does not depend on the user's
   `vim.ui.input` provider.
   Sound-row key names use the existing `StrdlConsoleKey` highlight.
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

## Amendment: command focus

A later user request changes the command UX: `:StrdlSidebar` and
`:StrdlSidebar <section>` now move the cursor into the sidebar after opening.
With the Reference section active, focus lands on the first category folder so
the tab row and headings are skipped; in the other sections it lands on the
active tab. This supersedes the "never steals focus" criterion above for the
command only. `strdl.sidebar.open()` still leaves focus in the
calling window, and `strdl.sidebar.focus()` is the explicit API for the same
behavior. Hover, detail, and preview floats remain non-focusing, `:StrdlSidebar
<word> ` still shows only the bottom-right popup, and closing the sidebar still
restores focus to the window that was current when it opened.

## Amendment: Current section removed

The static `## Current` panel is removed; the Reference tab now starts at
`## Reference`. It rendered a four-line preview of a pinned word but registered
no row in `entry_at` /`node_at`/`resource_at`, so `<CR>`, `K` and `p` did
nothing
on it, and with `follow_cursor` off by default it only displayed a stale hint.
`strdl.sidebar.pin(word)` and `reference.sidebar.follow_cursor` remain as the
default word for `strdl.sidebar.detail()` and `strdl.sidebar.example()` when
called without a word; no config key or public API is removed.

## Amendment: Current section restored, follow_cursor default on (2026-12-14)

The operator asked for the word under the code cursor to be visible in the
Reference tab. The `## Current` section is restored as a bounded, actionable
row: it shows the pinned word with a short description, maps `<CR>` /mouse to
the same documentation action as other reference rows, and falls back to a hint
when no word is pinned. `reference.sidebar.follow_cursor` now defaults to
`true`, so ordinary cursor movement in a `strudel` buffer updates Current after
the existing debounce; explicit `false` keeps the previous pin-only behavior.
This supersedes the default-off choice in the earlier amendment above. No new
config key or public API is introduced.

## Amendment: web REPL settings mapping (2026-12-13)

The settings tab also mirrors the Strudel web REPL settings. Where a web
setting has a real client equivalent it becomes a live, validated, session-only
edit: audio output device, maximum polyphony and multi-channel orbits map to
`runtime.audio.*` (allowlisted in `config.set`, applied by the hidden engine on
the next `hello` /`connect`); highlight events, auto-completion, flashing and
auto-eval mode map to existing sidebar-editable paths. Auto-eval stays
refresh-only: it can never start a set. Browser-only settings (engine target,
theme, fonts, keybinding scheme, panel position, CodeMirror editor toggles,
tab sync, CSS animations) are informational rows labelled read-only whose hover
names the Neovim facility that replaces them; no new config key, localStorage
write, helper protocol change or hidden-page setting is introduced. `More
Settings`, `Hide action buttons` and `Zen Mode` are local display choices, and
`Reset Settings` restores session-only edits to `setup()` defaults and is not
pinned in the footer. ADR-0032's
rejection of a browser editor in Neovim remains the reason these are not real
toggles here.

## Amendment: relative numbers free the digit keys (2026-12-14)

`reference.sidebar.relative_numbers` now enables `relativenumber` in the sidebar
window by default, session-togglable with `n`, the Settings row and
`strdl.sidebar.toggle_relative_numbers()`. The original `1` –`5` section
shortcuts are removed so digits can be typed as motion counts: `5j` and `3k`
jump that many useful rows, and `j` /`k` now count actionable stops rather than
sampling buffer rows at a wider stride. Section switching still works with
`<Tab>` /`<S-Tab>`, `<` /`>`, a click on the tab row, `:StrdlSidebar <section>`
and `strdl.sidebar.set_section()`. No config, protocol, consent or API surface
is removed beyond those five buffer-local mappings.

## Amendment: reset only in the Settings section (2026-12-14)

`Reset Settings` is offered only as the red row at the bottom of the Settings
section. The earlier pinned footer button and its click handler are removed:
the footer keeps the separator and the right-aligned `Press ? for help` hint,
dropping the separator first when the window is short. `Enter` on the Settings
row remains the only way to reset session-only edits. No config key, protocol,
consent or API surface changes.

## Amendment: export tab (R-94, 2026-12-19)

A sixth `export` section is appended to `SECTIONS`, so the original five
sections keep their indices and the existing tab navigation, hover and click
handling apply unchanged. The section shows the configured
`runtime.io.export.dir` and the WAV/PNG/event gates as bounded local data plus
three actions delegating to the existing `strdl.export_wav/png/events` API.
Rendering is pure: no export, write, fetch or config change happens on open or
selection, and disabled kinds are labelled as unavailable. The active session
gate remains authoritative when an action runs.
`reference.sidebar.default_section` and `:StrdlSidebar export` accept the new
name; no new config key, dependency,
protocol version or default mapping is introduced. This amends only the section
list above; the other decisions in this ADR remain in force.

## Related decisions

- [ADR-0040](0040-strudel-resource-sidebar.md) — native sidebar is retained;
  its neo-tree deferral is unchanged.
- [ADR-0031](0031-network-sample-maps.md) — network sample maps remain
  out of scope for the sounds section.
- [ADR-0024](0024-v1-api-stability.md) — additive API/config keys.
- [`../SIDEBAR_TABS_PLAN.md`](../archive/plans/SIDEBAR_TABS_PLAN.md) —
  implementation phases.
