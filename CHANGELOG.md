# Changelog

All notable changes to `strdl.nvim` are recorded here. `v0.1.0` was tagged and
published on 2026-11-30 at release commit `e330338`.

## Unreleased

### Added

- `_spiral()` now has the same three-layer parity treatment as scope, punchcard
  and spectrum: a pure `runtime-helper/public/spiral-options.mjs` helper that
  bounds and forwards the pinned painter settings and mirrors the REPL wrapper's
  `size`/`size / 5` geometry, deterministic option/geometry and catalog specs, a
  23-case `make spiral-parity` wizard, and an opt-in `make real-spiral-matrix`
  check. On 2026-12-12 the real matrix printed `PASS: 18 spiral settings cases
  rendered`; hashes changed for size, inset, stretch, fade, cap, thickness,
  colours, padding and combined settings, while `steady` stayed identical
  because a refresh-only frame has no moving clock. Evidence and the option
  contract are in `docs/TEST_PLAN.md`, `docs/USER_MANUAL.md`, and
  `docs/SPIRAL_PARITY_MANUAL.md`.
- Reference-row actions changed from the manual checklist: hovering previews
  the full method doc in a float whose long lines wrap to fit; `<CR>` now opens
  that doc in the code window (superseding ADR-0043's inert `<CR>`) and `i`
  inserts the first example at the code cursor as one undo block without
  evaluating. `q` returns from the opened doc to the sidebar.
- Console status and advisory counters now render one `key: value` per line for
  narrow sidebars, and pattern git markers use distinct highlight groups
  (`StrdlGitModified`, `StrdlGitAdded`, `StrdlGitUntracked`) like Neo-tree.
- The sidebar's Patterns file rows now use nvim-web-devicons icons and their
  highlight colours when that plugin is already installed. Nothing is installed
  or required: a missing, incompatible, or failing devicons module falls back to
  the existing text glyph. The new validated `reference.sidebar.icons` key
  (default `true`) is also a session-only setting and takes effect on the next
  refresh. Directory arrows, other sections, focus handling, and bounded output
  are unchanged (ADR-0048). The opt-in dev sessions and the sidebar manual
  wizard now expose an already-installed nvim-web-devicons to their isolated
  Neovim via `scripts/devicons-path.sh` (or `STRDL_DEVICONS_PATH`), and the
  checklist gained S023 for icons, fallback, and icon-row activation.
- The sidebar's default width is now 56 columns so the full
  `[patterns]| sounds | reference | console | settings ` tab row fits without
  truncation, and a separator line divides that header from the section
  content. Width remains user-configurable and validated between 20 and 100.
- Pressing `?` in the sidebar opens a floating list of every implemented
  keybind; `q`, `<Esc>`, or moving the cursor closes it. Pressing `S` on a
  pattern row opens that file in a vertical split, while `<CR>` keeps opening
  it in the code window.
  Both paths have regression tests.
- `<` and `>` now step backward and forward through the sidebar sections
  (patterns, sounds, reference, console, settings), wrapping at both ends.
  `<Tab>` still moves forward and `<S-Tab>` now moves backward. All four share
  the same cycle helper; regression tests cover both directions and wraparound.
- All six interactive testing wizards (pianoroll, punchcard, scope, spectrum,
  visual matrix, and sidebar checklist) now accept `r` / `relaunch` at the
  verdict prompt. It reopens the current case's Neovim session without
  recording a verdict or advancing to the next case; under `--no-launch` it
  repeats the case details instead. Help text, prompts, manuals, and
  deterministic tests were updated.
- The native sidebar's `patterns` section is now a bounded directory tree:
  `<CR>` or `o` toggles a folder, `h` collapses, `l` expands, and `<Tab>` still
  switches tabs. File rows show a text icon plus a local git marker (`M`, `A`,
  `?`) and an open-buffer diagnostic marker (`E`, `W`, `I`, `H`). Git status is
  one fakeable local `git status` call per refresh that fails soft outside a
  repository; diagnostics cover only files already open in a buffer, since
  unopened files have no LSP diagnostics. Hovering a file previews its first
  lines in the existing hover window. Closing the sidebar now returns focus to
  the opening window, the split sets `winfixwidth` so other windows cannot
  shrink it, and `<CR>` on a file opens it in the code buffer. No dependency,
  network path, config change, or default mapping was added
  (ADR-0047, R-92).
- `:StrdlGo` / `strdl.go()` is a one-command first set: it enables inline
  visuals, starts the hidden runtime, grants per-session audio consent, then
  evaluates the whole buffer. The stages are chained through callbacks so each
  waits for the previous one, and any failed stage stops the chain and is
  reported once. Visuals are enabled for this command only; the global
  `visual.enable = false` default and `:StrdlVisual` behavior are unchanged.
  Strudel buffers also get a `<leader>sg` mapping (falling back to `<leader>sG`
  when `<leader>sg` is already mapped globally or in the buffer); it calls the
  same API and does not replace an existing mapping.
- `_spectrum()` now has the same three-layer parity treatment as scope and
  punchcard: a pure `runtime-helper/public/spectrum-frame.mjs` helper mirroring
  the pinned fscope frequency bars, deterministic specs for geometry, option
  bounds and no-ops, a 23-case `make spectrum-parity` wizard, and opt-in
  `make real-spectrum-matrix` / `make real-spectrum-bars` checks. The helper
  respects user `min`/`max` instead of hardcoding `-80..0`, and the silent
  baseline uses the configured colour (white by default). `thickness`, `speed`
  and `smear` are explicitly proven no-ops: the widget renders a fresh
  200×200 snapshot, so it cannot reproduce upstream's scrolling waterfall or
  fscope fade. Measured matrix hashes and the live two-spectrum result are in
  `docs/TEST_PLAN.md`; see `docs/SPECTRUM_PARITY_MANUAL.md`.

### Removed

- [ADR-0041](docs/adr/0041-image-only-inline-visuals.md): removed all ASCII/native text pattern rendering, managed draw/hydra/native visual windows and layouts, `visual_frame`/`visual_geometry` frames, visual snapshots/summaries, and backend fallbacks. Visuals are now only `image.nvim` inline renders of real `@strudel/draw` canvas PNG frames emitted during evaluation of graphics calls (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, `_animate`). If `image.nvim` is unavailable or a render fails, one non-modal notice is shown, zero visuals are drawn, and audio is unaffected. Config is reduced to `visual.enable`, `visual.inline.image_backend`, `visual.image.fps`, and `visual.image.max_frame_bytes`; removed keys are ignored with warnings. `:StrdlVisual` was later repurposed to enable/disable/toggle inline frames, while `:StrdlVisualStop`, `:StrdlVisualSummary`, `:StrdlVisualSnapshot` and `strdl.visual.show/stop/summary/snapshot/visibility` remain retired no-ops that print guidance; `strdl.visual.status()` reports inline image state. The helper keeps its `native` source only as a transport-only event pump. Audio consent, LSP, parser, snippets, export, and session behavior are unchanged.

### Changed

- `runtime.timeout_ms` now defaults to 10000 instead of 2000. Real evaluations with several widget captures exceeded two seconds and produced "request timed out: evaluate" even though the helper completed and rendered; the longer timeout removes the false failure while remaining configurable.
- `_punchcard()` no longer blanks its frame when the source supplies an `id`: the hidden page drops the REPL tag before calling `getPunchcardPainter`, matching the pianoroll path, because captured per-line haps carry no tag. Added the pure `runtime-helper/public/punchcard-options.mjs`, deterministic option and hidden-page contract specs, an operator-run `make punchcard-parity` wizard with a 27-case escalating catalog (`docs/PUNCHCARD_PARITY_MANUAL.md`), and the opt-in `make real-punchcard-matrix` 28-case check. `cycles`/`playhead` are documented no-ops because the pinned painter derives its window from a fixed `[-2, 2]` timeframe. None of these enter `make check`, `make verify`, or CI.
- `_scope()` now draws a live waveform instead of only a flat baseline. The hidden page reads bounded analyser samples by a numeric id assigned per graphics-call occurrence, uses the pinned wrapper defaults (`pos: 0.5`, `scale: 1`) and upstream time-scope geometry, and falls back to a styled baseline when audio is not granted or samples are silent. `web.initStrudel()` does not inject the REPL's widget tags, so without the per-occurrence id every scope reads analyser 1 and stays flat; an explicit `id` in the call is respected. Added the pure `runtime-helper/public/scope-frame.mjs`, deterministic geometry/contract/catalog specs, an operator-run `make scope-parity` wizard with a 23-case escalating catalog (`docs/SCOPE_PARITY_MANUAL.md`), the opt-in `make real-scope-matrix` 13-case hidden-engine check, and `make real-scope-waveform`, which grants session audio consent and verifies that two scopes animate independently. The manual fixture now uses two self-contained chord-based synth scopes with explicit rests, so a flat line is not caused by a sample bank that needs network maps, silence is visible between notes, and the waveform is a complex joined-peak trace rather than a single oscillator shape. None of these enter `make check`, `make verify`, or CI.
- The current-note source decoration now fills the sounding mini-notation token's background with the hap's colour instead of underlining it, matching the highlighted element in the web REPL. Text turns black or white by WCAG relative luminance so bright and dark note colours stay readable; colourless haps use a neutral `StrdlVisualSource` background. Highlight groups remain overridable. Added [ADR-0046](docs/adr/0046-filled-source-highlight.md), which amends the presentation choice in ADR-0045; event filtering, exact ranges, and lifecycle are unchanged.
- `visual.image.fps` now defaults to `12` instead of `6`, doubling the inline frame rate for analyser widgets such as scope and spectrum while keeping the value configurable and session-editable.
- The Strudel sidebar is now enabled by default (`reference.sidebar.enable = true`, authorized in ADR-0043); `:StrdlReference` still opens it explicitly, and `setup()` can disable it. The original off-by-default decision in ADR-0040 is superseded.
- `:StrdlVisual` now enables (`on`), disables (`off`), or toggles (`toggle`/bare) inline image frames instead of being a retired no-op; `:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` remain compatibility no-ops. `visual.enable` defaults to `false`, so `:StrdlEval` is audio-only until inline visuals are enabled; disabling clears active images.
- Opt-in verification was refreshed on 2026-12-10: the real LSP smoke passed against the installed `strudel-lsp-server@1.4.0` (exact three settings keys and `documentSymbol`) and the ABI check passed against the installed `tree-sitter-strudel@2.1.1` parser (ABI 15, both official queries, 14 active captures). No pin or config changed; evidence is in `docs/TEST_PLAN.md`.
- [ADR-0029](docs/adr/0029-upgrade-language-tooling-pins.md): upgraded the compatibility pins to published `strudel-lsp-server@1.4.0` and `tree-sitter-strudel@2.1.1`. The LSP releases are additive, the parser keeps ABI 15 and the same CST, and the shipped `highlights.scm` now matches the official 2.1.1 query (which includes the method-call priority fix). Conservative LSP capability gating, the three-key settings payload, stdio transport, opt-in bootstrap, and no-telemetry behavior are unchanged. On 2026-12-04 an approved opt-in bootstrap refreshed the artifacts to `1.3.0` / `2.1.1` and the real LSP and ABI checks passed; that evidence is point-in-time for those versions. This change installs or vendors nothing, and the opt-in checks have not been re-run against `1.4.0`.
- LSP keymaps now follow conventional Neovim bindings: `K` for hover and `gd` for definition are added as buffer-local, capability-gated mappings. Existing leader mappings remain as aliases; Neovim built-ins (`grr`, `grn`, `gra`, `gO`, `<C-s>`) are unchanged. This is an editor-side change in `strdl.nvim`, not in the language server.

### Fixed

- `_spiral()` options now reach the painted frame. Capturing the full widget
  expression left the REPL's own painter attached, with a baked DOM canvas
  context and `id` tag, so the hidden page emitted a frame that ignored `size`,
  `inset`, colours and the other settings. The hidden page evaluates the plain
  pattern before the `_spiral()` call, attaches its own bounded painter, and
  derives the canvas size from `size`; the REPL tag filter is dropped because
  captured haps are already isolated per widget. A real-matrix probe failed on
  `inset` and `playheadColor` before the fix and all 18 cases pass after it.
- Two failures from the second sidebar manual walk are fixed. `follow_cursor`
  no longer raises `E5101` on `CursorMoved` or at close: all timer handles are
  stopped through a helper that accepts both numeric ids and `vim.defer_fn`'s
  uv timer handle. A click outside the sidebar tab row no longer re-feeds
  `<LeftMouse>` into the buffer-local mapping and recurses; it places the cursor
  directly, and the isolated wizard session enables mouse explicitly. Both
  fixes have failures-first regressions.
- The sidebar console now puts each advisory counter (`eval`, `frame`, `event`)
  on its own line, so the section stays readable at narrow sidebar widths. A
  regression test asserts the separate lines.
- Scrolling the sidebar no longer opens a floating hover on section titles or
  other non-reference rows. The cursor-driven hover now fires only on reference
  method rows; pressing `K` still shows details for tabs, resources, patterns,
  sounds, settings, and toggles. A regression test covers both paths.
- Two notes from the first sidebar manual run are addressed. The word popup now uses a markdown heading and blank-line-separated Params, Aliases, and Examples sections instead of a flat list. Selecting a Resources entry now opens its guide in the code window instead of replacing the sidebar buffer, and guide buffers have `q` / `<Esc>` mappings that close them and return focus to the sidebar. Failures-first regressions cover both: the focused sidebar spec moved from 15 passed / 2 failed to 17 passed / 0 failed. Human re-review of S002 and S004 is still pending.
- Fixes from the fourth `make spectrum-parity` human run (5 pass, 1 fail): the silent spectrum baseline now uses the configured `pos` instead of mid-canvas, so it agrees with the bar reference line when audio starts. The default baseline sits at 0.75, matching the pinned fscope geometry; `pos` now changes the silent PNG hash in the opt-in matrix.
- Fixes from the third `make spectrum-parity` human run (3 pass, 1 fail): the `min`/`max` operator case now uses a `-120..-60` dB window inside the signal range, so it visibly raises bar heights and reveals more bins instead of producing no bars. A deterministic regression test asserts the height change; a live probe measured 22 active bars at 50px versus 3 at 19px for the default window.
- Fixes from the second `make spectrum-parity` human run (21 pass, 2 fail): invalid `scale`, `pos`, `lean`, `min` or `max` now fall back to documented defaults instead of producing zero-height invisible bars, and the dense-signal case uses two explicit chords with rests so its check matches the frequency-snapshot contract instead of a note-event waterfall. Deterministic regression tests cover the fallback geometry; live probes and both opt-in real checks are green.
- Analyser widgets with options now attach their analyser. The pinned REPL widget wrapper takes `(id, options, pattern)`, but the source rewrite injected `id` into an options object left in argument one, so upstream used the object as the analyser id and rendered only a baseline. Options-only `_scope()` and `_spectrum()` calls are now rewritten to `(numericId, options)`; explicit numeric and object ids are honoured. A deterministic regression test asserts the exact rewrites, and both spectrum opt-in real checks were re-run green.
- Fixes from the first `make punchcard-parity` human run (23 pass, 3 fail, 1 skip): `hideNegative` is now applied to punchcard haps by the hidden page, matching the piano-roll wrapper; the fill/stroke parity cases now set explicit bright colours because the pinned painter uses `active`/`inactive` for stroke colour and `stroke` only enables stroking; and the smear case now states that its trails require a running set, which this refresh-only walk does not start. The hidden page also keeps a persistent canvas per widget when `smear` is set (reset on each evaluation), so trails accumulate in live sessions rather than being discarded with each frame. Real captures confirm outlined notes and a filled active note.
- Fixes from the first full `make pianoroll-parity` human run. Images now disappear when their source line scrolls out of view and reappear when it returns, instead of piling up at the top of the buffer. Widget capture truncates the expression at the graphics call for the piano-roll only, so a trailing `.color()` no longer recolours its frame while painter-based widgets such as punchcard still honour it. Reserved-row extmarks now track line insertions above the pattern, so frames follow their source line after edits without a re-evaluation. The option-stress case uses a Strudel-valid quoted colour (upstream rejects commas/parentheses inside quoted object values), the parity session disables soft wrap so long option calls do not put a frame on top of their own continuation, and `:StrdlStart` after `:StrdlQuit` now builds a fresh session instead of reusing a permanently closed provider. The command comment explains the quit/start ordering.
- Native images no longer leak into another tmux window. Kitty placements belong to the outer terminal, so switching tmux windows left frames visible there; on `FocusLost` the renderer now deletes only its own image ids and keeps the frame records, and on `FocusGained` it retransmits them. Renders while suspended are held until focus returns. Requires tmux `focus-events on` (the default here).
- Parity note visuals are now visible and outlined. The case patterns applied `gain(0.02)`, which the painter maps to `globalAlpha` and made every note 2% opaque; because parity cases are refresh-only, the gain was unnecessary and has been removed from all three parity catalogs. A shared test config now fills notes in high-contrast colours with a bright stroke and leaves the active note unfilled (`fillActive: false`), so its outline is visible against filled neighbours after downscaling to terminal cells. Deterministic catalog tests assert both properties, and a real hidden-engine capture was inspected visually.
- Inline image placement now aligns with the pattern text. `placement()` used column one instead of `screenpos().col`, so line numbers and sign columns shifted frames several cells left of their source line (verified in a real tmux TUI: `screenpos().col = 5`, CUP column now 5). Parity case buffers now put the pattern on the first line and the instructions after it, so a short terminal window no longer scrolls the pattern out of view before the first render; all three parity scripts and their deterministic catalog tests cover this. The user re-ran `P002-baseline` and `P010-cycles` and both passed.
- LSP-formatted `.strudel` buffers no longer break graphics calls. The formatter turns a chained call into several physical lines, but the hidden page and the text detector scanned line by line: `note(...)\n  .gain(...)\n  ._pianoroll({ ... })` produced an invalid `stack(...)`, failed evaluation, and lost options such as `vertical`. Added the pure `runtime-helper/public/logical-source.mjs` scanner, made `combinePatternLines`, widget capture, analyser-id assignment, and Lua text detection work on whole logical statements, and added deterministic and real-engine regressions. `make real-pianoroll-matrix` now asserts that a formatter-style multi-line call renders the same PNG as its single-line equivalent.
- Current-note highlighting now works in multi-line buffers and in real sessions. Three causes were fixed: `source_map.setup()` was never called by `setup()`, so no eval anchor was ever recorded; helper `source_range` offsets referred to the generated `stack(...)` program rather than the buffer, so they landed in comments or the wrong columns (now translated by `runtime-helper/public/source-offset-map.mjs`); and `pattern_events` arrive in a fast event where `source_map` buffer lookups are forbidden, so ingestion is deferred to the main loop. Verified end to end with `tests/fixtures/inline/multiple.strudel`: seven extmarks on `c4`, `d3`, `bd`, `hh`, `a4`, `e3`, `d3` at their exact source columns.
- The currently sounding note is now highlighted like the Strudel REPL. A standalone `visual.source_highlight` bridge (on when visuals are enabled, no Editor Engine requirement) underlines and bolds the exact mini-notation token in the note's colour; it filters to active haps, uses the helper's precise per-token source ranges, picks the earliest onset per token, and clears on stop/disconnect. The hidden page also emits active sustained haps and leaves `fillActive` at the pinned painter default so the sounding canvas note is outlined instead of filled. Added [ADR-0045](docs/adr/0045-current-note-source-highlight.md) and deterministic coverage in `tests/visual/source_highlight_spec.lua`; `:StrdlVisual off` clears the decoration.
- `_pianoroll()` now applies the upstream wrapper options that the raw `@strudel/draw` painter skips. `cycles`, `playhead` and `overscan` derive the helper's query window (instead of a fixed four-cycle span), and `hideNegative` drops negative-onset haps before the frame is painted. The `id` tag filter stays deliberately unused because each widget already has its own captured pattern. Added the pure `pianoroll-window.mjs` helper with deterministic unit tests, hidden-page contract assertions, and a `hide-negative` pixel-hash case to the opt-in 41-case matrix.
- `_pianoroll()` settings now reach the captured frame. The hidden page re-invoked painters with only `{ id }`, so every settings case produced the same PNG; per-widget capture now keeps the options object and forwards it to the raw draw painter, with a 41-case opt-in matrix asserting visible settings change the frame. The painter's `id` tag filter is deliberately not forwarded because captured haps carry no matching tag. Option parsing also handles quoted commas and parentheses, and no longer truncates a call body at a `)` inside a quoted color. Off-screen widget frames stay tracked and place on scroll instead of emitting a failure notice.
- Native inline visuals now render inside tmux. Neovim's `vim.ui.img` sends bare Kitty APC sequences, which tmux consumes even with `allow-passthrough on`; the renderer now wraps its own `set`/`del` UI sends in tmux DCS passthrough. Cursor-anchored placements are also shifted by `#{pane_left}`/`#{pane_top}`, so images appear inside the Neovim pane instead of at the terminal's top-left, and a failed pane query keeps the last known offset instead of snapping to column one. A top `pane-border-status` title row is also added so frames sit below their source line rather than on top of it. The wrapper stays installed for the session so `vim.ui.img`'s own `VimLeavePre` delete-all is forwarded too; earlier sessions could leave unwrapped ghosts in the outer terminal.
- Animated widgets now actually update their pixels. `vim.ui.img.set(id, opts)` only repositions an existing image and never transmits new bytes, so changed frames were silently showing the first frame forever; the renderer now transmits changed PNG bytes as a new image and deletes the previous one, while unchanged frames only reposition. Multiple graphics calls in one buffer now reserve virtual rows below their own source line, so a later source line is pushed down instead of being covered by the previous image; extmarks are released when an image is cleared. New corpus fixtures cover two piano-rolls, two calls on one line, mixed widget heights, and blank/comment spacing. The opt-in `make real-native-img` check validates the wrapped bytes. Outside tmux the native API is unchanged; direct Ghostty/Kitty sessions never take this path.
- Scope and spectrum widgets now emit a flat baseline frame without audio consent or when their analyser is silent, so a stale buffer cannot keep drawing a waveform after the set stops. Each occurrence gets a stable analyser id in both the playing and captured patterns, and the upstream painter receives it as an options object, so each widget reads its own line rather than sharing analyser 1.
- Every pianoroll visual now highlights the note playing at the current cycle. Captured haps are shifted into the current cycle and the painter receives the cycle position, replacing the fixed four-cycle window that left the active note off-canvas except by coincidence.
- Editing a pattern and re-evaluating now refreshes the same inline image in place. Reusing a stable image.nvim id keeps the backend object and its reserved rows, and a new frame sequence invalidates only the backend transmit cache instead of clearing the placement, so pixels update without the delete/display gap that caused flicker; the previous recreate path could leave an old pianoroll frame after notes were removed.
- Multi-widget `.strudel` buffers no longer show the same mixed frame under every graphics line when evaluation is refresh-only: the hidden page now captures each graphics line's own pattern regardless of `autostart`, and uses the pattern returned by `repl.evaluate`. This also keeps each frame's canvas height tied to its own notes instead of the stacked buffer. Repeated calls to the same widget now route each frame only to its matching occurrence anchor instead of repainting every anchor of that type. The opt-in real inline check asserts per-line and per-occurrence widget keys.
- `:StrdlVisual on` now enables the runtime image and source-range bridges that `visual.enable = false` left disabled at startup. Previously `:StrdlVisual on` after `:StrdlStart` only installed autocmds, so no `visual_image` events were subscribed and no inline frames rendered; disabling now shuts both bridges down and clears images.
- Inline canvas frames no longer cover the Strudel line that calls `_pianoroll()` or `_punchcard()`: `image.nvim` placements now use `render_offset_top = 1`, shifting the frame below its source row while reserving the matching virtual row.
- The sidebar tab row no longer raises `attempt to perform arithmetic on field 'col'` when `getmousepos()` returns no position fields, and every row now has an immediate LSP-style markdown hover on cursor movement or `K`, placed beside the left edge of the sidebar instead of on top of it: reference methods show their description, params, aliases, and examples, while patterns, sounds, resources, toggles, and tabs show their own details. The hover title omits the `strdl reference:` prefix and is bold/colored with the `StrdlHoverTitle` highlight. Reference rows now show method names only; descriptions appear in the hover. The sidebar is a normal right-hand vertical split, resizable with `:vertical resize`, `<C-w>>`/`<C-w><`, mouse drags, and `+`/`-`.
- `:StrdlReference` no longer fails with `attempt to index field 'sidebar'`: the public `strdl.sidebar` namespace is exported and the command delegates through it, matching the rest of the command/API surface.
- The Strudel sidebar now follows the image-only visual contract: its Resources entry opens current inline-visual guidance instead of the retired `:StrdlVisual*` command, the image-backend guide no longer claims a native-text default or recommends Kitty/Sixel/ueberzugpp/tmux placeholders, and the Live set section shows up to three recent evaluations. No default mapping was added; the later default-on decision is recorded separately above.
- LSP diagnostics now resolve the client namespace safely on Neovim 0.13: namespace lookup is guarded and falls back to the registered `nvim.lsp.*` / `vim.lsp.*` name, so a failed `vim.lsp.diagnostic` load cannot break attach or leave later requires poisoned. The deterministic fake LSP client now includes the fields Neovim 0.13 touches while loading that module.
- `:StrdlBootstrap` / `make bootstrap` now detects a stale installed LSP by reading its package version and reinstalls the pinned build; previously any existing executable was reported ready even when it was 1.3.0 versus the 1.4.0 pin.
- Hidden Chromium is no longer launched with Playwright's default `--mute-audio` flag. Audio still requires an explicit per-session grant via `:StrdlEnableAudio` / `strdl.grant_autoplay()`, but once granted the Web Audio output is no longer silenced at the browser level. Restart an already-running session so the helper relaunches Chromium with the corrected launch options.
- Dev launchers (`make dev-nvim`, `make dev-session`, `make visual-session`) now validate browser candidates with `--version` before setting `CHROMIUM_PATH`, so a broken `chromium` wrapper or a missing inherited env var no longer leaves the runtime in `browser_unavailable` / `state: error`.
- The hidden engine now reports Strudel evaluation failures back to the client instead of returning `ok: true` with a silent no-op; full sample support is provided by network sample maps while synth sounds still work offline. Multi-line buffers now stack their standalone expression lines, so every pattern line plays instead of only the last one.
- Inline visuals now use Neovim 0.13's built-in `vim.ui.img` instead of `image.nvim`; [ADR-0044](docs/adr/0044-native-image-backend.md) supersedes the renderer choice in ADR-0041. `image.nvim` code, config values, docs, tests, and the local dotfiles fork were removed. Neovim 0.11/0.12 keep audio and editing with one notice and no visuals. The renderer uses PNG bytes, screen-row placement with refresh on scroll/resize/window changes, and per-widget image ids. The earlier stabilization work (fps 6, `fillActive: true`, per-line patterns, per-widget keys, note-scaled canvas height) is retained.

### Added

- Added the opt-in `make pianoroll-parity` progressive human test walk: 27 cases in six tiers (baseline, single options, combinations, multiple widgets, edit/lifecycle, and a final stress tier), driven by `scripts/pianoroll-parity.mjs` and documented in `docs/PIANOROLL_PARITY_MANUAL.md`. It opens each case in the controlled visual session, records pass/fail/skip/note verdicts in a gitignored local JSONL log, and supports `--only`, `--tier`, `--stress`, `--resume`, and `--no-launch`. `tests/helper/pianoroll-parity.test.mjs` gates the catalog, ordering, filtering, case buffers, and deterministic listing without a terminal or browser. The visual checks themselves are executed by the user, never by `make verify` or CI.
- Added two buffer-local quick-start mappings in Strudel buffers: `<leader>ss` starts the runtime and grants audio consent in sequence, and `<leader>sl` additionally enables inline visuals. Both wait for the runtime to reach ready before requesting consent, and the keypress itself is the explicit gesture; `<leader>sE` and save-triggered eval remain the evaluation paths. The mappings are installed on Strudel `FileType`, so they work even when the language server does not attach; LSP attach only adds the capability-gated mappings. Enabling visuals from the chained consent callback is deferred to Neovim's main loop, because helper control callbacks are fast events where autocmd APIs are forbidden.
- Added a curated `tests/fixtures/inline/widgets/` corpus: one case per graphics method, simple two- and three-widget combinations, and stress cases with five, seven, and repeated widgets. Deterministic specs assert method coverage, combination descriptors, and per-occurrence source rows; the files are also available for manual checks with `make dev-nvim <file>` or `make visual-session`.
- Save-triggered evaluation is on by default (`runtime.eval.on_save = true`; `:StrdlToggleSaveEval` disables it). Saving a Strudel buffer evaluates the whole buffer with manual eval semantics, so consented playback updates on save while typed auto-eval remains refresh-only. Added `strdl.set_save_eval/toggle_save_eval/save_eval_enabled` and tests for the gate, non-Strudel buffers, and command delegation.
- [ADR-0043](docs/adr/0043-tabbed-native-sidebar.md): the Strudel sidebar, now enabled by default, has a clickable five-tab row for `patterns`, `sounds`, `reference`, `console`, and `settings`. Patterns lists trusted local `.strudel`/`.strdl` files without evaluating them; sounds lists local samples, offline synths, and display-only network sample maps registered by the hidden page (never fetched by the sidebar); console aggregates status, logs, counters, and event schemas; settings exposes a validated, allowlisted, session-only `config.set(path, value)` writer: boolean rows toggle, other rows prompt, width and `visual.enable` apply immediately, and nothing writes config. Switching works with `1`–`5`, `<Tab>`, `<CR>`, or a mouse click on a tab. `:StrdlSidebar` is the sidebar command: bare toggles it, `<section>` switches tabs, and `<word>` shows a compact bottom-right reference popup. `:StrdlReference [filter]` is now the offline reference picker (Telescope or `vim.ui.select`) with a method-detail preview and a `<C-i>` mapping that inserts the selected method's first example. Hovering a reference row and pressing `<CR>` no longer opens a redundant detail window; the hover closes with the sidebar and when a pattern is opened. No new dependency, network call, config persistence, or default mapping was added.

The following are earlier additions recorded for history. Visual-specific
items are superseded by the image-only removal at the top of this section.

- Full Strudel sample support: the hidden engine registers upstream sample maps over the network and evaluates patterns through the `@strudel/web` playback instance, so `s("bd sd")` loads samples and renders real audio. Sample files are fetched on demand; none are vendored or packaged, and no composition data is sent externally. See [ADR-0031](docs/adr/0031-network-sample-maps.md); this supersedes the synth-only direction in ADR-0030.
- Inline visual layout: `:StrdlVisual native inline` renders native pattern text as extmark virtual lines below the evaluated code line, with `visual.inline.max_lines` and `visual.inline.show_header` configuration. It is a code-derived native approximation, not pixel or full web-REPL parity (ADR-0033); it never mutates the source buffer or opens a window, and rejects PNG sources that cannot render in virtual lines. The widget is derived from the evaluated mini-notation on `StrdlEvalPost`, with live `pattern_events` replacing it when available.
- Animated inline graphics parity for Strudel's six REPL widget methods: ABI 15 parser detection with a text fallback, a bounded event/analyser contract under `strdl/1`, a playhead and active-step renderer for `_pianoroll`/`_punchcard`, pitch-class and spiral views, analyser text views for `_scope`/`_spectrum`, labels and colour mapping, and per-event source-range highlighting. `editor.runtime_visual` is on by default; `reduce_motion` freezes sweeps. See ADR-0033, ADR-0034, and `docs/INLINE_ANIMATION_PLAN.md`. No new dependency or image backend was added.
- Inline look parity with the pinned Strudel REPL: helper-derived cycle/phase, a four-cycle keyboard-style `_pianoroll` / `_punchcard` grid, C2 pitch-wheel and time-derived spiral views, analyser-driven `_scope` / `_spectrum`, and expression-end widget placement with an outline-style source highlight. Under ADR-0035 the hidden page calls the pinned Strudel painters through a bounded fake 2D context and emits an additive `visual_geometry` event; no pixels, visible browser, image backend, or new dependency is introduced, and the local renderer remains the fallback. See `docs/INLINE_LOOK_PARITY_PLAN.md`; pixel fidelity and canvas antialiasing remain non-goals.
- Inline draw images now actually render. Helper stdout callbacks are fast events where `nvim_buf_is_valid` is forbidden; the runtime visual handler now defers those events to Neovim's main loop, so `image.nvim` is called instead of silently failing with E5560 and leaving only ASCII frames. A regression test covers the deferred path.
- A manual `:StrdlEval` without an audio grant now falls back to refresh-only instead of failing outright, so inline pattern events, motion, and `@strudel/draw` canvas frames work without `:StrdlEnableAudio`. Audio still requires explicit per-session consent; see the ADR-0012 amendment.
- Draw canvas frames are now the default inline visual when `image.nvim` is available (`visual.inline.image_backend = 'image.nvim'`); native ASCII text is used only as a fallback. A rendered pixel frame suppresses the quantized text for that widget, so images and ASCII no longer overlay. No float window is used by evaluation-driven visuals; managed draw windows remain explicit via `:StrdlVisual draw <layout>`. See the ADR-0036 amendment.
- [ADR-0040](docs/adr/0040-strudel-resource-sidebar.md): opt-in native right-hand Strudel resource sidebar via `:StrdlReference [word]`, with Current, Reference, Resources, and Live set sections. It reads the offline reference data directly, needs no third-party plugin, never takes focus when opened, and copies examples to scratch buffers without evaluating them. Optional `follow_cursor` is off by default.
- [ADR-0039](docs/adr/0039-offline-strudel-reference-data.md): opt-in offline Strudel function reference for editor hover. `@strudel/reference@1.2.2` is vendored with its AGPL license, a filtered 451-entry dataset is generated by `make reference-refresh`, and `editor.providers.reference = true` appends bounded context to `strdl.editor.hover()` without replacing LSP hover, contacting the network, or adding a required dependency. No `strdl/1` change.
- Real-canvas inline frames for draw-backed widgets, under [ADR-0038](docs/adr/0038-real-canvas-inline-frames.md): the hidden page calls pinned painters on a real offscreen 2D canvas and emits the additive `visual_image` event with a local PNG path plus `width`, `height`, and `source = 'canvas'`. `image.nvim` is the only opt-in backend; native text stays the default and the fallback, `reduce_motion`/`no_color` suppress pixels, and no pixel bytes enter `strdl/1`. A new plugin-specific `_animate` inline widget drives upstream `Pattern.animate` from the helper frame clock with a bounded native fallback. No new dependency or visible browser. See `docs/REAL_CANVAS_INLINE_PLAN.md`.
- Developer workflow: `make dev-session` opens an isolated interactive Neovim session with a local Hydra/draw demo, and `make install-runtime` is the opt-in install for helper dependencies and vendored Strudel/Hydra assets. Neither runs during `setup()` or the required gate.
- Developer workflow: `make sidebar-manual` (`scripts/sidebar-manual.mjs`) walks the seventeen-case R-73 sidebar UX checklist, opening each case with `scripts/sidebar-session.sh` and logging human pass/fail/skip/note responses locally. It is opt-in and never part of the required gate.
- Developer workflow: `make dev-nvim` (`scripts/nvim-dev.sh`) launches Neovim with the user's own config while forcing this checkout's `strdl.nvim` over a published copy; plugin managers still call `setup()` with their configured options. `NVIM_ARGS` forwards extra Neovim arguments, and no config or data file is changed.
- Dedicated `ux` and `session` test layers: `tests/ux/` covers the tutorial, dashboard, text objects, statusline tokens, and history presentation, while `tests/session/` covers opt-in persistence, named-session isolation, and `VimLeavePre` cleanup with a stubbed data directory. `tests/run.sh` now runs both layers in the required gate; the full deterministic suite passes 251 checks across 36 specs.
- P1/P2 scope expansion for `v1.0.0`: documented statusline tokens (R-10), fresh-install health hints and quick start (R-07), lazy/packer recipes and migration policy (R-08), `make helper-refresh` (R-09), real-I/O/cleanup/consent decisions (R-12–R-14), and ADR-0027/ADR-0028 for language-tooling and visual/export evolution (R-15–R-23). A fresh advisory perf run is recorded in `docs/TEST_PLAN.md`; deferred non-goals R-24–R-33 remain out of scope.
- Phase 4 (v1.0.0 gate): opt-in advisory Windows CI job added; required Linux/macOS Node 24 matrix unchanged. Node 26 and nightly remain advisory with a documented rationale in `docs/RELEASE.md` (R-04).
- Phase 3 (v1.0.0 gate): ADR-0025 completes the license/provenance audit (atlas excluded until licensed), and ADR-0026 records privacy/security boundaries. `docs/RELEASE.md` adds dependency install/update/rollback guidance; health reports version mismatches with recovery steps (R-03, R-35, R-36).
- Phase 2 (v1.0.0 gate): `tests/run.sh` isolates `XDG_CONFIG_HOME`/`XDG_DATA_HOME` and uses `-i NONE` (R-06). A real `make bootstrap` installed the pinned LSP/parser under `stdpath('data')/strdl`; opt-in real LSP and ABI checks then passed against the installed `1.2.1`/`2.1.0` artifacts (R-02, R-01), with evidence in `docs/TEST_PLAN.md`.
- Phase 1 (v1.0.0 gate): ADR-0024 defines stable, opt-in-stable, and experimental API tiers with deprecation rules. `docs/RELEASE.md` adds a tested-vs-advisory compatibility matrix, a `v0.1.0` → `v1.0.0` upgrade guide, and a release artifact checklist. Health now reports editor conflicts without auto-fixing (R-37); docs consistency is guarded by `tests/unit/release_spec.lua` (R-05).
- [`docs/ROADMAP.md`](docs/ROADMAP.md) now owns all future improvements, deferred items, and production-readiness exit criteria. [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) is the completed WP0–WP13 record; `SPEC.md` and `AGENTS.md` point to the roadmap instead of duplicating it. Stale "tutorial stub"/"WP12 pending" wording in current-state docs was corrected.
- [ADR-0023](docs/adr/0023-opt-in-tooling-bootstrap.md): opt-in `:StrdlBootstrap` / `strdl.bootstrap()` and `make bootstrap`. With confirmation, they install the pinned LSP into `stdpath('data')/strdl/npm` and build the pinned parser; a bootstrapped server is then found automatically. No install happens in `setup()`, nothing is bundled, and deterministic specs use injected runners.
- Portable dev workflow: `make dev-config` (`scripts/local-dev.sh`) generates a standalone init file using published npm packages and pins read from `config.lua`; no sibling checkout, install, build, or vendoring is required. `docs/LOCAL_DEVELOPMENT.md` documents the fresh-machine steps and optional manual checkout overrides. `tests/unit/dev_config_spec.lua` guards against local paths returning.
- [ADR-0022](docs/adr/0022-upgrade-package-pins.md): upgraded compatibility pins to published `strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`, kept conservative LSP capability gating, and synced `highlights.scm` to the official 2.1.0 captures with the local method-call priority tweak. `strudel-formatter@0.1.0` and `strudel-atlas@0.1.0` are documented as related versions only.
- WP11: local-only WAV, PNG, and redacted JSONL event-log export behind explicit `runtime.io.export` gates, with client/helper path containment and WAV audio reinitialization.
- WP11: opt-in OSC/WebMIDI configuration, validated `runtime.audio` knobs gated on the handshake-reported `@strudel/web` version, public `strdl.export_*` / `strdl.configure_*` APIs, and thin `:StrdlExport*` / `:StrdlConfigure*` commands. All external I/O is off by default.
- WP10: data-only `.strdl/config.json` discovery with explicit `setup()` > project > defaults precedence, non-fatal rejection of unsupported versions and executable/unknown keys, and structured `StrdlLog` reasons.
- WP10: deterministic snippet entries with stable `snippet:` ids, `// @strdl` metadata (`-- @strdl` compatibility alias), session-scoped external-path trust via `strdl.workspace.accept_external(path)`, and bounded versioned recents/favorites under `stdpath('data')` with `workspace.store_state = false` as the opt-out.
- WP10: local sample browsing with stable `sample:` ids through `strdl.samples('local:', opts)`, `strdl.samples_available(opts)`, `:StrdlSamples [filter]`, and the `strdl` Telescope `samples` export, sharing the snippet picker/fallback with no remote fetch or auto-evaluation.
- WP9: vendored `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` locally with their AGPL licenses, mapped the hidden page to local assets, exposed `initHydra`/`clearHydra`/`H` with a same-origin `src`, and tagged the Hydra canvas for source-aware capture. See [ADR-0021](docs/adr/0021-hydra-local-assets.md).
- WP9: added `make real-engine-hydra` and `tests/unit/hydra_spec.lua`; the opt-in real check captured a 160x90 Hydra PNG frame from the hidden local engine with no network fetch.

### Fixed

- Native inline visuals now receive live `pattern_events`: the bundled page stores the pattern returned by the REPL on evaluation, and the helper queries it on each capture tick. The inline widget updates its cycle header over time and anchors below the last line of the evaluated range.
- Autoplay consent now calls `initAudio()` in the hidden engine, so Web Audio is initialized when `:StrdlEnableAudio` is granted. Actual audible output still requires a working system audio device.
- Runtime events and eval UI cleanup emitted from the helper's stdout callback are deferred when Neovim is in a fast event context, avoiding `E5560` during `start()` and `:StrdlEval`.
- `:StrdlEnableAudio` now reports runtime-not-ready and other errors instead of silently discarding them; the controlled dev session exports `CHROMIUM_PATH` for a system browser and starts the hidden runtime automatically.
- Health reporting resolves the configured `lsp.cmd` executable and reads the server version from package metadata instead of invoking `--version`, which the published server does not implement and which could start a stdio session that never exits.
- WP10: accepted directories now authorize descendant files, `deny` mode refuses explicit acceptance, and symlinks resolve before trust comparison.

## [0.1.0] - 2026-11-30

### Added

- WP0/WP1: documentation baseline, `.strudel`/`.strdl` filetype support,
  ABI 15 Tree-sitter query registration, config validation/migration, health
  checks, and `:StrdlInfo`.
- WP2: published-v1 `strudel-lsp-server@1.0.0` stdio lifecycle through built-in
  `vim.lsp`, exact settings forwarding, capability-gated editing UX, diagnostics
  controls, and `:StrdlRestartLsp`.
- WP3: versioned `strdl/1` helper protocol, provider state machine, explicit
  autoplay consent, latest-wins eval coalescing, bounded reconnect/backoff,
  reason-bearing status/log events, full handshake in health, and helper-side
  reattach after disconnect.
- WP4: deterministic visual protocol and frame validation, bounded Lua stream
  state/backends/native renderer, source-tagged visual windows, and thin visual
  commands.
- WP4: the opt-in real-engine smoke now asserts a real `draw`/`pianoroll` PNG
  frame and its versioned `visual_frame` transport metadata.
- WP5: the opt-in `make real-engine-controls` verification for real no-autostart
  evaluation, stop cancellation, and the panic control sequence outside required
  gates.
- WP5: canonical Lua API and command wrappers, whole-buffer default eval,
  explicit fragment composition, bounded history, refresh-only auto-eval with
  cancellation, eval marks, logs, and versioned `User` autocommands.
- WP6: snippet discovery with metadata, optional Telescope extension,
  action-identical `vim.ui.select` fallback, syntax-highlighted previews, and
  no auto-eval-on-pick.
- WP7: named deterministic test layers, first-release CI workflow, opt-in real
  LSP/Telescope/ABI/engine scripts, this changelog, and the release checklist in
  `docs/RELEASE.md`.
- WP8: advisory eval/frame/event/control counters, bounded helper-event
  backpressure, strict control priority with helper-side cancellation,
  structured/redacted logs, versioned event/status schemas, a measured
  `:StrdlPerf`, a local JSON `health_report()`, the `make perf-advisory`
  timing tool, helper event-dispatch counters, and the opt-in
  `make real-engine-perf` verification outside required gates.
- WP9: six canonical draw views, focus-window projection with prior-window
  restore, helper-side `visual.snapshot` with buffered-frame fallback,
  validated `visual.accessible` settings, accessible native/backend output, and
  structured event summaries. Hydra asset vendoring remained gated on
  licensing/version approval at v0.1.0 and was completed under Unreleased.

### Fixed

- WP3: an unavailable hidden engine now fails `connect` with an actionable
  `engine_unavailable` error instead of reporting a false `ready` state.
- WP3: structured `strudel.log` DOM events are bridged to versioned `StrdlLog`
  envelopes, with the page binding installed before navigation.
- WP3: handshake resolves the configured/discovered Chromium version at hello
  time; unresolved package or Chromium versions produce an explicit health
  warning, and `:checkhealth` prints capability values.
- WP3: the hidden helper page is served from a loopback HTTP server so locally
  vendored ESM bundles load without a network request or `file://` CORS failure,
  and evaluation now sets mirror code before calling Strudel's evaluator.
- WP5: the opt-in real control check now waits for a new `evaluating` status and
  delayed engine entry before sending `stop`, so it verifies post-start
  cancellation instead of a pre-start queued cancel.
- WP6: the opt-in ABI check supports both the Neovim 0.11 ABI function API and
  the 0.12 numeric field, and now asserts active highlighting instead of
  skipping on current Neovim.
- WP7: the opt-in real LSP smoke now blocks for server attach and response using
  the registered client name instead of exiting before async events, with a
  deterministic regression guard.
- WP7: client capabilities now explicitly assert every v1 exclusion when older
  Neovim baselines omit unsupported keys, with a regression guard for the 0.11
  matrix.

### Verified

- WP3: `STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh` passed
  against local Chromium with pinned `@strudel/web@1.3.0`,
  `@strudel/repl@1.3.0`, and `@strudel/draw@1.2.6`; handshake, connect,
  evaluate, and quit completed with no `eval_error`.
- WP4: the same smoke captured a valid PNG `visual_frame` for `draw`/`pianoroll`
  from bundled local assets, with matching dimensions and byte count, then
  stopped the stream cleanly.
- WP5: `NO_COLOR=1 make real-engine-controls` verified a real no-autostart
  evaluation, client-visible stop cancellation with `control_cancelled`, and the
  `mute`/`stop`/`hush` panic sequence against hidden Chromium; no `eval_error`
  was emitted and the result is in `docs/TEST_PLAN.md`.
- WP5: `NO_COLOR=1 make perf-advisory` recorded advisory eval latency and
  observed frame throughput fps on local fakes; the table is in
  `docs/TEST_PLAN.md`.
- WP8: `NO_COLOR=1 make perf-advisory` completed on local fake LSP/engine/frame
  sources with no budget overruns, no missed timer ticks, and no telemetry; the
  median/p95 table is in `docs/TEST_PLAN.md`.
- WP8: `NO_COLOR=1 make real-engine-perf` verified 140 real hidden-engine draw
  frames, three heavier no-autostart evaluations, and helper event samples
  capped at 128; the result is in `docs/TEST_PLAN.md`.
- WP6: opt-in real Telescope verification registered the `strdl` extension with
  all three shared actions; the then-current `tree-sitter-strudel@2.0.2` parser
  produced 14 active `highlights.scm` captures under ABI 15. The pins then were
  `2.1.0` (parser) and `1.2.1` (server) per ADR-0022; ADR-0029 records the
  current pins.
- WP7: `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh` passed against
  isolated published `strudel-lsp-server@1.0.0`; an advisory run with `1.1.0`
  also passed. Those are historical verification pins; the pin at that time
  was `1.2.1` (see ADR-0029 for the current pin).
- WP7: required GitHub Actions run 46315070324 passed all four Linux/macOS,
  Neovim 0.11/stable, Node 24 jobs at candidate commit `670e07a`; advisory
  jobs were skipped and no tag or release was published.
- WP8: required GitHub Actions run 46315665788 passed the same four jobs at
  code commit `1c44c25`; run 46380252373 passed them at release commit
  `e330338`, after which `v0.1.0` was tagged and published.

### Known limitations

- WP4 is DONE; real Hydra capture remained gated on licensing/version approval
  at v0.1.0, while the WP9 six-view/focus/snapshot/accessibility core was
  implemented. The gate was cleared later under Unreleased.
- WP5 is DONE; the full tutorial/dashboard/glossary/troubleshooting UX is WP12
  work and is not claimed here. WP6 is DONE; snippet trust/recents/favorites and
  sample browsing are implemented in the WP10 increment under Unreleased.
- WP7 is DONE: required CI passed all four platform/version jobs in run
  46315070324 at candidate commit `670e07a`; the v0.1.0 tag and GitHub release
  were published later.
- WP8 is DONE: required CI run 46380252373 passed at release commit `e330338`,
  and tag `v0.1.0` plus the GitHub release are published; local synthetic timing
  and opt-in real hidden-engine verification are recorded in `docs/TEST_PLAN.md`.
  WP9–WP13 are post-first-release work and are not claimed here.
