# Command index

> Derived reference, not a specification. Every `:Strdl*` command is a guarded
> thin wrapper over the public Lua API in
> [`lua/strdl/api.lua`](../lua/strdl/api.lua); behavior lives in the API.
> [`doc/strdl.txt`](../doc/strdl.txt) `*strdl-commands*` is the canonical
> in-editor reference, and [`docs/USER_MANUAL.md`](USER_MANUAL.md) §12 is the
> guided tour. `:Telescope strdl snippets` / `samples` are optional third-party
> extension entries, not plugin-owned commands.

There are **61** `:Strdl*` commands (60 named plus bare `:Strdl`); all are
implemented. Keymaps call the API directly
([`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua)) and own their buffer-local
keys in a Strudel buffer.

## First set and orientation

| Command | Purpose | API |
| --- | --- | --- |
| `:Strdl` | Session dashboard with common actions | `overview()` |
| `:StrdlInfo` | Read-only state snapshot (`strdl://info`) | `show_info()` |
| `:StrdlGo` | Visuals on, start, audio consent, buffer eval (`<leader>sg`) | `go()` |
| `:StrdlTutorial` | Offline command and shortcut cheatsheet | `tutorial()` |
| `:StrdlHealth` | Alias of `:checkhealth strdl` | `health()` |

## Evaluation and transport

| Command | Purpose | API |
| --- | --- | --- |
| `:StrdlEval [scope] [bufnr]` | Evaluate `auto`, `buffer` (default), `node`, `line`, `selection`, or `mini` | `eval()` |
| `:StrdlToggleAutoEval` | Toggle debounced auto-eval (`refresh_only` default) | `toggle_auto_eval()` |
| `:StrdlToggleSaveEval` | Toggle eval after saving a Strudel buffer | `toggle_save_eval()` |
| `:StrdlHistory` | Bounded evaluation history (200 entries) | `history()` |
| `:StrdlStart` | Start owned helper + hidden Chromium to `ready`, no audio | `start()` |
| `:StrdlEnableAudio` | Grant per-session autoplay consent (no default keymap) | `grant_autoplay()` |
| `:StrdlEnableAudioCapture` | Grant per-session hidden audio capture consent for device enumeration | `grant_audio_capture()` / `audio_devices()` |
| `:StrdlStop` / `:StrdlPause` | Stop scheduler / pause keeping phase | `stop()` / `pause()` |
| `:StrdlHush` / `:StrdlPanic` | Clear patterns / cancel work then mute + stop + hush | `hush()` / `panic()` |
| `:StrdlTempo {bpm}` / `:StrdlMute` | Set tempo / toggle mute | `tempo()` / `mute()` |
| `:StrdlConnect` / `:StrdlDisconnect` | Attach / detach transport (detach keeps helper alive) | `connect()` / `disconnect()` |
| `:StrdlQuit` | Stop playback, clear images, kill owned processes | `quit()` |

## Visuals, export and external I/O

Inline frames are image-only through `vim.ui.img` (`ADR-0044`); visuals are
off by default so evaluation is audio-only until `:StrdlVisual on`. `ADR-0060`
adds an opt-in Hydra inline or whole-window background presentation.

| Command | Purpose | API |
| --- | --- | --- |
| `:StrdlVisual [on\|off\|toggle]` | Enable, disable or toggle inline frames | `set_visual()` / `toggle_visual()` |
| `:StrdlVisual hydra [background]` | Select Hydra inline or background presentation | `set_visual_source()` |
| `:StrdlSlider` | Toggle inline live slider controls (`<Left>`/`<Right>` adjust) | `toggle_slider()` / `set_slider()` |
| `:StrdlVisualStop` / `:StrdlVisualSummary` / `:StrdlVisualSnapshot` | Retired compatibility no-ops (image-only guidance) | `visual.*` |
| `:StrdlExportWav [path] [k=v ...]` | Render active pattern to local WAV; bounded knobs | `export_wav()` |
| `:StrdlExportPng [path]` | Export a draw/hydra PNG locally | `export_png()` |
| `:StrdlExportEvents [path]` | Export redacted JSONL events | `export_events()` |
| `:StrdlPreview [path]` | Preview an exported PNG (`vim.ui.img`) or WAV (consent-gated) | `preview()` |
| `:StrdlConfigureOsc on\|off [host] [port]` | Opt in/out of local OSC output (off) | `configure_osc()` |
| `:StrdlConfigureMidi on\|off` | Opt in/out of WebMIDI output (off) | `configure_midi()` |

## Editor, LSP and pickers

| Command | Purpose | API |
| --- | --- | --- |
| `:StrdlNew` | Open a new unnamed Strudel buffer in the current window and `:lcd` to the Strudel Vault so `:w <name>.strdl` saves there | `new_buffer()` |
| `:StrdlMetadata` | Insert/update `@strdl` title/tags/description header | `metadata()` |
| `:StrdlScaffold` | Insert C major / 120 BPM intro/verse/chorus/outro + studio mixer + `arrange` scaffold | `scaffold()` |
| `:StrdlScaffoldWizard` | Prompt for style, instrument preset picks, section names, key, mode, motif style, BPM, meter, instruments and optional layers, then insert | `scaffold_wizard()` |
| `:StrdlScaffoldRetune` | Prompt for new key/tempo and update an existing scaffold's constants in place | `scaffold_wizard({ mode = 'retune' })` |
| `:StrdlScaffoldTempo {bpm}` | Set only the scaffold BPM constant without prompts | `scaffold_tempo()` |
| `:StrdlScaffoldLayer {layer} [on\|off\|toggle]` | Mute/unmute a layer (`drums`, `bass`, `synth`, `counter`, `chords`, `all`) | `scaffold_layer()` |
| `:StrdlScaffoldHarmony` | Cycle the scaffold chord progression formula in place | `scaffold_harmony()` |
| `:StrdlScaffoldSection [cycle]` | Report the live `arrange` section from cps/time, or for an explicit cycle | `scaffold_section()` |
| `:StrdlEffect [chain] [static\|sliders]` | Apply, toggle, swap or clear a vetted effect chain on the instrument under the cursor; no argument opens the fuzzy picker | `apply_effect()` |
| `:StrdlMixer [preset\|off\|toggle] [static\|sliders\|toggle]` | Apply, refresh, toggle sliders/static or toggle/remove an opt-in global mixer preset; evaluates the buffer | `mixer()`, `mixer_toggle()`, `mixer_toggle_variant()` |
| `:StrdlMixerBus [effect]` | Add a vetted effect bus wired to every track in the mixer; no argument opens the fuzzy picker | `mixer_bus()` |
| `:StrdlRestartLsp` | Restart the built-in `strudel_lsp` client | `restart_lsp()` |
| `:StrdlDiagnostics mute\|unmute\|toggle` | Change diagnostic display only | `diagnostics()` |
| `:StrdlMcpLookup <query> [k=v ...]` | Read-only lookup via opt-in local MCP client | `mcp_lookup()` |
| `:StrdlMcpInspect <source>` | Read-only structural parse via opt-in MCP client | `mcp_inspect()` |
| `:StrdlMcpDoc <id\|uri>` | Read full Strudel guide/entity prose via opt-in MCP resources/read | `mcp_doc()` |
| `:StrdlGrantMcpEval` | Grant short-lived muted runtime evaluation to `strudel-mcp` (ADR-0083) | `mcp_grant_eval()` |
| `:StrdlRevokeMcpEval` | Revoke muted runtime evaluation and stop its helper | `mcp_revoke_eval()` |
| `:StrdlSidebar [section\|word]` | Toggle/focus five-tab sidebar or show a word popup | `sidebar.*` |
| `:StrdlReference [filter]` | Search the offline Strudel reference | `reference.*` |
| `:StrdlSnippets [filter]` / `:StrdlSamples [filter]` | Browse snippets / all sample sources | `snippets` / `samples()` |
| `:StrdlVoices [insert|swap|preview] [filter]` | Browse offline voice handles in a rounded fuzzy float; cursor-derived default action, `<Tab>` cycles | `voices()` |
| `:StrdlLogs` / `:StrdlConsole` / `:StrdlPerf` | Structured logs / live console float / advisory budgets and counters | `logs()` / `console()` / `perf()` |
| `:StrdlBootstrap` | One-step opt-in pinned LSP + parser + helper deps install (network) | `bootstrap()` |
| `:StrdlInstallRuntime` | Opt-in helper dependency install (network) | `install_runtime()` |

## Keymaps

Default `<leader>s*` mappings are buffer-local; set `keymaps.enable = false` to
disable them. `K` (hover) and `gd` (definition) are capability-gated; Neovim
0.11+ built-ins `grr`, `grn`, `gra`, `gO`, `<C-s>` are left untouched. Details
are in [`doc/strdl.txt`](../doc/strdl.txt) `*strdl-keymaps*` and
[`USER_MANUAL.md`](USER_MANUAL.md) §12.2.
