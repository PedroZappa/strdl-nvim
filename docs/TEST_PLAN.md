# Test and CI Plan — `strdl.nvim` (planned)

**Status:** WP1 and WP2 unit tests exist in `tests/unit/` and are runnable with `./tests/run.sh` or `make test`; WP2 LSP coverage uses the local in-process fake in `tests/harness/fake_lsp.lua`. WP3 runtime coverage is implemented in `tests/unit/runtime_spec.lua`, `tests/harness/fake_runtime.lua`, and `tests/helper/`; it runs through the same authoritative entry point. The WP3 hardening increment covers bounded reconnect/backoff, reason-bearing status/log events, full handshake health output, and helper-side reattach; real hidden-Chromium startup remains unverified and is exercised only by the opt-in script below, so WP3 is PARTIAL. WP4 fake-based visual tests exist in `tests/helper/visual.test.mjs` and the Lua specs under `tests/visual/`; both run by default through `tests/run.sh`, while real hidden-engine capture remains unverified, so WP4 is PARTIAL. WP5 deterministic eval/API/UI tests exist in `tests/unit/eval_spec.lua`, `tests/unit/api_spec.lua`, `tests/unit/config_spec.lua`, and `tests/unit/lsp_spec.lua`; they use fakes only. Measured perf metrics, the full dashboard/glossary, and real-engine evaluation remain unverified, so WP5 is PARTIAL. All other fixtures, layers, and workflows below are future work aligned with [`docs/IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md), including the post-first-release packages WP8–WP13.

Required CI will use headless Neovim, a fake LSP, a fake headless engine, and a fake frame source. **No real browser, visible window, real Telescope install, real server, network access, or telemetry is required for any gating check.** Real-server, real-hidden-browser, real-Telescope, Node 26, and real external-I/O checks are opt-in integrations. Windows is excluded from required CI.

## Test principles

- Test observable behavior (states, emitted events, buffer/window contents, protocol messages), not internal implementation details.
- Every layer must have a helper-absent path; `runtime.enable = false` and `provider = 'noop'` are tested explicitly.
- Fakes are deterministic and local. Composition text is never sent to an external service. There is no telemetry.
- Fakes mirror only the contracts in the locked decisions: published-v1 LSP settings/capabilities, JSON-lines helper protocol, three visual targets, and the snippet pick actions.
- Timing and resource measurements are advisory unless explicitly called out as gating.

## Current harness (WP1)

```text
tests/
  run.sh                        runs all current headless unit specs
  testutil.lua                  plain Lua assertions; no plenary dependency
  unit/config_spec.lua          defaults, migration, validation, LSP whitelist
  unit/filetype_spec.lua        extension mapping, ftplugin options, StrdlInfo
  unit/ts_spec.lua              parser/query contract reporting
  unit/health_spec.lua          structured report and checkhealth messages
  unit/lsp_spec.lua             v1 config, settings, capabilities, fake attach
  harness/fake_lsp.lua          in-process v1 server; no external process
```

`./tests/run.sh` and `make test` print colored `PASS` / `FAIL` lines for each
check, a status line per spec, and a final summary with passed/failed/total
check and spec counters. Failures are repeated in a final `Failure details`
section with the assertion message and a Lua traceback. Set `NO_COLOR=1` or
`STRDL_NO_COLOR=1` to disable ANSI color. `STRDL_TEST_DIR` can point the runner
at an alternate spec directory for harness self-checks.

## Harness (planned)

```text
tests/
  minimal_init.lua              minimal runtimepath/plugin loading for headless nvim
  run.sh                        entry point; layer selection via arguments
  harness/
    assert.lua                  plain Lua assertions; no plenary dependency
    lsp_client.lua              helpers for LspAttach and request/response inspection
    fake_engine.lua             Lua-side fake JSON-lines helper peer
    frame_source.lua            deterministic synthetic frame/event stream
    telescope_stub.lua          minimal telescope.nvim stand-in
    ui_select.lua               recording vim.ui.select replacement
    export_sink.lua             local-only file write recorder for exports
    osc_peer.mjs                fake WebSocket OSC peer (opt-in layer)
    midi_peer.lua               fake WebMIDI peer (opt-in layer)
  fixtures/
    compositions/               representative .strudel files
    syntax_gaps/                known grammar-gap inputs
    recovery/                   incomplete/erroneous inputs
    snippets/                   snippet dirs for picker tests
    workspaces/                 project-local .strdl/config.json cases
    fake_lsp.mjs                stdio fake LSP server with pinned v1 surface
    fake_headless_engine.mjs    versioned JSON-lines fake of the hidden engine
    fake_frame_source.mjs       configurable PNG/event frame producer
  unit/
  lsp/
  runtime/
  visual/
  picker/
  observability/
  workspace/
  io/
  ux/
  session/
  integration/
```

Invocation will be planned as:

```sh
./tests/run.sh                 # all required layers
./tests/run.sh unit
./tests/run.sh lsp
./tests/run.sh runtime
./tests/run.sh visual
./tests/run.sh picker
./tests/run.sh observability    # WP8 schemas, logs, perf/health report
./tests/run.sh workspace        # WP10 config precedence, snippets, samples
./tests/run.sh io               # WP11 export and fake OSC/MIDI
./tests/run.sh ux               # WP12 tutorial, dashboard, text objects
./tests/run.sh session          # WP13 persistence and multi-session
./tests/run.sh integration      # opt-in only; real deps required
```

Fakes will communicate with Neovim through stdio or Lua callbacks; no test will assume a real Chromium process, a real LSP server, or an installed Telescope.

---

## Layers

### 1. Config and public API unit tests

Planned files: `tests/unit/config_spec.lua`, `tests/unit/api_spec.lua`.

Verify:
- Default config shape includes `provider = 'headless'`, `config_version = 1`, `runtime.engine.autoplay_gesture = false` (and accepts `'prompt'`, never an implicit `true`), `runtime.eval.auto_eval_mode = 'refresh_only'`, `runtime.eval.in_flight = 'latest'`, `runtime.eval.fragment_context = 'definitions'`, `runtime.eval.should_hush = { buffer = true, fragment = false }`, `runtime.history.max_entries = 200`, `keymaps.enable = true`, `ui.statusline`/`ui.eval_marks`/`ui.eval_mark_ttl_ms`/`ui.logs`, visual settings, fps/frame-size/layout/pause-when-hidden defaults, the WP8 `runtime.performance` / `debug` defaults, the WP9 `visual.accessible` defaults, and configurable snippet dirs.
- Only the three allowed LSP settings keys survive config validation; unknown keys are not forwarded.
- `setup()` is idempotent; provider `custom`, `noop`, and disabled runtime are accepted.
- Public API presence and argument validation against the full canonical set in WP5, including `start`/`quit`/`connect`/`disconnect`/`grant_autoplay`, `visual.*`, `snippets.*`, `perf`, `health_report`, and `sessions`; commands are thin wrappers with no duplicated logic.
- `config_version` migration and reload: older and unknown versions migrate deterministically to `1` with a non-modal notice, repeated `setup()`/reload does not compound migration, and unknown future versions are rejected without silently accepting a downgrade.
- Invalid fps, frame size, severity, layout, auto-eval mode, in-flight policy, consent value, and snippet dir inputs are rejected or normalized predictably.

### 2. Filetype and Tree-sitter tests

Planned files: `tests/unit/filetype_spec.lua`, `tests/unit/ts_spec.lua`.

Verify:
- `.strudel` and `.strdl` map to filetype `strudel`.
- ABI 15 language registration is detected; an ABI mismatch is reported as an error, not silently ignored.
- Only `highlights.scm` and `locals.scm` are loaded; expected captures resolve; overlapping `@function.method` priorities are deterministic.
- `commentstring`, folds, and incremental selection options are set without buffer mutation.
- `has_error()` handling on the recovery corpus; known grammar gaps are treated as graceful-degradation cases.
- Parser pin `2.0.2` is reflected in health/config reporting.

### 3. LSP tests with a fake server

Planned files: `tests/lsp/capabilities_spec.lua`, `tests/lsp/settings_spec.lua`, `tests/lsp/diagnostics_spec.lua`; fixture `tests/fixtures/fake_lsp.mjs`. WP2 currently covers this layer through `tests/unit/lsp_spec.lua` and `tests/harness/fake_lsp.lua`.

Verify:
- Built-in `vim.lsp` config attaches only to `strudel` buffers; `nvim-lspconfig` is neither required nor probed.
- The fake server's pinned v1 capability surface is respected: mappings/requests appear only where `client:supports_method()` allows.
- Configuration payload contains exactly `strudelLsp.diagnostics.enabled`, `strudelLsp.diagnostics.severity`, and `strudelLsp.inlayHints.enabled`.
- Configuration changes republish `workspace/didChangeConfiguration`.
- Diagnostics remain quiet on incomplete fixtures; disabling diagnostics or setting severity `off` suppresses diagnostics and derived quick fixes.
- Completion, hover, signature help, symbols, rename, code actions, folding, selection ranges, document highlights, call hierarchy, and semantic tokens are routed through the fake server without post-v1 assumptions.
- No request is issued for unadvertised methods.

### 4. Headless runtime helper and provider tests

Current files: `tests/unit/runtime_spec.lua`, `tests/harness/fake_runtime.lua`, and `tests/helper/{harness,protocol.test,engine.test,run}.mjs`. These run through `tests/run.sh`; no real browser, visible window, installed helper dependencies, network, or telemetry is involved.

Verified now:
- Lua and Node protocol helpers build and decode versioned JSON-lines envelopes; malformed lines and unknown versions produce structured diagnostics/failures rather than being treated as compatible.
- The fake helper handshake reaches `ready` without audio; an unknown `protocol_version` leaves the Lua session in `error` without issuing `connect`. Health and status expose the handshake and consent state.
- The default `headless` provider reaches `ready` against a fake transport, and the Node dispatcher reports versions/capabilities without starting a browser.
- Explicit consent is enforced on both sides: with no grant, audio-start evaluation is refused before reaching the fake engine; `:StrdlEnableAudio`/`strdl.grant_autoplay()` grants per session. With `'prompt'`, an injected prompt is shown once on the first audio start, and a declined prompt refuses evaluation.
- `start`, `disconnect`, `quit`, and simulated `VimLeavePre` preserve or close the fake helper as documented; each tested transition emits `StrdlStatusChanged`.
- Evaluation carries an explicit `bufnr` and metadata. Latest-wins coalescing is covered in both Lua and Node, including the three-eval burst case where each superseded callback fires exactly once and stale callbacks are ignored.
- One `evalError` event produces exactly one `StrdlRuntimeError` plus one structured `StrdlLog`; helper-side eval failures emit one structured `eval_error` event.
- `custom` provider adapters and `runtime.enable = false`/`provider = 'noop'` are first-class, helper-absent modes.

Hardening coverage for this increment (fake-based, no browser):
- Unexpected helper exit with `runtime.reconnect = true`: bounded exponential retries that re-handshake and reattach the engine, with no retry after explicit `disconnect`, `quit`, or `VimLeavePre`.
- Reason-bearing `StrdlStatusChanged` payloads (`helper_exit`, `reconnect_attempt`, `reconnected`, `reconnect_retry`, `reconnect_exhausted`, `handshake_failed`, `protocol_version_mismatch`, `connect_failed`, `protocol_error`, `consent_granted`, `consent_denied`, `eval_rejected`) with matching structured `StrdlLog` entries and `version = 'strdl/1'`; protocol errors carry no payload data.
- `:checkhealth` / `health_report()` print the full negotiated handshake after start, and `connect` after `disconnect` reattaches the helper-side engine instead of relaunching Chromium.

Still unverified for WP3 DONE:
- Real hidden-Chromium/Strudel engine startup with installed optional dependencies and bundled assets (opt-in script only).
- Fragment/whole-buffer composition metadata belongs to WP5. Helper visual/snapshot/capture methods belong to WP4/WP9 and OSC/MIDI/I-O to WP11; none are WP3 DONE criteria.

The planned `get_code`/`set_code` mirror path is intentionally omitted: the locked no-hidden-buffer decision makes each eval supply its code and authoritative source `bufnr`.

### 5. Visual frame, backend, and native visualizer tests

WP4 deterministic coverage is fake-based and local:

- `tests/helper/visual.test.mjs` runs through the authoritative `tests/run.sh` entry point and covers frame/pattern normalization, controller validation, newest-pending-frame coalescing, fps throttling, visibility pause/resume, dispatcher methods, and status/config shapes.
- `tests/visual/frames_spec.lua`, `tests/visual/backends_spec.lua`, `tests/visual/visual_spec.lua`, and `tests/visual/native_spec.lua` run by default through `tests/run.sh`. They cover Lua-side frame validation, bounded queues, source/window/status/visibility events, backend selection/fallback, command wrappers, cleanup, and native rendering. Frame fixtures are inline fakes; no browser or real capture fixture is used.
- `STRDL_TEST_DIR` remains available for harness self-checks and focused alternate spec directories.

Verify frame decode and transport (WP4):
- Base64 PNG frames from versioned events decode into bounded Lua data; PNG chunk structure, IHDR, IDAT, IEND, and CRC are checked. Malformed frames are rejected with `frame_invalid`, unsupported views with `invalid_view`, oversize frames with `frame_oversize`, and neither payload is truncated.
- **Source** tags are preserved for draw, hydra, and native data. Frames and batches route to windows named exactly `strdl://visual/draw`, `strdl://visual/hydra`, and `strdl://visual/native`.
- Configured fps, maximum frame size, queue depth, and drop/backpressure behavior are respected under synthetic streams; older queued frames are dropped and the newest queued frame wins.
- `visual_visibility` pauses frame consumption/drawing for hidden windows; late frames are counted as drops rather than queued, and visible windows resume from fresh frames.
- Visual window options, extmark cleanup, and `VimLeavePre` cleanup are covered by `visual_spec.lua` and `native_spec.lua`.

Verify backend selection and fallback (WP4):
- Feature-based detection follows `vim.ui.img`, `image.nvim`, `ueberzugpp`, `ansi`, and `ascii`; the experimental PNG/Kitty path is stubbed, not a real terminal protocol.
- Auto mode falls through on runtime failure and emits a non-modal diagnostic; explicit override failures report a diagnostic without fallback.
- Layouts `float|split|buffer|focus` are passed through to stubbed backends. Full `focus` projection behavior is WP9.

Verify native visualizer (no image protocol):
- Helper tests cover `pattern_events` normalization with `steps`, bounded event fields, and deterministic cycle/events.
- Dedicated headless renderer tests for `steps`, `pianoroll`, and `spiral`, note/label summary output, extmark replacement/clear, and assertions that `step-grid` never appears are implemented in `tests/visual/native_spec.lua`.
- The visualizer works with all image backends disabled and without any image protocol available. Stopping visuals leaves evaluation and editing state unchanged.

Still unverified for WP4 DONE:
- Real hidden-Chromium/Strudel capture from bundled assets (opt-in script only).
- Six draw views, helper-side snapshot/full export, Hydra vendoring, and accessibility flags remain WP9 work, not WP4 DONE criteria.

Verify WP9 visual controls and accessibility (laid out in detail in layer 10 below):
- All six draw views — `pianoroll|punchcard|wordfall|spiral|pitchwheel|scope` — are selectable and produce distinct synthetic output.
- `visual.accessible` fallbacks are asserted for `palette = 'colorblind'`, `no_color`, `reduce_motion`, `ascii_only`, and `event_summary`; the textual summary is readable with every image backend disabled.
- Helper-side PNG snapshot output is validated via the local `export_sink` harness; Hydra vendored assets are loaded from a local path with no network request recorded.

### 6. Telescope extension, fallback picker, and snippet action tests

Planned files: `tests/picker/telescope_spec.lua`, `tests/picker/fallback_spec.lua`, `tests/picker/actions_spec.lua`; fixtures `tests/harness/telescope_stub.lua`, `tests/harness/ui_select.lua`, `tests/fixtures/snippets/`.

Verify:
- With the Telescope stub installed, the `strdl` extension registers and `:Telescope strdl snippets` lists snippets from configured dirs.
- Without Telescope, `vim.ui.select` offers the same snippet set and **the same default/insert/preview actions**, with identical ordering, labels, and preview content — assert parity by recording both paths against the same fake snippets (action-parity matrix).
- Preview content is syntax-highlighted using the `strudel` filetype/Tree-sitter setup from the filetype tests.
- Default pick action opens a **new** `.strudel` buffer with `filetype=strudel`; fake LSP attach and Tree-sitter highlighting are asserted in that new buffer.
- Secondary actions insert at cursor and show preview only; neither mutates unrelated buffers. Insert is a **single undo block**: one `u` restores the prior buffer exactly, and preview-only leaves `b:changedtick` unchanged.
- **No pick action triggers evaluation.** Assert that no provider/eval call is recorded after any pick, including from the fallback path.
- `snippets.pick`, `snippets.available`, and `snippets.register_dirs` are asserted on the canonical API, and both picker paths call them rather than duplicating logic.
- Configurable snippet dirs are honored; unreadable or malformed snippet files produce clear, non-fatal errors.

The stub will implement only the registration and picker hooks the extension calls; no real Telescope APIs beyond those hooks will be assumed by tests.

### 7. Evaluation composition and history tests

Implemented WP5 files: `tests/unit/eval_spec.lua`, `tests/unit/api_spec.lua`. Integration coverage with the real runtime remains future work.

The implemented local specs cover scope resolution:
- A no-argument `eval()` resolves to `buffer`; explicit `buffer`, `node`, `line`, `selection`, and `auto` fallback are asserted, with `<leader>se` mapped to `auto` and `<leader>sE` to `buffer`.
- Every eval request carries an explicit `bufnr`, including fragment and auto-eval paths; there is no hidden synced buffer.

Composition coverage:
- Fragments include top-level declarations/imports exactly once; `$:` labels are preserved.
- `should_hush = false` for fragments; `true` for whole buffer.
- Unsafe composition falls back to whole-buffer evaluation with a non-modal notice.
- Parse-error and size-limit refusal, explicit override path, and no buffer mutation.
- History entries capture timestamp, `bufnr`, range, scope, provider, code, success, latency, and error; the buffer is bounded at `max_entries = 200` (oldest dropped first) and `:StrdlHistory` reflects it.

Auto-eval and concurrency coverage:
- `runtime.eval.auto_eval_mode = 'refresh_only'` (default) refreshes visuals without starting audio and emits a non-modal skip notice; `'autostart'` still **cannot start a set** — assert no set/audio-start call in either mode.
- `runtime.eval.in_flight = 'latest'`: under a burst of fake edits, superseded evals are cancelled and exactly one latest eval is in flight at any time; no concurrent eval is observed.
- Auto-eval is cancelled on `BufLeave`, `FocusLost`, panic, `stop`, and error; each cancellation leaves no pending eval and emits the expected status.
- Tempo mapping prefills the command line without evaluating or starting playback.

Feedback coverage:
- `StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`, and `StrdlStatusChanged` fire with documented, versioned payloads (schema assertions live in layer 9).
- Each `evalError` yields exactly one `StrdlRuntimeError` and one structured log entry, shared with the runtime layer.
- Eval extmarks appear/disappear; statusline handles disconnected and error states; logs open in the configured destination.

Remaining WP5 coverage: explicit panic-ordering integration, measured latency/fps counters, full dashboard/glossary UX, and real hidden-Chromium evaluation. Those are not gating claims in the current increment.

### 8. Health tests

Planned file: `tests/unit/health_spec.lua`.

Verify:
- Missing parser, missing queries, ABI mismatch, missing Node/npm, missing `strudel-lsp-server@1.0.0`, missing helper, and missing hidden Chromium are reported distinctly.
- Image backend status is reported for 0.13+ `vim.ui.img`, 0.11/0.12 optional backends, and ANSI/ASCII fallback.
- Health explicitly states that **no visible browser window is expected** for the default headless provider.
- Health reports `config_version`, `protocol_version`, handshake versions/capabilities, and current autoplay consent state; a mismatched version or denied consent is surfaced distinctly rather than shown as ready.
- `:StrdlHealth` produces the same output as `:checkhealth strdl`, and `strdl.health_report()` produces an exportable structured report.
- Good state reports all components ready; disabling runtime/LSP suppresses their process-start checks without hiding their status.

### 9. Performance, observability, and structured logging (WP8)

Planned files: `tests/observability/schemas_spec.lua`, `tests/observability/logs_spec.lua`, `tests/observability/perf_spec.lua`.

Verify:
- Stable, versioned payload schemas for all five `User` autocommands (`StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`, `StrdlStatusChanged`): assert exact field names/types from the fake events, with schema version aligned to `config_version` and protocol `strdl/1`.
- A documented status schema feeds statusline output; disconnected, error, and consent-denied states are represented without inventing fields.
- Log levels `debug|info|warn|error`: `debug.enable = false` suppresses debug records, `debug.level` filters as documented, and `debug.include_code = false` redacts composition text and base64 frame payloads. With `include_code = true`, a one-time warning is emitted.
- `strdl.perf()` / `:StrdlPerf` report collected counters and durations in the documented shape; budget overruns are recorded as advisory data, never treated as a hard CI failure.
- Strict control ordering: `stop`/`pause`/`hush`/`panic` are applied before any queued eval, and no eval runs after `panic`/`stop`.
- Backpressure counters stay bounded under a synthetic high-rate event stream; frames are dropped rather than accumulating unbounded memory.
- `strdl.health_report()` emits a structured local JSON report; no test opens a socket or sends data externally.

### 10. Visual controls and accessibility (WP9)

Planned files: `tests/visual/views_spec.lua`, `tests/visual/accessibility_spec.lua`, `tests/visual/snapshot_spec.lua`; fixture `tests/fixtures/frames/`; harness `tests/harness/export_sink.lua`.

Verify:
- All six draw views `pianoroll|punchcard|wordfall|spiral|pitchwheel|scope` are selectable through `visual.show` and produce distinct synthetic frame output.
- The `focus` layout projects a selected source into `strdl://visual/draw|hydra|native` and restores the prior layout without touching audio state.
- `visual.accessible` fallbacks: `palette = 'colorblind'` changes generated colors deterministically; `no_color`, `reduce_motion`, and `ascii_only` alter output as documented; `event_summary` and `visual.summary` produce readable text with every image backend disabled.
- Helper-side `visual.snapshot` / `:StrdlVisualSnapshot [path]` writes a valid PNG through the local `export_sink`; WP4's local buffered-frame PNG already uses a default under `stdpath('data')`.
- Hydra vendored assets resolve from a local path; zero network requests are recorded.
- Visibility pause/resume and disconnect/`VimLeavePre` cleanup are re-asserted here for every view.

### 11. Workspace, snippets, and samples (WP10)

Planned files: `tests/workspace/config_spec.lua`, `tests/workspace/snippets_spec.lua`, `tests/workspace/samples_spec.lua`; fixtures `tests/fixtures/workspaces/`, `tests/fixtures/snippets/`.

Verify:
- Precedence is explicit `setup()` > project-local `.strdl/config.json` > defaults, including after reload; project config is data-only and executes no code.
- Deterministic snippet discovery (sorted, stable ids) with optional `// @strdl title|tags|description` metadata; malformed files yield clear non-fatal errors.
- Trust warning appears for snippets outside configured/local dirs and requires explicit acceptance before loading.
- Recents/favorites are stored under `stdpath('data')` and disappear when opted out.
- Insert/undo semantics match layer 6: one undo block, no unrelated buffer mutation; preview-only never changes `b:changedtick`.
- `samples('local:')` resolves a local sample root and populates the same picker/fallback path; no network request is recorded while browsing.

### 12. Export and external I/O (WP11)

Planned files: `tests/io/export_spec.lua`, `tests/io/osc_spec.lua`, `tests/io/midi_spec.lua`; harness `tests/harness/export_sink.lua`, `tests/harness/osc_peer.mjs`, `tests/harness/midi_peer.lua`.

Verify:
- WAV export produces valid local bytes via the fake `renderPatternAudio()` path and reinitializes audio afterward; playback state is usable in the fake engine.
- PNG snapshot reuse (layer 10) and event-log JSON export contain only structured, redacted event fields.
- OSC is off by default: the fake `osc_peer.mjs` records zero connection attempts until explicitly enabled; when enabled, configured host/port are honored.
- WebMIDI is off by default: the fake `midi_peer.lua` records zero access requests until explicitly enabled.
- Audio knobs `maxPolyphony`, `multiChannelOrbits`, `audioDeviceName`, and `disableWorklets` are forwarded to the fake helper and ignored safely by `noop`/`custom`.
- No export or I/O test contacts a network service or emits telemetry.

### 13. Onboarding and editor UX (WP12)

Planned files: `tests/ux/tutorial_spec.lua`, `tests/ux/dashboard_spec.lua`, `tests/ux/textobjects_spec.lua`.

Verify:
- `:StrdlTutorial` presents local step-by-step lessons with fakes; no implicit audio or consent grant occurs while stepping through.
- Bare `:Strdl` opens a dashboard showing session/consent/visual state sourced from the WP8 status schema and links to local docs.
- Optional `ic` / `ac` text objects operate only on `strudel` buffers, are undo-safe, and do not override pre-existing mappings when disabled or already mapped.
- Glossary and scenario-based troubleshooting topics (denied consent, version mismatch, missing parser/helper, visual backend failure) are present in the docs and map to concrete health/status signals.
- `commentstring = '//'` remains effective after snippet insertion and project config reload.

### 14. Session persistence and multi-session (WP13)

Planned files: `tests/session/persistence_spec.lua`, `tests/session/multi_spec.lua`.

Verify:
- Named sessions default to `default`; `sessions()` is flagged experimental until the multi-session layer is complete, then reports the named set.
- Saved set state (tempo/mute/visual layout) round-trips under `stdpath('data')`, includes `config_version`, and is absent when opted out.
- No browser profile is persisted or reused; only plugin-side state is written.
- Multiple sessions isolate transport, eval `bufnr` targeting, and visual windows; `sessions()` stays stable across `start`/`quit`/`connect`/`disconnect`.
- `quit` and simulated `VimLeavePre` leave no helper/Chromium process in a multi-session scenario.
- Shared-clock / multi-instance sync is asserted absent and documented as deferred P2+, not silently assumed.

---

## Fixtures

### Composition corpus

- Small representative `.strudel` patterns.
- Method chains and mini-notation strings.
- Explicit relative imports and `$:` labels.
- Template strings with `${...}` and all grammar-accepted comment forms (`//`, `/* */`, `--`).

### Syntax-gap and recovery corpora

- Object shorthand/destructuring, rest/spread arguments, `&&`/`||`/`??`, and default imports are expected to produce parse errors under the pinned grammar; tests verify graceful handling, not successful parsing.
- Unfinished calls, unterminated strings, missing delimiters, incomplete arrow functions, and errors adjacent to valid declarations.

### Synthetic visual fixtures

- Deterministic pattern-event streams covering `steps`, notes, velocities, and empty frames; source-tagged for `draw`/Hydra/native.
- Tiny generated PNG frames (valid, truncated, oversized, and wrong dimensions) plus Hydra/source-tagged frames for all six draw views.
- High-rate frame source with configurable jitter to exercise backpressure without a browser.
- Local vendored-Hydra stand-ins so no fixture requires network access.

### Workspace, config, and export fixtures

- Project-local `.strdl/config.json` cases: valid, legacy `config_version`, unknown version, malformed, and code-bearing content that must be ignored as data only.
- Snippet files with and without `// @strdl title|tags|description` metadata, plus one untrusted directory case for the trust warning.
- Local sample-root tree for `samples('local:')` resolution and browsing.
- Export sink outputs: expected WAV bytes, PNG snapshot, and event-log JSON with redacted fields.

### Fake contracts

- `fake_lsp.mjs`: pinned v1 capability surface, exact settings assertions, deterministic diagnostics.
- `fake_headless_engine.mjs`: versioned JSON-lines subset for handshake, connect/evaluate/control/log/error/status, gesture-consent recording, and per-session `start`/`quit`/`connect`/`disconnect` ownership tracking.
- `fake_frame_source.mjs`: PNG and native-event frames with source tags and all six draw views.
- `osc_peer.mjs` / `midi_peer.lua`: opt-in fakes that record zero attempts until explicitly enabled.

---

## Opt-in real integration checks

These are documented but **not required for CI**. Each will require an explicit opt-in and locally installed dependencies.

- `tests/integration/real_lsp.sh`: use published `strudel-lsp-server@1.0.0`; open a fixture; check completion, symbols, diagnostics, and clean shutdown.
- `tests/integration/real_headless_engine.sh`: opt-in real hidden/headless Chromium smoke. It requires `STRDL_REAL_ENGINE=1`, checks Node and `playwright-core` availability, and then drives `hello` → `connect` → `evaluate` (no audio autostart) → `quit` over helper stdio against the bundled local page only, with no network. It prints `SKIP` when disabled or when prerequisites are absent, and is never called by `tests/run.sh` or `make test`. Confirm the handshake, consent gating, logs/errors, stop/hush, and that no visible window opens; capture `@strudel/draw` and Hydra frames only when available in the installed Strudel version, treating missing optional sources as skips.
- `tests/integration/real_telescope.sh`: run with an actual `telescope.nvim` install; verify `:Telescope strdl snippets`, preview highlighting, and all three pick actions, then compare to the fallback action-parity matrix.
- `tests/integration/abi_check.sh`: verify parser ABI compatibility with the running Neovim.
- `tests/integration/real_export.sh`: with real `@strudel` packages, verify WAV/PNG/event-log exports to a temporary local directory and confirm audio reinitialization; no network.
- `tests/integration/opt_in_io.sh`: opt-in OSC/WebMIDI smoke checks against locally started fake peers only.
- `tests/integration/node26.sh`: repeat the helper/protocol layers on Node 26 as an opt-in compatibility check.

Real checks must be safe, local-only, and must not publish composition text or logs externally. Windows checks, if added later, are best-effort and excluded from required CI.

## CI matrix

Required gating jobs (Linux and macOS only):

| OS | Neovim | Node | Scope |
| --- | --- | --- | --- |
| ubuntu-latest | 0.11 | 24 | unit, LSP, runtime, visual, picker, observability, workspace, io, ux, session, eval, health |
| ubuntu-latest | current stable | 24 | full required suite |
| macos-latest | 0.11 | 24 | unit, LSP, runtime, visual, picker, observability, workspace, io, ux, session, eval, health |
| macos-latest | current stable | 24 | full required suite |

Advisory/nightly (not gating):

| OS | Neovim | Node | Scope |
| --- | --- | --- | --- |
| ubuntu-latest | nightly | 24 | full required suite, advisory |
| macos-latest | nightly | 24 | full required suite, advisory |
| ubuntu-latest / macos-latest | 0.11 / stable | 26 | helper/protocol layers, opt-in |

Excluded from required CI:

- **Windows** — later/best-effort only.
- Real browser/Chromium, real Telescope installation, real `strudel-lsp-server`, real image protocols, network access, and telemetry.

Notes:
- The 0.13+ `vim.ui.img` branch is tested with an injected stub so no real 0.13 binary or image protocol is needed in required CI.
- Required jobs never require Chromium, a visible browser, a real server install, real Telescope, network access, or telemetry; all external I/O uses local fakes.
- Node 24 is the required baseline for the helper and LSP server checks; Node 26 is opt-in.
- Performance measurements are collected and reported in advisory jobs only (see below); no timing gate blocks a required job.

## Performance measurement procedure (advisory — not a hard CI gate)

Configuration under test: `runtime.performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true }` and `debug = { enable = false, level = 'info', include_code = false }`. The 16 ms eval and 4 ms frame figures are **advisory budgets**, not pass/fail thresholds.

Environment:
- Required-equivalent host: `ubuntu-latest` or `macos-latest`, Neovim 0.11 and current stable, Node 24.
- Fake LSP, fake headless engine, and fake frame source only — no visible browser, real server, image protocol, network, or telemetry.
- Run in a dedicated advisory/nightly job or a local script; after a warm-up, repeat each scenario enough times to report a median and p95. Real-browser or real-server runs are opt-in only.

How to measure:
1. Eval trigger path: instrument `StrdlEvalPre` → `StrdlEvalPost` and record synchronous main-loop time (e.g. `vim.loop.hrtime()` deltas) on the composition corpus; report median/p95 against the ~16 ms advisory budget.
2. Frame path: emit the fixed high-rate synthetic stream and record decode + queue time per frame plus dropped-frame counts; report median/p95 against the ~4 ms advisory budget.
3. Asynchrony: keep a timer tick running during eval/frame bursts. A missed tick is a **correctness failure** covered by required layers, not a performance warning.
4. Memory/soak: run a fixed-duration synthetic stream and eval burst; record peak RSS as advisory data. No RSS gate is planned.
5. Control ordering: record event order for `stop`/`pause`/`hush`/`panic` plus queued evals; ordering assertions are gating in layer 9, timing is not.

How to report:
- Publish a small table per OS / Neovim / Node with median and p95 milliseconds, drop counts, peak RSS, fixture name, and fake seed.
- Compare results to the advisory budgets and record regressions as follow-up work for WP8; **never fail a required CI job on a budget miss**.
- Include only counters and durations — no composition text and no base64 frame payloads in reports or logs.

## Definition of done for test coverage

- [ ] All required CI jobs pass on Linux and macOS with Neovim 0.11 and stable, Node 24; Node 26 is opt-in and Windows is excluded.
- [ ] Fake LSP pins the published-v1 contract and exact three settings keys.
- [ ] Config `config_version` migration/reload and protocol `strdl/1` handshake, version reporting, and unknown-version rejection are covered.
- [ ] Fake headless engine covers consent denial with no gesture before grant, `start`/`quit`/`connect`/`disconnect` transitions, `VimLeavePre` cleanup, bounded reconnect with reason-bearing status/log payloads, full handshake health output, helper-side reattach, latest-wins eval, and error/log events without a browser; visual/I-O methods remain out of WP3 scope.
- [ ] WP4 frame decode, bounded queues/drop policy, backend selection/fallback, and `visual_visibility` are covered by default-run fake-based Lua and helper specs, including the dedicated native renderer spec; no image protocol is needed for the native path.
- [ ] Draw views and full accessibility fallbacks, including textual event summary with no image backend, are covered; WP4 provides the summary baseline.
- [ ] Telescope extension is tested with a stub and the `vim.ui.select` fallback is tested separately with identical default/insert/preview actions.
- [ ] Snippet discovery metadata, trust warnings, local sample roots, and insert/undo semantics are covered, including assertions that picking never auto-evaluates.
- [ ] Project config precedence (`setup()` > project config > defaults), data-only enforcement, and recents/favorites opt-out are covered.
- [ ] Eval composition, safety, `bufnr` targeting, bounded history, `refresh_only` skip notice, auto-eval cancellation, and all five versioned `User` autocommands are covered.
- [ ] Log levels/redaction, strict control ordering, backpressure, status schema, `perf`, and `health_report` are covered.
- [ ] WAV/PNG/event export and opt-in fake OSC/MIDI are covered with no network access.
- [ ] Tutorial, dashboard, optional text objects, glossary/troubleshooting, statusline format, and `commentstring = '//'` are covered.
- [ ] Session persistence under `stdpath('data')` with opt-out, named sessions, no browser-profile persistence, and per-session cleanup are covered.
- [ ] Health distinguishes missing components, reports versions/consent, and states that no visible browser window is expected.
- [ ] Performance budgets are measured with the advisory procedure and reported without gating required CI.
- [ ] Real server, real hidden browser, real Telescope, real export, and Node 26 checks are documented as opt-in and excluded from required CI.
- [ ] No test sends data to an external service and no telemetry is emitted.
