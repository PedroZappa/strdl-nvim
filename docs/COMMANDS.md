# Commands: reference and necessity assessment

> Status: derived reference, not a specification. This document narrows the
> command surface into one place and explains what each command is for and
> whether it is needed. It does not change behavior.

## 1. Scope and sources of truth

- **Implemented surface:** 34 `:Strdl*` user commands, all defined in
  [`lua/strdl/commands.lua`](../lua/strdl/commands.lua). The runtime enumeration
  on Neovim 0.12.6 matched the 34 definitions exactly.
- **Canonical command contract:**
  [`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5 (command registry and eval
  policy) and the API mapping table in that section.
- **In-editor reference:** [`doc/strdl.txt`](../doc/strdl.txt) `*strdl-commands*`.
- **Guided usage:** [`docs/USER_MANUAL.md`](USER_MANUAL.md) and
  [`README.md`](../README.md).
- **Not counted here:** `:Telescope strdl snippets` / `:Telescope strdl samples`
  are extension entries of an optional third-party plugin, not plugin-owned
  commands.

Every command is a thin wrapper over the public Lua API in
[`lua/strdl/api.lua`](../lua/strdl/api.lua). Definitions are guarded, so a
pre-existing user command is never overwritten. Keymaps call the API directly
([`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua)), which means commands are
the **ex-command/discoverability surface**, not where behavior lives.

## 2. Narrowed-down view

For most sessions only a handful matter:

| When | Commands |
| --- | --- |
| First set, minimum | `:StrdlStart` → `:StrdlEnableAudio` → `:StrdlEval` → `:StrdlStop` / `:StrdlPanic` → `:StrdlQuit` |
| Normal live editing | `:StrdlEval [scope]`, `:StrdlTempo`, `:StrdlMute`, `:StrdlVisual`, `:StrdlVisualStop`, `:StrdlToggleAutoEval` |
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
| `:StrdlInfo` | One-shot notification of buffer, parser, LSP, runtime, visual, auto-eval, and mute state. | `show_info()` → `info()` | Convenience |
| `:StrdlTutorial` | Open the offline five-lesson quick-start buffer (start, consent, eval, stop/panic, visuals). | `tutorial()` | Contract |

### 3.2 Evaluation

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`/`buffer`/`node`/`line`/`selection` in an explicit buffer; no argument means whole `buffer`. Never mutates the buffer. | `eval({ scope, bufnr })` | Core |
| `:StrdlToggleAutoEval` | Toggle debounced auto-eval. `refresh_only` (default) may refresh output but never starts a set. | `toggle_auto_eval()` | Contract |
| `:StrdlHistory` | Open the bounded evaluation history (200 entries; code hidden unless `debug.include_code`). | `history({})` + `ui.show_history()` | Contract |

### 3.3 Session lifecycle

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlStart` | Create/ensure the session and start the owned helper + hidden Chromium to `ready`, **without audio**. | `start()` | Core |
| `:StrdlQuit` | Cancel auto-eval, stop/close/kill processes owned by the session, clean up visuals and UI. | `quit()` | Core |
| `:StrdlConnect` | Attach the transport to a session, launching and owning a helper if none runs. | `connect()` | Core |
| `:StrdlDisconnect` | Detach the transport, cancel auto-eval and clean up visuals, but **keep the helper alive** for the next connect. | `disconnect()` | Core |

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

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlVisual [source] [layout]` | Start or join `draw`, `hydra`, `native`, or `all` in `float`, `split`, `buffer`, `focus`, or `inline`. | `visual.show(opts)` | Core |
| `:StrdlVisualStop [source]` | Stop one source or all streams and close the managed windows. | `visual.stop(opts)` | Core |
| `:StrdlVisualSummary` | Print the textual event summary; the accessibility equivalent for the text-only `native` source. | `visual.summary({})` | Contract |
| `:StrdlVisualSnapshot [path]` | Save a local PNG of an active draw/hydra frame (default `stdpath('data')/strdl/<source>.png`, with buffered-frame fallback). Native is textual and is refused. | `visual.snapshot(opts)` | Contract |

### 3.6 Export and external I/O

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlExportWav [path]` | Render the active pattern to WAV under `runtime.io.export.dir`, gated by `runtime.io.export.wav`; reinitialize audio afterwards. | `export_wav({ path })` | Contract |
| `:StrdlExportPng [path]` | Helper-side PNG of a draw/hydra source into the export dir, gated by `runtime.io.export.png`. | `export_png({ path })` | Contract |
| `:StrdlExportEvents [path]` | Write bounded, redacted structured events as JSONL, gated by `runtime.io.export.events`. | `export_events({ path })` | Contract |
| `:StrdlConfigureOsc on\|off [host] [port]` | Opt in/out of local OSC output. Off by default; no socket opens until enabled. | `configure_osc(opts)` | Core |
| `:StrdlConfigureMidi on\|off` | Opt in/out of WebMIDI access. Off by default; no access is requested until enabled. | `configure_midi(opts)` | Core |

### 3.7 Editor and LSP integration

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlRestartLsp` | Disable and re-enable the built-in `strudel_lsp` config without changing the server contract. | `restart_lsp()` | Contract |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Change how strdl diagnostics are **displayed** only; never changes server settings or stops the server. | `diagnostics(action)` | Contract |

### 3.8 Observability and provisioning

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlLogs` | Open captured runtime logs and errors in quickfix or a scratch buffer. This is the structured error path. | `logs({})` | Contract |
| `:StrdlPerf` | Show local advisory budgets, eval/frame/event/control counters, duration samples, and queue depths. | `perf()` | Contract |
| `:StrdlHealth` | Alias of `:checkhealth strdl`; reports pins, detected versions, handshake, parser/LSP state, and consent. | `health()` | Alias |
| `:StrdlBootstrap` | After confirmation, install the pinned LSP and build the pinned parser into `stdpath('data')`. Opt-in; uses the network. | `bootstrap()` | Core |

### 3.9 Pickers

| Command | Role | API route | Assessment |
| --- | --- | --- | --- |
| `:StrdlSnippets [filter]` | Browse trusted snippets with Telescope or the `vim.ui.select` fallback. Picking never evaluates. | `snippets.pick({ filter })` | Contract |
| `:StrdlSamples [filter]` | Browse workspace samples through the same picker contract. | `samples('local:', { filter })` | Contract |

## 4. Are they all necessary?

**Verdict: yes, all 34 are justified; none is dead code.** By the scale above,
14 are Core, 17 are Contract, 2 are Convenience, and 1 is an Alias. No command
is a pure duplicate of another command's behavior.

The apparent overlaps, and why they are not redundant:

- **`:Strdl` / `:StrdlInfo` / `:StrdlTutorial`** are three different read-only
  products: a navigable dashboard, a one-shot state snapshot, and a guided
  lesson buffer. Their content overlaps but their jobs do not.
- **`:StrdlStart` vs `:StrdlConnect`** are different state transitions: Start
  owns and initializes a fresh helper/Chromium; Connect attaches to a running
  session and owns one only if none exists. **`:StrdlQuit` vs
  `:StrdlDisconnect`** are likewise different: Quit kills owned processes;
  Disconnect detaches and keeps the helper for reattachment.
- **`:StrdlStop` / `:StrdlPause` / `:StrdlHush` / `:StrdlPanic`** are not four
  spellings of "stop": they differ in phase preservation, pattern cleanup, and
  whether mute and pending-work cancellation are part of the operation. Panic
  is the documented safety barrier.
- **`:StrdlVisualSummary` and `:StrdlVisualSnapshot`** serve the accessibility
  contract: a text equivalent and a PNG from a buffered frame. Native visuals
  are text-only, so summary is their only capture path.
- **`:StrdlVisualSnapshot` vs `:StrdlExportPng`** both produce PNGs but are
  intentionally separate: Snapshot is a quick local capture with a default
  path under `stdpath('data')`, while ExportPng is gated by
  `runtime.io.export.png` and writes into the project export directory.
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

- Source: all 34 `define('Strdl…')` entries and their `opts.desc` values read from
  `lua/strdl/commands.lua`; API targets checked in `lua/strdl/api.lua`.
- Runtime: `nvim --headless --clean -u tests/minimal_init.lua` enumerated exactly
  34 `Strdl*` commands on Neovim 0.12.6, matching the source definitions.
- Keymap/API separation checked in `lua/strdl/keymaps.lua` and `lua/strdl/init.lua`.
- `make check` was run after the documentation change: 102 Lua files parsed
  cleanly, 257/257 checks passed across 38 specs, and the tracked-file
  whitespace check passed. No code or configuration was modified.
