# Commands: reference and necessity assessment

> Status: derived reference, not a specification. This document narrows the
> command surface into one place and explains what each command is for and
> whether it is needed. It does not change behavior.

## 1. Scope and sources of truth

- **Implemented surface:** 40 `:Strdl*` user commands, all defined in
  [`lua/strdl/commands.lua`](../lua/strdl/commands.lua). A local headless
  enumeration matched the 40 definitions exactly.
- **Canonical command contract:**
  [`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5 (command registry and eval
  policy) and the API mapping table in that section.
- **In-editor reference:** [`doc/strdl.txt`](../doc/strdl.txt)
  `*strdl-commands*`.
- **Guided usage:** [`docs/USER_MANUAL.md`](USER_MANUAL.md) and
  [`README.md`](../README.md).
- **Not counted here:** `:Telescope strdl snippets` / `:Telescope strdl samples`
  are extension entries of an optional third-party plugin, not plugin-owned
  commands.

Every command is a thin wrapper over the public Lua API in
[`lua/strdl/api.lua`](../lua/strdl/api.lua). Definitions are guarded, so a
pre-existing user command is never overwritten. Keymaps call the API directly
([`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua)); their buffer-local
mappings own their keys in a Strudel buffer and override conflicting mappings
there. Commands are
the **ex-command/discoverability surface**, not where behavior lives.

## 2. Narrowed-down view

For most sessions only a handful matter:

| When | Commands |
| --- | --- |
| First set, minimum | `:StrdlStart` → `:StrdlEnableAudio` → `:StrdlEval` → `:StrdlStop` / `:StrdlPanic` → `:StrdlQuit`; `:StrdlGo` bundles the first three with visuals on |
| Normal live editing | `:StrdlEval [scope]`, `:StrdlTempo`, `:StrdlMute`, `:StrdlToggleAutoEval`, `:StrdlVisual on\|off\|toggle` |
| Looking at state | `:StrdlInfo`, `:StrdlPerf`, `:StrdlHistory`, `:StrdlLogs`, `:StrdlHealth` |
| Opt-in / advanced (never implicit) | `:StrdlEnableAudio`, `:StrdlExport*`, `:StrdlConfigure*`, `:StrdlBootstrap`, `:StrdlRestartLsp`, `:StrdlDiagnostics` |

## 3. Role of each implemented command

Assessment scale: **Core** = the plugin cannot do its job without it;
**Contract** = an explicit documented contract (consent, opt-in I/O, lifecycle,
accessibility, observability) relies on it; **Convenience** = duplicates an API
or keymap path but is useful as an ex command; **Alias** = duplicates another
surface exactly.

### 3.1 Orientation and onboarding

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:Strdl` | Open the dashboard buffer with session state and a list of common actions. | `overview()` → `dashboard()` | Convenience |
| `:StrdlInfo` | Persistent read-only `strdl://info` scratch buffer with buffer, parser, LSP, runtime, visual, auto-eval, and mute state; the sidebar's Info and health row shows the same report in a float. | `show_info()` → `info()` | Convenience |
| `:StrdlGo` | One-command first set: enable visuals, start the runtime, grant per-session audio, then evaluate the buffer; stages are chained and a failure stops the chain. Mapped to `<leader>sg`, which owns the key in a Strudel buffer. | `go()` | Convenience |
| `:StrdlTutorial` | Open the offline command and shortcut cheatsheet: every `:Strdl` command, the default `<leader>s*` mappings and opt-in text objects. Sidebar keys are not duplicated; `?` points to the sidebar's own key list. The sidebar's Tutorial row shows the same cheatsheet in a float. | `tutorial()` | Contract |

### 3.2 Evaluation

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`/`buffer`/`node`/`line`/`selection`/`mini` in an explicit buffer; no argument means whole `buffer`. Never mutates the buffer. | `eval({ scope, bufnr, mini })` | Core |
| `:StrdlToggleAutoEval` | Toggle debounced auto-eval. `refresh_only` (default) may refresh output but never starts a set. | `toggle_auto_eval()` | Contract |
| `:StrdlHistory` | Open the bounded evaluation history (200 entries; code hidden unless `debug.include_code`). | `history({})` + `ui.show_history()` | Contract |

### 3.3 Session lifecycle

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlStart` | Create/ensure the session and start the owned helper + hidden Chromium to `ready`, **without audio**. | `start()` | Core |
| `:StrdlQuit` | Cancel auto-eval, stop/close/kill processes owned by the session, clear inline images and UI. | `quit()` | Core |
| `:StrdlConnect` | Attach the transport to a session, launching and owning a helper if none runs. | `connect()` | Core |
| `:StrdlDisconnect` | Detach the transport, cancel auto-eval and clear inline images, but **keep the helper alive** for the next connect. | `disconnect()` | Core |

### 3.4 Playback control and consent

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlStop` | Stop the scheduler and cancel pending/auto eval; queued work is not started. | `stop()` | Core |
| `:StrdlPause` | Pause while preserving phase where the runtime supports it. | `pause()` | Contract |
| `:StrdlHush` | Clear named patterns and transforms. | `hush()` | Contract |
| `:StrdlPanic` | Cancel auto-eval, then mute + stop + hush as one highest-priority barrier. | `panic()` | Core |
| `:StrdlTempo {bpm}` | Set tempo in BPM; validates a positive number. `<leader>st` only prefills this command. | `tempo(bpm)` | Contract |
| `:StrdlMute` | Toggle session mute. | `mute(nil)` | Core |
| `:StrdlEnableAudio` | Grant per-session autoplay consent. Deliberately has **no default keymap**; without it no gesture is simulated. | `grant_autoplay()` | Core |

### 3.5 Visual output

Visuals are image-only inline per ADR-0044 (superseding ADR-0041's renderer
choice): `vim.ui.img` renders real
`@strudel/draw` canvas PNG frames emitted during evaluation of code with
graphics calls. ADR-0060 adds one opt-in exception: a whole-window Hydra
background behind text. There are no windows, layouts, text renderers, or
fallbacks. Inline visuals are off by default, so evaluation is audio-only
until `:StrdlVisual on`; the stop/summary/snapshot commands remain no-ops.

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlVisual [on\|off\|toggle]` | Enable, disable, or toggle inline image frames; disabling clears images. | `set_visual(bool)` / `toggle_visual()` | Core |
| `:StrdlVisual hydra [background]` | Select opt-in Hydra inline or whole-window background presentation. | `set_visual_source(opts)` | Core; ADR-0060 |
| `:StrdlVisualStop [source]` | Retired no-op; no streams or windows to stop. | `visual.stop(opts)` | Compatibility |
| `:StrdlVisualSummary` | Retired no-op; returns/prints guidance, not an event summary. | `visual.summary({})` | Compatibility |
| `:StrdlVisualSnapshot [path]` | Retired no-op; writes no PNG. Use `:StrdlExportPng` under an explicit export gate. | `visual.snapshot(opts)` | Compatibility |

### 3.6 Export and external I/O

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlExportWav [path] [key=value ...]` | Render the active pattern to WAV under `runtime.io.export.dir`, gated by `runtime.io.export.wav`. Optional bounded `cps`, `begin`, `end` and `sample_rate` knobs; reinitialize audio afterwards. | `export_wav({ path, cps?, begin?, end?, sample_rate? })` | Contract |
| `:StrdlExportPng [path]` | Helper-side PNG of a draw/hydra source into the export dir, gated by `runtime.io.export.png`. | `export_png({ path })` | Contract |
| `:StrdlExportEvents [path]` | Write bounded, redacted structured events as JSONL, gated by `runtime.io.export.events`. | `export_events({ path })` | Contract |
| `:StrdlConfigureOsc on\|off [host] [port]` | Opt in/out of local OSC output. Off by default; no socket opens until enabled. | `configure_osc(opts)` | Core |
| `:StrdlConfigureMidi on\|off` | Opt in/out of WebMIDI access. Off by default; no access is requested until enabled. | `configure_midi(opts)` | Core |

### 3.7 Editor and LSP integration

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlMetadata` | Insert or update the bounded `// @strdl title\|tags\|description` header in the current Strudel buffer in one undo step. Prompts with existing values as defaults; cancel changes nothing; unsafe or non-Strudel buffers are refused. Never evaluates (R-102). | `metadata()` | Convenience |
| `:StrdlScaffold` | Insert a fixed `intro` / `verse` / `chorus` / `outro` scaffold plus one `arrange` timeline at the cursor in one undo step. No prompt, evaluation or session start; the template is edited by hand (R-103). | `scaffold()` | Convenience |
| `:StrdlRestartLsp` | Disable and re-enable the built-in `strudel_lsp` config without changing the server contract. | `restart_lsp()` | Contract |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Change how strdl diagnostics are **displayed** only; never changes server settings or stops the server. | `diagnostics(action)` | Contract |
| `:StrdlMcpLookup <query> [key=value ...]` | Read-only documentation lookup through the opt-in external `strudel-mcp` server. `limit` and the `entity_type`, `category`, `package` and `tag` filters are `key=value` tokens; shows a bounded summary. Off by default; no install or process start until first use (R-115, ADR-0064). | `mcp_lookup(opts, callback)` | Optional |
| `:StrdlMcpInspect <source>` | Read-only structural parse of the literal source argument through the opt-in MCP client. Never evaluates code or reads/writes a buffer; shows a bounded summary. | `mcp_inspect(opts, callback)` | Optional |

### 3.8 Observability and provisioning

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlLogs` | Open captured runtime logs and errors in quickfix or a scratch buffer. This is the structured error path. | `logs({})` | Contract |
| `:StrdlPerf` | Show local advisory budgets, eval/frame/event/control counters, duration samples, and queue depths. | `perf()` | Contract |
| `:StrdlHealth` | Alias of `:checkhealth strdl`; reports pins, detected versions, handshake, parser/LSP state, and consent. | `health()` | Alias |
| `:StrdlBootstrap` | After confirmation, install the pinned LSP and build the pinned parser into `stdpath('data')`. Opt-in; uses the network. | `bootstrap()` | Core |
| `:StrdlInstallRuntime` | After confirmation, run `npm ci --prefix runtime-helper` in the plugin directory and verify `playwright-core`. Run once before audio, `:StrdlGo` or visuals unless a package-manager build hook already did it. Opt-in; uses the network and is never called from `setup()` or the test gate (ADR-0056). | `install_runtime()` | Core |

### 3.9 Pickers

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlSnippets [filter]` | Browse trusted snippets with Telescope or the `vim.ui.select` fallback. Picking never evaluates. | `snippets.pick({ filter })` | Contract |
| `:StrdlSamples [filter]` | Browse local files, network maps, sample snippets and sample reference examples through the same picker contract. | `samples('all:', { filter })` | Contract |

## 4. Are they all necessary?

**Verdict: 40 commands are still defined.** The scale above still applies;
`:StrdlGo` is one more Convenience shortcut that composes three existing stages
rather than adding new capability. The three remaining
`:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` entries
are Compatibility no-ops kept so existing muscle memory prints image-only
guidance instead of failing. `:StrdlVisual on|off|toggle` is live and gates
inline frames; visuals otherwise happen automatically during evaluation of
code with graphics calls.

The apparent overlaps, and why they are not redundant:

- **`:Strdl` / `:StrdlInfo` / `:StrdlTutorial` ** are three different read-only
  products: a navigable dashboard, a one-shot state snapshot, and a guided
  lesson buffer. Their content overlaps but their jobs do not.
- **`:StrdlStart` vs `:StrdlConnect` ** are different state transitions: Start
  owns and initializes a fresh helper/Chromium; Connect attaches to a running
  session and owns one only if none exists. **`:StrdlQuit` vs
  `:StrdlDisconnect` ** are likewise different: Quit kills owned processes;
  Disconnect detaches and keeps the helper for reattachment.
- **`:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic` ** are not four
  spellings of "stop": they differ in phase preservation, pattern cleanup, and
  whether mute and pending-work cancellation are part of the operation. Panic
  is the documented safety barrier.
- **`:StrdlVisual`** gates inline frames while the three stop/summary/snapshot
  variants remain retired no-ops. `:StrdlExportPng` remains the only explicit
  PNG-producing command, gated by `runtime.io.export.png` and writing into the
  project export directory.
- **`:StrdlHealth`** is an exact alias of `:checkhealth strdl`. It is the only
  command that could be removed with zero loss of capability.

If the goal were strictly the smallest ex-command surface, the only candidates
for removal would be `:StrdlHealth` (pure alias) and bare `:Strdl` (dashboard
content duplicated by `:StrdlInfo` + `:StrdlTutorial`). Both are kept because
they cost little and are the documented discovery entry points. Removing any
other command would remove a documented capability from ex-command users.

Removing a command would **not** disable the corresponding feature for keymap
or Lua API users: keymaps call `api.*` directly, so commands are an additional
interface, not the implementation. The trade-off is discoverability and
documented muscle memory, not runtime capability.

## 5. Verification

- Source: all 39 `define('Strdl…')` entries and their `opts.desc` values read
  from
  `lua/strdl/commands.lua`; API targets checked in `lua/strdl/api.lua`.
- Runtime: a headless Neovim session with `tests/minimal_init.lua`
  enumerated exactly 39 `Strdl*` commands, matching the source definitions.
- Keymap/API separation checked in `lua/strdl/keymaps.lua` and
  `lua/strdl/init.lua`.
- `make check` passed: at the time 148 Lua files parsed cleanly and 451/451
  checks passed across 53 specs; the current gate parses 161 Lua files and runs
  836/836 checks across 58 specs. Tracked-file whitespace was clean.
