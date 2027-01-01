# Test and CI Plan — `strdl.nvim`

**Last recorded gate (2026-12-30):** `NO_COLOR=1 make verify` passed 1342/1342
checks across 79/79 specs (Lua syntax, `tests/run.sh`, typed in-code docs,
strict JS types, 80-column Markdown, whitespace, structured health) on the next
unreleased minor candidate; helper runtime pins are in
`runtime-helper/package-lock.json` (ADR-0066). Required CI
is defined in `.github/workflows/test.yml` (Linux/macOS, Neovim 0.11/stable,
Node 24); Windows and nightly versions are advisory. Required CI run
`51065263788` passed all four required jobs at release commit `bdbfc2b`
(`v1.6.0`); required run `51343236625` passed all four jobs at release commit
`5ea3d45` (`v1.7.0`, after reruns of cancelled macOS runner jobs). Gating specs
are deterministic and local: no real browser, visible
window, real LSP server, real Telescope, network access, or telemetry. Advisory
timing and real-browser/real-server checks are opt-in and never gate CI.

Required CI uses headless Neovim, a fake LSP, a fake headless engine, and a fake
`visual_image` source. **No real browser, visible window, real Telescope
install, real server, network access, or telemetry is required for any gating
check.** Real-server, real-hidden-browser, real-Telescope, Node 26, and real
external-I/O checks are opt-in integrations. Windows is excluded from required
CI.

**Current pins (ADR-0084, ADR-0085):** `strudel-lsp-server@1.9.4` and
`tree-sitter-strudel@3.0.2`. The deterministic gate asserts these pins and the
official 3.0.2 highlight-query form. On 2026-12-10 the opt-in real LSP and ABI
checks were re-run against the installed artifacts and both passed; see the
opt-in integration section below. On 2026-12-13, after an approved opt-in
bootstrap, both checks passed again against installed `1.5.0` and rebuilt
`2.1.1`. Earlier installed-artifact results remain point-in-time evidence for
the versions current when they ran.

## Lua annotation environment (2026-12-16)

The required gate tests Lua through the Lua embedded in the supported Neovim
versions; there is no standalone Lua interpreter or language server in CI. The
"Show tool versions" step prints both `nvim --version` and the embedded Lua
version (`jit.version` / `_VERSION`) so each run records its actual runtime.
Contributors can use the repository's `.luarc.json` for editor diagnostics: it
sets `workspace.library` to `${env:VIMRUNTIME}` plus the project root, disables
third-party checks and LuaLS telemetry, and is not installed or invoked by
`make check`, `make verify` or CI. Export `VIMRUNTIME` from
`nvim --headless -c 'echo $VIMRUNTIME' -c 'qa!'` if the editor does not set it.

`make docs-check` now enforces typed LuaLS annotations in every non-vendored
Lua file and checks JSDoc `@param` names against signatures in `.js` /`.mjs`
files (`scripts/check-doc-comments.mjs`).
`tests/helper/doc-comments.test.mjs` gates the new rules with inline fixtures
that are accepted by the structural check and rejected by the typed check. The
dialect and type vocabulary are owned by `docs/DOCUMENTATION_STYLE.md`; the
phases and exit criteria are in
`docs/archive/plans/LUA_TYPED_ANNOTATIONS_PLAN.md`.

A headless type checker is not part of any gate.
[ADR-0050](adr/0050-typed-lua-tooling.md)
records the approved, measurement-only provisioning of pinned LuaLS `3.19.4`
(sha256 verified) in `/tmp/opencode/luals`. With the repository `.luarc.json`
and `VIMRUNTIME` set from Neovim, `--checklevel=Error` reported no problems and
exited `0`; `--checklevel=Warning` initially reported **1818 problems in 95
files** and exited `1`. Adding `types/strdl.lua` aliases, migrating callback
annotations and adding `---@class` declarations reduced that to **1043 problems
in 78 files**. The remainder was triaged as test-double and nil-narrowing
artifacts with no diagnostics suppressed. ADR-0050 is Accepted for an
**advisory-only** LuaLS job: `.github/workflows/test.yml` now has an
`advisory-types` job behind `workflow_dispatch advisory=true` with
`continue-on-error`, pinned LuaLS `3.19.4` and sha256 verification. It is not
part of `make check`, `make verify` or the required matrix, and has not been
dispatched here; the local 1043-finding baseline is recorded in ADR-0050.

## JavaScript annotation environment (2026-12-17)

`make docs-check` now enforces typed JSDoc in every non-vendored `.js` and
`.mjs` file: `@param` names and presence, `@returns`, type tokens from the
`DOCUMENTATION_STYLE.md` vocabulary, and `@module` agreement with the file
path. Named helpers nested inside other functions are covered too; only
anonymous callbacks passed inline remain exempt.
`tests/helper/doc-comments.test.mjs` gates those rules with inline
failures-first fixtures. The annotation sweep normalised `*` to `unknown`,
`Function` /`function` to the `Callable` alias declared in
`types/js-strdl.d.ts`, and `Object<K,V>` to `Record<K,V>`; see
`docs/archive/plans/JS_TYPED_ANNOTATIONS_PLAN.md`.

`jsconfig.json` runs TypeScript in check-only JS mode with `strict`,
`allowJs`, `checkJs` and `noEmit`. After four annotation waves the strict
baseline reached **zero findings** across all 96 non-vendored JavaScript
files. `make types-check` is now a prerequisite of `make check` and therefore
of `make verify` and the required CI matrix; the required job installs the
pinned type tools from the helper lockfile with
`npm ci --ignore-scripts --omit=optional` (ADR-0054 amendment). The pinned tools
are `typescript@6.0.3` (Apache-2.0, integrity
`sha512-y2TvuxSZPDyQakkFRPZHKFm+KKVqIisdg9/CZwm9ftvKXLP8NRWj38/ODjNbr43SsoXqNuAisEf1GdCxqWcdBw==`)
and `@types/node@22.20.1` (MIT, integrity
`sha512-EANqOCF9QFyra+4pfxUcX9STKJpCLjMbObVzljIJomAWSnuSIEAvyzEU53GaajbXJEgdh0iEcPL+DGvpUd4k1Q==`),
recorded in `runtime-helper/package-lock.json`. Local measurement on this
tree with `tsc -p jsconfig.json` reported **2192 findings in 96 files** before
the annotation sweep and **2283** after it (`unknown` is intentionally
stricter than the old `*` token). Four triage waves reduced the count to
**zero**; the final run exited `0`. These are local observations, not CI
evidence.

`.github/workflows/test.yml` also has an `advisory-js-types` job behind
`workflow_dispatch advisory=true` with `continue-on-error`. It installs the
pinned tools with `npm ci --ignore-scripts --omit=optional` (lockfile integrity
verification), runs `tsc -p ../jsconfig.json` and prints the finding count. It
is informational now that `types-check` gates `make verify`.

Dispatch run `50021757517` on branch `dev` at `bce777c` printed
`typescript 6.0.3, @types/node 22.20.1` and **`TypeScript findings: 0`**. Both
required Ubuntu jobs (Neovim 0.11.0 and stable, Node 24) and the required
macOS stable job passed with the new gate; the required macOS Neovim 0.11.0
job was still queued when this was recorded.
The push-triggered run `50021745635` for the same commit was cancelled by the
workflow's `test-${{ github.workflow }}-${{ github.ref }}` concurrency group
when the dispatch started, which is expected behavior and not a test failure.
Advisory Windows, nightly and LuaLS jobs in the dispatch run failed as
pre-existing non-gating jobs; the advisory Node 26 and TypeScript jobs passed.

## Test principles

- Test observable behavior (states, emitted events, buffer/window contents,
  protocol messages), not internal implementation details.
- Every layer must have a helper-absent path; `runtime.enable = false` and
  `provider = 'noop'` are tested explicitly.
- Fakes are deterministic and local. Composition text is never sent to an
  external service. There is no telemetry.
- Fakes mirror only the contracts in the locked decisions: published-v1 LSP
  settings/capabilities, JSON-lines helper protocol, the `visual_image` inline
  event, and the snippet pick actions.
- Timing and resource measurements are advisory unless explicitly called out as
  gating.
- Tracked Markdown prose stays within 80 columns. `make md-width-check` gates
  `make check`, `make verify` and required CI; `node scripts/md-width.mjs --fix`
  reflows prose. Tables, fenced code and atomic tokens too long to fit are
  exempt; headings are edited by hand. `tests/unit/release_spec.lua` guards the
  target and its gate membership.

## Harness baseline (WP1–WP13, historical)

```text
tests/
  run.sh                        authoritative gate; named layers and helper suite
  minimal_init.lua              local runtimepath/package.path bootstrap
  testutil.lua                  plain Lua assertions; no plenary dependency
  unit/                         config, API, eval, health, LSP, runtime, snippets,
                                Tree-sitter, and first-release contract specs
  visual/                       widget, runtime, and inline-image specs
  visualization/                renderer-free core, scheduler, and backend specs
  picker/                       Telescope-stub, fallback, and action-parity specs
  workspace/                    project config, snippet trust/state, and sample specs
  helper/                       Node protocol, engine, and visual tests
  harness/                      fake LSP/runtime, Telescope, and ui.select fakes
  fixtures/                     LSP and snippet fixtures
  integration/                  opt-in real LSP/Telescope/ABI/engine scripts
  advisory/                     local advisory timing script; excluded from gates
```

`./tests/run.sh`, `./tests/run.sh all`, and `make test` print colored `PASS` /
`FAIL` lines for each check, a status line per spec, and a final summary with
passed/failed/total check and spec counters. Failures are repeated in a final
`Failure details` section with the assertion message and a Lua traceback. Set
`NO_COLOR=1` or `STRDL_NO_COLOR=1` to disable ANSI color. `STRDL_TEST_DIR` can
point the runner at an alternate spec file or directory for harness
self-checks.

Named layers (add `visualization` for the renderer-free core):

```sh
./tests/run.sh             # all required first-release specs plus Node helper tests
./tests/run.sh all         # same as above
./tests/run.sh unit        # Lua unit specs only
./tests/run.sh lsp         # published-v1 fake LSP spec only
./tests/run.sh runtime     # runtime Lua spec plus Node helper tests
./tests/run.sh visual      # deterministic visual specs only
./tests/run.sh visualization  # renderer-free visualization core specs
./tests/run.sh picker      # Telescope-stub/fallback/action specs only
./tests/run.sh observability  # Lua observability specs plus helper metrics specs
./tests/run.sh workspace  # project config, snippet trust, and local samples
./tests/run.sh io            # local export/OSC/MIDI fakes
./tests/run.sh ux            # onboarding, text objects, statusline, history, surface-doc drift
./tests/run.sh session       # opt-in persistence, named sessions, VimLeavePre cleanup
./tests/run.sh integration  # SKIP; use tests/integration/*.sh explicitly
```

`make test-layer LAYER=<name>` delegates to the same runner. Unknown layer
names, missing paths, and directories with no `_spec.lua` files fail the runner
instead of producing a false-green summary. `make perf-advisory` runs
`tests/advisory/perf.lua` outside the runner; it never runs in `make check` or
`make verify`.

## Harness inventory

```text
tests/
  run.sh                        authoritative entry point; named layer selection
  minimal_init.lua              local runtimepath/package.path bootstrap
  testutil.lua                  plain Lua assertions; no plenary dependency
  harness/
    fake_lsp.lua                stdio fake LSP with the published v1 surface
    fake_runtime.lua            versioned JSON-lines fake helper peer
    telescope_stub.lua          minimal telescope.nvim stand-in
    ui_select.lua               recording vim.ui.select replacement
    export_sink.lua             local-only file-write recorder for exports
    midi_peer.lua               fake WebMIDI peer
    osc_peer.mjs                fake WebSocket OSC peer
    workspace_env.lua           cwd/stdpath isolation for project config tests
  fixtures/
    lsp/                        fake server and smoke input
    snippets/                   snippet discovery and trust inputs
    workspaces/                 project-local .strdl/config.json cases
  helper/
    *.test.mjs                  Node helper protocol/engine/metrics/visual specs
    run.mjs                     Node helper suite entry; STRDL_HELPER_TESTS filters suites
  unit/ visual/ visualization/ picker/ workspace/ io/ ux/ session/  deterministic Lua specs
  integration/                  opt-in real LSP/Telescope/ABI/engine scripts
  advisory/                     local advisory timing script; excluded from gates
```

The `observability` layer runs `tests/unit/observability_spec.lua` plus the
`metrics` helper suite. The `workspace` layer runs `tests/workspace/` with a
cwd/`stdpath('data')` isolation harness; the `io` layer runs `tests/io/` plus
the `io` helper suite. The `ux` layer runs `tests/ux/onboarding_spec.lua` and
`tests/ux/statusline_spec.lua`; the `session` layer runs
`tests/session/session_spec.lua` with a `stdpath('data')` stub and the noop
provider. Fakes communicate with Neovim through stdio or Lua callbacks; no
required test assumes a real Chromium process, a real LSP server, or an
installed Telescope.

---

## Layers

### 1. Config and public API unit tests

Planned files: `tests/unit/config_spec.lua`, `tests/unit/api_spec.lua`.

Verify:
- Default config shape includes `provider = 'headless'`, `config_version = 1`,
  `runtime.engine.autoplay_gesture = false` (and accepts `'prompt'`, never an
  implicit `true`), `runtime.eval.auto_eval_mode = 'refresh_only'`,
  `runtime.eval.in_flight = 'latest'`,
  `runtime.eval.fragment_context = 'definitions'`,
  `runtime.eval.should_hush = { buffer = true, fragment = false }`,
  `runtime.history.max_entries = 200`, `keymaps.enable = true`, `ui.statusline`
  /`ui.eval_marks`/`ui.eval_mark_ttl_ms`/`ui.logs`, image-only visual settings
  (`visual.enable`, `visual.inline.image_backend`, `visual.image.fps`,
  `visual.image.max_frame_bytes`), the WP8 `runtime.performance` / `debug`
  defaults, and configurable snippet dirs.
- Only the three allowed LSP settings keys survive config validation; unknown
  keys are not forwarded.
- `setup()` is idempotent; provider `custom`, `noop`, and disabled runtime are
  accepted.
- Public API presence and argument validation against the full canonical set in
  WP5, including `start` /`quit`/`connect`/`disconnect`/`grant_autoplay`,
  `visual.*`, `snippets.*`, `perf`, `health_report`, and `sessions`; commands
  are thin wrappers with no duplicated logic.
- `config_version` migration and reload: older and unknown versions migrate
  deterministically to `1` with a non-modal notice, repeated `setup()` /reload
  does not compound migration, and unknown future versions are rejected without
  silently accepting a downgrade.
- Invalid fps, frame size, severity, auto-eval mode, in-flight policy, consent
  value, and snippet dir inputs are rejected or normalized predictably; legacy
  visual keys are ignored with warnings.

### 2. Filetype and Tree-sitter tests

Planned files: `tests/unit/filetype_spec.lua`, `tests/unit/ts_spec.lua`.

Verify:
- `.strudel` and `.strdl` map to filetype `strudel`.
- ABI 15 language registration is detected; an ABI mismatch is reported as an
  error, not silently ignored.
- Only `highlights.scm` and `locals.scm` are loaded; expected captures resolve;
  overlapping `@function.method` priorities are deterministic.
- `commentstring`, folds, and incremental selection options are set without
  buffer mutation.
- `has_error()` handling on the recovery corpus; known grammar gaps are treated
  as graceful-degradation cases.
- Parser pin `3.0.2` is reflected in health/config reporting.

### 3. LSP tests with a fake server

Historical WP1–WP13 plan text; current files:
`tests/lsp/capabilities_spec.lua`, `tests/lsp/settings_spec.lua`,
`tests/lsp/diagnostics_spec.lua`; fixture `tests/fixtures/fake_lsp.mjs`. WP2
currently covers this layer through `tests/unit/lsp_spec.lua` and
`tests/harness/fake_lsp.lua`.

Verify:
- Built-in `vim.lsp` config attaches only to `strudel` buffers; `nvim-lspconfig`
  is neither required nor probed.
- The fake server's pinned v1 capability surface is respected: mappings/requests
  appear only where `client:supports_method()` allows.
- Configuration payload contains exactly `strudelLsp.diagnostics.enabled`,
  `strudelLsp.diagnostics.severity`, and `strudelLsp.inlayHints.enabled`.
- Configuration changes republish `workspace/didChangeConfiguration`.
- Diagnostics remain quiet on incomplete fixtures; disabling diagnostics or
  setting severity `off` suppresses diagnostics and derived quick fixes.
- Completion, hover, signature help, symbols, rename, code actions, folding,
  selection ranges, document highlights, call hierarchy, and semantic tokens are
  routed through the fake server without post-v1 assumptions.
- No request is issued for unadvertised methods.
- Diagnostic namespace resolution is guarded: a failed `vim.lsp.diagnostic` load
  (Neovim 0.13 iterates stubbed clients during module load) falls back to the
  registered `nvim.lsp.*` / `vim.lsp.*` namespace, and the fake v1 client now
  includes the fields that load touches. `NO_COLOR=1 make verify` passed 371
  checks across 51 specs on 2026-12-10.

### 4. Headless runtime helper and provider tests

Current files: `tests/unit/runtime_spec.lua`, `tests/harness/fake_runtime.lua`,
and
`tests/helper/{harness,protocol.test,engine.test,visual.test,metrics.test,run}.mjs`.
These run through `tests/run.sh`; no real browser, visible window, installed
helper dependencies, network, or telemetry is involved.

Verified now:
- Lua and Node protocol helpers build and decode versioned JSON-lines envelopes;
  malformed lines and unknown versions produce structured diagnostics/failures
  rather than being treated as compatible.
- The fake helper handshake reaches `ready` without audio; an unknown
  `protocol_version` leaves the Lua session in `error` without issuing
  `connect`. Health and status expose the handshake and consent state.
- The default `headless` provider reaches `ready` against a fake transport, and
  the Node dispatcher reports versions/capabilities without starting a browser.
- Explicit consent is enforced on both sides: with no grant, a manual eval that
  would start audio is downgraded to refresh-only in Lua before reaching the
  engine, so visuals still animate; the helper still refuses any
  gesture-dependent request that reaches it. `:StrdlEnableAudio`
  /`strdl.grant_autoplay()` grants per session. With `'prompt'`, an injected
  prompt is shown once on the first audio start, and a declined prompt refuses
  evaluation. `tests/unit/eval_spec.lua` asserts the downgrade and that granted
  sessions still autostart.
- `start`, `disconnect`, `quit`, and simulated `VimLeavePre` preserve or close
  the fake helper as documented; each tested transition emits
  `StrdlStatusChanged`.
- Evaluation carries an explicit `bufnr` and metadata. Latest-wins coalescing is
  covered in both Lua and Node, including the three-eval burst case where each
  superseded callback fires exactly once and stale callbacks are ignored.
- One `evalError` event produces exactly one `StrdlRuntimeError` plus one
  structured `StrdlLog`; helper-side eval failures emit one structured
  `eval_error` event.
- `custom` provider adapters and `runtime.enable = false` /`provider = 'noop'`
  are first-class, helper-absent modes.

Hardening coverage for this increment (fake-based, no browser):
- Unexpected helper exit with `runtime.reconnect = true`: bounded exponential
  retries that re-handshake and reattach the engine, with no retry after
  explicit `disconnect`, `quit`, or `VimLeavePre`.
- Reason-bearing `StrdlStatusChanged` payloads (`helper_exit`,
  `reconnect_attempt`, `reconnected`, `reconnect_retry`, `reconnect_exhausted`,
  `handshake_failed`, `protocol_version_mismatch`, `connect_failed`,
  `protocol_error`, `consent_granted`, `consent_denied`, `eval_rejected`) with
  matching structured `StrdlLog` entries and `version = 'strdl/1'`; protocol
  errors carry no payload data.
- `:checkhealth` / `health_report()` print the full negotiated handshake after
  start, and `connect` after `disconnect` reattaches the helper-side engine
  instead of relaunching Chromium.
- A hidden page with only an unavailable mirror fails `connect` with
  `engine_unavailable`; browser/page hooks are installed before navigation so
  early `strudel.log` events are not lost.
- Structured `strudel.log` DOM events become versioned `StrdlLog` envelopes, the
  hidden page emits those events from its bounded log buffer, and health warns
  when handshake package or Chromium versions remain unresolved while still
  printing capability values.
- The hidden page sets the mirror code before calling Strudel's evaluator, so an
  explicit `evaluate` request uses the supplied code rather than the empty
  editor default.

Verified for WP3 DONE:
- Real hidden-Chromium/Strudel engine startup with installed optional
  dependencies and locally vendored assets passed the opt-in
  `STRDL_REAL_ENGINE=1` smoke: `hello` → `connect` → `evaluate` (no audio
  autostart) → `quit`, with no `eval_error` event.

Out of WP3 DONE scope:
- Fragment/whole-buffer composition metadata belongs to WP5. Helper
  visual/snapshot/capture methods belong to WP4/WP9 and OSC/MIDI/I-O to WP11;
  none are WP3 DONE criteria.

The planned `get_code` /`set_code` mirror path is intentionally omitted: the
locked no-hidden-buffer decision makes each eval supply its code and
authoritative source `bufnr`.

### 5. Image-only inline visual tests

Current deterministic coverage is fake-based and local. ADR-0041 removed the
text renderer, managed windows/layouts, backend chain, geometry feed, snapshot,
summary, and accessibility glyph options; no required test expects text pattern
output.

- `tests/helper/events.test.mjs` runs through the authoritative `tests/run.sh`
  entry point and covers bounded `visual_image` forwarding (`widget_type`, local
  path, optional `seq` /`width`/`height`/`source = 'canvas'`),
  byte/dimension/widget/fps caps, and failure-isolated local PNG writes.
- `tests/visual/widgets_spec.lua`, `tests/visual/runtime_spec.lua`, and
  `tests/visual/native_img_spec.lua` run by default through `tests/run.sh`. They
  cover graphics-call detection, `visual_image` fast-event scheduling,
  successful inline image placement, zero text extmarks, failed render or
  unavailable `vim.ui.img` producing one notice and no visual, and per-widget
  cleanup. Regression coverage drives the native renderer through the event path
  with an injected fake `vim.ui.img` API, so a renderer method-signature
  mismatch cannot pass via a fake that happens to match. `native_img_spec.lua`
  verifies create/update/delete, bounded geometry, placement, and per-widget
  cleanup. On 2026-12-09 the visual layer passed 20 checks across 3 specs and
  the full gate passed 326 checks across 46 specs.
- `tests/visualization/` is the renderer-free core layer for ADR-0042/R-65.
  `core_spec.lua` verifies normalized events, timeline windows/playhead,
  viewport math, coordinate conversions, and color parsing; `scheduler_spec.lua`
  verifies single-start, deterministic stop, error reporting, and fast-event
  deferral; `backend_spec.lua` verifies the minimal backend contract and a
  recording fake; `visualizers_spec.lua` verifies roll geometry, piano-roll
  call-site behavior, punchcard draw-time windows, and the post-painter
  transformation/source-range distinction; `infrastructure_spec.lua` verifies
  bounded event history, deterministic painter ordering, shared event views,
  dirty-frame invalidation, and painter error handling;
  `geometry_visualizers_spec.lua` verifies spiral polar/pitch angle conversions,
  bounded fades, EDO labels, and polygon mode; `animate_spec.lua` verifies
  upstream smear encoding, rect/ellipse geometry, linear and radial placement,
  pure parameter transforms, and explicit session start/stop/cancellation;
  `audio_spec.lua` verifies bounded analyser normalization, trigger alignment,
  waveform segments, baseline fallback, and dB bar geometry; `editor_spec.lua`
  verifies that `pattern_events` source ranges map through `source_map` to
  reused mini-notation spans, with dedupe, entry caps, session subscription,
  stop-state teardown, and a disabled-engine guard; `capabilities_spec.lua`
  verifies injected terminal hints, explicit placeholder configuration, and
  noop/unavailable fallback without switching protocols. No renderer, image
  backend, or Neovim window is involved. On 2026-12-09 this layer passed 45
  checks across 10 specs, and the full gate passed 345 checks across 50 specs.
- `STRDL_TEST_DIR` remains available for harness self-checks and focused
  alternate spec directories.

Verify transport and rendering (image-only):
- PNG paths are local and bounded; no pixel bytes enter `strdl/1`. The helper's
  native stream is only an event pump.
- `visual_image` events received in a fast event context are scheduled before
  any buffer/window work.
- A successful render places an image for the matching widget and writes no text
  extmarks; a failed render clears that widget and emits one notice per session.
- With `visual.inline.image_backend = false` or no vim.ui.img module, zero
  visuals are rendered and audio evaluation is unchanged.
- Stop, disconnect, quit, and `VimLeavePre` clear placements; no window/buffer
  cleanup is needed.

Historical opt-in evidence (superseded visual decisions recorded for context):
- `STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh` remains the
  real engine hello/connect/evaluate/quit smoke; it no longer asserts a visual
  window frame.
- Hydra assets remain vendored locally for the hidden engine; there is no Hydra
  visual surface in Neovim. See [ADR-0021](adr/0021-hydra-local-assets.md).
- The opt-in `make real-engine-inline` now checks real canvas PNG emission
  including `_animate` and `_pitchwheel`; see the layer-10 note and the opt-in
  integration list below.

### 6. Telescope extension, fallback picker, and snippet action tests

Implemented files: `tests/picker/telescope_spec.lua`,
`tests/picker/fallback_spec.lua`, `tests/picker/actions_spec.lua`,
`tests/unit/snippets_spec.lua`; fixtures `tests/harness/telescope_stub.lua`,
`tests/harness/ui_select.lua`, `tests/fixtures/snippets/`.

The implemented local specs verify:
- With the Telescope stub installed, the `strdl` extension registers and its
  export lists snippets from configured dirs in sorted order.
- Without Telescope, `vim.ui.select` offers the same snippet set and canonical
  action labels with identical ordering and preview content — both paths are
  recorded against the same fixtures (action-parity matrix).
- Preview content uses the `strudel` filetype and matches
  `snippets.preview_lines()`.
- The default action opens a new buffer with `filetype=strudel`, runs filetype
  attach, and attaches matching fake LSP clients.
- Secondary actions insert at the cursor and show a preview only; insert is one
  undo block and preview-only leaves `b:changedtick` unchanged.
- **No pick action triggers evaluation.** The provider is replaced with an
  evaluator that fails the test if called.
- `snippets.pick`, `snippets.available`, and `snippets.register_dirs` are
  exposed on the canonical API; both picker paths call the shared snippet
  implementation.
- Configurable snippet dirs are honored; unreadable or malformed snippet files
  produce clear, non-fatal errors.

The stub implements only the registration and picker hooks the extension calls;
no real Telescope APIs beyond those hooks are assumed by gating tests. Real
Telescope installation and active highlighting with the pinned parser are opt-in
verification and passed locally; see the result below.

### 7. Evaluation composition and history tests

Implemented WP5 files: `tests/unit/eval_spec.lua`, `tests/unit/api_spec.lua`,
and the opt-in `tests/integration/real_engine_controls.mjs` described below.
Deterministic specs cover the Lua boundary; the opt-in script covers the real
hidden-Chromium evaluation/control boundary.

The implemented local specs cover scope resolution:
- A no-argument `eval()` resolves to `buffer`; explicit `buffer`, `node`,
  `line`, `selection`, and `auto` fallback are asserted, with `<leader>se`
  mapped to `auto` and `<leader>sE` to `buffer`.
- Every eval request carries an explicit `bufnr`, including fragment and
  auto-eval paths; there is no hidden synced buffer.

Composition coverage:
- Fragments include top-level declarations/imports exactly once; `$:` labels are
  preserved.
- `should_hush = false` for fragments; `true` for whole buffer.
- Unsafe composition falls back to whole-buffer evaluation with a non-modal
  notice.
- Parse-error and size-limit refusal, explicit override path, and no buffer
  mutation.
- History entries capture timestamp, `bufnr`, range, scope, provider, code,
  success, latency, and error; the buffer is bounded at `max_entries = 200`
  (oldest dropped first) and `:StrdlHistory` reflects it.

Auto-eval and concurrency coverage:
- `runtime.eval.auto_eval_mode = 'refresh_only'` (default) refreshes visuals
  without starting audio and emits a non-modal skip notice; `'autostart'` still
  **cannot start a set** — assert no set/audio-start call in either mode.
- `runtime.eval.in_flight = 'latest'`: under a burst of fake edits, superseded
  evals are cancelled and exactly one latest eval is in flight at any time; no
  concurrent eval is observed.
- Auto-eval is cancelled on `BufLeave`, `FocusLost`, panic, `stop`, and error;
  each cancellation leaves no pending eval and emits the expected status.
- Tempo mapping prefills the command line without evaluating or starting
  playback.

Feedback coverage:
- `StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`, and
  `StrdlStatusChanged` fire with documented, versioned payloads (schema
  assertions live in layer 9).
- Each `evalError` yields exactly one `StrdlRuntimeError` and one structured log
  entry, shared with the runtime layer.
- Eval extmarks appear/disappear; statusline handles disconnected and error
  states; logs open in the configured destination.

WP5 coverage is complete: deterministic specs cover eval/command/feedback
behavior, `make perf-advisory` records latency and frame-throughput
measurements, and the opt-in panic-ordering and real hidden-Chromium
evaluation/control checks are described below. Full
dashboard/glossary/troubleshooting UX is WP12 and does not gate WP5.

### 8. Health tests

Implemented file: `tests/unit/health_spec.lua`.

Verify:
- Missing parser, missing queries, ABI mismatch, missing Node/npm, missing
  `strudel-lsp-server@1.9.4`, missing helper, and missing hidden Chromium are
  reported distinctly.
- Image backend status is reported as vim.ui.img availability/configured backend
  with guidance; a missing/unusable backend produces one notice and no text
  fallback claim.
- Health explicitly states that **no visible browser window is expected** for
  the default headless provider.
- Health reports `config_version`, `protocol_version`, handshake
  versions/capabilities, and current autoplay consent state; a mismatched
  version or denied consent is surfaced distinctly rather than shown as ready.
- `:StrdlHealth` produces the same output as `:checkhealth strdl`, and
  `strdl.health_report()` returns local JSON with schema
  `strdl/health_report/1`.
- Good state reports all components ready; disabling runtime/LSP suppresses
  their process-start checks without hiding their status.

### 9. Performance, observability, and structured logging (WP8)

Implemented files: `tests/unit/observability_spec.lua` and
`tests/helper/metrics.test.mjs`, selected by
`make test-layer LAYER=observability` / `tests/run.sh observability`.
`tests/advisory/perf.lua` is the local timing tool selected by
`make perf-advisory`; it is not a gate.

Verify:
- Stable, versioned payload schemas for all five `User` autocommands
  (`StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`,
  `StrdlStatusChanged`): assert exact field names/types from the fake events,
  with schema version aligned to `config_version` and protocol `strdl/1`.
- A documented status schema feeds statusline output; disconnected, error, and
  consent-denied states are represented without inventing fields.
- Log levels `debug|info|warn|error`: `debug.enable = false` suppresses debug
  records, `debug.level` filters as documented, and `debug.include_code = false`
  redacts composition text and base64 frame payloads. With
  `include_code = true`, a one-time warning is emitted.
- `strdl.perf()` / `:StrdlPerf` report collected counters and durations in the
  documented shape; budget overruns are recorded as advisory data, never treated
  as a hard CI failure.
- Strict control ordering: `stop` /`pause`/`hush`/`panic` are applied before any
  queued eval, no eval runs after `panic` /`stop`, the helper cancel epoch
  clears a coalesced pending evaluate and skips a not-yet-started evaluate, and
  an already-started engine result is suppressed rather than reported as a set.
- Backpressure counters stay bounded under a synthetic high-rate event stream;
  frames are dropped rather than accumulating unbounded memory.
- `strdl.health_report()` emits a structured local JSON report; no test opens a
  socket or sends data externally.

### 10. Image-only inline visual coverage

Implemented files: `tests/visual/widgets_spec.lua`,
`tests/visual/pianoroll_options_spec.lua`, `tests/visual/runtime_spec.lua`,
`tests/visual/native_img_spec.lua`, `tests/visual/source_highlight_spec.lua`,
plus `tests/helper/events.test.mjs`, `tests/helper/pianoroll-window.test.mjs`,
`tests/helper/punchcard-options.test.mjs`,
`tests/helper/punchcard-parity.test.mjs`, `tests/helper/scope-frame.test.mjs`,
`tests/helper/scope-parity.test.mjs`, `tests/helper/spectrum-frame.test.mjs`,
`tests/helper/spectrum-parity.test.mjs`,
`runtime-helper/public/spectrum-frame.mjs`,
`tests/integration/real_spectrum_matrix.mjs`,
`tests/integration/real_spectrum_bars.mjs`,
`tests/helper/spiral-options.test.mjs`, `tests/helper/spiral-parity.test.mjs`,
`runtime-helper/public/spiral-options.mjs`,
`tests/integration/real_spiral_matrix.mjs`, and the hidden-page contract
assertions in `tests/helper/engine.test.mjs`. Fixtures use local temporary PNG
paths, not inline base64 payloads. The old
view/focus/accessibility/snapshot/animation/native files were removed with
ADR-0041.

Verified:
- On 2026-12-13 the two widgets without dedicated parity walks gained
  deterministic coverage: `tests/helper/animate-options.test.mjs` checks smear
  defaults, clamping, formatted options and marker stripping for the new
  `runtime-helper/public/animate-options.mjs`; `tests/helper/engine.test.mjs`
  asserts the hidden-page `_pitchwheel` painter, 200x200 frame and captured haps
  plus the `_animate` helper wiring; `tests/helper/analyser-silence.test.mjs`
  checks the new pure silence detector used for scope/spectrum baselines; and
  the opt-in `real-engine-inline` check requires a real `_pitchwheel` canvas
  frame. The piano-roll parity all-options cases now include the deprecated
  `timeframe` key. `_pitchwheel` options other than the captured haps are still
  not forwarded by the inline page, so no parity catalog claims them.
- On 2026-12-13 the opt-in real checks were re-run on the current checkout with
  Node 26.14.0 and Chromium 159: `make real-engine-smoke` passed
  hello/connect/evaluate/draw-capture/quit; `make real-engine-controls` passed
  evaluation cancellation and the mute/stop/hush panic sequence;
  `make real-engine-hydra` captured a local 160x90 frame without network access;
  `make real-engine-inline` passed 16 inline images including real canvas
  `_animate` and `_pitchwheel` frames; `make real-engine-perf` passed after a
  post-burst frame wait (140 frames, median observed eval 6 ms, no eval errors).
  `make real-pitchwheel-matrix` passed 15 settings cases with 11 visibly changed
  frames; `hapcircles` is a documented no-op in a refresh-only frame and invalid
  values match the baseline. `make real-animate-lifecycle` passed frame
  emission,
  one shared `_animate:0` key for multiple markers, and cleanup on
  `stop_visual` /`quit`; all captured PNGs were byte-identical, which is the
  pinned
  shim limitation recorded in ADR-0038, so visible animation is not claimed.
  `make perf-advisory` was repaired for the image-only runtime and re-run:
  eval p50 0.031 ms / p95 0.060 ms, frame-handle p50 0.001 ms / p95 0.002 ms,
  zero overruns, peak RSS 18268 KiB. No budgets or defaults were changed.
- Graphics-call detection covers `_pianoroll`, `_punchcard`, `_spiral`,
  `_scope`, `_pitchwheel`, `_spectrum`, and `_animate` for source rows; other
  code produces no widget. `tests/helper/logical-source.test.mjs` and
  `tests/visual/widgets_spec.lua` check that LSP-formatted chained calls
  spanning several physical lines stay one logical statement, keep all options,
  and report the graphics-call row; `tests/helper/engine.test.mjs` checks the
  hidden page uses logical statement/call scanning.
- `visual_image` events are scheduled out of fast event contexts before buffer
  work; successful renders place a matching inline PNG and write zero text
  extmarks.
- A failed render or unavailable `vim.ui.img` yields one notice, zero visuals,
  and unchanged audio state; no window or alternate backend is opened.
- Disconnect, stop, quit, and `VimLeavePre` clear images per widget/buffer.
- `:StrdlVisual on|off|toggle` is checked for gating inline frames; the retired
  `:StrdlVisualStop` /`Summary`/`Snapshot` commands and
  `strdl.visual.show/stop/summary/snapshot/visibility` APIs are checked as
  guidance-only no-ops.
- Current-note source highlight (ADR-0045):
  `tests/visual/source_highlight_spec.lua` checks that only `active` events
  decorate, exact per-token `source_range` columns are used instead of whole
  quoted strings, the earliest onset wins per token, valid hap colours produce
  bounded background groups with contrast-aware text while invalid colours fall
  back, unmapped ranges clear, fast-event ingestion is deferred to the main
  loop, plugin setup installs the `source_map` listener, session subscription
  and stop-state teardown work, and a real helper offset (`6..8` from
  `note("c4 e4 g4 b4")`) maps through `source_map` to actual extmark columns.
  `tests/helper/source-offset-map.test.mjs` guards the single-line identity
  path, two-line `stack(...)` translation, and
  `tests/fixtures/inline/multiple.strudel` with comment lines. On 2026-12-11 a
  real hidden-engine + Neovim run of that fixture placed seven marks on `c4`,
  `d3`, `bd`, `hh`, `a4`, `e3`, `d3` at their exact source columns. The hidden
  page now emits active non-onset haps and leaves `fillActive` at the painter
  default so the sounding canvas note is stroked; `tests/helper/engine.test.mjs`
  guards both. On 2026-12-15 a real-engine run of `examples/visual-demo.strudel`
  showed that chained `.color()` /`.gain()` locations could precede the
  mini-notation range in `hap.context.locations`, so `locations[0]` highlighted
  the colour argument (or the closing `)` of `note(...)`) instead of the
  sounding note. `runtime-helper/public/mini-location.mjs` now selects the
  narrowest range when transpiler mini ranges are unavailable, which is the
  mini-notation leaf, and the hidden page uses it for every `pattern_events`
  source range. `tests/helper/mini-location.test.mjs` covers the preference,
  ties and malformed/capped inputs. A real hidden-engine re-run now reports
  ranges on the mini-notation digits (`0`, `2`, `1`, `3`) rather than the colour
  token. A follow-up found that fragment evaluations with
  `fragment_context = 'definitions'` prepend variable declarations to the
  composed code, while `source_map` still offset from the evaluated fragment
  row; mini notation stored in variables therefore appeared a few columns to the
  left. `source_map.note_eval` now records the first composed line's buffer row
  as `code_start_row` and `locate` offsets from it.
  `tests/visual/source_highlight_spec.lua` adds a failures-first case that fails
  on the pre-change map and passes now. On 2026-12-15 an operator reported that
  `snippets/sine.strdl` with two identical `_pianoroll()` lines highlighted only
  the first line: `buildSourceOffsetMap` matched both generated `stack(...)`
  statements to the first identical source line. It now prefers the first unused
  line on an equal-length prefix match, falls back to the best used match when
  no unused prefix matches, and `tests/helper/source-offset-map.test.mjs` adds a
  failures-first case mapping the second occurrence to the second source line. A
  second operator run of C001 on 2026-12-15 highlighted the `2` in
  `note("<c4 e4 g4 b4>*2").gain(0.02)._pianoroll()` instead of the sounding
  note: the hidden page called `selectMiniLocation(locations)` without the
  available `repl.state.miniLocations`, so the narrowest-range fallback chose
  the width-one repeat range. A real hidden-engine probe confirmed the hap
  locations `619..621` (note) and `632..633` (repeat count), with transpiler
  mini ranges covering both. The hidden page now passes the REPL mini ranges;
  `tests/helper/engine.test.mjs` guards the call and
  `tests/helper/mini-location.test.mjs` covers the repeat-count boundary. Two
  more operator reports on 2026-12-15 completed the placement work: the
  generated C001 buffer has an em dash in a comment, so `source_map.locate`
  compared helper UTF-16 offsets against Lua byte columns and placed marks two
  columns early; it now converts code-unit offsets to byte columns with
  `vim.str_utfindex` / `vim.str_byteindex`. In `snippets/sine.strdl`, haps from
  `.s("saw")` carried the sample-name range before the note token, so the
  highlight followed `saw` instead of the mini notation; the hidden page now
  retains the generated program and passes the hap's note or sample label to
  `selectMiniLocation`, which prefers the range spelling that label. A real
  hidden-engine probe now reports note tokens on the correct rows in both
  buffers, and failures-first cases cover the UTF-8 columns, sample-name
  ordering and repeat-count boundary. A 2026-12-17 real-engine probe of the
  joint `stack(notes, drums)._pianoroll()` in `examples/visual-demo.strudel`
  found two more placement faults: `buildSourceOffsetMap` left leading
  indentation in each generated line, so the chained `.sound("saw")` /
  `.color("cyan magenta")` lines had no prefix match and their ranges collapsed
  onto the `)` of `note(...)`; and the `s("saw")` hint outranked a numeric
  `note`, so the sample name stole the mark from the sounding digit. The
  translator now trims both ends, and the hidden page prefers a numeric note as
  the label hint while sample-only haps keep their sample token; failures-first
  cases in `source-offset-map.test.mjs` and `engine.test.mjs` cover both. A
  post-fix real hidden-engine run then reported ranges on the exact digits `0`
  (`943..944`, cyan), `2` (`945..946`, cyan; `951..952`, magenta), `1`
  (`947..948`, magenta) and `3` (`949..950`, cyan), plus `bd` /`sd`/`hh`/`cp` on
  their sample names.
- Current-note extmark wizard: `scripts/extmarks-wizard.mjs` is an opt-in,
  tiered human walk over mini notation placed directly in calls and in variables
  (T1 single forms, T2 combinations, T3 chained-method traps, T4 variables, T5
  lifecycle, STRESS). It reuses `scripts/visual-session.sh` and injects a
  generated `:StrdlExtmarkProbe` that prints each source-highlight extmark as
  row, columns, covered token and group; verdicts are appended as JSONL under
  `tests/fixtures/extmarks-wizard/results/` (gitignored).
  `tests/helper/extmarks-wizard.test.mjs` gates the catalog structure,
  escalation, rendered buffers, syntax balance, probe contract, filters and CLI
  output; it never launches Neovim. The procedure and triage live in
  `docs/EXTMARKS_MANUAL.md`, and `make extmarks-wizard` is never part of `check`
  or `verify`.
- Operator extmarks walk and chord findings (2026-12-15): `make extmarks-wizard`
  recorded 30 pass, 0 fail, 0 skip and 2 note
  (`tests/fixtures/extmarks-wizard/results/2026-12-15T17-49-38-182Z.jsonl`). The
  notes were sound issues, not extmark failures: E021 played `G7` from
  `note("<Cmaj7 Am7 Dm7 G7>")` as a single very high note, and E034 made no
  sound from `note(chords).gain(0.02)`. Both cases now voice chord symbols with
  `.voicing().s("sawtooth")` and use an audible gain; a focused rerun of
  E021/E034 is still outstanding. The new `make chord-audio-parity` (owned by
  [`CHORD_AUDIO_PARITY_MANUAL.md`](CHORD_AUDIO_PARITY_MANUAL.md)) is an 11-case
  sound-and-mark wizard covering those cases and their adjacent T3/T4 patterns,
  gated deterministically by `tests/helper/chord-audio-parity.test.mjs`. No
  human verdict has been recorded for that new wizard.
- Operator extmark walk (2026-12-15): 27 cases passed; three failed. E041 and
  E042 showed that `source_map` stored numeric code and range rows at evaluation
  time, so lines inserted above the pattern left new marks on the old row until
  `:StrdlEval`. Anchors now carry row-following extmarks that `resolve` and
  `locate` read on every event; `tests/visual/source_highlight_spec.lua` adds
  failures-first cases for both the decoration row and the resolved range
  (including a deletion). E052 used `note("c4*7 e4*9 [g4 b4]*5")`, which a real
  hidden-engine probe showed emits exactly 64 events per batch, so g4/b4 were
  dropped by the helper's four-cycle cap before placement. The case now uses
  `note("c4*3 e4*3 [g4 b4]*2")` (40 events per batch, all four notes present),
  and the deterministic catalog test guards the repeat-sum bound so a future
  case cannot silently exceed the cap again. E052 then passed, but a second
  operator run still failed E041/E042: line marks that follow the buffer row are
  not enough when a line is inserted *inside* the evaluated code, because
  offsets are charged against current lines rather than the code text the helper
  saw. Anchors now also hold up to 256 per-code-line extmarks; `locate` resolves
  offsets against the recorded code line and reads that line's current row from
  its mark. `tests/visual/source_highlight_spec.lua` adds a repeated
  insert/delete case that fails without the per-line mapping (mark on row 2
  instead of 3) and passes with it.
- `_pianoroll` wrapper parity: `runtime-helper/public/pianoroll-window.mjs`
  mirrors the pinned wrapper's `cycles` /`playhead`/`overscan` query window and
  `hideNegative` onset filter, which the raw painter does not apply.
  `tests/helper/pianoroll-window.test.mjs` checks defaults, each option,
  interactions, non-finite fallbacks, bounded spans, and onset filtering with
  Fraction-like `valueOf`; `tests/helper/engine.test.mjs` checks that the hidden
  page uses the module. The `id` tag filter stays deliberately unapplied because
  captured per-widget haps carry no matching tag.
- `_punchcard` option parity: `runtime-helper/public/punchcard-options.mjs`
  drops the REPL `id` tag before creating `getPunchcardPainter` (captured haps
  carry no tag, so forwarding it filtered out every note) and keeps the pinned
  `[-2, 2]` timeframe. `tests/helper/punchcard-options.test.mjs` checks the fold
  default, tag removal, option preservation, and invalid input;
  `tests/helper/engine.test.mjs` checks the hidden page uses the helper and
  fixed timeframe. `cycles` /`playhead` remain in the options but are overridden
  by the painter timeframe and are documented as no-ops.
- `_scope` waveform parity: `runtime-helper/public/scope-frame.mjs` mirrors the
  pinned REPL widget defaults (`pos: 0.5`, `scale: 1`) and the upstream
  time-scope geometry, assigns a numeric analyser id per occurrence
  (`assignAnalyserIds`), reads bounded analyser samples with that id, and paints
  a flat baseline when samples are absent or non-finite.
  `tests/helper/scope-frame.test.mjs` checks id assignment for
  empty/option-bearing/explicit-id calls, option bounds, trigger alignment,
  baseline fallback, Float32Array samples, canvas coordinates, capped samples,
  and a fake-canvas paint call; `tests/helper/engine.test.mjs` checks that the
  hidden page uses the module instead of the rAF `draw()` loop. The
  `web.initStrudel()` transpiler does not generate widget tags, so the plugin's
  numeric ids are required: without them every analyser widget reads analyser 1.
- Clean full `make scope-parity` run (2026-12-16, gitignored
  `tests/fixtures/scope-parity/results/2026-12-16T11-25-53-326Z.jsonl`): 23
  pass, 0 fail, 0 skip, 0 note, including S002, S010, S030, S031 and S032. This
  confirms the analyser silence-helper fix, the shadowed `analyserSilent`
  removal, simultaneous-token marking on stacked source lines, and per-call
  analyser capture for two scope widgets on one line.
- Full `make scope-parity` run (2026-12-16, gitignored
  `tests/fixtures/scope-parity/results/2026-12-16T10-23-14-224Z.jsonl`): 22
  pass, 1 fail, 0 skip, 2 note after the analyser fix. S030 and S031 were
  recorded as notes because source extmarks appeared only under the first of two
  source lines while both frames rendered correctly: simultaneous haps from
  stacked lines tie on onset and the old selector always chose the first source
  range. `current_token.select_all_at` now marks every token sharing the latest
  onset, with dedupe and the entry cap; a failures-first Lua spec asserts marks
  on both rows. S032-same-line failed because the first of two `_scope()` calls
  on one source line stayed flat: both calls were captured as the full chained
  expression, so the later `analyze` control overwrote the earlier one.
  `captureWidgetPatterns` now truncates `_scope` /`_spectrum` expressions at
  their own call site; a page-contract spec guards it, and
  `make real-scope-waveform` still passes. A fresh full re-walk is pending.
- Scope analyser diagnosis corrected (2026-12-16): the earlier conclusion that
  this browser's Strudel analyser returns all-zero buffers was wrong. The hidden
  page defined a local `analyserSilent` that shadowed the imported pure helper
  and recursively called itself with the sample buffer, so every analyser was
  classified silent and every frame stayed a flat baseline.
  `runtime-helper/public/index.html` now reads time-domain samples with
  `timeSamples(id)` and passes them to the imported `analyserSilent`;
  page-contract specs guard against shadowing. `make real-scope-waveform` now
  prints
  `PASS: two scopes animate independently ({"_scope:0":26,"_scope:1":26} unique frames)`.
  The visual-matrix C005 and scope-parity S010 "environment limitation" notes
  below are superseded; those cases should be re-walked, not recorded as skips.
- Partial `make scope-parity` run (2026-12-16, gitignored
  `tests/fixtures/scope-parity/results/2026-12-16T09-38-55-648Z.jsonl`):
  S001-empty and S002-baseline passed; S010-color failed with "the waveform
  didn't movew, it stays a straght line even when audio was playing". A same-day
  re-run of `make real-scope-waveform` printed
  `FAIL: _scope:0: frame never changed; analyser id or audio consent is wrong`,
  reproducing the 2026-12-15 finding that this browser's Strudel analyser
  returns all-zero buffers while a minimal oscillator-to-analyser graph produces
  a full signal. This is an environment/audio-backend limitation, not a scope
  colour or option regression: S010 and other live waveform cases should be
  recorded as `skip` with that reason until a browser with working Strudel
  analyser output is used. **Superseded 2026-12-16:** the flat waveform came
  from a shadowed silence helper in the hidden page, not the browser;
  `make real-scope-waveform` now passes. `docs/SCOPE_PARITY_MANUAL.md` triage
  now directs operators to the canonical check before calling such a case a
  failure.
- Source marks jumping with `_scope()` (operator report, 2026-12-16): the mark
  moved back and forth when a scope call was in the buffer, while the scope
  still produced no waveform (the known analyser-environment limit).
  `assignAnalyserIds` rewrites `_scope()` to `_scope(1)`, and the injected
  bare-number range could win `selectMiniLocation` when no note label matched.
  `runtime-helper/public/mini-location.mjs` now prefers a non-numeric named
  token over numeric ranges; `tests/helper/mini-location.test.mjs` gained a
  failures-first spec for injected ids and another for repeat counts. A fresh
  scope run is needed to confirm the marks stay on note tokens.
- Highlight timing fluctuation (operator report, 2026-12-16): the mark's
  position varied erratically between batches. A headless simulation with an
  ideal 12 fps batch stream advanced monotonically, so the instability came from
  real jitter: the per-batch cycle-rate estimate and rebasing to each batch's
  relative phase. `source_highlight` now keeps an absolute playhead, smooths the
  rate with an exponential average, and corrects gently toward each batch time;
  `current_token.select_at` compares absolute haps instead of relative phases.
  `tests/visual/source_highlight_spec.lua` now uses absolute onsets and fails
  against the old selector.
- Second partial `make scope-parity` run (2026-12-16, gitignored
  `tests/fixtures/scope-parity/results/2026-12-16T09-48-08-499Z.jsonl`):
  S001-empty passed. S002-baseline was recorded as a note: "the ext marks when
  the _scope() method is in place are doing some strange things, it seems to be
  the scope's fault. the scope doesnt react to sound still". The flat scope is
  the already-confirmed analyser-environment limitation. The operator's
  follow-up probe showed one mark on the final note (`L1 c15..17 "b4"`) that
  jumped between positions instead of sweeping, while the case has
  `no_audio: true` and no set is playing. The hidden page now reports `playing`
  from the REPL state and the helper forwards it; `source_highlight.ingest`
  clears the current-note mark and stops the update loop for a stopped set. A
  failures-first Lua spec and page/helper contract specs cover the flag. A fresh
  S002 run is still needed to confirm the mark is gone.
- `_spectrum` frequency-bar parity: `runtime-helper/public/spectrum-frame.mjs`
  mirrors the pinned `drawFrequencyScope` painter from `@strudel/webaudio@1.3.0`
  (reached through vendored `@strudel/web`): `min: -80`, `max: 0`,
  `scale: 0.25`, `pos: 0.75`, `lean: 0.5`, `color: 'white'`, bounded dB
  normalization, `max(sliceWidth, 1)` bars, and a no-bar baseline frame for
  silence or non-finite data. `tests/helper/spectrum-frame.test.mjs` checks
  defaults and invalid-value bounds, dB→bar geometry, user `min`
  /`max`/`scale`/`pos`/`lean`, Float32Array samples, a 1024-bin cap, baseline
  reasons, colour painting, and that `thickness`, `speed` and `smear` change
  neither geometry nor painted pixels. `tests/helper/engine.test.mjs` checks the
  hidden page uses the helper for its own analyser id and no longer hardcodes
  `min: -80, max: 0`; the silent baseline uses the configured colour, white by
  default. This widget renders the pinned fscope snapshot, not the upstream
  scrolling `drawSpectrum()` waterfall, so a fresh canvas cannot implement
  `speed` shifting or `smear` fading.
- Required CI failure (runs 49808090889, 49798708128, 49792256953): five helper
  specs failed on macOS with "Missing runtime or Hydra assets" / "Missing
  runtime or visual assets". `session-history` and `visual-session-audio`
  generate an init by running the real session launchers, which require
  `runtime-helper/node_modules` assets absent from a fresh checkout. The
  launchers now honour test-only `STRDL_SESSION_SKIP_PREREQS=1`, set by both
  specs, to skip asset and demo checks while still generating the init.
  Reproduced with a copy of the working tree without
  `runtime-helper/node_modules`: `NO_COLOR=1 make verify` passed all checks, and
  the workflow's docs-tags/clean and shell-syntax steps passed. Production
  prerequisite checks are unchanged.
- Clean closure of `make pitchwheel-parity` (2026-12-16): the 22-pass run above
  covers every case except N032, and the focused N032 rerun recorded 1 pass, 0
  fail, 0 skip, 0 note
  (`tests/fixtures/pitchwheel-parity/results/2026-12-16T13-46-16-895Z.jsonl`).
  All 23 pitchwheel cases now have passing human verdicts across the run and
  focused reruns.
- Partial `make pitchwheel-parity` run (2026-12-16, gitignored
  `tests/fixtures/pitchwheel-parity/results/2026-12-16T13-36-02-257Z.jsonl`): 22
  pass, 1 fail, 0 skip, 0 note. N032-repeated was recorded as a failure with
  "when I add another note to the first line the ext marks on the second get
  messed up". The operator subsequently retracted it: the loops were working
  correctly, just at a slower pace in the line with fewer haps. No code change
  was made for this entry; a focused pass verdict is still needed for a fully
  clean record.
- Second partial `make pitchwheel-parity` run (2026-12-16, gitignored
  `tests/fixtures/pitchwheel-parity/results/2026-12-16T13-24-09-889Z.jsonl`): 6
  pass, 1 fail, 0 skip, 0 note. N014-thickness failed with "for large thickness
  values like 55 the pitchwheel doesnt render like in the web REPL".
  `pitchwheelOptions` silently dropped `thickness > 32`, so 55 fell back to the
  default stroke; the bound is now 200 (the canvas size), N014 uses 55, and the
  generated offline reference entry was refreshed to `[1, 200]`. Failures-first
  specs in `pitchwheel-options.test.mjs` and `pitchwheel-parity.test.mjs` cover
  the large value, `make real-pitchwheel-matrix` still passes 15 cases, and a
  real-engine PNG capture shows the thick hook. A fresh full walk is pending.
- Partial `make pitchwheel-parity` run (2026-12-16, gitignored
  `tests/fixtures/pitchwheel-parity/results/2026-12-16T13-14-27-762Z.jsonl`):
  N001-empty passed; N002-baseline failed with "the pitchwheel should render
  only a line towards the note that is being played not render all the notes in
  the mini notation simultaneously. As it is there is no animation." Upstream
  `Pattern#pitchwheel` filters haps with `isActive(time)` at paint time, but the
  hidden page called the raw painter with the whole four-cycle `widgetHaps`
  array. It now filters to active haps first; a page-contract spec guards it,
  `make real-pitchwheel-matrix` passes 15 settings cases, and a real-engine PNG
  capture shows one arm toward a single note. A fresh N002 verdict is pending.
- Full `make spiral-parity` run (2026-12-16, gitignored
  `tests/fixtures/spiral-parity/results/2026-12-16T12-28-28-564Z.jsonl`): 22
  pass, 1 fail, 0 skip, 0 note. S053-option-overload failed with "no visuals
  render though there was space made for them", and a focused rerun reproduced
  it. `require('strdl.visual.runtime').status()` reported `images = 1`,
  `widgets = 1`, `notices = 0`, so placement succeeded. A real-engine PNG
  capture was **fully transparent**: the pinned painter computes
  `to = endClipped - time + inset - padding`, and `padding: 1` exceeded each
  note's ~0.33-cycle duration, inverting every arm. The operator confirmed the
  same line renders nothing in the web REPL, so this is upstream behaviour for
  an out-of-range value, not a plugin defect. S053 and the real-matrix padding
  case now use `padding: 0.05`; `tests/helper/spiral-parity.test.mjs` asserts
  all arms have positive length, and would fail with the old value. A focused
  rerun recorded 1 pass, 0 fail, 0 skip, 0 note
  (`tests/fixtures/spiral-parity/results/2026-12-16T13-13-14-970Z.jsonl`), so
  all 23 spiral cases now have passing verdicts across the full run and the
  focused rerun.
- Clean full `make spectrum-parity` run (2026-12-16, gitignored
  `tests/fixtures/spectrum-parity/results/2026-12-16T11-41-04-465Z.jsonl`): 23
  pass, 0 fail, 0 skip, 0 note across T1 through STRESS. This closes the earlier
  partial pre-fix runs below and confirms real analyser bars, option forwarding,
  no-op keys, per-widget analyser ids and lifecycle behaviour after the scope
  analyser fix.
- Operator regression (2026-12-11): the first `make spectrum-parity` run
  (gitignored
  `tests/fixtures/spectrum-parity/results/2026-12-11T19-25-45-086Z.jsonl`)
  passed X001/X002 but failed X010-color ("red horizontal line but it does not
  move") and X011-min-max ("if the spectrum() call takes options it renders
  nothing"). The pinned REPL widget wrapper takes `(id, options, pattern)`;
  `assignAnalyserIds` injected `id` into an options object still occupying
  argument one, so upstream used that object as the analyser id and attached no
  analyser. `tests/helper/scope-frame.test.mjs` now asserts exact two-argument
  rewrites such as `_spectrum(1, { color: "red" })` and an explicit object id
  becoming `_scope(9, { id: 9, pos: 0.2 })`; these assertions fail against the
  old rewrite. A fresh-session live probe with `:StrdlEnableAudio` confirmed
  that both colour and `min` /`max` cases now produce changing frames with
  analyser data, and both opt-in real checks were re-run green (`PASS: 15
  spectrum settings cases rendered`; `PASS: two spectra animate independently`).
- Second operator run (2026-12-11): `make spectrum-parity` recorded 21 pass, 2
  fail in gitignored
  `tests/fixtures/spectrum-parity/results/2026-12-11T19-37-10-929Z.jsonl`.
  X022-invalid-values reported "nothing shows in the widget": `scale: -1` was
  clamped to zero, producing zero-height bars and only a baseline.
  X050-dense-signal reported "not rendering multiple notes like the web repl
  would": the original `<[...]*4>` pattern and check described note-event
  history, while this widget renders an instantaneous frequency snapshot.
  Invalid/out-of-range `scale`, `pos`, `lean`, `min` and `max` now fall back to
  defaults instead of collapsing the frame;
  `tests/helper/spectrum-frame.test.mjs` asserts that the exact X022 options
  produce the same bars as defaults. X050 now uses two explicit dense chords
  separated by rests with `.s("sawtooth")`, and its steps require two distinct
  bar groups plus the shared empty baseline rather than a waterfall. A
  fresh-session live probe with audio consent emitted a baseline and seven
  distinct frames for both cases; both opt-in real checks remained green.
- Third operator run (2026-12-11): `make spectrum-parity` recorded 3 pass, 1
  fail in gitignored
  `tests/fixtures/spectrum-parity/results/2026-12-11T20-07-03-323Z.jsonl`.
  X011-min-max reported "what changes is the amount of repetition horizontally,
  the height of the bars stays the same". Measurement showed the case's
  `-60..-20` dB window sat above the signal (peak around -58 dB), so it produced
  zero active bars rather than taller ones. The case now uses `-120..-60`: a
  fresh-session live probe with the exact case pattern produced 22 active bars
  with a tallest height of 50px, versus 3 active bars and 19px for the default
  window. `tests/helper/spectrum-frame.test.mjs` adds a regression asserting
  that a lowered window increases bar height and reveals more bins, while a
  window above the signal yields no bars.
- Fourth operator run (2026-12-11): `make spectrum-parity` recorded 5 pass, 1
  fail in gitignored
  `tests/fixtures/spectrum-parity/results/2026-12-11T20-14-50-661Z.jsonl`.
  X013-pos reported "the baseline was roughly in the middle of the widget, when
  audio started playing the spectrogram rendered on the upper portion". The
  silent baseline was still drawn at mid-canvas while bar geometry used the
  configured `pos`, so the two references disagreed.
  `runtime-helper/public/index.html` now draws the silent baseline at
  `spectrumOptions(options).pos` height; the default is 0.75, matching the
  fscope bar reference. `tests/helper/engine.test.mjs` asserts the new baseline
  formula, and `real-spectrum-matrix` now expects `pos` to differ from the
  default baseline hash (it printed `PASS: 15 spectrum settings cases rendered`
  after the change).
- `_spiral` option parity: `runtime-helper/public/spiral-options.mjs` mirrors
  the pinned `Ye` /`me` painter in `@strudel/draw@1.2.6` and the REPL `_spiral`
  wrapper: `size` becomes the canvas dimension (275 by default) and the painter
  receives `size / 5`; numeric settings are bounded, invalid values are omitted
  so upstream defaults apply, and the `id` tag filter is dropped for isolated
  captured haps. `tests/helper/spiral-options.test.mjs` checks defaults, option
  bounds and invalid-value fallbacks, polar point geometry, segment
  inset/padding/colour/fade/steady setup, and malformed input.
  `tests/helper/engine.test.mjs` checks the hidden page evaluates the plain
  pattern before the `_spiral()` call, attaches its own bounded painter, and
  derives the frame size from `size`. A deterministic first run of the real
  matrix failed on `inset` and `playheadColor` before that wiring; the
  option-driven hashes in the real check now prove the settings reach the
  painted frame.
- Opt-in real check: `make real-engine-inline` (`STRDL_REAL_ENGINE=1 node
  tests/integration/real_inline.mjs`) evaluates a widget fixture against the
  hidden local engine and requires real `visual_image` paths, including a
  real-canvas `_animate` frame. It also asserts that a refresh-only multi-widget
  buffer emits one canvas frame per graphics line with per-line widget keys, so
  every painter uses its own pattern rather than the stacked buffer. The helper
  contract test separately asserts that pianoroll haps are shifted into the
  current cycle so the active note is visible in every widget; the real check
  cannot inspect pixel contents. It prints `SKIP` without the
  flag/Chromium/assets and is never part of `make check`, `make verify`, or CI.
  Historical runs recorded real canvas PNG frames; those counts are
  point-in-time, not a current gate result.

Still gated/out of scope:
- No text renderer, window layout, visual snapshot, geometry feed, or
  accessibility glyph option exists to test.

Manual visual widget matrix (opt-in, owned by
[`VISUAL_MATRIX.md`](VISUAL_MATRIX.md)):
- `node scripts/visual-matrix.mjs --generate` writes 62 committed `.strudel`
  fixtures for every combination of 1–5 of the six v1.0.0 graphics calls, plus 4
  extras (repeated widget, no-widget negative, options, painter ordering).
  `_animate` is deferred while upstream `Pattern.animate` is under development;
  `--ordered --generate` writes 1236 ordered permutations into a gitignored
  directory.
- `make visual-matrix` runs a terminal wizard that opens each case with
  `scripts/visual-session.sh` (`STRDL_VISUAL_FILE`) and records human `pass`
  /`fail`/`skip`/`note` responses to a gitignored JSONL log. It is a
  human-visible boundary check, never a gate; it needs real Chromium and
  `vim.ui.img`, both opt-in and outside CI.
- `tests/helper/visual-matrix.test.mjs` is part of the ordinary helper suite and
  gates only the generator's catalog, counts, uniqueness, rendered source lines,
  and byte-for-byte determinism.
Manual multi-call-per-line walk (opt-in, owned by
[`MULTI_CALL_MANUAL.md`](MULTI_CALL_MANUAL.md)):

- Operator M001 verdict (2026-12-16): both piano rolls on one line rendered at
  the same screen row. `native_img` now gives each later call a display-only
  virtual line below the source row, hiding the source tail with a restored
  window-local conceal override and placing that call's frame below its virtual
  line. `tests/visual/native_img_spec.lua` adds a failures-first case proving
  the virtual call line, the frame rows, the unchanged buffer text, and the
  layout after `refresh()`.
- `make multi-call-wizard` walks 21 escalating cases with two to five graphics
  calls on one source line, keeping them out of the one-call-per-line matrix.
  Each case prints its expected frame count and helper `widget_key` values;
  those keys were confirmed with a real hidden-engine probe before the catalog
  was committed. `scripts/visual-session.sh` evaluates a temporary buffer, and
  verdicts go to a gitignored JSONL log under
  `tests/fixtures/multi-call-wizard/results/`.
  `tests/helper/multi-call-wizard.test.mjs` gates the catalog structure and
  buffers in the ordinary helper suite without launching Neovim. No operator
  verdict is claimed here.
- Closure run (2026-12-16): the full 21-case walk passed 20 cases, and the
  focused M032 rerun passed
  (`tests/fixtures/multi-call-wizard/results/2026-12-16T18-46-38-529Z.jsonl`).
  All 21 cases now have passing human verdicts; earlier results for M001, M012,
  M023 and M030 are superseded by the fixed runs. The deterministic gate still
  claims no visual verdict.
- Operator M032 verdict (2026-12-16):
  `const p = note(...); p._pianoroll()._punchcard()` rendered no frames.
  `captureWidgetPatterns` evaluated each call in an isolated REPL block where
  `p` was out of scope, and both widget detectors required a quoted receiver so
  no anchors were registered. Captures now carry buffer declarations into each
  evaluation, and detectors accept variable receivers. `make real-engine-inline`
  asserts both keyed frames are non-blank, and `tests/visual/widgets_spec.lua`
  asserts both anchors.
- Operator M030 verdict (2026-12-16):
  `stack(note(...)._pianoroll(), note(...)._punchcard())` emitted only the
  punchcard frame, and the operator clarified that the second argument's virtual
  line should begin just after the comma inside `stack(`. Truncating the nested
  pianoroll at its own call end left `stack(` unclosed, so its capture failed to
  evaluate. `captureWidgetPatterns` now balances unclosed delimiters and
  `make real-engine-inline` asserts distinct, non-blank frames.
  `native_img.display_dot` applies the after-comma break only to `stack(...)`;
  other enclosing calls keep the old behavior. A failures-first spec asserts the
  virtual argument text and conceal column.
- Operator M023 verdict (2026-12-16): a graphics call nested inside `.add(...)`
  broke the virtual line at the inner call, so only `._pianoroll())` moved to
  the new line. `native_img.display_dot` now walks left to the innermost
  unmatched `(` and uses the enclosing method's dot for the virtual code line,
  its segment boundary and the conceal mark; `tests/visual/native_img_spec.lua`
  asserts the full `.add(note(...)._pianoroll())` text and an unchanged source
  buffer.
- Operator M012 verdicts (2026-12-16): the spiral frame had reserved space but
  no visible PNG, and worked when `._spiral()` preceded `._punchcard()`. A
  real-engine payload comparison showed a 2,627-byte fully transparent PNG in
  the failing order versus 8,976 bytes with 35 colours in the working order.
  `captureWidgetPatterns` now strips earlier graphics wrappers from the spiral
  capture, and `make real-engine-inline` asserts a non-blank spiral frame in
  both orders. The renderer never rejected these frames, so blank-PNG detection
  belongs to the real-engine check, not the deterministic gate.
  `strdl.visual.status().frames` and `:checkhealth strdl` now report
  renderer-side outcomes (`placed`, `offscreen`, `no_buffer`, `set_failed`,
  `suspended`) with Lua specs for the withheld and failed paths.

- First partial operator run (2026-12-15, gitignored
  `tests/fixtures/visual-matrix/results/2026-12-15T13-12-16-746Z.jsonl`):
  C001–C004 passed, C005-scope failed with "when audio was sounding the scope
  didn't move at all"; no skips or notes were recorded and 118 cases remain.
  Triage found no environment skip: the session's opening eval is refresh-only,
  so granting audio alone does not start the analyser's set. The wizard steps
  and generated case buffers now require a second `:StrdlEval` after
  `:StrdlEnableAudio`. The matrix gains are also intentionally quiet (`0.02`),
  so live traces are small; `make real-scope-waveform` owns live fidelity. This
  was a human-executed verdict; no agent reproduced it in a browser. A later run
  (2026-12-15,
  `tests/fixtures/visual-matrix/results/2026-12-15T13-50-46-720Z.jsonl`) again
  passed C001–C004 and failed C005 with "after :StrdlEnableAudio the scope
  baseline did not animate". A temporary `gain(0.5)` change to the analyser
  patterns was reverted: a real hidden-engine probe showed
  `web.getAnalyzerData('time', 1)` and `('time', 2)` returning 4096-sample
  buffers whose maximum absolute value is 0, even though the audio context is
  running and the hap controls carry `analyze: 1` /`analyze: 2`. The canonical
  `make real-scope-waveform` check also failed with "frame never changed" under
  the same browser, while a minimal oscillator-to-analyser graph in that browser
  produced a full-amplitude signal. This is an environment/audio-backend
  limitation, not a matrix pattern or renderer defect; C005 should be recorded
  as a skip with that reason until a browser with working Strudel analyser
  output is used. **Superseded 2026-12-16:** the flat frames were caused by a
  shadowed silence helper in the hidden page, not the browser; see the scope
  analyser diagnosis above.
- First `make punchcard-parity` run (2026-12-11,
  `tests/fixtures/punchcard-parity/results/2026-12-11T17-20-20-782Z.jsonl`): 23
  pass, 3 fail, 1 skip. Failures: C015 (no visible white stroke), C016 (all
  notes filled), C018 (negative-onset haps still shown); C019 failed because
  smear showed no trail. Fixed by applying `hideNegativeHaps` in the punchcard
  capture, giving fill/stroke cases explicit bright colours that match the
  painter's actual stroke-colour semantics, and keeping a persistent per-widget
  canvas for `smear` (cleared on each evaluation). The parity walk is
  refresh-only, so its clock does not advance and C019 now explicitly expects no
  visible trail; a probe confirmed that repeated refresh-only frames are
  byte-identical even with smear. Real engine captures were inspected for
  C015/C016.
- Closure run of `make punchcard-parity` on 2026-12-11, after the fixes in
  `c30d417`
  (`tests/fixtures/punchcard-parity/results/2026-12-11T18-33-58-481Z.jsonl`): 27
  pass, 0 fail, 0 skip, 0 note across T1 (2), T2 (12), T3 (3), T4 (3), T5 (3)
  and STRESS (4). This includes C015-fill, C016-fill-active, C018-hide-negative
  and C019-smear, which failed or were skipped in the first run. Focused reruns
  of those four cases are in separate gitignored logs; this full run is the
  operator verdict record for R-87. The log is local-only, and the required gate
  still claims no visual verdict. After recording this evidence,
  `NO_COLOR=1 make verify` passed 454 checks across 53 specs (148 Lua files
  parsed, tracked-file whitespace clean) and `git diff --check` was clean.
- First full `make pianoroll-parity` run (2026-12-11, 27 recorded verdicts): 22
  pass, 2 fail and 3 skip. Failures were P034 (piano-roll recoloured by a
  trailing `.color()`) and P051 (frames piled up when scrolling instead of
  disappearing with their source lines); skips were P013 (no restart after
  `:StrdlQuit`), P023 (frame covered a soft-wrapped option line) and P053
  (Strudel parse error from a quoted rgba value). All four root causes were
  fixed: per-widget capture truncates at the graphics call, off-screen
  placements are deleted and restored on scroll, the parity session disables
  soft wrap, quit/start creates a fresh provider, and the stress case uses a
  Strudel-valid quoted colour. P032's two eval timeouts were transient (the case
  passed on retry) and are not claimed as fixed. Of the six focused reruns,
  P013, P023, P051 and P053 passed. P034 then showed that the punchcard must
  keep trailing `.color()` while the piano-roll must not, so truncation is now
  pianoroll-specific (verified by a real capture: blue pianoroll, red
  punchcard). P042 showed that inserting lines above the pattern left the frame
  at the old row; reserved-row extmarks now report their current position and
  `apply()` uses it for placement. Re-run evidence is recorded in the gitignored
  result log under `tests/fixtures/pianoroll-parity/results/`.
- Two highlighted tokens on a 36-note pattern (operator probe, 2026-12-16):
  `:StrdlExtmarkProbe` reported two adjacent marks in the
  `strdl_source_highlight` namespace (`g2` at c72..74 and `a2` at c75..77). Root
  cause was the mirror wrapper `patternEvents()` in
  `runtime-helper/public/index.html`: it kept `cycle`, `events` and `dropped`
  but discarded the hook's `time` and `phase`, so `source_highlight.ingest`
  never saw a timed batch and always used the multi-active fallback. The wrapper
  now forwards both timing fields, guarded by page-contract assertions in
  `tests/helper/engine.test.mjs`. The probe command is now defined by every
  controlled session (`lua/strdl/visual/extmark_probe.lua`) and listed in
  session help, so any wizard can inspect marks.
- Fast-pattern highlight policy (operator report, 2026-12-16): with many notes,
  option 1 lit two adjacent tokens at once and the mark stuttered. The full 12
  fps batch already contains all onsets for the four-cycle query window, so
  source highlighting now caches it and resolves one current token from the
  batch phase. A 30 fps update loop (`visual.source_highlight.fps`, default 30)
  advances the mark using a cycle rate estimated from consecutive batch times;
  no new protocol method, stream or event traffic is involved. Empty or
  unchanged sets still clear/skip as before.
  `tests/visual/source_highlight_spec.lua` checks one mark per batch and the
  hand-over on a tick. The shared frame scheduler's default timer cancellation
  was also fixed for Neovim 0.13's uv timer handles, which surfaced as E5101
  when the new loop stopped.
- Repeated-batch flicker (operator report, 2026-12-16): with many notes the
  highlight sometimes stuttered. Every poll used to clear the provider namespace
  and recreate the same marks; `source_highlight.ingest` now skips the
  decoration call when the resolved entries are identical to the last applied
  set, while empty batches still clear stale marks.
  `tests/visual/source_highlight_spec.lua` gained a failures-first spec that
  failed before the change.
- Intermittent highlight on long patterns (operator report, 2026-12-16): with a
  36-note pattern the last note lit up only sometimes. At the default
  `cps = 0.5` a note lasts ~56 ms while `pattern_events` are polled at 12 fps
  (~83 ms), so sampling `hap.isActive(time)` missed notes whose whole interval
  fell between polls. `runtime-helper/public/active-onset.mjs` now treats a hap
  as current when it is sounding at the poll or its onset lies in
  `(previous poll, current poll]`; the page stores `lastPatternEventTime` and
  clears it on evaluation. No extra polling, event traffic or config was added.
  `tests/helper/active-onset.test.mjs` and the page-contract assertions in
  `tests/helper/engine.test.mjs` were written first and failed before the
  change. A human check with the 36-note pattern is outstanding.
- Full `make pianoroll-parity` run (2026-12-16, gitignored
  `tests/fixtures/pianoroll-parity/results/2026-12-16T08-08-27-540Z.jsonl`): 27
  pass, 0 fail, 0 skip and 1 note. The note on P050-many-notes said source
  highlights stop at 16 notes in a mini-notation pattern. Root cause was the
  hidden page's `events.length >= 64` break in its four-cycle query: 18 notes
  per cycle dropped the last two haps before both the frame and the extmarks
  were built. The limit was raised rather than the case shrunk:
  `runtime-helper/public/index.html` now uses `PATTERN_EVENT_LIMIT = 256`
  (matching Lua's `events.MAX_EVENTS = 256`, below the helper's 512-event batch
  limit), and `visual.source_highlight.max_entries` plus
  `source_highlight.M.MAX_ENTRIES` are now 256. P050 keeps its original 18-note
  pattern and asks for marks on all 18. Failures-first specs in
  `tests/helper/engine.test.mjs` (old 64-event cap),
  `tests/helper/pianoroll-parity.test.mjs` (P050 must exceed 16 notes) and
  `tests/visual/source_highlight_spec.lua` (100 distinct tokens highlighted by
  default) each failed before the change and pass now. A focused P050 rerun with
  the raised cap is still outstanding; the other 26 verdicts and the rest of
  this run are passing.
- Human run on 2026-12-11: after the parity visibility fix the user caught
  images leaking into another tmux window on window switch. `FocusLost`
  /`FocusGained` suspension was added and the user confirmed clean switching
  (images vanish in the other window and return on focus).
  `tests/visual/native_img_spec.lua` covers the delete/retransmit cycle.
- Human run on 2026-12-11: the first two non-negative parity cases failed with
  "visuals didn't render" and frames offset left of the source line. Three
  causes were fixed: the renderer used column one instead of `screenpos().col`;
  the generated case buffers put instructions before the pattern, pushing it
  off-screen in a short pane; and the catalog's `gain(0.02)` became
  `globalAlpha = 0.02` in the painter, making notes effectively invisible.
  Parity patterns no longer use `gain()` (refresh-only evaluation starts no
  audio), and a shared outline config fills notes in high-contrast colours with
  a bright stroked active note. After the first two fixes the user re-ran
  `P002-baseline` and `P010-cycles` and both passed; the visibility fix was
  verified by a real hidden-engine capture. `tests/helper/*-parity.test.mjs`
  asserts the command comments, pattern-first buffers, no gain modifier, and the
  outline config.
- Progressive piano-roll parity walk (opt-in, owned by
  [`PIANOROLL_PARITY_MANUAL.md`](PIANOROLL_PARITY_MANUAL.md)):
  `make pianoroll-parity` runs `scripts/pianoroll-parity.mjs --run`, a 27-case
  wizard whose tiers escalate from a single frame through single options,
  combinations, multiple widgets, and edit/lifecycle checks to a final stress
  tier. The human records `p` /`f`/`s`/`n` verdicts in a gitignored JSONL log
  under `tests/fixtures/pianoroll-parity/results/`.
  `tests/helper/pianoroll-parity.test.mjs` gates the deterministic half: tier
  order, strict complexity increase, unique ids, per-case steps/check/pattern,
  filtering, and deterministic `--list` output. No visual verdict is claimed by
  the required gate; a human must execute the wizard.
- Progressive scope parity walk (opt-in, owned by
  [`SCOPE_PARITY_MANUAL.md`](SCOPE_PARITY_MANUAL.md)): `make scope-parity` runs
  `scripts/scope-parity.mjs --run`, a 23-case wizard with the same tier
  structure. Baseline cases run without audio grant; waveform cases need
  `:StrdlEnableAudio`. `tests/helper/scope-parity.test.mjs` gates the catalog,
  buffers, syntax balance, filters, and stable `--list` output. Human verdicts
  go to gitignored `tests/fixtures/scope-parity/results/`; the required gate
  claims no visual verdict.
- Progressive spectrum parity walk (opt-in, owned by
  [`SPECTRUM_PARITY_MANUAL.md`](SPECTRUM_PARITY_MANUAL.md)):
  `make spectrum-parity` runs `scripts/spectrum-parity.mjs --run`, a 23-case
  wizard covering baseline, `min` /`max`/`scale`/`pos`/`lean`, colour, the three
  no-op keys, explicit ids, mixed widgets, edits/lifecycle, and stress.
  `tests/helper/spectrum-parity.test.mjs` gates tier order, strict complexity,
  buffers, syntax balance, filters, and stable `--list` output. Human verdicts
  go to gitignored `tests/fixtures/spectrum-parity/results/`; the required gate
  claims no visual verdict.
- Progressive spiral parity walk (opt-in, owned by
  [`SPIRAL_PARITY_MANUAL.md`](SPIRAL_PARITY_MANUAL.md)): `make spiral-parity`
  runs `scripts/spiral-parity.mjs --run`, a 23-case wizard covering baseline,
  `size` /`inset`/`stretch`/`steady`/`fade`/`cap`/`thickness`/colours,
  combinations, explicit ids, mixed widgets, edits/lifecycle, and stress.
  `tests/helper/spiral-parity.test.mjs` gates tier order, strict complexity,
  buffers, syntax balance, filters, and stable `--list` output. Human verdicts
  go to gitignored `tests/fixtures/spiral-parity/results/`; the required gate
  claims no visual verdict.
- Progressive punchcard parity walk (opt-in, owned by
  [`PUNCHCARD_PARITY_MANUAL.md`](PUNCHCARD_PARITY_MANUAL.md)):
  `make punchcard-parity` runs `scripts/punchcard-parity.mjs --run`, a 27-case
  wizard covering fold, layout, colours, fill/stroke, negative haps, the `id`
  /window no-ops, multiple widgets, edits, and stress.
  `tests/helper/punchcard-parity.test.mjs` gates tier order, complexity,
  buffers, syntax balance, filters, and stable `--list` output. Human verdicts
  go to gitignored `tests/fixtures/punchcard-parity/results/`; the required gate
  claims no visual verdict.

### 11. Workspace, snippets, and samples (WP10)

Implemented files: `tests/workspace/config_spec.lua`,
`tests/workspace/snippets_spec.lua`, `tests/workspace/samples_spec.lua`; harness
`tests/harness/workspace_env.lua`; fixtures `tests/fixtures/workspaces/`,
`tests/fixtures/snippets/`.

Verify:
- Precedence is explicit `setup()` > project-local `.strdl/config.json` >
  defaults, including after reload; project config is data-only and executes no
  code.
- Deterministic snippet discovery (sorted, stable ids) with optional
  `// @strdl title|tags|description` metadata; malformed files yield clear
  non-fatal errors.
- Trust warning appears for snippets outside configured/local dirs and requires
  explicit acceptance before loading.
- Recents/favorites are stored under `stdpath('data')` and disappear when opted
  out.
- Insert/undo semantics match layer 6: one undo block, no unrelated buffer
  mutation; preview-only never changes `b:changedtick`.
- `samples('local:')` resolves a local sample root and populates the same
  picker/fallback path; no network request is recorded while browsing.

**Verification:** `NO_COLOR=1 tests/run.sh workspace` passes 18 checks across 3
specs for precedence/version rejection/structured logging/reload/opt-out, stable
snippet ids/metadata/trust, accepted-root loading, strict deny, symlink escape
rejection, recents/favorites persistence, local sample discovery,
Telescope/fallback parity, command delegation, and status documentation.
Existing layer-6 assertions cover insert-undo and no-auto-eval; opt-in real
Telescope and real LSP checks were not re-run for this increment.

### 12. Export and external I/O (WP11)

Layer files: `tests/io/export_spec.lua`, `tests/io/osc_spec.lua`,
`tests/io/midi_spec.lua`; harness `tests/harness/export_sink.lua`,
`tests/harness/osc_peer.mjs`, `tests/harness/midi_peer.lua`; Node suite
`tests/helper/io.test.mjs`.

Verified:
- WAV export produces valid local bytes via the fake `renderPatternAudio()` path
  and reinitializes audio afterward; playback state is usable in the fake
  engine.
- PNG snapshot reuse (layer 10) and event-log JSON export contain only
  structured, redacted event fields.
- OSC is off by default: the fake `osc_peer.mjs` records zero connection
  attempts until explicitly enabled; when enabled, configured host/port are
  honored.
- WebMIDI is off by default: the fake `midi_peer.lua` records zero access
  requests until explicitly enabled.
- Audio knobs `maxPolyphony`, `multiChannelOrbits`, `audioDeviceName`, and
  `disableWorklets` are forwarded in `hello` /`connect` and ignored safely by
  `noop` /`custom`.
- Runtime `io` settings reach the helper in `hello` and `connect`, so the Lua
  gate and helper capability/gate agree for a real headless session.
- No export or I/O test contacts a network service, device, or emits telemetry.

**Verification:** `NO_COLOR=1 tests/run.sh io` passes 21 checks across 4 specs
(6 Lua export, 4 Lua MIDI, 3 Lua OSC, 8 Node helper). `NO_COLOR=1 make verify`
passes 211 checks and 0 failures across 30 specs. Real WAV rendering and real
OSC/WebMIDI devices are opt-in and outside the required gate.

### 13. Onboarding and editor UX (WP12)

Layer files: `tests/ux/onboarding_spec.lua`, `tests/ux/statusline_spec.lua`.
Both
run headlessly with local buffers and no audio, consent grant, helper, or
Telescope install.

Verified:
- The tutorial is an offline, read-only `strdl://tutorial` cheatsheet buffer
  with a `strdl-tutorial` filetype, every registered `:Strdl` command and
  default shortcut, and buffer reuse; `api.tutorial()` delegates to it. The
  sidebar Tutorial float renders the same lines.
- The dashboard reports session, state, provider, consent, auto-eval, and mute
  in a reusable `strdl://dashboard` buffer; `api.dashboard()` /
  `api.overview()` delegate to it and include the status snapshot.
- `ic` / `ac` text objects compute inner and around fragment bounds, select a
  linewise range, stay opt-in, and do not overwrite an existing `ic` mapping.
- The statusline renders state/provider/LSP/eval/pending/reconnect/error/audio/
  mute/visual tokens, accepts a state string, shows `audio:prompt` without
  implying a grant, can be disabled, and delegates through
  `strdl.statusline.render`.
- History is formatted into quickfix by default and into a `strdl://history`
  scratch buffer when `ui.logs = 'scratch'`.

Still covered elsewhere or manual: glossary/troubleshooting prose is checked by
documentation-consistency specs; `commentstring` after snippet insertion is
covered by layer 11; interactive window focus behavior remains a manual check.

### 14. Session persistence and multi-session (WP13)

Layer file: `tests/session/session_spec.lua`. It stubs `vim.fn.stdpath('data')`
with a temporary directory and uses the noop provider, so no helper or Chromium
process is launched and no real user data is written.

Verified:
- `session.persist` defaults to `false` and `persistence.save()` refuses writes
  while disabled with an explicit `persistence disabled` reason.
- With the opt-in enabled, state writes a versioned, session-scoped JSON file
  under `stdpath('data')/strdl/sessions/`, carries `config_version` and the
  session name, round-trips supplied fields, and returns no state for an
  unsaved session. `persistence.delete()` removes only the named file.
- `strdl.session.save/load` delegate to the persistence module.
- Named sessions are addressable and listed; quitting one leaves another
  ready, and `api.start({ session = ... })` reuses an existing session instead
  of creating another.
- A simulated `VimLeavePre` quits the owned default session and all named
  sessions, dropping consent state. No browser profile is persisted.

Still gated or deferred: real helper/Chromium process reaping in a multi-session
scenario is an opt-in integration concern; shared-clock / multi-instance sync
remains deferred P2+ and is documented as such. `strdl.sessions()` stays an
experimental listing even though `strdl.session.list()` is stable.

### 15. Tooling bootstrap (ADR-0023)

Layer file: `tests/unit/bootstrap_spec.lua`. The gate injects fake runners,
parser installers, verification callbacks, and `vim.ui.select`, so no npm
install, parser build, or network access occurs.

Verify:
- The plan derives both exact pins from `config.lua` and targets the user data
  prefix.
- A confirmed run invokes one npm install command, builds the parser once, and
  restarts the LSP only after success.
- Missing prerequisites, npm failures, and cancellation stop the run with
  explicit reasons and no install command.
- `lsp.config()` uses the bootstrapped binary when present, while default-path
  specs stub `lsp_bin()` so machine state cannot change their outcome.
- `make bootstrap` is opt-in and excluded from `check`, `verify`, and CI.

---

## Fixtures

### Composition corpus

- Small representative `.strudel` patterns.
- Method chains and mini-notation strings.
- Explicit relative imports and `$:` labels.
- Template strings with `${...}` and all grammar-accepted comment forms (`//`,
  `/* */`, `--`).

### Syntax-gap and recovery corpora

- Object shorthand/destructuring, rest/spread arguments, `&&` /`||`/`??`, and
  default imports are expected to produce parse errors under the pinned grammar;
  tests verify graceful handling, not successful parsing.
- Unfinished calls, unterminated strings, missing delimiters, incomplete arrow
  functions, and errors adjacent to valid declarations.

### Synthetic visual fixtures

- Bounded `visual_image` events with local temporary PNG paths, `widget_type`,
  optional `seq`, `width`, `height`, and `source = 'canvas'`.
- Injected image renderer that records successful placements and failures; no
  real image protocol or browser is used.
- High-rate inline image bursts to exercise helper caps and backpressure without
  a browser.
- Graphics-call fixture code covering the seven recognized widget names.

### Workspace, config, and export fixtures

- Project-local `.strdl/config.json` cases: valid, legacy `config_version`,
  unknown version, malformed, and code-bearing content that must be ignored as
  data only.
- Snippet files with and without `// @strdl title|tags|description` metadata,
  plus one untrusted directory case for the trust warning.
- Local sample-root tree for `samples('local:')` resolution and browsing.
- Export sink outputs: expected WAV bytes, PNG snapshot, and event-log JSON with
  redacted fields.

### Fake contracts

- `fake_lsp.mjs`: pinned v1 capability surface, exact settings assertions,
  deterministic diagnostics.
- `fake_headless_engine.mjs`: versioned JSON-lines subset for handshake,
  connect/evaluate/control/log/error/status, gesture-consent recording, and
  per-session `start` /`quit`/`connect`/`disconnect` ownership tracking.
- Fake inline image source: bounded `visual_image` events with local PNG paths
  for widget detection, placement, and failure paths.
- `osc_peer.mjs` / `midi_peer.lua`: opt-in fakes that record zero attempts until
  explicitly enabled.

---

## Offline reference data (R-62)

- `tests/unit/reference_spec.lua` covers lazy loading, name and synonym lookup,
  cursor anchoring, bounded hover context, safe failure on missing data, and
  opt-in provider registration through `editor.interactions.collect`.
- `tests/helper/reference.test.mjs` covers the generated dataset's version,
  source/license attribution, transformation note, bounded entry/field counts,
  and exclusion of CodeMirror, MIDI, motion, OSC and csound entries plus the
  console-debugging `print` name. Since R-93 it also asserts that the four
  user-facing `draw` methods (`pianoroll`, `pitchwheel`, `spiral`, `wordfall`)
  are present with `draw/` provenance, the Visual category, the `visualization`
  tag and bounded fields.
  Dataset v2 is generated from the vendored live REPL docs: it keeps tags,
  argument types, return types and both `s` examples, and includes the related
  `soundAlias` entry. It also asserts that HTML prose becomes structured text
  (the `note` description keeps its paragraph and list lines with no stray
  spaces before commas), that HTML entities such as `&lt;` are decoded, and
  that the `n` example keeps Strudel's `<0 1>` alternation syntax. Generation is
  opt-in via `make reference-refresh`; no install or network access occurs in
  `make check` or `make verify`.
- `tests/visual/runtime_spec.lua` asserts that `visual_image` events received in
  a fast event context are scheduled before any buffer/window work, and that a
  successful render writes no text extmarks. A historical instrumented run
  recorded 314 successful image renders and zero inline ASCII marks before the
  text path was removed.
- The only inline backend is `vim.ui.img`; current tests assert successful
  placement, per-widget cleanup, and that a failed render or unavailable module
  yields one notice and zero visuals. No float window or text fallback exists.
- Default hover output is unchanged when `editor.providers.reference` is false;
  the provider appends context and never replaces LSP hover.
- On 2026-12-09 `NO_COLOR=1 make check` passed 376/376 across 52 specs,
  `NO_COLOR=1 make verify` passed, the helper reference suite passed 1/1, and a
  second `make reference-refresh` reproduced the same data checksum. A real-LSP
  comparison remains opt-in and is not recorded here.
- On 2026-12-13 the dataset was refreshed to v2 from the public Strudel REPL
  docs (Strudel 1.2.5) with the user's approval; provenance is recorded in
  `runtime-helper/public/vendor/@strudel/reference/PROVENANCE.md` and ADR-0039.
  `tests/unit/reference_spec.lua` asserts that `s` detail carries tags,
  `Synonyms`, argument types, `Returns Pattern` and both examples;
  `tests/unit/sidebar_spec.lua` asserts the same fields in the hover float and
  that its height matches the rendered line count. Both tests were confirmed
  to fail against the v1 dataset. `NO_COLOR=1 make verify` passed 513 checks
  across 53 specs, `make verify` passed, and `git diff --check` was clean.
- On 2026-12-13 malformed v2 descriptions and examples were fixed. The old
  generator collapsed every whitespace run, inserted spaces where `<code>` tags
  were removed (`c, bb`), stripped Strudel's `<...>` pattern syntax from code
  examples (`.n("<0 1>")` became `.n(" ")`), and left entities such as `&lt;`
  undecoded. The prose converter now preserves paragraph and list breaks and
  decodes entities, examples are passed through verbatim, and `reference.wrap`
  wraps each source line separately. New assertions in `reference.test.mjs` and
  `reference_spec.lua` reproduce all three symptoms on the old data. The helper
  runner passed the new case, the standalone `reference_spec.lua` passed 8/8,
  and `NO_COLOR=1 make check` passed 518 checks across 53 specs.

### Upstream draw visual methods (R-93, 2026-12-16)

`node scripts/build-reference.mjs` regenerated `lua/strdl/data/reference.json`
offline from the already-vendored `live-docs.json`: 542 entries, Visual 11
(seven curated inline widgets plus `pianoroll`, `pitchwheel`, `spiral`,
`wordfall`). No new package, network fetch, protocol method or config key was
introduced; provenance and the exclusion rationale are in the ADR-0039
amendment. `print` is excluded as console debugging and `draw/` provenance is
retained for the included methods.

Failures-first evidence: before the generator change,
`STRDL_HELPER_TESTS=reference node tests/helper/run.mjs` failed the Visual count
and `pianoroll` lookup, and `sh tests/run.sh tests/unit/reference_spec.lua
tests/unit/sidebar_spec.lua` failed the Visual count, the upstream lookup and
the
sidebar `Visual (11)` header. After the change the same commands passed 5/5
helper checks and 416/416 Lua checks; adding the hover case then passed
254/254 in the standalone reference run. The sidebar Reference tab and
`:StrdlReference` are covered by `tests/unit/sidebar_spec.lua` and
`tests/unit/reference_picker_spec.lua`; editor hover resolution of an upstream
draw method is covered by `editor.interactions.collect` in
`tests/unit/reference_spec.lua`.

`NO_COLOR=1 make verify` then passed 790 checks across 55 specs with docs-check
and health green, and `git diff --check` was clean. Re-running
`node scripts/build-reference.mjs` produced the same `reference.json` checksum
(`d335c037d41699f096fa914b5c87e2e61f7a2dc70a6990352c12e289cced2a56`), so the
regeneration is deterministic offline.

## Native resource sidebar (R-63)

- `tests/unit/sidebar_spec.lua` covers opt-in config validation, section
  rendering from real reference entries, category/resource row mapping, pinning,
  filtering, right-hand placement without stealing focus, cleanup, and the
  disabled-mode refusal. No third-party plugin, browser, network, or image
  backend is involved.
- The Reference accessor and `category` field are covered by the existing
  `reference_spec.lua` and `reference.test.mjs` suites. On 2026-12-13 the
  sidebar stopped truncating the catalogue: a regression builds the real v2
  data and asserts one icon-prefixed row per entry (531/531), a folder-icon
  category row for every category, that collapsing a category hides only its
  rows, and that the `o` mapping folds it once. Pattern folders carry the same
  folder icon, and reference method rows use the optional devicons path with
  the built-in fallback. `NO_COLOR=1 make check` passed 525 checks across 53
  specs after the change. On the same date the top row gained `<Left>`
  /`<Right>`
  tab selection with `<CR>` confirmation, and `##` headers gained a bold accent
  highlight. `sidebar_spec.lua` asserts the header and tab extmarks, that arrows
  move the selection without changing the section and wrap, that `<CR>` confirms
  it, and that arrows off the tab row still move one character. Float titles
  and `##` sub headings use extmarks in the hover namespace, and example floats
  call `strdl.ts.start` on their buffer; the deterministic gate stubs that call
  because its isolated `XDG_DATA_HOME` has no parser, while a local run with the
  pinned parser confirmed `ts_highlight` is active. The default width is 54,
  asserted to equal the rendered tab row length. `p` /`P` file previews are
  covered with stubbed workspace files: a non-focusable float opens on the file
  row, follows the cursor to the next file, leaves focus in the sidebar so arrow
  keys still move, and toggles closed on a second press. A manual wizard run on
  2026-12-13 recorded 17 pass / 6 fail; the six failures were traced and fixed:
  real `getmousepos()` keys for tab clicks, `/ <CR>` clearing the filter plus
  immediate hover refresh and insert-mode cleanup, resources as floats,
  left-edge
  mouse-drag resize, a generated chain call for methods without examples, and a
  built-in fuzzy picker when Telescope is absent. The final gate passed 538
  checks across 53 specs. The pinned header is covered by a regression that
  finds the two-line overlay showing the sidebar buffer, asserts it displays the
  exact tab row and ─ separator plus the selected-tab extmark, clicks a pinned
  tab to switch sections, and confirms the overlay survives scrolling and closes
  with the sidebar.
- On 2026-12-13 float documentation gained generic key-label highlighting.
  `tests/unit/sidebar_spec.lua` asserts that `source:` and `Synonyms:` in detail
  floats, `Waveform:` /`Alias:` in sound floats and `Config path:` /`Current:`
  in
  settings hover floats carry `StrdlConsoleKey` extmarks on the label only, that
  values stay plain, and that typed `## Arguments` keys keep their own float
  groups. A narrow-float regression covers a label wrapped alone on its line;
  `tests/unit/reference_picker_spec.lua` asserts the same label highlight in the
  built-in picker preview. These regressions were confirmed to fail with the
  highlight calls disabled. `NO_COLOR=1 make verify` passed 598 checks across 54
  specs and `git diff --check` was clean.
- `tests/unit/api_spec.lua` asserts that `strdl.sidebar` is the canonical
  namespace and that `:StrdlReference <word>` delegates through it. The
  regression was confirmed to reproduce the pre-fix `attempt to index field
  'sidebar'` command error.
- `:StrdlReference [word]` is the only entry point; no default mapping is added,
  and example-copy actions are asserted to target scratch buffers rather than
  evaluating content.
- On 2026-12-09 `NO_COLOR=1 make check` passed 382/382 across 53 specs and
  `NO_COLOR=1 make verify` passed. No plugin, dependency, browser, network, or
  image backend was installed or required.
- All human-facing terminal output shares one colour policy. Node scripts use
  [`scripts/wizard-colors.mjs`](../scripts/wizard-colors.mjs); shell scripts use
  [`scripts/terminal-colors.sh`](../scripts/terminal-colors.sh). Colour is on
  when stdout is a TTY, `NO_COLOR` or `STRDL_NO_COLOR` disables it, and
  `FORCE_COLOR=1` enables it for captured output. Wizards colour case headings,
  checks, warnings, prompts and summaries; opt-in integration checks colour
  SKIP/INFO/PASS/FAIL labels; session launchers colour errors and status lines;
  the documentation check and reference generator colour their summaries.
  The wizard palette is semantic: blue marks structure (walk headers, tiers and
  case labels), cyan marks identifiers and paths, yellow marks checks and
  warnings, magenta marks notes, dim marks secondary text, and the verdict
  legend colours each key with its outcome colour. Case catalogs, generated
  buffers, generated Lua and JSONL verdicts stay plain, so deterministic specs
  remain byte-for-byte stable. Regression specs live in the `wizard-colors` and
  `terminal-colors` helper suites.
- Manual UX checklist (R-73, opt-in, not a gate):
  `node scripts/sidebar-manual.mjs --run` (`make sidebar-manual`) walks
  thirty cases. Each case opens an isolated Neovim through
  [`scripts/sidebar-session.sh`](../scripts/sidebar-session.sh) (sidebar
  enabled, runtime disabled; no install, browser, or network). The isolated
  config hides user plugins, so
  [`scripts/devicons-path.sh`](../scripts/devicons-path.sh) optionally exposes
  an already-installed nvim-web-devicons from the data directory (or
  `STRDL_DEVICONS_PATH`); a missing plugin leaves the built-in text icons.
  `STRDL_SIDEBAR_ICONS=0` keeps icons off. `STRDL_SIDEBAR_WIDTH` and
  `STRDL_SIDEBAR_COLUMNS` let a case set the sidebar and screen width; the
  four-column case uses 98 and 120. Then the wizard asks for
  `pass` /`fail`/`skip`/`note`; responses go to a gitignored JSONL log. All
  interactive wizards also accept
   `r` / `relaunch` to reopen the current case without recording a verdict or
   advancing; `--no-launch` repeats the case details instead. The
  next case and its commands print before Neovim opens and again after it
  closes (Neovim's alternate screen can erase the first print). Each step
  opens a generated `.strudel` buffer containing only that case's commands in
  comments; the full command list stays in
  [`tests/fixtures/sidebar/checklist.strudel`](../tests/fixtures/sidebar/checklist.strudel).
  S001–S010 cover: right-hand open without focus change; a word-argument popup
  that does not open the full sidebar;
  hover detail with `<CR>` opening the doc in the code window; resource guides
  with
  no retired command, including the Info and health, Dashboard and Tutorial
  report
  floats, their `S` scratch splits, whole `<leader>` shortcut highlighting and
  the full-window Help reference; `i` example inserted at the code cursor
  without evaluation; `/` filter; `follow_cursor`; `q` /`WinClosed`;
  stop-status/`VimLeavePre`; and the disabled-mode refusal. S011–S015 cover tab
  switching by `<Tab>` /`<`/`>`/click (digits now count for `j` /`k`), opening a
  pattern without evaluating, the local
  sound bank plus display-only network map names, the read-only console, and
  validated session-only settings edits with safe actions, including the
  `sidebar relative_numbers` row and the `n` toggle. S016 checks the
  LSP-style `K` / `CursorMoved` hover on reference rows and tabs; S017 checks
  resizing the right-hand split with normal window commands and mouse drags;
  S018 checks the `:StrdlReference` picker preview and the `<C-i>`
  insert-example mapping; S019 checks that `:StrdlVisual on|off|toggle` flips
  the reported visual state while eval stays audio-only. S020–S022 cover tree
  expand/collapse with `<Tab>` still switching tabs, local marker and preview
  behaviour, and focus restoration with a stable width and code-window file
  opening; S023 exercises optional devicons file rows, the built-in glyph
  fallback, and icon-row activation without evaluation. S024 checks the
  pinned tab row, separator, a single Current block and footer while content
  scrolls; S025 checks `j` /`k`/`G`
  useful-row navigation, skipped group labels and the pinned Current rows; S026
  checks two-step float
  dismissal with `q` and `K` -only reopen; S027 checks the width-driven
  one-to-four method-column layout, column-aware `<Left>` /`<Right>`, `<CR>`,
  `K`, `i` and resize reflow; S028 checks grouped settings, `More Settings`
  folding, hover, validation, `Zen Mode` and `Reset Settings`; S029 checks the
  local audio-device picker; S030 checks `p` /`P` file preview. S001–S023
  were also refreshed to match implemented behaviour (detail opens in the
  code window, `i` inserts at the cursor, filtering by tag and method call,
  full hover documentation, Live set rows, tree arrows and tab-row arrows).
  `tests/helper/sidebar-manual.test.mjs` asserts that every case id and its
  coverage keywords are present, that the wide case sets width 98 and 120
  columns, and that the session forwards those switches. `--list` prints
  ids, `--only` and `--resume` select or resume cases, and `--no-launch`
  records reviews without opening Neovim. The refreshed steps for S001,
  S004, S007, S015, S024 and S025 were executed by an operator in the
  2026-12-15 full walk recorded below. The historical operator runs below
  predate these additions. On 2026-12-12 a partial opt-in run
  recorded S001–S004 (3 pass, 0 fail, 0 skip, 2 note) in
  [`2026-12-12T10-44-40-086Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-12T10-44-40-086Z.jsonl);
  a second run covered all 22 cases (18 pass, 2 fail, 2 skip, 7 note) in
  [`2026-12-12T11-09-52-467Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-12T11-09-52-467Z.jsonl).
  The two failures were fixed with regressions; the open notes were addressed
  in later 2026-12-15 passes and R-73/R-84/R-92 are closed below.
- On 2026-12-10 `NO_COLOR=1 make verify` passed 385 checks across 51 specs with
  the new sidebar assertions; the new test was confirmed to fail against the
  pre-change sidebar in a temporary overlay. The manual checklist above was
  executed on 2026-12-15 with all cases passing, superseding this earlier
  status.
- A later 2026-12-10 fix made `:StrdlVisual on` start the runtime image bridge
  that `visual.enable = false` leaves disabled at setup. The regression tests in
  `tests/visual/runtime_spec.lua` and `tests/visualization/editor_spec.lua` were
  confirmed to fail against the pre-fix checkout in a temporary overlay: the
  facade test reported `image bridge starts with the facade: expected true,
  got false`, and the editor test reported a missing `set_enabled`. After the
  fix `NO_COLOR=1 make test` passed 376/376 checks across 51 specs. A second
  fix routed repeated-widget frames to their own occurrence anchor; both the
  facade test and the real inline check were extended. A third fix refreshed
  edited frames in place using the frame sequence instead of recreating a
  cached image.nvim object, then reduced per-frame flicker by invalidating the
  backend transmit cache in place instead of deleting the placement; those
  regression tests failed against the pre-fix checkout.
  `tests/unit/eval_spec.lua`
  now covers save-triggered eval enabled by default: one whole-buffer
  manual-style
  eval after `BufWritePost`, no eval after disabling, and no eval for
  non-Strudel
  buffers; the config-driven gate, command, and API delegation are covered in
  `eval_spec.lua` and `api_spec.lua`. The
  The curated `tests/fixtures/inline/widgets/` set adds single-widget, simple
  combination, and stress cases; `tests/visual/widgets_spec.lua` asserts that
  the seven single cases cover every graphics method and that the stress cases
  layer five, seven, and repeated widgets on distinct source rows. The final
  `tests/unit/lsp_spec.lua` also asserts the two buffer-local quick-start
  mappings and their start→audio→visual callback order. The final gate passed
  385/385 checks across 51 specs. `tests/unit/filetype_spec.lua` also proves
  the core Strudel mappings are installed on `FileType` without an LSP client,
  and `tests/visual/runtime_spec.lua` proves a visual toggle from a fast event
  is deferred to the main loop before touching the image bridges.
- Tabbed sidebar (R-84, ADR-0043): `tests/unit/sidebar_spec.lua` covers
  `default_section` validation, the five-tab row, section dispatch, bounded
  patterns/sounds/console output, display-only network map names, validated
  session-only settings edits, and
  row-specific LSP-style hover. The hover test asserts editor-relative placement
  left of the split and that a `CursorMoved` autocmd opens it immediately; the
  mouse mapping is asserted to tolerate an empty `getmousepos()` result;
  `tests/unit/api_spec.lua` covers `strdl.sidebar.set_section` and the
  `:StrdlSidebar <section>` command path. No dependency, install, network, or
  protocol change is involved. The interactive tab checklist is recorded in
  `tests/fixtures/sidebar/checklist.strudel` and `scripts/sidebar-manual.mjs`.
- Sidebar relative line numbers (R-84, ADR-0043): `tests/unit/sidebar_spec.lua`
   asserts `reference.sidebar.relative_numbers` defaults to `true`, rejects a
   non-boolean value, and applies `relativenumber` (with `number` off) at open.
   Regressions cover the `n` mapping, `strdl.sidebar.toggle_relative_numbers()`,
   the editable Settings row, and `Reset Settings`; the note-wrapping and
   skip-navigation cases were updated for the extra overview row. Focused run:
   `NO_COLOR=1 sh tests/run.sh tests/unit/sidebar_spec.lua tests/unit/config_spec.lua`
   passed 310/310 checks across 3 specs; `NO_COLOR=1 make check` passed
   659/659 checks across 54 specs with docs coverage on 225 files. No
   dependency, install, network, helper protocol or config file is involved.
- Web REPL settings parity (R-84, ADR-0043 amendment):
  `tests/unit/sidebar_spec.lua` adds three failures-first cases for grouped row
  rendering with advanced rows folded, `More Settings` /`Hide action
  buttons`/`Zen Mode` toggles, validated audio edits (boolean toggle, number
  prompt with rejection of `0`, device name set and empty-input clear),
  `Reset Settings`, and `(read-only)` markers on browser-only rows.
  `tests/unit/config_spec.lua` asserts the three audio paths are
  session-settable, validation rejects `0` polyphony without mutating config,
  and unmapped audio keys stay read-only. Before implementation the same specs
  reported 3 failed (audio group not rendered, orbits row missing, `config.set`
  refusing the audio path); afterwards they reported 234 passed / 0 failed via
  `NO_COLOR=1 sh tests/run.sh tests/unit/sidebar_spec.lua tests/unit/config_spec.lua`.
  No dependency, install, network, helper protocol or hidden-page setting is
  involved.
- Neo-tree-like native sidebar (R-92, ADR-0047): `tests/unit/sidebar_spec.lua`
  adds three failures-first cases for the directory tree (expansion survives a
  section switch, nested folders stay collapsed, bounded output), local extras
  (exactly one fakeable `git status` call, `M` /`?` markers, open-buffer
  diagnostic markers that clear with the buffer, text icons, and a soft failure
  when git is unavailable), and window QoL (`winfixwidth`, focus restoration on
  close, and `<CR>` opening a file in the code window rather than the sidebar).
  Before implementation the same spec reported 13 passed / 3 failed (16
  checks); afterwards it reported 16 passed / 0 failed. The two manual notes
  added two more failures-first regressions (15 passed / 2 failed), and the
  final spec is 17 passed / 0 failed via
  `NO_COLOR=1 sh tests/run.sh tests/unit/sidebar_spec.lua`. No dependency,
  install, network, protocol, or config change is involved. On 2026-12-12
  `NO_COLOR=1 make verify` passed 497/497 checks across 53 specs, `git diff
  --check` was clean, and the health report was green. The opt-in manual
  checklist was executed twice on 2026-12-12. The first run recorded S001–S004
  (3 pass, 0 fail, 0 skip, 2 note) in
  `tests/fixtures/sidebar-manual/results/2026-12-12T10-44-40-086Z.jsonl`; the
  second recorded all 22 cases (18 pass, 2 fail, 2 skip, 7 note) in
  `tests/fixtures/sidebar-manual/results/2026-12-12T11-09-52-467Z.jsonl`.
  S007-follow failed because `vim.defer_fn` returns a uv timer handle that was
  stopped with `vim.fn.timer_stop` (`E5101`); all sidebar timer stops now use a
  handle-aware helper, with a regression that reproduces the CursorMoved error.
  S011-tabs failed because a non-tab `<LeftMouse>` re-fed the same mapping and
  recursed; clicks now place the cursor directly, and the isolated sidebar
  session enables mouse explicitly. The first run's notes (word-popup
  formatting, return keybinding from Resources guides) were fixed earlier. Of
  the second run's notes, S003/S005/S014/S016/S021 were addressed: floats wrap
  long lines, `<CR>` opens the full doc in the code window, `i` inserts an
  example at the code cursor without evaluating, console values use one
  `key: value` per line, and git markers get distinct highlight groups. S013
  (scratch buffers hiding the sidebar) is now fixed: local/synth snippets open
  in the code window with a `q` mapping back, network maps open only a float,
  sound names are highlighted as keys, and custom maps can be added for the
  session. Regressions check the sidebar keeps its buffer, no scratch buffer is
  opened for maps, and custom maps clear on shutdown. S015 (mute explanation)
  was later resolved in the 2026-12-15 walk recorded below, where all S001–S030
  cases passed and R-92 was closed. Regressions also cover cursor hover only on
  reference
  rows, `<` / `>` / `<S-Tab>` section cycling, `?` keybind help closing on q and
  cursor movement, `S` split opening, the default width fitting the tab row
  with a separator, and optional devicons with a local fallback.
- On 2026-12-13 a fresh opt-in run recorded S001-open `fail` ("the `?` does
  nothing") in
  [`2026-12-13T10-35-28-261Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-13T10-35-28-261Z.jsonl).
  Entering the keybind help float emitted a `CursorMoved` at the initial cursor
  position, and the `once` autocmd closed the float before it could be read.
  `M.show_keys()` now ignores that initial event and closes only after a real
  cursor move; a failures-first regression in `tests/unit/sidebar_spec.lua`
  was confirmed to fail against the pre-fix code. `NO_COLOR=1 make verify`
  passed 509/509 checks across 53 specs and `git diff --check` was clean. The
  checklist needs a fresh operator run (`--resume` skips only passes, so
  S001-open will be retried).
- On 2026-12-13 a second opt-in run recorded 4 pass, 2 fail, 0 skip, 1 note,
  with S003-detail and S006-filter `fail` in
  [`2026-12-13T10-41-13-050Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-13T10-41-13-050Z.jsonl).
  The S003 note reported long example lines breaking mid-word or ending in
  `@` padding: `hover` used `open_preview`, which enabled `wrap` but neither
  wrapped the lines nor set `linebreak`, unlike `M.detail` / `M.example`. The
  preview now uses the same bounded word wrapping, grows its height with the
  wrapped lines, and breaks any residual long word on whitespace. The S007
  note clarified that S006 was searched as `gain()`, which the plain substring
  filter could not match. `/` now normalizes a method-call form (`gain()`,
  `.gain()`) to the bare name before filtering and shows the effective query.
  Failures-first regressions in `tests/unit/sidebar_spec.lua` were confirmed to
  fail against the pre-fix code. `NO_COLOR=1 make verify` passed 513/513 Lua
  checks across 53 specs, 143/143 helper checks, the health report, and
  `git diff --check`. The checklist needs a fresh operator run for S003 and
  S006.
- On 2026-12-13 the sidebar filter was extended so a function's synonyms are
  search keys and matching is case-insensitive fuzzy (in-order characters).
  `/` now opens a one-line `strdl://sidebar/filter` float whose
  `TextChanged` /`TextChangedI` autocmd refreshes the catalogue on every change;
  Enter applies and Esc or `<C-c>` restores the pre-prompt filter.
  `tests/unit/reference_spec.lua` covers name, synonym, case, fuzzy and empty
  queries; `tests/unit/sidebar_spec.lua` covers live narrowing, apply and
  cancel. These regressions were confirmed to fail against the pre-change code
  (the old `vim.ui.input` path also blocked the headless spec until stubbed).
- Example text in sidebar floats is wrapped at complete Strudel calls. A
  formatter-style pass splits a line with several chained methods into one
  method per line, and the wrapper keeps each call (parentheses and quoted
  strings) whole instead of hard-splitting it. `tests/unit/sidebar_spec.lua`
  covers chain formatting in the example float, a call wider than the float
  that must stay intact, and hover-preview chain boundaries; all three were
  confirmed to fail against the pre-change code. `NO_COLOR=1 make verify`
  passed 521/521 checks across 53 specs, the health report, and
  `git diff --check`. A real-data spot check rendered `wt`, `warp`,
  `compressor`, `s` and `note` examples with no call split.
- Reference picker: `tests/unit/reference_picker_spec.lua` covers filtering,
  formatted rows, plain-title preview, action validation, the `<C-i>`
  insert-example path, and the Telescope extension export. `:StrdlReference`
  uses the shared picker with a `vim.ui.select` fallback and never records a
  workspace recent for reference entries.
- On 2026-12-14 an operator ran `make sidebar-manual` at HEAD `e1948df`: 19
  pass, 11 fail, 0 skip, 4 note. Results are in
  [`2026-12-14T08-12-30-789Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-14T08-12-30-789Z.jsonl).
  Failures: S003-detail (reference doc open/highlight, `q` and mouse),
  S006-filter (clearing an applied filter), S007-follow (missing Current
  section), S012-patterns (playback/audio consent and `_animate()` visuals —
  an operator expectation outside this negative check, which runs with
  `runtime.enable = false`; real audio and visible animation remain R-76 and
  R-91/ADR-0038),
  S013-sounds (`q` closes the sidebar instead of the float), S015-settings
  (missing action/active-option feedback), S016-hover (float overlaps the
  wrapped sidebar line), S018-reference-picker (fallback select and `i` insert
  after filtering), S023-devicons (icons toggle does not reach nerd-font rows),
  S026-float-dismissal (`p` preview and arrow-triggered reopen), and
  S029-audio-device (`i` filter input). The notes also request `d` /`n` file
  actions in the patterns tree. These are outstanding operator findings; no
  fix or verdict is claimed here.
- On 2026-12-14 the ten in-scope findings were fixed with failures-first
  regressions in `tests/unit/sidebar_spec.lua`,
  `tests/unit/audio_devices_spec.lua`
  and `tests/unit/reference_picker_spec.lua`: S003 detail buffers now open as
  highlighted markdown and `q` restores the original code buffer; mouse clicks
  on reference method rows open the doc; S006 ignores the deferred `TextChanged`
  from the filter prompt's own prefill; S007 renders a bounded `Current` section
  for the pinned word; S013 finds sound and word floats even when hover is nil
  (the old `ipairs` over window ids stopped at the first nil); S015 marks action
  words and active choice values with `StrdlSidebarAction`; S016 keeps a
  two-column
  gap between hover floats and the sidebar; S018 normalizes call-form queries,
  keeps the prompt cursor at the end, and selects after filtering; S023 uses
  ASCII glyphs when `reference.sidebar.icons = false`; S026 reopens dismissed
  hovers only with `K`, not arrows; S029 keeps the audio-device filter cursor at
  the end of the query; sidebar keyboard navigation still centers rows that
  would sit under the pinned footer, while hover and scroll events keep the
  viewport where the wheel left it; and pattern opens retry with `:noswapfile`
  on E325 instead of raising an error.
  `scripts/sidebar-manual.mjs` now states the S012 negative
  scope and the `K` -only dismissal rule, and its helper keywords were updated.
  `reference.sidebar.follow_cursor` now defaults to `true`, so the Current row
  follows the code cursor after the existing debounce in a normal
  `:StrdlSidebar`
  session as well as in S007; a headless isolated-session reproduction printed
  `FT=strudel`, `PIN=note`, and the rendered Current row.
  `NO_COLOR=1 make verify`
  passed 647/647 checks across 54 specs, docs coverage passed 225 files,
  `git diff --check` was clean, and health was green. The earlier S012 verdict
  was an expectation mismatch about playback/audio in a negative check that
  runs with `runtime.enable = false`; the `d` /`n` file-action note (S021) is
  left as a separate feature request. A fresh operator `make sidebar-manual`
  pass/fail run was completed on 2026-12-15 with all cases passing, which closed
  R-73/R-84/R-92.
- On 2026-12-14 a second operator `make sidebar-manual` run recorded 11 pass,
  1 fail, 0 skip, 1 note, in
  [`2026-12-14T10-24-17-642Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-14T10-24-17-642Z.jsonl).
  S012-patterns failed on layout rather than consent: after the sidebar had
  been resized almost to the full editor width, `S` left the original code
  window one column wide. `open_pattern()` now reserves 20 columns for each
  side of a `vsplit`, taking the space back from an overly wide sidebar before
  the edit; a failures-first regression asserts both code panes stay usable
  after a wide drag. `NO_COLOR=1 make verify` passed 647/647 checks across
  54 specs, docs coverage passed 225 files, and health was green.
- On 2026-12-14 a third operator `make sidebar-manual` run recorded 5 pass,
  1 fail, 0 skip, 0 note, in
  [`2026-12-14T10-50-41-076Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-14T10-50-41-076Z.jsonl).
  S006-filter failed on the cancel path after a clear: `<C-c>` restored an
  empty filter instead of the last applied query. Clearing with `/` and an
  unedited Enter left the catalogue empty, and the next `open_filter()` used
  that empty filter as the cancel restore point. `open_filter()` now keeps the
  cleared query as the restore point while the catalogue is unfiltered, and
  `setup()` / `shutdown()` reset that value. A failures-first regression in
  `tests/unit/sidebar_spec.lua` covers apply, clear, then `<C-c>` /`<Esc>`
  restore and was confirmed to fail against the pre-fix code with the active
  filter empty rather than the expected query. `NO_COLOR=1 make verify` passed
  651/651 checks across
  54 specs, docs coverage passed 225 files, `git diff --check` was clean, and
  health was green. A fresh operator verdict is still required for S006.
- Reference descriptions such as `fm` kept the vendored JSDoc's soft line wraps
  as hard newlines in `lua/strdl/data/reference.json`, so floats broke sentences
  mid-line. `scripts/build-reference.mjs` now gives `<br>`, `<li>` and closing
  list tags a distinct break sentinel, joins source soft wraps with spaces and
  keeps only paragraph, list and `<br>` breaks. The dataset was regenerated from
  the vendored docs; `note` and `transpose` keep their list items and paragraph
  boundaries. Reference detail no longer pre-wraps at 72 columns, and float
  wrapping rebalances a short trailing row so a lone word is not orphaned.
  `tests/helper/reference.test.mjs` and two failures-first regressions in the
  Lua specs cover `fm`, `s`, `fmdecay` and narrow float output.
  `NO_COLOR=1 make verify` passed 659/659 checks across 54 specs, docs coverage
  passed 225 files, `git diff --check` was clean, and health was green.
- On 2026-12-14 an operator `make sidebar-manual` run recorded 6 pass, 1 fail,
  0 skip, 0 note, in
  [`2026-12-14T11-38-57-751Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-14T11-38-57-751Z.jsonl).
  S007-follow failed because the pinned Current block appeared twice: once in
  the header overlay and once in the scrollable catalogue. With relative line
  numbers enabled by default, the number gutter left the content split narrower
  than the pinned rows, so those rows wrapped and spilled below the overlay
  even though the overlay height is measured in buffer rows. `M.open()` now sets
  `wrap = false` on the content split, giving one screen row per buffer row.
  A failures-first regression asserted the content `wrap` option and the last
  pinned row's screen position and failed before the fix (`expected false, got
  true`). A tmux reproduction showed the duplicate at the default width and its
  disappearance with `nowrap`. A fresh operator verdict is still required for
  S007.
- On 2026-12-14 an operator `make sidebar-manual` run recorded 18 pass, 3 fail,
  0 skip, 0 note, in `2026-12-14T13-14-37-172Z.jsonl` (operator-held; not in the
  workspace).
  S018-reference-picker lost typed queries: `render()` rewrote the prompt row,
  whose own `TextChanged` fired another render in a loop, and a strict `^> `
  parse reset the query when the first keystroke landed before the prefix. The
  fallback picker now writes the prompt once, redraws only the result rows,
  guards the autocmd with the buffer changed tick, and accepts unspaced
  queries; a pseudo-terminal reproduction confirmed `n` /`nt` narrow the list.
  Its preview now replays pinned Tree-sitter captures on example lines through
  the shared `sidebar.highlight_examples`, matching the other floats.
  S019-visual-gate replaced the code buffer with `strdl://info` and offered no
  way back: `api.show_info()` now maps `q` /`<Esc>` in the report to restore the
  buffer that was current before the call. S021-extras showed no new git marker
  after a save because the sidebar never listened for writes: a trusted
  `BufWritePost` on `.strudel` /`.strdl` now refreshes the patterns tree.
  Failures-first regressions in `tests/unit/reference_picker_spec.lua`,
  `tests/unit/api_spec.lua` and `tests/unit/sidebar_save_spec.lua` failed before
  each fix. `NO_COLOR=1 make verify` passed 682/682 checks across 55 specs,
  docs coverage passed 226 files, `git diff --check` was clean, and health was
  green. A fresh operator verdict is still required for S018, S019 and S021.
- An operator reported that the Settings note and the right-aligned `Reset
  Settings` row were clipped at the right edge. The content split sets `wrap =
  false`, and relative numbers (on by default) reserve four gutter columns, so
  rows laid out at the full window width lost their last characters. Settings
  rows now use `sidebar.content_width()`, which measures the live gutter and
  reserves four columns before the window exists; the note wraps to that width
  and `Reset Settings` is right-aligned within it. A failures-first regression
  asserts both rows fit the text area at the default width. The three
  right-alignment assertions now derive the expected row from `content_width()`
  instead of the window width, and the pinned-header test sets an explicit
  window height so it no longer inherits a short split from an earlier case.
  `NO_COLOR=1 make verify` passed 683/683 checks across 55 specs, docs coverage
  passed 226 files, `git diff --check` was clean, and health was green.
- On 2026-12-14 a second operator `make sidebar-manual` run recorded 28 pass,
  2 fail, 0 skip, 5 note, in `2026-12-14T16-40-28-921Z.jsonl` (operator-held;
  not
  in the workspace).
  S018-reference-picker could fuzzy search but not select: insert-mode
  `<C-i>` typed a literal `i` and the prompt kept focus. Enter now commits the
  filter and leaves the picker open, with normal-mode `j` /`k`, `<CR>` and
  `<C-i>` for navigation and actions. S020-tree lost the code window when a
  pattern opened from the tree was closed, leaving the sidebar full width; the
  opened buffer now maps `q` back to the buffer it replaced. The five notes
  were addressed: the filter row is skipped by `j` /`k`, `h` /`l` step between
  reference method columns instead of folding (`o` remains the fold key),
  inserting a sound closes its hover or sound float, `n` /`d` create a pattern
  file or folder (the relative-numbers toggle moved to `N`), and file previews
  highlight Strudel source. Failures-first regressions in
  `tests/unit/reference_picker_spec.lua` and `tests/unit/sidebar_spec.lua`
  failed before each fix. Focused Lua specs (`sidebar`, `reference_picker`,
  `api`, `sidebar_save`) passed 347/347 checks.
- For S011 the sidebar now numbers only navigable rows. `M.build()` caches the
  rows that `j` /`k` can stop on, and a `statuscolumn` expression renders the
  cursor row's ordinal and each other stop's distance from it; layout rows get
  no number. `relativenumber` stays enabled so Neovim invalidates the custom
  column on cursor movement, while the expression replaces the built-in digits.
  A failures-first regression checks that a layout row is blank, the next stop
  is labelled 1 and the fifth stop 5, and a pty check confirmed the gutter
  updates after cursor moves. Focused Lua specs passed 347/347 checks.
- On 2026-12-15 a full capability audit compared `lua/strdl/sidebar.lua` with
  all 30 wizard cases. Stale expectations were corrected: `N` (not `n`) toggles
  relative numbers, `o` /`<CR>` folds but `h` /`l` only step method columns, and
  digits are motion counts rather than tab shortcuts. Coverage was extended to
  the Snippets/Samples resource rows, `s` /`S` splits, the Help-reference split,
  all three Settings action rows, prompt cancellation, save-refresh of the
  patterns tree, reference-row devicons, navigable-row statuscolumn numbering,
  the `strdl://sidebar/sound` scratch buffer, and the `strdl.sidebar`
  open/focus/entry-point contract. The generated fixture, sidebar setting
  prose, `doc/strdl.txt` and `CHANGELOG.md` were reconciled. Failures-first
  coverage was added in `tests/helper/sidebar-manual.test.mjs` (new coverage
  needles plus a stale-token guard) and `tests/unit/release_spec.lua` (stale
  help token). `NO_COLOR=1 make verify` passed 691/691 checks across 55 specs,
  docs coverage passed 226 files, `git diff --check` was clean, and health was
  green. No operator walk is claimed by this audit.
- On 2026-12-15 an operator ran `make sidebar-manual`: 26 pass, 4 fail, 0 skip,
  4 note, in
  [`2026-12-15T09-28-13-378Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-15T09-28-13-378Z.jsonl).
  All S001–S030 cases were executed by a person; none was skipped or recorded
  without launching Neovim. The failures were S017-resize (a native mouse drag
  bypassed the 36-column clamp), S018-reference-picker (no visible selection
  feedback after Enter) and S021-extras/S030-file-preview (one cause: captures
  were placed on unwrapped source rows while the float displayed wrapped
  lines). The notes covered hover-float relative numbers (already off), a stale
  git marker after a later save (now covered by a regression), sound floats
  staying open when leaving the sidebar, and the S018 feedback. `sync_width()`
  now applies `clamp_width` to the window as well as state; the fallback picker
  defines and uses `StrdlPickerSelected` for the selected row; `open_preview`
  maps the source code row through wrapping and `M.highlight_code` reads the
  display buffer; `WinLeave` closes the sound float. Failures-first regressions
  were added in `tests/unit/sidebar_spec.lua` and
  `tests/unit/reference_picker_spec.lua`, plus the clean-save transition in
  `tests/unit/sidebar_save_spec.lua`. Focused specs passed 353/353 checks. The
  four failed manual cases still need fresh operator verdicts; no new walk is
  claimed by these code changes.
- A follow-up operator pass re-ran five cases in separate logs: S017-resize and
  S030-file-preview passed; S013-sounds passed with the new `WinLeave`
  dismissal;
  S018-reference-picker still failed with "couldn't insert the selected
  reference
  entry", and S021-extras still failed because wrapped `//` comment rows in a
  preview picked up Strudel code captures. `<C-i>` is now mapped in insert mode
  as well as normal mode, so the insert action no longer depends on committing
  the query first. Wrapped rows that came from a comment source line are tracked
  through `wrap_float_lines_indexed` and receive a `StrdlFloatComment` mark
  instead of parser captures. Failures-first regressions were added in
  `tests/unit/reference_picker_spec.lua` and `tests/unit/sidebar_spec.lua`.
  Focused specs passed 355/355 checks. Fresh operator verdicts for
  S018-reference-picker and S021-extras were recorded later on 2026-12-15; see
  the final sidebar entry below.
- On 2026-12-15 an operator re-ran S017-resize and S018-reference-picker in
  [2026-12-15T11-05-51-828Z.jsonl](../tests/fixtures/sidebar-manual/results/2026-12-15T11-05-51-828Z.jsonl)
  and
  [2026-12-15T11-06-31-955Z.jsonl](../tests/fixtures/sidebar-manual/results/2026-12-15T11-06-31-955Z.jsonl).
  S017 passed; S018 failed with "I couldn't inssert the selected reference entry
  from the picker". A pseudo-terminal reproduction showed that Enter commits the
  query, `j` /`<Down>` move the selection, and `<C-i>` inserts an example when
  the
  selected row has one, but the first `nt` result (`isControlName`) has no
  example: `<C-i>` only emitted an INFO notice and changed no text. The picker
  now falls back to the sidebar's generated chain call for entries without a
  documented example, and its rows carry `params` so placeholders derive from
  the argument types, matching the S005 `i` contract. Failures-first regressions
  cover both row shapes, `M.load` and the fallback picker's `<C-i>` mapping, and
  failed before the fix. A PTY check confirmed `<C-i>` now inserts
  `.isControlName("")` on that row. `NO_COLOR=1 make verify` passed 710/710
  checks across 55 specs, docs coverage passed 229 files, `git diff --check` was
  clean, and health was green. A fresh operator verdict for S018 was recorded
  later on 2026-12-15 (pass); see the final sidebar entry below.
- On 2026-12-15 an operator re-ran the two remaining sidebar cases:
  S018-reference-picker passed in
  [`2026-12-15T11-27-32-336Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-15T11-27-32-336Z.jsonl)
  and S021-extras passed in
  [`2026-12-15T11-28-59-019Z.jsonl`](../tests/fixtures/sidebar-manual/results/2026-12-15T11-28-59-019Z.jsonl).
  Together with the full 2026-12-15 walk and the five-case re-check, every case
  S001–S030 now has a passing human verdict; no case is skipped or pending.
  R-73, R-84 and R-92 are marked `Done` in
  [`ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md). The
  deterministic gate was green at each fix (`NO_COLOR=1 make verify` passed
  710/710 checks across 55 specs, docs coverage 229 files, `git diff --check`
  clean, health green). No new walk is claimed by this documentation closure.
- On 2026-12-15 the agent-side R-75 release-artifact work was completed. A
  `v1.0.0` section was added to `CHANGELOG.md` with the compatibility pins and
  known limitations. `make clean` followed by `make docs-tags` was run and the
  then-tracked `doc/tags` was regenerated with no content change. On 2026-12-17
  the generated file was removed from version control and gitignored, so it is
  no longer part of the release artifact. `NO_COLOR=1 make
  verify` passed 710/710 checks across 55 specs, docs coverage passed 229 files,
  `git diff --check` was clean and health was green on that candidate tree. On
  2026-12-17 the local dependency tree was aligned with the CI install
  (`npm ci --ignore-scripts --omit=optional --prefix runtime-helper`) and
  `NO_COLOR=1 make verify` was re-run at candidate code commit `4637d1c`:
  841/841 checks across 58 specs, docs coverage 259 files, types and Markdown
  width clean, health green and `git diff --check` clean. Required run
  `50034124982` at the same commit passed all four Linux/macOS, Neovim
  0.11/stable and Node 24 jobs with advisory jobs skipped. R-75 is closed on
  this evidence. The release commit `9ac5298` passed the same four required
  jobs in run `50039003366` (attempt 2); the first attempt's macOS stable job
  was cancelled after about 15 minutes with no logs, so the full matrix was
  re-run. The `v1.0.0` tag and GitHub release were then published with explicit
  operator approval, closing R-75.

---

## Opt-in real integration checks

These are documented but **not required for CI**. Each requires an explicit
opt-in variable and locally installed dependencies. No script installs software
or contacts a network service. Interactive manual sessions (`make dev-session`
and `make visual-session`) are also outside the gate: `visual-session` is an
interactive image-only inline check for observation, not assertion.

- `tests/integration/real_lsp.sh` (`STRDL_REAL_LSP=1`): use the published pinned
  `strudel-lsp-server` (currently `@1.9.4`); open a local fixture; assert client
  attach, exact settings keys, and a `textDocument/documentSymbol` response.
  Full completion/diagnostics UX remains covered by the deterministic fake.
  Historically this check passed against pinned `1.0.0` and, advisory only,
  `1.1.0`. An advisory run against the local `1.2.0` checkout (the same contract
  as `1.2.1`) attached with the exact three settings keys and answered
  `documentSymbol`. On 2026-12-03 the opt-in check also passed against the
  **installed `strudel-lsp-server@1.2.1` ** binary under
  `stdpath('data')/strdl/npm/node_modules/.bin/`: PASS, exact settings and
  `documentSymbol`. On 2026-12-04 it passed against the **installed
  `strudel-lsp-server@1.3.0` ** binary at the same path after the opt-in
  bootstrap refresh:
  `PASS: published-v1 server attached with exact settings and answered documentSymbol`.
  On 2026-12-10 it passed against the **installed `strudel-lsp-server@1.4.0` **
  binary at `stdpath('data')/strdl/npm/node_modules/.bin/strudel-lsp-server`:
  `PASS: published-v1 server attached with exact settings and answered documentSymbol`.
  On 2026-12-13 it passed against the **installed `strudel-lsp-server@1.5.0` **
  binary at the same path after an approved opt-in bootstrap:
  `PASS: published-v1 server attached with exact settings and answered documentSymbol`.
  On 2026-12-22 it passed against the **installed `strudel-lsp-server@1.6.0` **
  binary at the same path after an approved targeted install:
  `PASS: published-v1 server attached with exact settings and answered documentSymbol`.
  This closes roadmap R-74.
- `make bootstrap` (explicit opt-in, ADR-0023/ROADMAP R-02): installs the pinned
  LSP into `stdpath('data')/strdl/npm` and builds the pinned parser into
  `stdpath('data')/strdl/parser`. On 2026-12-03 a real run completed with no
  global npm mutation; health then reported the resolved LSP command, version
  `1.2.1`, and parser pin `2.1.0` verified. Required gates never invoke it. On
  2026-12-04, with explicit approval, the stale `stdpath('data')/strdl/npm` and
  `.../parser` directories were removed and `make bootstrap` installed `1.3.0` /
  built `2.1.1` without global npm mutation; health then reported LSP version
  `1.3.0` and parser pin `2.1.1` verified. On 2026-12-13, with explicit
  approval, `make bootstrap` installed `1.5.0` and rebuilt `2.1.1` without
  global npm mutation; health then reported LSP version `1.5.0` matching the
  pin.
- `tests/integration/real_native_img.sh` (`make real-native-img`,
  `STRDL_REAL_NATIVE_IMG=1`): opt-in Neovim 0.13 `vim.ui.img` check. It runs in
  a
  real TUI (not `--headless`) because `_supported()` needs `stdout_tty`. Outside
  tmux it verifies `set` /`get`/update/`del` against a local 1x1 PNG and prints
  `SKIP` when the terminal does not answer the Kitty query. Inside tmux the
  query is consumed by tmux, so the check instead verifies that
  `allow-passthrough`
  is on and that strdl's renderer emitted DCS-wrapped Kitty sends with pane
  offsets applied. On 2026-12-10 it printed `PASS: native backend rendered via
  tmux DCS passthrough on Neovim 0.13 (3 sends wrapped)` in this tmux harness.
  That is a protocol and
  Lua-contract result; visible placement was confirmed separately by the manual
  matrix below. It is never part of `make check`, `make verify`, or CI.

- `make real-pianoroll-matrix` (`STRDL_REAL_PIANOROLL=1 node
  tests/integration/real_pianoroll_matrix.mjs`): opt-in systematic
  `_pianoroll()`
  settings check. It evaluates 42 cases through the real hidden engine: every
  documented painter option with a non-default value, numeric boundaries,
  interactions, quoted-value parser edges, an all-25-options call, and a
  formatter-style multi-line version of that call (`formatted-many`). Each case
  must emit a canvas `_pianoroll` frame; 27 settings that must visibly affect a
  static frame also have to produce a different PNG hash from baseline, and
  `formatted-many` must hash exactly like the single-line `many-options` case.
  On 2026-12-10 it printed `PASS: 41 pianoroll settings cases rendered`; on
  2026-12-11 it passed again after the wrapper-option parity fix, with
  `hide-negative` added to the changed set because the hidden page now applies
  the wrapper filter the raw painter lacks, and again at 42 cases after adding
  the formatter regression. The all-options fixture uses high-contrast colors so
  its notes are visible on a dark terminal. It is never part of `make check`,
  `make verify`, or CI.
- `make real-punchcard-matrix` (`STRDL_REAL_PUNCHCARD=1 node
  tests/integration/real_punchcard_matrix.mjs`): opt-in systematic
  `_punchcard()`
  check over 28 settings cases. Every case emits a real canvas frame with a
  bounded 500×width canvas; 19 settings must hash differently from baseline,
  while `cycles`, `playhead`, `id`, `colorizeInactive`, `hideNegative`, `smear`
  and `fontFamily` must match baseline in this silent, label-free frame. That
  equality is the regression guard for the dropped tag filter and the fixed
  timeframe. On 2026-12-11 it printed
  `PASS: 28 punchcard settings cases rendered`, including two distinct widget
  keys. It skips without the flag, `playwright-core`, bundled assets, or a local
  Chromium and is never part of `make check`, `make verify`, or CI.
- `make real-scope-matrix` (`STRDL_REAL_SCOPE=1 node
  tests/integration/real_scope_matrix.mjs`): opt-in systematic `_scope()` check
  over 13 settings cases. Every case must emit a real canvas `_scope` frame at
  500×60; multi-widget cases require distinct `widget_key` values, and six
  style/position cases must hash differently from baseline even without audio
  consent (`scale` intentionally does not change a silent baseline). It prints
  `SKIP` without the flag, `playwright-core`, bundled assets, or a local
  Chromium, and is never part of `make check`, `make verify`, or CI. On
  2026-12-11 it printed `PASS: 13 scope settings cases rendered`, including two
  scopes with distinct widget keys and a mixed scope/spectrum buffer; the
  `scale` case correctly matches baseline because a silent analyser has no
  amplitude to scale. This does not prove live waveform fidelity; the operator
  wizard owns that check.
- `make real-scope-waveform` (`STRDL_REAL_SCOPE_WAVEFORM=1 node
  tests/integration/real_scope_waveform.mjs`): opt-in live two-scope check.
  It grants session audio consent, evaluates the self-contained
  `tests/fixtures/inline/widgets/widget-scope.strudel` (two chord-based synth
  lines with explicit `~` rests, no sample maps or network) with autostart, and
  requires
  both widget keys to return to the shared flat baseline during silence and
  produce at least one frame unique to each analyser while sounding. Hashes are
  captured when each `visual_image` event arrives because the helper rewrites
  one PNG path per widget. On 2026-12-11 it printed
  `PASS: two scopes animate independently ({"_scope:0":26,"_scope:1":26} unique frames)`.
  It skips without the flag, `playwright-core`, bundled assets
  or Chromium and is never part of `make check`, `make verify`, or CI.
- `make real-spectrum-matrix` (`STRDL_REAL_SPECTRUM=1 node
  tests/integration/real_spectrum_matrix.mjs`): opt-in systematic `_spectrum()`
  check over 15 settings cases. Every case emits a real 200×200 canvas frame;
  two-spectrum and mixed scope/spectrum cases require distinct widget keys, and
  colour and `pos` cases must hash differently from the baseline while bar
  geometry cases and the three no-op cases stay hash-identical in silence. On
  2026-12-11 it printed `PASS: 15 spectrum settings cases rendered`: default
  baseline `a9568a21ec58` repeated for `min` /`max`, `scale`, `lean`,
  `thickness`,
  `speed`, `smear` and invalid-value cases, while `pos` (`4f544d080dec`),
  `color-red` (`6cf05917ca13`), `color-green` (`daecac43e75b`) and the combined
  yellow cases (`b8e4e4ba57a7`) differed. This
  is the measured boundary showing that `speed` cannot scroll and `smear` cannot
  fade on a fresh canvas; it never becomes a required gate.
- `make real-spectrum-bars` (`STRDL_REAL_SPECTRUM_BARS=1 node
  tests/integration/real_spectrum_bars.mjs`): opt-in live two-spectrum check.
  It grants session audio consent, evaluates the self-contained
  `tests/fixtures/inline/widgets/widget-spectrum-live.strudel` (two chord-based
  synth spectra with distinct synths and explicit `~` rests, no sample maps or
  network) with autostart, and requires both keys to return to the shared empty
  baseline during silence and produce at least one frame unique to each analyser
  while sounding. On 2026-12-11 it printed
  `PASS: two spectra animate independently ({"_spectrum:0":26,"_spectrum:1":21} unique frames)`.
  It skips without the flag, `playwright-core`, bundled assets or Chromium and
  is never part of `make check`, `make verify`, or CI.
- `make real-spiral-matrix` (`STRDL_REAL_SPIRAL=1 node
  tests/integration/real_spiral_matrix.mjs`): opt-in systematic `_spiral()`
  check over 18 settings cases. Every case is evaluated refresh-only, requires
  a real canvas frame with the option-derived dimensions, and checks distinct
  widget keys for two spirals and mixed spiral/piano-roll buffers. On
  2026-12-12 it printed `PASS: 18 spiral settings cases rendered`: the baseline
  hash `15f004540410` changed for size (`d2b738fa2891`), inset
  (`47c544f6b5b2`), stretch (`43e9fba3afe5`), fade (`c7501519d341`), cap
  (`79b014aa890c`), thickness (`f09c14bf0d26`), active colour
  (`94436e40f267`), padding (`9d94d63c06d1`) and the option overload
  (`c840b610aa4d`), while `steady` stayed identical because a refresh-only
  snapshot has no moving clock. Playhead colour and thickness were compared
  against a smaller-inset reference (`9c015f8a1d18`) because the playhead at
  `inset: 3` sits outside the canvas. Invalid values returned the baseline
  hash. This is measured evidence that the documented settings reach the
  painted frame; the check never becomes a required gate. `make
  real-engine-inline` was re-run after the capture change and still printed
  `PASS: 4 refresh-only frames keyed per widget line`.
- Environment note (2026-12-11, reaffirmed 2026-12-12): the default
  `/opt/homebrew/bin/chromium` shim points to a missing
  `/Applications/Chromium.app`. The spectrum and spiral opt-in checks were run
  with `CHROMIUM_PATH` set to the locally installed Google Chrome executable.
  No install or download was performed.
- Manual native-image matrix (2026-12-10, recorded for R-85 Phase 3):
  - **Ghostty + tmux, Neovim 0.13, `allow-passthrough on`,
    `pane-border-status top`, `status-position top` :** user confirmed two
    `_pianoroll()` frames on separate lines both render below their own source
    lines, animate frame to frame, stay inside Neovim's pane when another pane
    is selected, and leave no ghosts after exit. Fixture:
    `tests/fixtures/inline/pianoroll-two.strudel`.
  - **Kitty direct:** not available in this environment; untested.
  - **WezTerm:** not available; untested.
  - **iTerm2 / Sixel:** unsupported by the native backend by design; one notice,
    no visual. Not exercised on hardware.
  - **Neovim 0.11/0.12:** config/health is covered deterministically; no manual
    run. Audio and editing are unaffected.
  These rows are evidence of what was actually checked, not claims about
  untested terminals.
- `tests/integration/real_headless_engine.sh` (`STRDL_REAL_ENGINE=1`): opt-in
  real hidden/headless Chromium smoke. It checks Node, `playwright-core`, and
  local bundled-page prerequisites, then drives `hello` → `connect` → `evaluate`
  (no audio autostart) → `quit` over helper stdio against the bundled local page
  only, and scans emitted events for `eval_error`. The page registers upstream
  sample maps over HTTP GETs (no composition data is sent); those requests are
  outside the required gate. It prints `SKIP` when disabled or when
  prerequisites are absent, and is never called by `tests/run.sh` or
  `make test`. Consent/log/control behavior is covered by deterministic fakes;
  inline image verification is the separate opt-in `make real-engine-inline`
  check, not part of this smoke.
- `tests/integration/real_inline.mjs` (`make real-engine-inline`,
  `STRDL_REAL_ENGINE=1`): opt-in real inline image verification. It evaluates a
  graphics-call fixture in the hidden local engine, uses the native stream only
  as a transport pump, and requires real `visual_image` events with local PNG
  paths and dimensions, including a real-canvas `_animate` frame. It also checks
  that refresh-only evaluation of a multi-widget buffer emits per-line widget
  keys, which keeps each widget's frame and canvas height tied to its own source
  line, and that the scope fixture emits a baseline frame without audio consent;
  helper contract tests cover the numeric per-occurrence analyser ids and
  silence detection. It prints `SKIP` without the opt-in flag,
  `playwright-core`, bundled assets, or a local Chromium, and is never part of
  `make check` or `make verify`. No audio consent, visible window, network, or
  telemetry is added. On 2026-12-10 it recorded
  `PASS: 4 refresh-only frames keyed per widget line`,
  `PASS: baseline scope frame without audio consent`,
  `PASS: repeated widget lines keep distinct occurrence keys`,
  `PASS: 4 pattern batches from the real hidden engine`, and
  `PASS: 16 inline images, including real-canvas _animate frames`; those counts
  are point-in-time evidence, not a claim about the current gate.
- `tests/integration/real_engine_perf.mjs` (`STRDL_REAL_ENGINE=1`, also
  `make real-engine-perf`): opt-in in-process helper drive against the same
  local hidden Chromium and bundled assets. It captures a real draw PNG frame
  burst as transport/export evidence (not a Neovim visual surface), runs heavier
  no-autostart evaluations while frames continue, checks frame ordering/payload
  metadata, and reads advisory helper counters directly without adding a
  protocol method. It prints counters and durations only, never composition text
  or base64 frames, and is excluded from required gates.
- `tests/integration/real_engine_controls.mjs` (`STRDL_REAL_ENGINE=1`, also
  `make real-engine-controls`): opt-in in-process helper drive against the same
  local hidden Chromium and bundled assets. It verifies a real no-autostart
  evaluation, client-visible cancellation of a delayed in-flight evaluation by
  `stop`, and the Lua panic control sequence (`mute`, `stop`, `hush`) against
  the real mirror. It adds a short local delay only to `evaluate` so
  cancellation is deterministic; engine work that already started may still
  finish in the page but its result is suppressed as `skipped`
  /`control_cancelled`. It prints counters and outcomes only, never composition
  text or base64 payloads, and is excluded from required gates.
- `tests/integration/real_telescope.sh` (`STRDL_REAL_TELESCOPE=1`): run with an
  actual `telescope.nvim` install; assert `:Telescope`, extension registration,
  snippet entries, preview lines, and all three shared action names. Interactive
  preview highlighting and key mappings are printed as a manual check.
- `tests/integration/abi_check.sh` (`STRDL_ABI_CHECK=1`): verify parser ABI
  compatibility with the running Neovim across the 0.11 function API and 0.12
  numeric field, confirm the pinned parser version, parse both official query
  files, and assert an active highlighter with real `highlights.scm` captures.
  On 2026-12-10 under Neovim 0.12.6 it passed:
  `PASS: ABI 15, pinned parser 2.1.1, both official queries parse, and 14 highlight captures are active`.
  On 2026-12-13 it passed again against the parser rebuilt by the approved
  bootstrap: the same
  `PASS: ABI 15, pinned parser 2.1.1, both official queries parse, and 14 highlight captures are active`.
  This closes roadmap R-74.
- `tests/integration/real_export_wav.mjs` (`make real-export-wav`,
  `STRDL_REAL_EXPORT_WAV=1`): opt-in real WAV export. It handshakes and connects
  the hidden Chromium engine with bundled assets, evaluates a short pattern
  without audio autostart, renders a WAV into a temporary export directory, and
  checks the returned path and byte count against the actual RIFF/WAVE file
  before removing the directory. On 2026-12-15 it printed
  `PASS: real local WAV export produced a valid RIFF/WAVE file` (705644 bytes);
  no network, visible window or telemetry is involved.
- `tests/integration/io_fake_peers.lua` (`make io-fake-peers`,
  `STRDL_IO_PEERS=1`): opt-in fake-peer OSC/MIDI/export gate smoke. It uses the
  in-memory fake helper, so no socket, device, file or browser is touched. It
  asserts that empty OSC/MIDI configuration and disabled WAV export send nothing
  to the helper, that explicitly enabled OSC/MIDI reach the fake peer with the
  requested host/port/enable, and that enabled WAV export reaches the helper
  with a confined path. On 2026-12-15 all checks passed.
- `tests/integration/real_audio_consent.mjs` (`make real-audio-consent`,
  `STRDL_REAL_AUDIO=1`): opt-in real audio-consent check. It grants session
  consent with `consent { autoplay: true }`, evaluates a short audible set with
  autostart, and stops and quits cleanly. It prints `PASS` only for the consent
  grant and error-free set start: audible output is explicitly an operator
  verdict, not a script result. On 2026-12-15 the local run printed
  `PASS: consent granted and audible set started without an eval error` and
  `NOTE: audibility is an operator verdict`. Also on 2026-12-15 an operator
  re-ran `make real-audio-consent` and confirmed that it produced sound
  successfully; that closes the audible-output verdict for R-76. Consent is
  never persisted and no device is added to the required gate.
- `make external-io-manual` (`scripts/external-io-manual.mjs`): opt-in
  human-executed walk over the same I/O boundary. T1 runs `make real-export-wav`
  and `make io-fake-peers`, T2 runs `make real-audio-consent`, T3 asks the
  operator to watch a loopback UDP listener while
  `:StrdlConfigureOsc on 127.0.0.1 57120` is active, and STRESS checks a real
  WebMIDI output or records an environment skip. Case details and repeatable
  commands are embedded in generated `.strudel` buffers and printed before and
  after each launch. Verdicts go to gitignored JSONL under
  `tests/fixtures/external-io-manual/results/` with the documented response
  protocol. `docs/EXTERNAL_IO_MANUAL.md` owns tiers, prerequisites, triage and
  the result contract; the deterministic catalog checks live in
  `tests/helper/external-io-manual.test.mjs`. No human verdict is claimed yet.
- `tests/integration/node26.sh` (planned): repeat the helper/protocol layers on
  Node 26 as an opt-in compatibility check.

Real checks must be safe, local-only, and must not publish composition text or
logs externally. Windows checks, if added later, are best-effort and excluded
from required CI.

## CI matrix

Required gating jobs are defined in `.github/workflows/test.yml` (Linux and
macOS only):

| OS | Neovim | Node | Scope |
| --- | --- | --- | --- |
| ubuntu-latest | 0.11 | 24 | deterministic gate, docs, shell syntax, ShellCheck |
| ubuntu-latest | current stable | 24 | deterministic gate, docs, shell syntax, ShellCheck |
| macos-latest | 0.11 | 24 | deterministic gate, docs, shell syntax, ShellCheck |
| macos-latest | current stable | 24 | deterministic gate, docs, shell syntax, ShellCheck |

All four required jobs install pinned dev tools and lint shell scripts with
`make shell-check`. `make install-dev-deps` installs the existing npm dev tools
with `npm ci --ignore-scripts --omit=optional`, then
`runtime-helper/install-shellcheck.mjs` fetches one pinned `v0.12.0` official
release asset, verifies its SHA-256 and caches the binary in the gitignored
`runtime-helper/.tools/`. The lint target runs that cached binary only, so the
gate needs no preinstalled runner tool and performs no download
([ADR-0055](adr/0055-pinned-shellcheck-dev-dependency.md)). There are no blanket
rule excludes. `install-dev-deps` and `shell-check` are opt-in locally and are
not part of `make check` or `make verify`.
On 2026-12-17 ShellCheck 0.12.0 reported 22 warnings across the 15 tracked
scripts: 16 `SC1007` for the intentional `CDPATH= cd` idiom (rewritten as
`CDPATH='' cd`), three `SC2154` from the variable-path source of
`session-history.sh` (resolved with `# shellcheck source=`), two genuinely
unused colour variables in `tests/run.sh` (removed), and one `SC2034` for the
shared shada option string (scoped disable with rationale). A rerun at
`-S warning` was clean.

Advisory jobs are opt-in via `workflow_dispatch` input `advisory=true` (not
gating):

| OS | Neovim | Node | Scope |
| --- | --- | --- | --- |
| ubuntu-latest | nightly | 24 | full deterministic gate, advisory |
| ubuntu-latest | current stable | 26 | runtime Lua and Node helper layers, advisory |
| windows-latest | current stable | 24 | deterministic gate, advisory (`continue-on-error`) |
| ubuntu-latest | current stable | 24 | LuaLS type diagnosis, advisory |
| ubuntu-latest | current stable | 24 | TypeScript JSDoc diagnosis, advisory |

Recorded required run: GitHub Actions run 46315070324 passed all four matrix
jobs at candidate commit `670e07a`. The Node 26 and nightly advisory jobs were
skipped. No tag or release was published by this verification.

Excluded from required CI:

- **Windows** — later/best-effort only; present as an opt-in advisory job, never
  gating.
- Real browser/Chromium, real Telescope installation, real `strudel-lsp-server`,
  real image protocols, network access, and telemetry.

Notes:
- Required visual checks use an injected image renderer and fake `visual_image`
  events, so no terminal image protocol or real backend is needed in CI.
- Required jobs never require Chromium, a visible browser, a real server
  install, real Telescope, network access, or telemetry; all external I/O uses
  local fakes.
- Node 24 is the required baseline for the helper and LSP server checks; Node 26
  is opt-in.
- The performance procedure below is advisory; no timing gate blocks a required
  job.

## Windows advisory validation (R-82, 2026-12-16)

GitHub Actions run `49879615761` was dispatched with `advisory=true` on branch
`dev` at commit `22ebff7` after explicit operator approval. All required jobs
remained in place: Ubuntu 0.11/stable and macOS stable passed; macOS 0.11 was
still queued at the time of recording. The advisory nightly and Node 26 jobs
passed. The advisory Windows job (`153711519854`) failed in 20 seconds at its
`Run NO_COLOR=1 make verify` step with PowerShell error `The term 'NO_COLOR=1'
is not recognized as a name of a cmdlet, function, script file, or executable
program` and exit code 1. No deterministic check ran on Windows, so this is not
evidence about plugin behavior on that platform. The job is `continue-on-error`
and the required matrix is unchanged; Windows remains best-effort per ADR-0017.

The env-syntax failure was subsequently fixed in CI: every `run:` step that
used an inline `NO_COLOR=1` assignment now calls `scripts/ci-make.mjs`, which
sets `NO_COLOR=1` in Node's environment and spawns `make` with the forwarded
target. The advisory Windows job also uses `shell: bash` so make's POSIX recipe
toolchain is available under Git for Windows. `tests/unit/release_spec.lua`
asserts that no `NO_COLOR=1 make` step remains and that the Windows job selects
bash.

A second dispatch, GitHub Actions run `49884022309` at commit `dff6b3a`, was
made
with `advisory=true` on branch `dev`. The Windows job (`153727021183`) started
`node scripts/ci-make.mjs verify` under Git Bash and reached the deterministic
gate: Lua syntax parsed 154 files, 51 of 55 specs passed, and the runner
reported 781 passed / 10 failed / 791 total checks. `make test` failed before
docs-check and health could run. The ten failures split into four path-separator
assertions (devicons lookup, shared shada path, `nvim-dev` source path, accepted
external sample root), four Node child-process failures in `wizard-colors`
(ESM cannot import a bare `D:\...` specifier), and two export containment
failures (WAV and PNG) caused by comparing `/` -normalized paths against a `\`
prefix on Windows. In the same run the required macOS 0.11 job
(`153727022227`) was cancelled after about 15 minutes with no logs; Ubuntu
0.11/stable, macOS stable, nightly and Node 26 passed.

All ten failures were fixed locally before this record: `samples.normalize`
now recognises drive-qualified absolute paths; `export.is_inside` and the test
sink compare with the `/` separator emitted by `vim.fs.normalize`; the Node
child tests import through `pathToFileURL`; and the three path assertions
normalise separators before comparison. `NO_COLOR=1 make verify` afterwards
passed 805 checks across 55 specs with docs-check and health green. No Windows
verdict for those fixes existed at that point.

A third dispatch, GitHub Actions run `49890215585` at commit `fe446b4`, had all
four required jobs and the nightly/Node 26 advisory jobs green. The Windows job
(`153748904379`) ran the gate in 58 seconds with 790 of 791 checks passing; the
only failure was `nvim-dev overrides the published plugin after a manager-style
rtp reset`. Its log showed the launcher handing MSYS paths (`/d/a/...` and
`/tmp/...`) to native Windows Neovim, which could not open them.
`scripts/nvim-dev.sh`
now uses `cygpath -m` when available for both the Lua bootstrap root and the
bootstrap file, and leaves POSIX paths untouched. A failures-first spec asserts
the conversion is wired into the launcher; `NO_COLOR=1 make verify` passed 806
checks across 55 specs locally afterwards. A final Windows verdict for this last
fix does not exist yet; another advisory dispatch with `advisory=true` requires
operator approval.

A fourth dispatch, run `49897561478` at commit `be8283a`, had all four required
jobs and the nightly/Node 26 advisory jobs green. Two advisory jobs failed. The
Windows job (`153775111736`) ran the full gate with one failure,
`export containment follows symlinks inside the root`: the fixture created a
directory symlink without libuv's `dir` flag, so Windows made a file symlink
whose realpath did not resolve outside the export root. Both symlink fixtures
now pass `{ dir = true }`. The new LuaLS job (`153775111830`) failed at
`Diagnose with LuaLS` with `Using VIMRUNTIME=` empty: `:echo $VIMRUNTIME` writes
headless messages, not stdout. It now reads stdout through
`lua io.write(vim.env.VIMRUNTIME or "")`, and `tests/unit/release_spec.lua`
asserts the form. Neither advisory job gates the required matrix. Both fixes
are local so far; a fresh advisory dispatch is needed for a new Windows and
LuaLS verdict.

A fifth dispatch, run `49898874612` at commit `8bc5e45`, confirmed both fixes:
the Windows advisory job passed the full gate, as did the four required jobs
except macOS stable, which was cancelled after about 15 minutes with no logs
(the same runner-side cancellation seen earlier). The LuaLS job still failed:
with `VIMRUNTIME` populated it reported the full Warning-level baseline rather
than the editor's narrowed set. The 91 editor-visible findings were annotation
and API-contract defects (comma-separated prose parsed as extra return types,
`or` /`state`/`truncated` read as type names, mismatched return and parameter
tags, and deprecated `nvim_*_option`, `nvim_win_set_width` /`height` and
`semantic_tokens.stop` calls), all corrected with precise doc blocks and current
APIs. The remaining 408 findings were test doubles and guarded nil checks:
deliberate field patches now use `rawset`, and nil-able fixture values are
narrowed with `assert` or precise class/function-shape annotations. No
diagnostic was suppressed and `.luarc.json` is unchanged. A local
`lua-language-server --check . --checklevel=Warning` now reports zero findings,
and `NO_COLOR=1 make verify` passes 811 checks across 55 specs. A fresh
advisory dispatch is needed for a CI verdict on this zero-finding state.

## Performance measurement procedure (advisory — not a hard CI gate)

Configuration under test:
`runtime.performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true }`
and `debug = { enable = false, level = 'info', include_code = false }`. The 16
ms eval and 4 ms frame figures are **advisory budgets**, not pass/fail
thresholds.

Environment:
- Required-equivalent host: `ubuntu-latest` or `macos-latest`, Neovim 0.11 and
  current stable, Node 24.
- Fake LSP, fake headless engine, and fake frame source only — no visible
  browser, real server, image protocol, network, or telemetry.
- Run in a dedicated advisory/nightly job or a local script; after a warm-up,
  repeat each scenario enough times to report a median and p95. Real-browser or
  real-server runs are opt-in only.

How to measure:
1. Eval trigger path: instrument `StrdlEvalPre` → `StrdlEvalPost` and record
   synchronous main-loop time (e.g. `vim.loop.hrtime()` deltas) on the
   composition corpus; report median/p95 against the ~16 ms advisory budget.
2. Frame path: emit the fixed high-rate synthetic stream and record decode +
   queue time per frame plus dropped-frame counts; report median/p95 against the
   ~4 ms advisory budget.
3. Asynchrony: keep a timer tick running during eval/frame bursts. A missed tick
   is a **correctness failure** covered by required layers, not a performance
   warning.
4. Memory/soak: run a fixed-duration synthetic stream and eval burst; record
   peak RSS as advisory data. No RSS gate is planned.
5. Control ordering: record event order for `stop` /`pause`/`hush`/`panic` plus
   queued evals; ordering assertions are gating in layer 9, timing is not.

How to report:
- Publish a small table per OS / Neovim / Node with median and p95 milliseconds,
  drop counts, peak RSS, fixture name, and fake seed.
- Compare results to the advisory budgets and record regressions as follow-up
  work for WP8; **never fail a required CI job on a budget miss**.
- Include only counters and durations — no composition text and no base64 frame
  payloads in reports or logs.

### Local advisory result (not a CI gate)

`NO_COLOR=1 make perf-advisory` was run locally with fake LSP/engine/frame
sources
only. Defaults were used: 120 eval samples after a 10-eval warm-up, 2000 frames
after a 200-frame warm-up, queue limit 4, 5 ms timer tick, and fake seed
`20261129`. The timer recorded 4 ticks over 18.5 ms; no tick was missed. Peak
RSS
was read from `/proc/self/status` (`VmHWM`). The frame rate is observed
fake-frame
throughput over the measurement window, not a configured visual stream fps. No
browser, real server, real Telescope, network, telemetry, composition text, or
PNG payload was involved.

A historical advisory run on 2026-12-03 (Linux, Neovim 0.12.6, Node 26.14.0,
fixture `composition_corpus_v1`, seed `20261129`) recorded eval median/p95
0.025/0.050 ms against a 16 ms advisory budget, frame median/p95 0.002/0.005 ms
against a 4 ms budget, 0 overruns, 2000 dropped frames under the synthetic
burst,
and 17,424 KiB peak RSS. Real Kitty/WezTerm/iTerm2/tmux terminal throughput was
not measured. That run predates ADR-0041; its text-renderer and backend-fallback
results are recorded only as historical context and describe no current visual
path. Budgets remain advisory and never gate CI.

The table below records a separate advisory run on the same day with Node
26.13.1; small differences from the follow-up figures above are run-to-run
variation, not conflicting results.

| OS / Neovim / Node | Eval median | Eval p95 | Frame median | Frame p95 | Frame fps | Drops | Peak RSS | Fixture | Seed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- | ---: |
| Linux 7.2.15-1-omarchy / 0.12.6 / v26.13.1 | 0.028 ms | 0.053 ms | 0.002 ms | 0.004 ms | 108012.9 | 2000 | 17604 KiB | `composition_corpus_v1` | 20261129 |

Both medians and p95 values are far below the 16 ms eval and 4 ms frame advisory
budgets in this local run. No timing budget failed anything.

### Opt-in real-engine verification (not a CI gate)

`NO_COLOR=1 make real-engine-perf` passed locally against hidden Chromium
158.0.8127.88 and vendored `@strudel` assets, with protocol `strdl/1` and no
audio autostart, network fetch, visible window, or telemetry. It captured 140
real `draw` /`pianoroll` PNG frames (seq 1–140, 160×90 canvas, median 684
bytes),
then completed three heavier no-autostart evaluations with 32/64/96 voices
(observed median 13 ms, helper-reported median 10 ms) while frames continued. No
`eval_error` event was emitted. Helper metrics reported
`events_dispatched=140`, `eval_completed=3`, and `samples.events=128`, showing
the event sample cap under a stream longer than the 128-sample bound. The script
printed only counters and durations: no composition text or base64 payload.

`NO_COLOR=1 make real-engine-controls` also passed locally against the same
hidden Chromium and vendored assets, with protocol `strdl/1`, no audio
autostart, network, visible window, or telemetry. A real no-autostart evaluation
completed, then the script started a second evaluation, waited for a new
`evaluating` status and entry into the 250 ms delayed engine wrapper, and only
then sent `stop`. That exercises the post-start cancellation path: the
client-visible response was `skipped` /`control_cancelled`, the helper returned
to
`ready`, and no `eval_error` was emitted. The panic sequence `mute`, `stop`,
`hush` completed against the real mirror, followed by `mute(false)` to restore
state. The script observed `delayed_calls=2` and helper metrics reported
`priority_controls=3`, `eval_cancelled=1`, `event_count=24`, and
`eval_errors=0`. It printed only counters and outcomes: no composition text or
base64 payload. Because the helper cannot abort
an already-started `page.evaluate`, this check verifies client-visible
suppression after the engine call has begun; Lua barrier ordering remains
covered
by deterministic fakes.

### Release-candidate re-run (2026-12-16, R-81)

`make perf-advisory` and `make real-engine-perf` were re-run locally at commit
`22ebff7` (Neovim 0.13.0, Node v26.15.0, Linux 7.3.8-arch1-1). These are
advisory/opt-in commands and remain outside `make check`, `make verify` and CI;
no budget or fps default was changed.

| Command | Result |
| --- | --- |
| `make perf-advisory` | Eval Pre→Post median 0.034 ms / p95 0.077 ms against the 16 ms advisory budget; frame handle median 0.001 ms / p95 0.002 ms against the 4 ms budget; 0 overruns, 0 rejected frames; synthetic throughput 138535.9 fps over 2000 samples; peak RSS 18376 KiB; telemetry=false. |
| `make real-engine-perf` | PASS against hidden Chromium 159.0.8154.58 with protocol `strdl/1`, local page only and no audio autostart, network fetch or telemetry. Frame burst 140 frames (seq 1–140, 160×90 canvas, median 684 bytes); heavy eval count 3, max_terms 96, observed median 6 ms, latency median 4 ms; helper metrics events_dispatched=140, eval_completed=3, samples.events=128, samples.eval=3. |

Both commands printed only counters and durations; no composition text or PNG
payload was logged. Historical figures above remain historical evidence.

### Opt-in real Telescope and parser verification (not a CI gate)

`STRDL_REAL_TELESCOPE=1 sh tests/integration/real_telescope.sh` passed against a
local `telescope.nvim` checkout with Plenary available on `runtimepath`. It
registered `:Telescope`, loaded the `strdl` extension, exported `snippets()`,
listed the configured fixture snippets, produced preview lines, and confirmed
`new_buffer`, `insert_at_cursor`, and `preview_only` actions. Interactive
preview
highlighting and key mappings remain a printed manual check.

`STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh` passed under Neovim 0.12.6
with ABI 15 and `tree-sitter-strudel@2.0.2` (historical evidence). After the
`2.1.0` pin upgrade, `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`
passed against the **installed `tree-sitter-strudel@2.1.0` parser** built by
`make bootstrap` into `stdpath('data')/strdl/parser/`: ABI 15, pinned version
verified, both official query files parsed, and 14 highlight captures active for
the fixture. After the ADR-0029 pin upgrade, the same check passed on 2026-12-04
against the **installed `tree-sitter-strudel@2.1.1` parser**: `PASS: ABI 15,
pinned parser 2.1.1, both official queries parse, and 14 highlight captures are
active`. The earlier local-checkout and 2.1.0 runs also passed. No real browser,
server, network, visible window, or telemetry was involved.

## Documentation consistency sweep (R-80)

Current-state documents were reconciled with ADR-0044 (the `vim.ui.img`
backend) and the archived R-21: `SPEC.md`, `docs/COMMANDS.md`,
`docs/LOCAL_DEVELOPMENT.md`, `docs/RELEASE.md`, `docs/adr/README.md`,
`docs/archive/plans/BACKEND_CAPABILITIES.md`, and
`docs/archive/plans/VISUALIZATION_ENGINE_PLAN.md`.
A second pass cleared stale `Proposed` wording from the implemented
`docs/PLUGIN_SKELETON.md`, completed plan headers (`STRUDEL_REFERENCE_PLAN.md`,
`IMAGE_ONLY_VISUAL_PLAN.md`, `SIDEBAR_TREE_PLAN.md`), and ADR-0042; it also
marked `REAL_CANVAS_INLINE_PLAN.md` historical and recorded the ADR-0029 pin
supersession. `docs/archive/plans/STRDL_SIDEBAR_PLAN.md` already carried the
historical
header. A new guard in `tests/unit/release_spec.lua` asserts that current-state
docs name `vim.ui.img`, carry no retired `image.nvim` renderer claims, stale
R-21 pointer, or `Proposed` headers for completed work, and that the ADR index
records the superseded statuses.

Recorded on 2026-12-14 on the working tree before the v1.0.0 release commit:

- `NO_COLOR=1 make verify` — passed: 629 checks, 0 failures across 54 specs;
  150 Lua files parsed; docs-check covered 225 files; health report clean.
- `git diff --check` — clean.
- Not run here: required CI on the final release commit (R-72/R-75). No tag or
  push was created.

## Release readiness attestations and deferrals (2026-12-16)

R-78 and R-86 were closed on explicit operator attestation, not on an
agent-reproduced run. The per-walk JSONL logs are operator-held and were not all
present in this workspace when the items were ticked, so no agent claims to have
verified the underlying browser sessions.

- R-78 — operator confirmed the complete v1.0.0 `make visual-matrix` walk:
  12 + 54 human verdicts across 66 cases (62 combinations of six widgets, with
  `_animate` deferred, plus 4 extras). The earlier C001 mark-placement and
  C005-scope analyser failures were fixed before this walk and are superseded;
  no `--ordered` defect was claimed.
- R-86 — operator confirmed the v1.0.0 opt-in checks are complete. The per-walk
  JSONL logs are operator-held; a `chord-audio-parity` log containing one
  verdict
  was present in the workspace at documentation time, but no full-walk verdict
  is claimed from it. Kitty, WezTerm and iTerm2 terminal rows and the
  release-candidate advisory re-runs (R-81) remain recorded limitations rather
  than claimed evidence. No opt-in command was added to `make check`,
  `make verify` or CI.
- R-79 — real external I/O (`I004-osc-loopback`, `I005-midi-device`) was
  explicitly deferred to post-v1.0.0 by the operator on 2026-12-16. I001–I003
  passed on 2026-12-15, and the real WAV export against bundled assets remains
  verified; default-off I/O behavior is unchanged. R-79 does not gate v1.0.0.

## R-102 metadata command (2026-12-17)

`:StrdlMetadata` and `<leader>sM` are thin wrappers over `strdl.metadata()`
(`lua/strdl/metadata.lua`). The header reuses the exact
`// @strdl title|tags|description` dialect `strdl.snippets` parses: values are
trimmed, bounded to 200 characters and rejected when multi-line; empty optional
keys are omitted; an existing contiguous header is replaced in place; and a
split header, a non-Strudel buffer or an invalid value is refused with an error
and no mutation. Cancelling any prompt is a no-op. The whole edit is one
`nvim_buf_set_lines` call, one undo step, and never evaluates.

Recorded agent verification:

- `node scripts/check-doc-comments.mjs` — 255 files clean.
- `NO_COLOR=1 sh tests/run.sh tests/unit/metadata_spec.lua tests/unit/api_spec.lua tests/unit/lsp_spec.lua tests/unit/filetype_spec.lua`
  — 288 passed, 0 failed, 5/5 specs (including helper tests). The new
  `metadata_spec.lua` passes 8/8: insert accepted by the snippet parser,
  in-place update, cancel no-op, prompt defaults, refusals, one-step undo with
  no eval event, the command/keymap surface, and a pre-existing `<leader>sM`
  mapping surviving setup. `api_spec.lua` asserts the command and re-export
  reach the API; `lsp_spec.lua` expects 18 core mappings including `<leader>sM`.
  The occupied-mapping case failed before the fix: `has_buffer_map` compared the
  raw `<leader>...` string against the expanded name from `nvim_buf_get_keymap`,
  so it now uses `vim.fn.maparg` with the buffer.
- Headless command enumeration — `STRDL_COMMAND_COUNT=39`, matching
  `docs/COMMANDS.md`.
- Final `NO_COLOR=1 make verify` on 2026-12-17: 830 passed, 0 failed across 830
  checks and 58/58 specs. Two intermediate runs during concurrent unrelated work
  failed (a `samples_spec.lua` source mismatch and two `sidebar_spec.lua`
  tutorial-cheatsheet expectations); both were resolved in that concurrent work.
  No R-102 spec failed in any run.
- `node scripts/check-doc-comments.mjs` — 257 files clean. `git diff --check`
  clean.

Operator buffer walk (2026-12-18): `:StrdlMetadata` was run in a real
`.strudel` buffer. The operator confirmed all five checks required by R-102:

- Insert: three `// @strdl` comment lines were added, for example
  `// @strdl title: Inline visual smoke pattern`,
  `// @strdl tags: yo` and `// @strdl description: yo`.
- Update in place: a second run changed the existing values without appending
  a duplicate header.
- One-step undo: one undo removed the whole edit.
- Cancel is a no-op: cancelling input left the buffer unchanged.
- Non-Strudel refusal: invoking outside a Strudel buffer refused with a
  non-modal notice and made no edit.

This is an operator-reported walk, not an automated test; no wizard or JSONL
log exists for this item. No opt-in browser, LSP server, network or install
step entered `make check`, `make verify` or CI. The "occupied `<leader>sM`
surviving setup" statement above is historical: R-104 supersedes it, and an
occupied `<leader>sM` is now replaced in a Strudel buffer. R-102's exit
criteria are met; the record is archived and the change ships in `v1.2.0`.

## R-104 keymap precedence in Strudel buffers (2026-12-17)

`strdl.keymaps.setup` now installs every command mapping unconditionally as a
buffer-local mapping, so it overrides conflicting global and buffer-local
mappings while the Strudel buffer is active. `<leader>sg` is always the first
set; there is no `<leader>sG` fallback. Capability-gated LSP mappings stay
gated, and opt-in `ic` /`ac` text objects keep their non-clobbering policy.

Recorded agent verification:

- `NO_COLOR=1 tests/run.sh tests/unit/lsp_spec.lua tests/unit/metadata_spec.lua tests/ux/onboarding_spec.lua tests/unit/sidebar_spec.lua`
  — 446 passed, 1 failed in an intermediate run; the failure was an assertion
  comparing a raw `<leader>sM` record with the expanded left-hand side, not the
  override behavior. After the assertion fix,
  `NO_COLOR=1 tests/run.sh tests/unit/metadata_spec.lua tests/unit/lsp_spec.lua`
  passed 275/275.
- The new `lsp_spec.lua` case proves an occupied `<leader>sg`, an occupied
  `<leader>se`, and a global `<leader>sg` are all overridden in the buffer and
  that no `<leader>sG` mapping is installed. The `metadata_spec.lua` case proves
  an occupied `<leader>sM` is replaced by the Strudel mapping.
- `NO_COLOR=1 make verify` on 2026-12-17: 830 passed, 0 failed across 830 checks
  and 58/58 specs; Lua syntax, documentation coverage, health, and
  `git diff --check` all green.
- No opt-in browser, server, network or install step entered the required gate.
  The operator check of this precedence in a real Strudel buffer is still
  outstanding.

## `v1.1.1` hidden Chromium auto-detection (2026-12-17)

PR #1 merged into `dev` at merge commit `580b032`. Recorded agent verification:

- `make check`: 860 passed, 0 failed across 860 checks and 59/59 specs;
  documentation coverage (261 files), JavaScript types, Markdown width and
  whitespace checks clean.
- `STRDL_HELPER_TESTS=engine node tests/helper/run.mjs`: 18 passed, 0 failed.
- Regression proof: with the old `executablePath` expression temporarily
  restored, the engine suite reported 17 passed and 1 failed; the failure was
  `auto-detects a system browser when no executable is configured`. The file
  was restored before re-running the suite green.
- Real discovery with no configured path and `CHROMIUM_PATH` unset:
  `createBrowser` resolved `/usr/bin/chromium`.
- Real headless Neovim runs reached `state=ready` with
  `chromium=Chromium 159.0.8154.58 Omarchy` and `last_error=nil`, both with an
  explicit path in user config and with the auto-detect default.

Required CI at the release commit `f93e73d` passed in run `50256211439` (all
four Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory skipped). The same
tree passed required CI in PR runs `50177993382` and `50178061002`. Tag
`v1.1.1` was created at `f93e73d`, pushed, and published as a GitHub release on
2026-12-18 after those runs; each step had explicit operator approval.

## `v1.2.0` release evidence (2026-12-18)

Release commit `993436f` on `main`, annotated tag `v1.2.0`, published as a
GitHub release on 2026-12-18. Required CI passed at the release commit in run
`50284832683` and at the candidate tree in run `50282810172` (Linux and macOS,
Neovim 0.11 and stable, Node 24; advisory skipped). `NO_COLOR=1 make verify`
passed 873/873 checks across 60 specs, with documentation coverage (266
files), JavaScript types, Markdown width, whitespace and structured health
green; `make docs-tags`, `make clean`, shell syntax checks and
`git diff --check` were run and clean. No pins, support floors, config keys,
protocol versions or new dependencies changed. The merge, tag, pushes and
release publication each had explicit operator approval.

## R-114 source-highlight stability investigation (2026-12-18)

A deterministic Lua harness fed captured-style `pattern_events` batches into
`strdl.visual.source_highlight` with an injected clock, timers and fake
decorations, then recorded every apply/clear call across simulated 30 fps
ticks. No browser, visible window, network or telemetry was involved.

Confirmed mechanisms:

- Healthy 12 fps batches were stable: a 0.25-cycle note at cps 0.5 stayed lit
  for about 495 ms (500 ms expected, 33 ms frame granularity) across 60
  batches. `cps` estimation alone is not sufficient to cause flicker.
- Empty/unusable batches cleared decorations through the fall-through path but
  left `cached_events` intact; the running tick loop then reapplied stale
  marks, producing a clear/reapply oscillation at batch cadence.
- A playhead stranded outside a new four-cycle window selected no token; the
  `<2` correction guard could not recover from a large time jump.
- Sparse batches could hold the last onset's mark about 950 ms past the note.
- Overlapping haps dropped the earlier mark at the later onset because
  selection is onset-only and never checks `end`; this is the documented
  behavior and was intentionally left unchanged.
- Events without a helper `source_range` never light; this is a plausible
  contributor but lower confidence because the operator confirmed per-section
  highlighting looked correct in S011.

Fix and verification:

- `source_highlight.ingest` now clears cached events, playhead state and the
  scheduler on an empty batch, and rebases the playhead when it falls outside
  the new batch's absolute event span. The onset-only selection rule is
  unchanged.
- Two new cases in `tests/visual/source_highlight_spec.lua` failed before the
  fix ("empty batch clears cached marks and stops stale reapply", "a time jump
  past the cached window rebases the playhead") and pass after it.
- `NO_COLOR=1 make check`: 875 passed, 0 failed across 875 checks and 60/60
  specs; documentation coverage, JavaScript types, Markdown width, whitespace
  and `git diff --check` clean.

Remaining limitation: no visible-stream capture of continuous batches or
recorded field mark durations exists yet, so the operator's exact mechanism is
unverified. The opt-in reproducer is `make source-highlight-wizard` with seven
cases across baseline, long arrange and stress tiers; its procedure and JSONL
handoff are owned by [`SOURCE_HIGHLIGHT_MANUAL.md`](SOURCE_HIGHLIGHT_MANUAL.md).
A first operator handoff in
`tests/fixtures/source-highlight-wizard/results/2026-12-18T11-51-57-710Z.jsonl`
recorded 5 pass and 2 fail: `H001-one-note` and `H020-rapid` both reported a
mark still present after `:StrdlHush`. This was a real defect: hush does not
change session state, so the lifecycle autocmd never cleared source highlights.
`strdl.api.hush` now clears `strdl.visual.source_highlight` after a successful
runtime hush; a new case in `tests/unit/api_spec.lua` failed before the fix and
passes after it. `NO_COLOR=1 make check` is 883/883 with width and whitespace
clean. Those two wizard cases were rerun
(`tests/fixtures/source-highlight-wizard/results/2026-12-19T09-18-01-425Z.jsonl`
and `...09-23-48-250Z.jsonl`) and still failed: the mark disappeared only on
`:StrdlQuit`. The first hush change called `source_highlight.clear()` without a
buffer, so it cleared cached state but not necessarily the visible buffer's
decorations. `strdl.visual.source_highlight.clear(bufnr)` now always drops
cached events/playhead and clears both the given and tracked buffers, and
`strdl.api.hush` passes the current buffer. The `api_spec.lua` case now asserts
the explicit buffer argument. `NO_COLOR=1 make check` is 883/883 with width and
whitespace clean.

An instrumented headless session reproduced the exact failure and identified
two stacked causes. First, `api.hush` 's runtime callback runs in a fast event:
`vim.api.nvim_get_current_buf()` raised `E5560` and the surrounding `pcall`
swallowed it, so `source_highlight.clear()` was never called. Second, the
helper's `normalizePatternPayload` stripped the `playing` field, so
`source_highlight.ingest` 's `playing == false` clear branch could never fire
and post-hush batches re-applied the mark at ~12 fps. `:StrdlQuit` worked only
because it clears synchronously from the main loop.

Final fix: `api.hush` captures the buffer before dispatch and clears via
`vim.schedule`, reporting clear errors instead of swallowing them;
`normalizePatternPayload` validates and preserves `playing`; the
`PatternBatch` typedef and helper tests were updated. Regressions cover the
deferred clear with a captured buffer and `playing` surviving both normalise
steps. `NO_COLOR=1 make check` is 885/885 with width and whitespace clean.

R-79's I004 case was corrected after R-99 evaluation: Strudel `.osc()` is
unavailable at the pin and the helper OSC peer is WebSocket, so no UDP packet is
expected. A focused rerun in
`tests/fixtures/external-io-manual/results/2026-12-19T11-19-53-945Z.jsonl`
recorded `I004-osc-loopback` as `pass` for evaluating the OSC address controls
without `eval_error`. This is not evidence of a real OSC packet send; R-99 owns
that documentation. I005 remains outstanding.

Final operator reruns in
`tests/fixtures/source-highlight-wizard/results/2026-12-19T10-01-35-975Z.jsonl`
and `...10-02-09-265Z.jsonl` recorded `H001-one-note` and `H020-rapid` as
`pass`. All seven wizard cases were executed by the operator and passed, R-114
exit criteria are met, and the item is Done and archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md).

## `v1.3.0` release evidence (2026-12-19)

Release prep on `dev` from candidate commit `f20492c`. `NO_COLOR=1 make verify`
passed 893/893 checks across 61 specs, with documentation coverage, JavaScript
types, Markdown width, whitespace and structured health green; `git diff
--check` clean. `make docs-tags` and `make clean` were run; `doc/tags` is
generated, gitignored and not a tracked release artifact. The opt-in
`make real-export-wav` check produced a bounded RIFF/WAVE payload. Required CI
at the release commit `d5a97c2` passed in run `50488243302` (Linux and macOS,
Neovim 0.11 and stable, Node 24; advisory skipped). No pins or support floors
changed, so the compatibility matrix in `RELEASE.md` is unchanged. The merge,
annotated tag `v1.3.0`, pushes and GitHub publication each had explicit operator
approval; the release is at
https://github.com/PedroZappa/strdl-nvim/releases/tag/v1.3.0.

## R-106 joint-pianoroll parity (2026-12-19)

Real hidden-engine evaluation of `examples/visual-demo.strudel` showed 40
events: coloured `notes` haps (`cyan`/`magenta`) followed by colourless `drums`
haps. The pinned `@strudel/draw` painter (`vendor/@strudel/draw/dist/index.mjs`
around lines 412-413) inherits the previous hap's colour when the current hap
has none, so the voice-grouped `queryArc` order painted every drum magenta —
the colour of the last note. Source-grouped order differs from the web REPL's
chronological accumulation.

Fix: `runtime-helper/public/pianoroll-order.mjs` sorts haps by absolute onset
with stable ties, and `index.html` feeds that order to `__pianoroll` without
editing the vendored painter. Deterministic specs in
`tests/helper/pianoroll-order.test.mjs` fail on grouped order and pass on the
chronological order; `tests/visual/source_highlight_spec.lua` asserts the
mini-notation digits `0`, `2`, `1`, `3` keep their own ranges and cyan/magenta
groups. Parity catalog case `P054-stacked-colors` records the manual criterion.

`NO_COLOR=1 make check` is 897/897 with width and whitespace clean. The opt-in
`make real-engine-inline` check still produced 24 inline images and 8 pattern
batches. The operator ran the focused `P054-stacked-colors` case and recorded
`pass` in
`tests/fixtures/pianoroll-parity/results/2026-12-19T20-03-05-946Z.jsonl`.
R-106 is Done and its record was archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.
The literal web REPL UI comparison was not performed by the agent; the
mechanism was established from the pinned painter source and real engine
events, and the operator verdict covers the in-editor result.

## R-94 sidebar export tab (2026-12-19)

A sixth `export` section renders `runtime.io.export.dir` and the WAV/PNG/event
gates as bounded local rows plus three actions delegating to
`strdl.export_wav/png/events`. Rendering is pure: no export, write, fetch or
config change happens on open or selection. `tests/unit/sidebar_spec.lua`
covers the section, six-tab navigation, bounded rendering, no implicit action
and `<CR>` delegation. `scripts/sidebar-manual.mjs` gained S031-export and
updated S011-tabs to six tabs.

Operator results in
`tests/fixtures/sidebar-manual/results/2026-12-19T12-20-58-406Z.jsonl`
(S011-tabs) and `...12-23-26-755Z.jsonl` (S031-export) are both `pass`.
`NO_COLOR=1 make check` is 893/893 with width and whitespace clean. The record
was archived in [`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the
same change.

## R-111 WAV render knobs (2026-12-19)

`strdl.export.wav` now validates and forwards `cps`, `begin`, `end` and
`sample_rate`: cps > 0, begin >= 0, end > begin with a span of at most 64
cycles, and an integer sample rate in 8000..192000. `:StrdlExportWav` accepts
the same values as `key=value` tokens after an optional path. Invalid values
are refused before any control request.

`tests/unit/export_spec.lua` covers forwarding, bounds, defaults and command
parsing. The opt-in `make real-export-wav` check ran with
`cps=2 begin=0 end=1 sample_rate=44100` and produced a valid RIFF/WAVE file
(88244 bytes). No dependency, protocol version, config key or automatic I/O was
added. Documentation was updated in `COMMANDS.md`, `USER_MANUAL.md`,
`doc/strdl.txt`, `SPEC.md` and `PLUGIN_SKELETON.md`. `NO_COLOR=1 make check` is
891/891 with width and whitespace clean. The record was archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.

## R-99 send surface evaluation (2026-12-19)

The pinned `@strudel/web@1.3.0` bundle exports MIDI send controls (`midi`,
`midiport`, `midichan`, `midicmd`, `control`, `ccn`, `ccv`, `nrpnn`, `nrpv`,
`progNum`, `sysex`, `midibend`, `miditouch`) and the OSC address controls
`oschost` /`oscport`. It does not export `.osc()`. A real helper evaluation of
`note('c4').oschost('127.0.0.1').oscport(57120).osc()` failed with
`{"code":"eval_error","message":"...osc is not a function","retryable":false}`.

Changes: `USER_MANUAL.md` §10.1 and `doc/strdl.txt` now distinguish the helper
WebSocket OSC path from Strudel `.osc()`, list the reachable MIDI controls, and
record why `.osc()` is unavailable. `reference.json` gained curated `midi`
(reachable) and `osc` (unavailable at pin) entries with provenance. I004 in the
external-I/O wizard no longer evaluates `.osc()` and instructs the operator to
record `skip` for real packet send. `tests/unit/release_spec.lua` guards the
documented claims.

`NO_COLOR=1 make check` is green with `git diff --check` clean.

Final operator handoff for R-79 in
`tests/fixtures/external-io-manual/results/2026-12-19T11-44-41-582Z.jsonl`
recorded `I005-midi-device` as `skip` with the reason that headless Chromium
exposed no WebMIDI output port even with a ReceiveMIDI virtual port open. I001–
I004 passed earlier. R-79's exit criteria allow an explicit environment skip,
so R-79 is Done. That same skip satisfies R-99's opt-in operator check and is
cross-linked here; R-99 is Done. Both records were archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.

## R-103 song-structure scaffold (2026-12-18)

`:StrdlScaffold` and `<leader>sC` are thin wrappers over `strdl.scaffold()`
(`lua/strdl/scaffold.lua`). The fixed template declares four top-level
sections with placeholder note patterns and one `arrange([cycles, section],
...)` timeline. It is inserted at the cursor in one `nvim_buf_set_lines` call,
so it is one undo step; validation bounds the shape to 11 lines, 1024 bytes,
allowlisted section names and cycle counts of 1–64. No prompt, evaluation,
consent grant or session start is involved.

Recorded agent verification:

- `NO_COLOR=1 sh tests/run.sh tests/unit/scaffold_spec.lua tests/unit/lsp_spec.lua`
  — 280 passed, 0 failed across 280 checks and 3/3 specs. The new spec first
  failed three checks (a literal-pattern assertion, an unbounded extra line,
  and an incorrect empty-buffer expectation); all were corrected in the code
  and spec before the green run.
- `tests/unit/scaffold_spec.lua` covers template validation and rejection of
  malformed section bodies, cycle counts, tails and extra lines; insertion at
  the cursor with original source preserved, one-step undo and zero
  `StrdlEvalPre` events; invalid-buffer and non-Strudel refusals; the command,
  API and `<leader>sC` mapping; and overriding an occupied `<leader>sC`.
- Headless command enumeration is now 40 commands, matching
  `docs/COMMANDS.md`; the keymap spec expects 19 core mappings including
  `<leader>sC`, and the tutorial cheatsheet covers both new surfaces.
- Final `NO_COLOR=1 make check`: 866 passed, 0 failed across 866 checks and
  60/60 specs; documentation coverage (264 files), JavaScript types, Markdown
  width and whitespace clean; `git diff --check` clean.
- `CHROMIUM_PATH=/usr/bin/chromium make real-scaffold` (opt-in,
  `STRDL_REAL_ENGINE=1`): the committed `tests/fixtures/scaffold/basic.strudel`
  fixture, generated from the module template, evaluated in the hidden engine
  with `autostart: false` and produced 4 pattern events with no `eval_error`.
  `tests/unit/scaffold_spec.lua` asserts the fixture matches `scaffold.lines()`.

The human boundary is owned by the opt-in `make scaffold-wizard` walk: seven
cases across buffer edits, runtime playback and an edit/re-eval stress tier,
with a versioned JSONL handoff. Its procedure, response protocol and triage are
in [`SCAFFOLD_MANUAL.md`](SCAFFOLD_MANUAL.md), and its catalog is gated by
`tests/helper/scaffold-wizard.test.mjs`.

Operator handoff
`tests/fixtures/scaffold-wizard/results/2026-12-18T10-27-45-915Z.jsonl`
recorded 5 pass, 2 fail, 3 note. Triage on 2026-12-18:

- `S001-insert`, `S002-undo`, `S010-section-eval`, `S011-arrange` and
  `S020-edit-reeval` were executed by the operator and passed.
- `S003-refusal` was a real defect: the command reported no non-modal warning
  when invoked in a non-Strudel buffer. `strdl.scaffold.apply` now emits a WARN
  notice on `invalid_bufnr` and `not_strudel`; `scaffold_spec.lua` asserts both
  warnings, and `NO_COLOR=1 make check` is green at 873/873. A focused
  operator rerun in
  `tests/fixtures/scaffold-wizard/results/2026-12-18T10-40-02-050Z.jsonl`
  recorded `S003-refusal` as `pass`, closing this defect.
- `S004-keymap` initially failed with a note that the test Neovim environment
  had no leader commands available. `scripts/visual-session.sh` now sets
  `mapleader` to Space in controlled sessions, with a guarded regression test.
  A focused rerun in
  `tests/fixtures/scaffold-wizard/results/2026-12-18T10-59-27-660Z.jsonl`
  recorded `S004-keymap` as `pass` using Space, s, C. The original operator log
  was not rewritten.
- Notes: the earlier `S010` extmark observation was withdrawn by the operator
  in a later `S011` note. The `S020` note and the follow-up report that extmarks
  flicker instead of lasting a note's full duration are recorded as unresolved
  observations, not failures. Source inspection found the hidden page emits a
  four-cycle event window (`cycle - 2`.. `cycle + 2`) and Lua caches one batch,
  interpolating the playhead at 30 fps from an estimated `cps`; a long `arrange`
  timeline and sparse batches are a plausible cause. A headless helper run
  produced one batch because capture pauses when the stream is hidden, so this
  is a hypothesis, not a confirmed root cause. Investigation is owned by
  [R-114](ROADMAP.md#r-114--source-highlight-stability-under-long-arrange-timelines).

No opt-in browser, LSP server, network or install step entered `make check`,
`make verify` or CI. The real-engine check is recorded above. With S003 and
S004 closed, all seven wizard cases passed and R-103's exit criteria are met;
the item is `Done` and archived in
[`ROADMAP-2026-12-18.md`](archive/ROADMAP-2026-12-18.md). The extmark
observation is tracked separately by R-114 and does not block the scaffold
contract.

## R-96 DAW audio send workflow (2026-12-20)

Agent-side work is complete. `USER_MANUAL.md` section 10.2 and `RELEASE.md`
document a concrete, default-off send path for Linux (PulseAudio/PipeWire null
sink or JACK routing) and macOS (BlackHole or Loopback) using the existing
`audio_device_name` picker and `multi_channel_orbits` knob. The pinned source
confirms `audioDeviceName` selects the Web Audio output via `setSinkId()` from
read-only local device discovery, with a warning and system-output fallback on
failure. No protocol version, dependency, network path or implicit device
change is introduced.

`tests/unit/release_spec.lua` adds static text guards that tie the documents to
the shipped config keys and defaults. The opt-in `external-io-manual` wizard
owns this walk as tier T4: I006 discovers the DAW-visible output, I007 checks
the session-only picker and I008 records the audible send verdict.

**Verification (2026-12-20).** The test layer passed 902/902 (61/61 specs),
`make syntax` parsed 166 Lua files and `make docs-check` covered 271 files.
`make health`, `make md-width-check` and `git diff --check` passed when run
separately. `NO_COLOR=1 make verify` stopped at `types-check` because TypeScript
is not installed in this local environment; no code changed in this closeout,
so the missing dev dependency is an environment limitation, not a failure of
the R-96 docs or tests.

**Operator evidence (2026-12-20).** The first full walk recorded 5 pass, 1 skip
(`I004-osc-loopback`, no upstream compatibility) and 1 fail
(`I008-daw-audible`) in
`tests/fixtures/external-io-manual/results/2026-12-20T11-26-13-491Z.jsonl`.
Diagnosis: every wizard case launches a fresh Neovim through
`scripts/dev-session.sh`, whose generated init sets no `audio_device_name` and
auto-starts the runtime at `VimEnter`; the session-only device picked in I007
therefore did not carry into I008, so audio used the system output. The
operator re-ran I008 in isolation with the device set before a
`:StrdlQuit` /`:StrdlStart` reconnect and recorded `pass` in
`tests/fixtures/external-io-manual/results/2026-12-20T12-00-00Z-I008.jsonl`.
That is the required I008 pass into a DAW or virtual sink; R-96 is complete.
The local machine needed `CHROMIUM_PATH` pointed at the installed Google Chrome
because the Homebrew `chromium` wrapper referenced a missing application; that
is an environment fix, not a plugin change. No real device, browser, network
or install entered `make check`, `make verify` or CI.

## R-97 external audio receive evaluation (2026-12-19)

Static evidence from the pinned `@strudel/web@1.3.0` bundle and the offline
reference is recorded in `USER_MANUAL.md` section 10.3. The core `AudioIn` ugen
calls `navigator.mediaDevices.getUserMedia()` with hardcoded constraints and
no device selection; the Kabelsalat `audioin()` inside `K(...)` compiles to a
worklet fed from the superdough FX chain, not a capture stream. The hidden
Chromium is granted no media permission, the helper has no capture config or
consent RPC, and `:StrdlEnableAudio` covers only the output gesture (ADR-0012).
No general, DAW-routable audio-in is available at the pin, and the plugin never
calls `getUserMedia()` itself.

`tests/unit/release_spec.lua` guards the no-capture-key invariant and the
documented limitation. No real device, browser or network entered the required
gate. Whether headless Chromium could obtain a virtual input and grant a media
permission is a hypothesis, not a verified result. The operator decided
2026-12-19 to document the limitation only: no capture consent, config,
permission or worklet change is authorized, so no ADR is needed. R-97 is Done
and its record was archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.

## R-101 other live-coding sources evaluation (2026-12-19)

`USER_MANUAL.md` section 10.4 records the source-by-source evidence table for
OSC, MQTT, gamepad, motion, `mouseX` /`mouseY`, Kabelsalat `cc` /`clockdiv` and
MIDI clock/transport at the pinned versions. OSC receive and MQTT receive are
not upstream Strudel features; adding either would be a new bridge, not a
config toggle. Gamepad, motion, MQTT and OSC packages are not pinned
dependencies. Kabelsalat `cc` /`clockdiv` are DSL ugens inside `K(...)`, with no
`bpm` API; Strudel tempo is `setcpm` /`cpm`. MIDI clock/transport is `midicmd`
send-only, with no slave mode.

`tests/unit/release_spec.lua` guards the documented catalog and the offline
reference entries for `osc`, `mousex` and `midicmd`. No bridge, dependency,
protocol message or network path was added. The operator decided 2026-12-19 to
document the limits and authorize no OSC/MQTT/gamepad/motion bridge, so no new
ADR or dependency is needed. R-101 is Done and its record was archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.

## R-100 MIDI input evaluation (2026-12-19)

Static evidence from the pinned `@strudel/midi@1.3.0` and `@strudel/web@1.3.0`
bundles is recorded in `USER_MANUAL.md` section 10.5. `midin()` and
`midikeys()` exist and are injected into the helper page by the REPL prebake;
Kabelsalat `midifreq` / `midigate` / `midivel` / `midicc` exist inside `K(...)`.
`:StrdlConfigureMidi on` calls bare `navigator.requestMIDIAccess()` and
discards it, so it is an operator opt-in gate rather than a technical input
boundary. Evaluated MIDI constructs request their own access (with different
`sysex` shapes) regardless of the gate; `WebMidi.enable()` opens all enumerated
inputs, `midin()` may fall back to IAC or the first port, `midikeys()` needs a
started transport and a fixed note length, and no channel filter is applied.
`configureMidi(false)` does not revoke access in the page.

`tests/unit/release_spec.lua` guards the no-input-key invariant, the absence
of `midin` / `midikeys` offline-reference entries and the documented
limitation. The existing opt-in `I005-midi-device` case is an environment
skip (`TEST_PLAN.md` above): headless Chromium exposed no MIDI port. No real
device, browser or window entered the required gate. Curating `midin` /
`midikeys` from the vendored `live-docs.json`, landing Kabelsalat ugen entries,
and any consent/config or implementation each need an explicit operator
decision and an ADR-0039 amendment or a new ADR before code. The operator
decided 2026-12-19 to document the limitation only, so no curation, consent,
config or implementation is authorized. R-100 is Done and its record was
archived in
[`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md) in the same change.

## Definition of done for test coverage

Checked items are covered by local deterministic gates in the current tree.
Unchecked items require an external opt-in run or cover behavior that is
documented but outside the deterministic harness.

- [x] All required CI jobs pass on Linux and macOS with Neovim 0.11 and stable,
      Node 24; run 46315070324 passed at candidate commit `670e07a`, while Node
      26 is opt-in and Windows is excluded.
- [x] Fake LSP pins the published-v1 contract and exact three settings keys.
- [x] Config `config_version` migration/reload and protocol `strdl/1` handshake,
      version reporting, and unknown-version rejection are covered.
- [x] Fake headless engine covers consent denial with no gesture before grant,
      `start` /`quit`/`connect`/`disconnect` transitions, `VimLeavePre` cleanup,
      bounded reconnect with reason-bearing status/log payloads, full handshake
      health output, helper-side reattach, unavailable-engine failure,
      `strudel.log` bridging, latest-wins eval, and error/log events without a
      browser; visual/I-O methods remain out of WP3 scope.
- [x] Image-only visuals are covered by default-run fake-based Lua and helper
      specs: widget detection, fast-event `visual_image` handling, successful
      inline placement, zero text extmarks, one notice and zero visuals on
      failure, and cleanup. The helper's native stream is a transport-only pump.
- [x] The opt-in `make real-engine-inline` check verifies real canvas PNG paths
      including `_animate`; `:StrdlVisual on|off|toggle` is checked for visual
      gating, and the retired `:StrdlVisualStop` /`Summary`/`Snapshot` commands
      are checked as guidance-only no-ops. No window, layout, backend fallback,
      text summary, or snapshot path exists to test.
- On 2026-12-09, after the image-only removal, `NO_COLOR=1 make check` passed
  293/293 across 40 specs, `NO_COLOR=1 make verify` passed, helper tests passed
  56 checks, and `make real-engine-inline` recorded `PASS: 1 pattern batches
  from the real hidden engine` plus `PASS: 9 inline images, including
  real-canvas _animate frames`. No `visual_geometry` events remain.
- [x] Telescope extension is tested with a stub and the `vim.ui.select` fallback
      is tested separately with identical default/insert/preview actions.
- [x] Snippet discovery metadata, session-scoped trust warnings and explicit
      acceptance, local sample roots, and insert/undo semantics are covered,
      including assertions that picking never auto-evaluates.
- [x] Project config precedence (`setup()` > project config > defaults),
      data-only enforcement, unsupported-version handling, and recents/favorites
      opt-out are covered.
- [x] Eval composition, safety, `bufnr` targeting, bounded history,
      `refresh_only` skip notice, auto-eval cancellation, and all five versioned
      `User` autocommands are covered.
- [x] Opt-in real hidden-Chromium verification covers no-autostart evaluation,
      client-visible stop cancellation, and the panic mute/stop/hush sequence;
      Lua barrier ordering remains covered by deterministic fakes. This closes
      WP5's integration boundary.
- [x] Opt-in real Telescope verification and pinned-parser active highlighting
      pass locally; interactive key mappings remain a manual check. This closes
      WP6's integration boundary.
- [x] Log levels/redaction, strict control ordering, backpressure, status
      schema, `perf`, and `health_report` are covered.
- [x] WAV/PNG/event export and opt-in fake OSC/MIDI are covered with no network
      access.
- [x] Tutorial, dashboard, optional text objects, statusline format, and history
      presentation are covered by the dedicated `ux` layer
      (`tests/ux/onboarding_spec.lua`, `statusline_spec.lua`).
      Glossary/troubleshooting prose and `commentstring = '//'` after snippet
      insertion remain covered by documentation-consistency and workspace specs.
- [x] Session persistence under `stdpath('data')` with opt-in `session.persist`,
      explicit `strdl.session.save()`, named-session isolation, no
      browser-profile persistence, and simulated `VimLeavePre` cleanup are
      covered by the dedicated `session` layer with a stubbed data directory and
      the noop provider.
- [x] Health distinguishes missing components, reports versions/consent, and
      states that no visible browser window is expected.
- [x] Performance budgets are measured with the local advisory procedure and
      reported without gating required CI; an opt-in real-engine frame
      burst/heavy-eval/metrics check also passed.
- [x] Real server, real hidden browser, real Telescope, and hidden-engine
      performance/control/Hydra checks are documented as opt-in and excluded
      from required CI. Real WAV export and fake-peer I/O checks are implemented
      and recorded above; audible output remains an operator verdict. Node 26
      has an advisory CI job, not a required one.
- [x] No test sends data to an external service and no telemetry is emitted.

## R-108 visual engine Phase 0 validation (2026-12-21)

The Phase 0 research and ADR-0057/0058/0059 decisions were accepted on
2026-12-18. This section records the remaining evidence: a proof of concept
that bridges a real Hydra frame to a bounded local `visual_image` and a local
performance baseline. No Neovim Hydra source or config/command surface is
implemented here; that remains R-95.

### Deterministic gate additions

`tests/helper/visual-image.test.mjs` adds four local checks: metadata is bounded
and source tagged, one local PNG is written and a versioned event is emitted,
the opt-in dispatcher seam bridges a fake captured frame, and the seam stays
off by default. `tests/unit/hydra_spec.lua` and `tests/unit/release_spec.lua`
guard that the real check and the new baseline remain opt-in and outside the
required gate. `NO_COLOR=1 make verify` passed 918 checks across 61 specs with
zero failures; `make docs-check`, `make types-check`, `make md-width-check` and
`git diff --check` were clean. No required layer installed a browser, contacted
a network, or opened a visible window.

### Real proof of concept

`NO_COLOR=1 make real-engine-hydra` passed locally against hidden Chromium
159.0.8154.112 with protocol `strdl/1`, no audio autostart, no network access,
no visible window and no telemetry. A real `initHydra({ detectAudio: false })`
pattern emitted a source-tagged `visual_frame` (seq 1, 160x90, 1377 PNG bytes)
that the opt-in `hydra_visual_image` seam bridged into a `visual_image` event
with `widget_type=hydra`, `widget_key=hydra:0`, matching `seq`, a local PNG path
of the same 1377 bytes with visible pixels, and no base64 payload in the
protocol.

### Local performance baseline

`NO_COLOR=1 make visual-engine-baseline` passed on Linux with Neovim 0.13.0,
Node 26.15.1 and the same hidden Chromium. It captured 24 real Hydra frames at
a configured 8 fps, measured PNG encoding with an opt-in page-side `toDataURL`
wrapper, measured frame-to-image transport from event arrival times, then fed
the saved PNGs through the shipped `native_img` renderer with an injected fake
`vim.ui.img` API in idle and active-editing scenarios. A 5 ms timer ran during
both Neovim scenarios.

| Stage | Median | p95 | Notes |
| --- | ---: | ---: | --- |
| Frame generation interval | 133.00 ms | 134.00 ms | Includes the configured 8 fps cadence. |
| PNG encoding (page) | 0.10 ms | 0.20 ms | `canvas.toDataURL` in the hidden page. |
| Frame-to-image transport | 0.14 ms | 0.25 ms | Event arrival delta; local PNG path only. |
| Neovim image update, idle | 0.05 ms | 0.08 ms | 24 timer ticks over 24 renders. |
| Neovim image update, editing | 0.06 ms | 0.12 ms | 24 timer ticks over 24 renders. |

The fake backend recorded 48 creates and 47 deletes with zero update calls:
each animated Hydra frame had different bytes, so ADR-0058's create-new and
delete-old path ran. All 48 renders succeeded
and the timer kept firing in both scenarios. These are advisory local
measurements, not CI gates; the 12 fps default and fixed `zindex = 10` are
unchanged, and no 10 fps default is adopted without a real terminal run. Real
Kitty/Ghostty/tmux image presentation and upstream issue #43268 redraw loss
remain unverified here because headless Neovim uses an injected fake backend.

An opt-in human walk is available as `make hydra-visual-manual`. Its catalog and
wizard are deterministic and gated by
`tests/helper/hydra-visual-manual.test.mjs`, but the walk itself is not a gate
and no operator verdict has been recorded for it. The procedure and result
contract live in [`HYDRA_VISUAL_MANUAL.md`](HYDRA_VISUAL_MANUAL.md); the agent
does not claim any human-visible case as verified.

#### Operator walk, 2026-12-21

The operator ran `make hydra-visual-manual` and recorded the results in
`tests/fixtures/hydra-visual-manual/results/2026-12-21T06-09-07-685Z.jsonl`:
**3 pass, 5 fail, 0 skip, 0 note**. H001, H002 and H003 passed as executed by
the operator: real capture, advisory baseline, and `vim.ui.img` API presence.
H004–H008 were reported as failures: reserved rows appeared but no Hydra image
was visible, so refresh, stack, edit/cleanup and live-redraw could not be
judged. No environment skip was recorded, so none of these five is being
reclassified by the agent as an environment limitation. The agent did not
independently observe the terminal and does not claim these cases as verified
either way.

The probe now reports `native_img.status()` outcomes so a focused rerun can
distinguish `offscreen`, `set_failed`, `suspended` and `placed` -but-invisible.
A Neovim case must be rerun with its capture prerequisite in the same walk, for
example `node scripts/hydra-visual-manual.mjs --only H001,H004 --run`, because
each walk uses a fresh work directory for the real PNG manifest.

**H004 focused rerun (operator-supplied diagnostic):** the probe printed
`HYDRA_RENDER ok=true mode=single frames=3 outcomes={"1:hydra:0":"placed"}
placed=1`, and the operator still saw no image. `placed` means the shipped
renderer's `vim.ui.img.set()` returned a placement id; it does not prove the
terminal drew the pixels. An initial reading suggested a terminal/protocol
limitation, but that reading was wrong and is superseded below.

A second focused walk was recorded in
`tests/fixtures/hydra-visual-manual/results/2026-12-21T06-26-24-766Z.jsonl`:
**1 pass, 1 fail, 0 skip, 1 note**. The note named tmux; H004 still failed with
"no image rendered, inside or outside tmux". Inspecting the PNG bytes behind
the `placed` outcome showed every RGBA channel was zero: the Hydra frame was
fully transparent, so there were no pixels to see. This is the out-of-frame
WebGL capture risk recorded in `VISUAL_ENGINE_PHASE0.md`, not a terminal or tmux
limitation and not a `vim.ui.img` placement defect.

The hidden page now reads Hydra pixels on successive animation frames and
stages them through a 2D canvas that rejects a transparent read, and the opt-in
checks assert visible pixels with `tests/helper/png-pixels.mjs`. The baseline
also now evaluates `initHydra` before capture; it had been timing a blank
placeholder canvas. `make real-engine-hydra` and `make visual-engine-baseline`
both pass again with visible 160x90 frames.

A third walk was recorded in
`tests/fixtures/hydra-visual-manual/results/2026-12-21T06-38-20-479Z.jsonl`:
**6 pass, 1 fail, 0 skip, 0 note**. After the transparent-frame fix, H004, H005,
H006 and H008 now pass as observed by the operator. H007 alone fails with the
note "the image doesnt move down when I add another line on top of the code
line". A deterministic headless reproduction with a fake `vim.ui.img` API shows
that inserting a line above the anchor moves the placement row by one after
`native_img.refresh()`, so the anchoring path works in isolation. The H007
failure is therefore still a real human-visible observation with no confirmed
root cause; it is not being reclassified as an environment skip. The probe now
performs its own insertion above the anchor and prints
`anchor_row before->after`
so a focused rerun can show whether the reconstructed anchor moved in the real
terminal. No production renderer change was made without that evidence.

A fourth, focused walk was recorded in
`tests/fixtures/hydra-visual-manual/results/2026-12-21T06-46-30-794Z.jsonl`:
**2 pass, 0 fail, 0 skip, 0 note**. With the probe performing its own insertion
above the anchor, H001 and H007 both passed as observed by the operator. The
earlier H007 failure is superseded by this rerun; no production renderer change
was needed. Across the third and fourth walks, a person has now passed all eight
human-visible cases after the transparent-capture fix. No single walk recorded
all eight passes, and the agent did not observe any of them.
The operator also noted an expectation that Hydra should fill the whole buffer
background; that is outside the image-only inline boundary (ADR-0041 and
ADR-0044) and needs an explicit decision, not a silent contract change.

## R-95 Hydra source and background presentation (in progress)

ADR-0060 accepted the opt-in negative-z background mode on 2026-12-21 and
classified the selector under ADR-0024 as stable when opted into. The helper now
emits source-tagged `visual_image` frames whenever a Hydra stream is started;
no config key, command name or protocol field was added. `native_img.render`
accepts a `background` presentation with window geometry and a negative
z-index, reserves no virtual rows, and rejects a supplied `seq` older than the
last rendered frame. `strdl.visual.runtime` routes the selected Hydra source
without a widget anchor, and `strdl.set_visual_source()` /
`:StrdlVisual hydra [background]` expose the selection.

Deterministic evidence: `tests/visual/native_img_spec.lua` asserts the
background placement geometry, negative z-index, zero reserved rows and stale
seq rejection; `tests/visual/runtime_spec.lua` asserts anchor-free Hydra routing
and the dedicated cache key; `tests/unit/api_spec.lua` asserts the command
delegates to the API; the helper specs assert Hydra frames emit local
`visual_image` while draw frames do not. `NO_COLOR=1 make verify` passed 921
checks across 61 specs.

The opt-in wizard gained H009 for the human-visible background verdict. A
focused walk recorded in
`tests/fixtures/hydra-visual-manual/results/2026-12-21T07-13-13-842Z.jsonl`
gave **2 pass, 0 fail, 0 skip, 0 note**: the operator passed H001 and H009 after
the probe placed a real Hydra frame behind the buffer text. This is a person's
observation; the agent did not see the terminal. Negative z-index behavior is
still undocumented in Neovim and terminal-dependent, so H009 remains an opt-in
mode and stays skippable where a terminal cannot place images behind text.

R-95 closed on 2026-12-21 with these additional checks:

- `tests/io/export_spec.lua` forwards `source = 'hydra'` and the Hydra window
  through the existing gated `strdl.export_png()` path; no new command or
  config key was added.
- `make real-engine-hydra` now writes a manifest from its real capture and
  invokes `tests/integration/hydra_visual_inline.lua`, which feeds those real
  local PNGs through `strdl.visual.runtime` with an injected fake renderer. It
  printed `Neovim inline path rendered 3 real Hydra frame(s), seq=3`. The
  operator's H004/H009 verdicts remain the human-visible evidence.
- `tests/unit/health_spec.lua` asserts a read-only `visual.hydra` capability
  block (`assets`, `browser`, `available`, `background`, `guidance`) and that
  `:checkhealth` prints it. No browser is launched by the health report.
- `NO_COLOR=1 make verify` passed 921 checks across 61 specs; docs, types,
  width and whitespace gates were clean.

## R-109 LSP fact discoverability (2026-12-21)

ADR-0039 was amended to record LSP-sourced reference entries. The generator
appends `initHydra`, `clearHydra`, `H`, `o0` –`o3`, `setCps` and `s_polymeter`
from the pinned `strudel-lsp-server@1.5.0` fact documents, with descriptions
copied verbatim and an upstream source recorded in each entry. `_scope` and
`_spectrum` were already present as curated Visual entries and were not
duplicated. Regenerating the dataset also restored the two pinned-bundle
send-surface entries that a previous manual refresh had added to the artifact
but not to the generator; the output stays indented to match the committed
file. `tests/unit/reference_spec.lua` and `tests/helper/reference.test.mjs`
assert the names, categories and provenance. `USER_MANUAL.md`, `doc/strdl.txt`
and the tutorial list the runtime/Hydra names and state that `gd` has no
definition target for runtime-injected names.

`NO_COLOR=1 make verify` passed 922 checks across 61 specs; no required gate
invoked the LSP binary, contacted a network or installed anything.

## R-110 mini-notation node evaluation (2026-12-21)

ADR-0061 classifies the additive `mini` eval scope and selector as stable when
opted into. `strdl.mini` is pure and selects `mini_step`, `mini_subsequence` or
`mini_euclidean` nodes from a Tree-sitter tree with no new query file.
`strdl.eval.mini_range()` exposes the read-only range, and `scope = 'mini'`
evaluates the selected fragment without changing the buffer. Malformed
selectors return `mini_invalid`; absent nodes return `mini_unavailable`; there
is no fallback to line or buffer eval, and the fragment `should_hush = false`
policy is unchanged.

Deterministic evidence: `tests/unit/mini_spec.lua` covers kind/index selection,
narrowest-node-at-position, and refusal cases with fake syntax nodes;
`tests/unit/eval_spec.lua` proves a selected step is sent as a fragment, the
buffer is unchanged, and both error codes refuse dispatch. No required gate
needs a real parser, network or install. `NO_COLOR=1 make verify` passed 927
checks across 62 specs with docs, types and width gates clean.

## R-112 transport introspection (2026-12-21)

ADR-0062 classifies two additive read-only functions under ADR-0024. The
existing `strdl/1` `status` response gains a `clock` object with `cps`, `time`,
`started` and `pattern`; unavailable values are null rather than zero/false.
`strdl.transport_info(callback)` reads it through the existing `status` control
method and caches a snapshot; `strdl.transport()` returns a deep copy for
status lines. No playback control, consent grant, evaluation, protocol version,
config key or control command was added.

`tests/helper/transport.test.mjs` checks normalization bounds, the additive
status field with a fake engine, and the all-null shape when no engine status
exists. `tests/unit/api_spec.lua` checks the callback read, the cached sync
accessor, reuse of the `status` method, and the no-session snapshot. No real
browser or network is involved. `NO_COLOR=1 make verify` passed 932 checks
across 62 specs with docs, types and width gates clean.

## R-113 Strudel 1.4.0 pin study (2026-12-21)

`docs/archive/plans/STRUDEL_1_4_0_PIN_STUDY.md` records registry metadata
fetched on
2026-12-21 for the published 1.4.0 package set, the verified dependency delta,
an impact matrix and explicit `unverified` markers where no primary release
notes were retrievable. ADR-0063 records the accepted decision to keep the
current pins; no install, vendoring, lockfile change or protocol change was
made. `tests/unit/release_spec.lua` asserts the helper pins are unchanged and
that the study and defer decision exist. No required gate contacted a network
or installed anything; the study's registry reads were research-only.

## R-115 opt-in MCP intelligence client (2026-12-21)

ADR-0064 accepts a default-off, read-only client for the sibling
`strudel-mcp` stdio server. `editor.mcp = {enable = false, command = false,
timeout_ms = 5000 }` adds no config version, protocol constant, dependency or
pin. `strdl.mcp.setup()` records settings only; the first `lookup` or `inspect`
call lazily spawns the configured binary, performs a JSON-RPC 2.0
`initialize` handshake with protocol `2025-11-25`, sends
`notifications/initialized`, then calls only `strudel_lookup` or
`strudel_inspect`. Request ids are monotonic and capped at 32 outstanding;
each request has its own timer. Errors are explicit tables (`mcp_disabled`,
`mcp_invalid_params`, `mcp_unavailable`, `mcp_protocol_error`,
`mcp_tool_error`, `mcp_unexpected_response`, `mcp_timeout`, `mcp_send_failed`,
`mcp_stopped`, `mcp_busy`) and are surfaced non-modally.

`tests/unit/mcp_spec.lua` uses an injected fake transport to cover sixteen
cases: inert disabled setup, the full handshake and lookup wire arguments,
numeric `chansend` success, read-only inspect arguments, tool and JSON-RPC
errors, split stdout reassembly, timeout with a late reply ignored, `stop()`
and child-exit cleanup with respawn, spawn failure, initialize failure, input
rejection, libuv timeout timers, a throwing `jobstart`, command wrappers with
bounded summaries, and malformed-line recovery. No case spawns a
real process or contacts a network. `tests/unit/config_spec.lua` checks the
defaults and rejects an enabled client without a command or with a
non-positive timeout. `tests/ux/onboarding_spec.lua` proves the tutorial lists
the new commands, so the cheatsheet stays complete.

Verification run on 2026-12-21: `NO_COLOR=1 make verify` passed 959 checks
across 63 specs; `docs-check` reported 289 documented files, JavaScript types,
Markdown width and whitespace were clean, and `git diff --check` was clean.
Focused `NO_COLOR=1 tests/run.sh tests/unit/mcp_spec.lua` passed both the Lua
spec and the helper suite. No required gate installed, downloaded or spawned
`strudel-mcp`.

Required CI at commit `3c19ef7` failed in run `50776157121`: all four required
jobs reached `md-width-check` and reported `docs/MCP_MANUAL.md:110: 81 columns`.
The line was reflowed and the fix was committed as `8970b1e`. Required CI at
that commit passed in run `50781245348` (all four Linux/macOS, Neovim 0.11 and
stable, Node 24 jobs; advisory skipped). A local `NO_COLOR=1 make verify` at the
fix tree passed 959 checks across 63 specs with types, docs, width and
whitespace clean.

`docs/MCP_MANUAL.md` owns the opt-in human walk over a locally built server.
`scripts/mcp-manual.mjs` and `tests/integration/mcp_probe.lua` provide ten
escalating cases from the deterministic baseline through real lookup and
inspect, invalid input, spawn failure, `stop()` cleanup and concurrent calls;
`tests/helper/mcp-manual.test.mjs` contributes nine structural checks over the
catalog, buffers, command resolution, filters, result records and terminal-free
CLI. The
`make mcp-manual` target is never part of `check`, `verify` or CI.

Operator walk on 2026-12-21: M001 passed; M002 failed with the note "the output
didnt match the exected" in
`tests/fixtures/mcp-manual/results/2026-12-21T09-58-45-752Z.jsonl`. Triage
showed the status probe prints the expected
`mode=status enabled=true ready=false pending=0` when a command string is set,
and `mode=setup ok=false reason=no_command` when `STRDL_MCP_COMMAND` is unset.
The wizard now resolves a placeholder for the inert status case, warns when the
variable is unset, and clarifies that `:checkhealth strdl` has no MCP-specific
line. M002 has not been re-run; no real-binary verdict is claimed. The opt-in
wizard remains available to a human who has that binary, and the gate does not
depend on it.

A later operator run in
`tests/fixtures/mcp-manual/results/2026-12-21T10-39-09-379Z.jsonl` passed M001
and M002 but failed M003 with the note "whjen running the given command it errs
saying the file does not exist". The exact error text was not captured. Two
concrete hazards were found and fixed: the generated case printed a relative
`:luafile` path (now absolute, with `STRDL_ROOT` exported to the dev session),
and `fail_pending` called `vim.fn.timer_stop` on the libuv timer object returned
by `vim.defer_fn`, which raised a Lua callback error on real Neovim. A raw
JSON-RPC exchange against the locally built server returned real Atlas hits,
and a headless probe with a waiting event loop completed the same lookup
successfully; M003 was later confirmed by an operator with the real binary.

The operator later captured the exact failure: a literal placeholder path
`/actual/path/to/strudel-mcp` was used, and Neovim raised `E475... not
executable`, which `jobstart` propagated as an uncaught Lua error. `start()` now
wraps `jobstart` in `pcall` and reports `mcp_unavailable` with the underlying
message; a regression case injects a throwing `jobstart`. The wizard also
preflights `STRDL_MCP_COMMAND` with `test -x` and warns before launching.

A later operator log
(`tests/fixtures/mcp-manual/results/2026-12-21T11-28-12-156Z.jsonl`) recorded
M003–M005 as passed with real Atlas hits and a real parse outcome. M006 failed
with "diagnostics was 0": the probe used an unknown function name, which is
syntactically valid for `strudel_inspect`. The case now uses an unclosed call,
verified against the local server to produce a `missing-syntax` diagnostic.

Final operator walk: all ten cases have recorded passes across two logs.
`2026-12-21T11-28-12-156Z.jsonl` passed M003–M005;
`2026-12-21T11-32-35-425Z.jsonl` passed M001, M002 and M006–M010 with
7 pass, 0 fail, 0 skip and 0 note. No operator verdict is agent-authored, and
required CI must still be green at the final code commit before the `v1.5.0`
cut.

## `v1.5.0` release candidate (2026-12-21)

Prepared on `dev` from commit `f7ca481`. `NO_COLOR=1 make verify` passed 959
checks across 63 specs, with 289 documented files, JavaScript types, Markdown
width and whitespace clean; `make docs-tags`, `make clean` and `git diff
--check` also passed. Required CI was green at `f7ca481` in run `50799367971`
and at candidate commit `ee97643` in run `50800465710` (all four required jobs;
advisory skipped). No merge, tag, push to `main` or publication is claimed.
Compatibility pins are unchanged: Neovim 0.11+, ABI 15 parser `2.1.1`, LSP
`1.5.0`, helper Strudel packages `1.3.0` / `1.2.6`, `config_version = 1` and
protocol `strdl/1`.

## LSP pin refresh to `1.6.0` (2026-12-21, `v1.5.1`)

ADR-0065 records the upgrade from `strudel-lsp-server@1.5.0` to `1.6.0`.
Registry evidence: `npm view strudel-lsp-server version` reported `1.6.0`, and
the published `v1.6.0` release notes describe an additive MINOR with unchanged
capabilities, settings keys, diagnostic codes, engine requirements and parser
pin. Helper pins, offline reference data, `config_version = 1` and protocol
`strdl/1` are unchanged.

Validation after the code, test and documentation changes: `NO_COLOR=1 make
verify` passed 959 checks across 63 specs, with 289 documented files,
JavaScript types, Markdown width and whitespace clean; the structured health
report completed. Health then warned that the locally installed server was
`1.5.0` and did not match the new pin; the opt-in refresh and real-server
smoke were completed on 2026-12-22 and are recorded below.

Required CI at the release-prep commit `e7cd45b` ran as `50816831645`: after
the first macOS jobs were cancelled around the runner timeout and an approved
rerun, all four required jobs passed (Linux and macOS, Neovim 0.11 and stable,
Node 24; advisory skipped). The earlier run `50815561676` at the pin commit
`9f322a9` is superseded: its macOS jobs were cancelled when the newer run
started.

## Real `1.6.0` server smoke and health resolution (2026-12-22)

With explicit operator approval, the installed LSP was upgraded from `1.5.0`
to `1.6.0` using the same npm command as `:StrdlBootstrap`, without touching
the verified `2.1.1` parser:

```sh
npm install --prefix /home/zedro/.local/share/nvim/strdl/npm \
  --no-audit --no-fund strudel-lsp-server@1.6.0
```

`package.json` then reported `1.6.0` and `make health` reported OK for the
LSP command at version `1.6.0` with no version-mismatch warning. The opt-in
real-server smoke then passed against that binary:

```sh
STRDL_LSP_BIN=/home/zedro/.local/share/nvim/strdl/npm/node_modules/.bin/strudel-lsp-server \
  STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh
# INFO: real strudel-lsp-server smoke (...)
# PASS: published-v1 server attached with exact settings and answered documentSymbol
```

This closes the recorded `v1.5.1` real-server verdict gap. No repository code,
pin, config version or protocol changed; the install was local to this machine
and the required deterministic gate remains unchanged.

## Syntax correctness audit and fixes (2026-12-22)

A full syntax survey of the official Strudel docs, `@strudel/mini` krill
grammar, `tree-sitter-strudel@2.1.1`, `strudel-lsp-server@1.6.0`, vendored
runtime bundles and the `strdl` MCP atlas drove a deterministic bug hunt across
evaluation, hidden-page combination, logical-source scanning, editor helpers,
visual anchors and the offline reference. Failing-first regression specs were
added before each fix. The deterministic gate and opt-in real checks passed:

- `NO_COLOR=1 make verify`: **992 passed, 0 failed (63/63 specs)**; Lua syntax,
  module/function doc coverage (291 files), strict JS types, Markdown width,
  whitespace and structured health all clean.
- `STRDL_LSP_BIN=/home/zedro/.local/share/nvim/strdl/npm/node_modules/.bin/strudel-lsp-server STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`:
  PASS against published `1.6.0`.
- `make real-engine-controls`: PASS (`eval_errors=0`, no telemetry).
- Opt-in hidden-Chromium check of `snippets/09-layered-dub-tune.strdl` and
  `$: s("bd*4")`: both returned `ok: true` with `eval_error: null`.

Confirmed defects fixed include real `userdata` Tree-sitter node handling in
`node_range` / `parse_ok`, 1-based visual mark rows and UTF-8 selection
boundaries, adjacent-line range extraction, statement-level node climbing,
multi-line definition and import composition, grammar-valid `--` comments and
regex literals, `import` /`export` preamble parity for widget capture,
comment/template/block-comment scanning in `logical-source.mjs`, comment-aware
editor and widget scanners, UTF-16 ↔ byte conversions for LSP hover/diagnostics
and source-map rows, template literal highlighting, and 16 curated
mini-notation reference entries. Labelled `$:` evaluation is handled by the
integration branch's `pattern-combiner.mjs` and `@strudel/repl` -before-web
import order, preserving Strudel's own `.p(label)` registration.

Remaining external limitations, documented in `docs/USER_MANUAL.md` §5.1:
`strudel-lsp-server@1.6.0` informational hints for `setcps`, `S` and `_animate`;
`tree-sitter-strudel@2.1.1` grammar gaps on `%`, `??`, `?.`, `c!`, `c(3, -8)`
and non-ASCII JS identifiers (tolerated by evaluation, still warned by the LSP).

## Strudel 1.4.0/1.3.0 runtime pin refresh (2026-12-22, ADR-0066)

After explicit operator approval, `make helper-refresh` installed exact
`@strudel/web@1.4.0`, `@strudel/repl@1.4.0`, `@strudel/draw@1.3.0` and
`@strudel/hydra@1.3.0` pins while retaining `hydra-synth@1.4.0` and
`@strudel/reference@1.2.2`. Transitive `@strudel/core@1.3.0`,
`@strudel/pattern@1.3.0` and `fraction.js@5.3.4` (MIT) are vendored locally
for the browser import map. The hidden page bridges upstream `_` -prefixed
widget methods onto the active Pattern class and protects the tagged
`initHydra` wrapper via a non-writable getter.

Validation on the refreshed runtime:

- `NO_COLOR=1 make verify`: 992 passed, 0 failed (63/63 specs).
- `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`: PASS against `1.6.0`.
- `make real-engine-smoke`: PASS; handshake reports `web@1.4.0`,
  `repl@1.4.0`, `draw@1.3.0`.
- `make real-engine-controls`: PASS (`eval_errors=0`, no telemetry).
- `make real-engine-inline`: PASS (24 inline images, non-blank frames).
- `make real-engine-hydra`: PASS (visible local Hydra WebGL pixels).
- `make visual-engine-baseline`: PASS (24 frames; median generation 117.00 ms,
  page PNG encoding 0.20 ms, transport 0.11 ms, Neovim update 0.03 ms idle).
- Real hidden-Chromium check of `snippets/09-layered-dub-tune.strdl` and
  `$: s("bd*4")`: both `ok: true`, `eval_error: null`, with `$:` labels and
  `.p` intact.
- `git diff --check`: clean (vendored third-party whitespace exempted via
  `.gitattributes`).

## LSP 1.7.0 and parser 2.2.1 pin upgrade (2026-12-22, ADR-0067)

`strudel-lsp-server@1.7.0` is byte-identical to `1.6.0` in `dist/` except for
its `tree-sitter-strudel@2.2.1` dependency; capability matrix, settings and
generated `strudel-1.3.0` facts are unchanged. Both latest pins were installed
locally via the opt-in path and validated:

- `NO_COLOR=1 make verify`: 1002 passed, 0 failed (63/63 specs), doc coverage,
  strict JS types, Markdown width, whitespace and structured health clean.
- `make health`: parser pin `2.2.1` and LSP `1.7.0` OK, no warnings.
- `STRDL_LSP_BIN=... STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`: PASS.
- `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`: PASS (ABI 15, pinned
  parser `2.2.1`, both official queries parse, 14 highlight captures active).
- Direct parser comparison: `note("c(3, -8)").dec(0.5)` now parses without
  ERROR on `2.2.1`; `c!` /`c!!`, `%`, `??`, `?.` and non-ASCII identifiers
  remain known gaps tolerated by `lua/strdl/eval.lua`.
- `git diff --check`: clean.

## `v1.6.0` release gate (2026-12-22)

Final `dev` state after colorscheme-linked UI highlights, catalog-driven menus,
ADR-0066/0067 pin upgrades and release metadata:

- `NO_COLOR=1 make verify`: 1004 passed, 0 failed (64/64 specs), doc coverage,
  strict JS types, Markdown width, whitespace and structured health clean.
- Required CI run `51053376542` passed all four required jobs (Linux/macOS ×
  Neovim 0.11/stable, Node 24; advisory skipped) after reruns of a cancelled
  macOS stable runner job (`51050858438` and early attempts on `51053376542`
  were cancelled with no runner assigned, not test failures).
- `git diff --check`: clean.

## Offline reference prose and API-fact refresh (2026-12-22)

Refreshed `runtime-helper/public/vendor/@strudel/reference/dist/live-docs.json`
from the current `https://strudel.cc/` `Repl` astro-island `props.docs` dataset
(624 entries, Strudel 1.3/1.4 era; AGPL-3.0-or-later provenance in
`PROVENANCE.md`), extended `scripts/build-reference.mjs` with `mini`, `xen` and
`edo` packages, and appended 13 provenance-tagged 1.3/1.4 API facts from
`strudel-lsp-server@1.7.0` (`scripts/data/lsp-api-facts.json`). The generated
`lua/strdl/data/reference.json` now has 629 entries. `reference.lookup`
prefers exact spelling over case-insensitive collisions (`H` over `h`).

- `node scripts/build-reference.mjs`: deterministic regeneration, 629 entries.
- `NO_COLOR=1 make verify`: 1005 passed, 0 failed (64/64 specs), doc coverage,
  strict JS types, Markdown width, whitespace and structured health clean.
- `git diff --check`: clean.

## `_animate` visible-change lifecycle (2026-12-22, R-91 agent work)

With `@strudel/draw@1.3.0`, upstream `Pattern.animate` (`callback`, `sync`,
`smear`) is fully implemented. The hidden page drives the captured frame
callback with `performance.now()` and maps plain note haps to bars via its
documented `callback` argument. `make real-animate-lifecycle` now hashes PNG
bytes at emission time (the local PNG path is reused) and asserts visible
change:

- `make real-animate-lifecycle`: PASS — 3 frames, 3 distinct hashes; one shared
  `_animate:0` key for multiple markers; no frames after `stop_visual` or
  `quit`.
- Operator decision (2026-12-22): `_animate` is plugin-only and has no upstream
  REPL parity target, so the `make animate-parity` wizard was removed and R-91
  was closed; see `docs/archive/ROADMAP-2026-12-22.md`. The agent-side
  `make real-animate-lifecycle` check and deterministic specs remain.

## Scale-dependent advisory benchmarks (2026-12-22)

`make perf-scale` runs `tests/advisory/scale.lua` and
`tests/advisory/scale-node.mjs` against a synthetic 6780-line buffer and the
629-entry expanded reference sidebar. It is advisory and never gates `check`,
`verify` or CI. All measurements are local on Linux 7.3.9-arch1-1, Neovim
0.13.0 and Node 26.15.1; the pinned Tree-sitter parser was not loaded by the
minimal init, so Tree-sitter-dependent paths took their text fallbacks.

| Workload | Before (median / p95) | After (median / p95) |
| --- | --- | --- |
| `source_highlight.tick` (8 events, 6780 lines) | 10.057 / 14.414 ms | 0.467 / 1.709 ms |
| `source_map.event_range` (6780 lines) | 0.833 / 4.036 ms | 0.040 / 0.207 ms |
| `sidebar.refresh` (629 entries, 9 expanded) | 9.969 / — ms | 1.037 / 2.847 ms |
| `sidebar.filter("n")` (expanded) | 7.990 / 8.848 ms | 1.094 / 1.708 ms |
| `findCalls` (Node, 6780 lines) | 54.439 / 62.964 ms | 33.145 / 39.693 ms |
| `findCalls` (Node, 1150 lines / 57 KB) | 6.504 / 6.917 ms | 6.089 / 7.645 ms |

Changes: `source_map.locate` reads only the two resolved rows instead of the
whole buffer; `sidebar.devicon` resolves `nvim-web-devicons` once per
`sidebar.build` via `state.devicons`; `logical-source.mjs` reuses `maskNonCode`
output and advances a statement cursor instead of reversing the statement list
per call. Control `NO_COLOR=1 make perf-advisory` remained green with 0 budget
overruns; `NO_COLOR=1 make verify` passed 1002/1002 checks across 65 specs.

## Security audit remediation (2026-12-22)

Static security review found no critical or high remote vulnerabilities; the
four highest-priority local enforcement gaps were fixed with regression tests
that fail before the fix:

- Consent: helper `evaluate` requires explicit boolean `meta.autostart`; the
  hidden page defaults to `false`; `export.wav` resumes audio only with consent.
- Export confinement: `visual.snapshot` routes through `export.png` 's enable
  gate and symlink-aware path check; `realpathWithMissing` now follows dangling
  symlinks (R-128 records health-report redaction and ADR wording follow-ups).
- Temp frames: `runtime-helper/tmp_png.mjs` writes UUID `O_EXCL` `0600` files,
  checks the PNG signature, and unlinks replaced/teardown frames.
- OSC host: `oscWebSocketUrl` / `config.valid_osc_host` reject URL syntax before
  peer creation or event forwarding.

Commands run and results:
- `NO_COLOR=1 make verify`: 1008 passed, 0 failed (65 specs), typed docs,
  strict JS types, 80-column Markdown, whitespace, structured health clean.
- `make real-audio-consent`: PASS (audibility remains an operator verdict).
- `make real-animate-lifecycle`: PASS (3 frames, 3 distinct hashes).
- `make io-fake-peers`: PASS (10/10 fake peer and export checks).
- `make real-export-wav`: initially failed with `InvalidStateError: Cannot close
  a closed AudioContext` in vendored `@strudel/web@1.4.0` `renderPatternAudio`;
  resolved under R-133 (see below).

Remaining security and upstream-parity items are in `docs/ROADMAP.md`
R-116–R-125 and the R-133 archive.

## Built-in identifier completion (R-116, 2026-12-22)

Operator decision: built-in identifier autotrigger with an opt-out config key,
no new dependency. `lsp.completion.identifier_trigger = true` registers a
throttled `TextChangedI` autocmd per attached Strudel buffer that invokes the
built-in LSP omnifunc for bare identifier prefixes of two or more characters
outside strings and comments (Tree-sitter node, conservative line heuristic
fallback). Member chains after `.` stay with Neovim's built-in dot autotrigger;
the autocmd is removed on `LspDetach` / buffer unload.

- `NO_COLOR=1 make verify`: 1009 passed, 0 failed (65 specs), including the new
  `tests/unit/lsp_spec.lua` trigger, throttle, comment/member exclusion and
  config validation cases.
- `STRDL_REAL_LSP=1 STRDL_LSP_BIN=<installed 1.7.0 bin> tests/integration/real_lsp.sh`:
  PASS (published-v1 server attach and `documentSymbol`).
- Operator human walk (`make completion-wizard`,
  `tests/fixtures/completion-wizard/results/2026-12-22T17-12-57-180Z.jsonl`):
  C002–C009 passed (8 operator verdicts). C001 was recorded `fail` during an
  intermediate uncommitted state (menu catalog grew to 18 entries before
  `tests/helper/menu.test.mjs` index assertions were updated); `NO_COLOR=1
  ./tests/run.sh tests/unit/lsp_spec.lua` subsequently passed 359/359 checks,
  and the operator confirmed all tests pass. All 9 cases are therefore verified.
- Health reports `autotrigger` /`identifier_trigger` plus completion-engine
  conflicts; `docs/COMPLETION_MANUAL.md` owns the human procedure.

## Curated LSP diagnostic defaults (R-117, 2026-12-22)

`lua/strdl/config.lua` sets curated `strudelLsp.diagnostics.severity` defaults
(`unknown-global` and `unknown-pattern-method` → `hint`; all other codes at
their server defaults), fully overridable through the forwarded settings.
`lua/strdl/lsp.lua` installs a client-scoped
`textDocument/publishDiagnostics` handler whose `M.filter_diagnostics` drops
only exact grammar-gap `syntax-error` snippets (`%`, `??`, `&&`, `||`, `?.`,
short non-ASCII identifier tokens), preserving real syntax errors and
mini-notation diagnostics. Upstream patch drafts for
`PedroZappa/strudel-lsp-server#3` and `PedroZappa/tree-sitter-strdl#7` are
handed off separately in `/tmp/opencode/upstream-patches/`.

- `NO_COLOR=1 make verify`: 1016 passed, 0 failed (65 specs), including new
  `tests/unit/lsp_spec.lua` cases for default/override severity, handler
  presence, exact snippet drops and retained diagnostics.

## First-set onboarding and health consistency (R-118, 2026-12-22)

`lua/strdl/health.lua` now reports `'Visual mode: image-only inline; no text
fallback; opt-in Hydra background (ADR-0060)'`, and `doc/strdl.txt` clarifies
the background presentation and teardown wording. `lua/strdl/dashboard.lua` and
`lua/strdl/tutorial.lua` present a compact first-set checklist (installRuntime /
bootstrap, checkhealth, `:StrdlGo`, Neovim 0.13+ Kitty visual prerequisite).

- `NO_COLOR=1 make verify`: 1016 passed, 0 failed (65 specs), including new
  description assertions in `tests/ux/onboarding_spec.lua` and health wording
  assertions in `tests/unit/health_spec.lua`.

## Visual backend boundary confirmation (R-119, 2026-12-22)

Operator decision: keep `vim.ui.img` as the only visual backend permanently; no
ASCII/text fallback or alternate graphics protocol (confirming ADR-0041/0044).
`SPEC.md`, `docs/adr/0041-image-only-inline-visuals.md`, `README.md`,
`doc/strdl.txt` and `docs/USER_MANUAL.md` now state the Neovim 0.13+ / Kitty
boundary and that a failed render produces one notice, zero visuals and no
effect on audio. `tests/ux/surface_docs_spec.lua` asserts this boundary across
the surface docs.

- `NO_COLOR=1 make verify`: 1017 passed, 0 failed (65 specs).

## Local PNG/WAV preview (R-120, 2026-12-22)

`:StrdlPreview [path]` / `strdl.preview` provides local preview of exported
`.png` and `.wav` files without a new dependency or export gate. Lua and helper
both enforce `runtime.io.export.dir` confinement including dangling symlinks
(`lua/strdl/export.lua`, `runtime-helper/export.mjs` `resolveExportPath`). PNG
preview uses `vim.ui.img` only (`lua/strdl/preview.lua`, R-119); WAV preview
uses a consent-gated `audio.preview` control and the hidden page's
`getAudioContext().decodeAudioData()` without touching pattern state.
GIF/video export remains deferred.

- `NO_COLOR=1 make verify`: 1020 passed, 0 failed (66 specs), including new
  `tests/io/preview_spec.lua` and `audio.preview` cases in
  `tests/helper/io.test.mjs`.

## External input boundary confirmation (R-121, 2026-12-22)

Inspection of the pinned vendored bundles confirmed that upstream exposes
`audioin()` (`@strudel/web`) and `midin` /`midikeys` (`@strudel/repl`), but they
depend on fixed `getUserMedia({ audio: true })` /
`enableWebMidi({ sysex: true })` calls with no device selection, per-session
capture consent or listener cleanup.
`getAudioDevices()` itself calls `getUserMedia({ audio: true })`, recorded as a
constraint on R-130. The plugin therefore confirms input as an unsupported
limitation (no new ADR or input bridge); `SPEC.md` §2 and `USER_MANUAL.md`
§10.3/10.5 document the evidence and requirements to revisit it.

- `NO_COLOR=1 make verify`: 1022 passed, 0 failed (67 specs), including new
  `tests/io/input_boundary_spec.lua` and hidden-page static guards in
  `tests/helper/events.test.mjs`.

## Multi-session boundary confirmation (R-122, 2026-12-22)

Operator decision: confirm shared-clock / phase-locked multi-session playback
as a non-goal and retire the unwired `lua/strdl/sync.lua` prototype and
`tests/unit/sync_spec.lua`. Named sessions (`lua/strdl/session.lua`) and opt-in
`session.persist` (`lua/strdl/persistence.lua`) remain the supported
multi-buffer story; no `strdl/1` `sync_group` /`sync_role`/`clock` fields were
added. `SPEC.md` §2, ADR-0037, `docs/adr/README.md`, `doc/strdl.txt`,
`docs/PLUGIN_SKELETON.md`, and `USER_MANUAL.md` §7.1 reflect the decision.

- `NO_COLOR=1 make verify`: 1018 passed, 0 failed (66 specs).

## Remaining scale hot paths (R-123, 2026-12-22)

`make perf-scale` now also measures `widgets.text_detect`, cached
`widgets.buffer_calls`, and `source_map.note_eval`. Optimizations:
`lua/strdl/visual/widgets.lua` masks comments/strings with byte slices instead
of per-character arrays and caches detections by `(bufnr, changedtick)`;
`lua/strdl/visual/native_img.lua` and `lua/strdl/visual.lua` use the cached
detectors; `lua/strdl/source_map.lua` indexes buffer rows by text once per
`note_eval`; `lua/strdl/eval.lua` reads the buffer lazily for
`fragment_context = 'none'`; `lua/strdl/sidebar.lua` caches git status for
`state.git_status_ttl_ms = 1000` and invalidates on trusted `BufWritePost`.

| Workload | Before (median) | After (median) |
| --- | --- | --- |
| `widgets.text_detect` (6780 lines) | 25.573 ms | 4.192–4.459 ms |
| `widgets.buffer_calls` warm (6780 lines) | ~25 ms (uncached) | 0.000 ms (p95 0.014 ms) |
| `source_map.note_eval` (256 code lines / 6780 buffer) | 1.519 ms | 0.780–0.817 ms |
| `git status --porcelain -uall` per patterns refresh | 3.710 ms | cached 1 s; invalidated on save |

The `_animate` full-screen `toDataURL` hypothesis was measured on a 500x60
hidden canvas: 0.10 ms median / 0.30 ms p95 — not a bottleneck, no change made.

- `NO_COLOR=1 make verify`: 1018 passed, 0 failed (66 specs; save-marker
  regression preserved by BufWritePost cache invalidation).
- `make perf-scale`, `make real-engine-perf`: PASS.

## Network sample-map transparency (R-124, 2026-12-22)

`runtime.network.sample_maps` (default `true`, startup-only) forwards to the
hidden browser as `?sample_maps=0` when disabled. The hidden page emits one
non-modal `sample_maps_network` `strudel.log` entry before its seven
`raw.githubusercontent.com` registrations and registers no URLs when disabled;
`lua/strdl/sample_maps.lua` `network_entries()` hides the sidebar Sounds and
samples-picker network groups in offline mode; `:checkhealth strdl` reports the
state. No sample files are vendored (ADR-0031 unchanged).

- `NO_COLOR=1 make verify`: 1020 passed, 0 failed (67 specs), including new
  `tests/workspace/sample_network_spec.lua` and static hidden-page guards.
- `make real-sample-network` (opt-in, `STRDL_REAL_SAMPLE_NETWORK=1`): PASS —
  7 URLs and startup notice by default; 0 URLs and `sample_maps=0` offline.

## Documentation surface consolidation (R-125, 2026-12-22)

Moved 17 historical implementation plans, capability studies and pin studies
from `docs/` to `docs/archive/plans/`, updated every relative and `docs/...`
reference across ADRs, archives, manuals, Makefile and specs, and simplified
[`docs/README.md`](README.md) to point at the plans directory. A deterministic
drift check in `tests/ux/surface_docs_spec.lua` verifies:
`docs/RELEASE.md` is the sole current-release status owner; README, VERSIONING
and Vim help point to it without competing claims; Vim help publication
evidence matches `RELEASE.md`; and all 17 plans live under
`docs/archive/plans/` with none left at `docs/` root.

- `NO_COLOR=1 make verify`: 1021 passed, 0 failed (67 specs), including
  80-column Markdown width after link reflow.

## Real WAV export AudioContext state (R-133, 2026-12-22)

Root cause: vendored `@strudel/web@1.4.0` `renderPatternAudio`
(`dist/index.mjs:8124-8130`) begins with `let a = getAudioContext(); await
a.close();`, which throws `InvalidStateError: Cannot close a closed
AudioContext` whenever the live context is already closed (first export or a
repeat export after `.finally(setAudioContext(null))`). The plugin's hidden
page now calls the vendored `web.setDefaultAudioContext()` before rendering
when `getAudioContext()` is absent or `state === 'closed'`, so upstream always
closes an open context without modifying the vendored bundle.

- `NO_COLOR=1 make verify`: 1021 passed, 0 failed (67 specs), including a
  hidden-page static guard in `tests/helper/events.test.mjs`.
- `make real-export-wav`: PASS — first and repeat exports in one session, both
  valid RIFF/WAVE (705644 bytes each).

## Full-window draw background presentation (ADR-0068, 2026-12-23)

`runtime-helper/public/full-window-options.mjs` detects and strips
underscoreless
canvas methods outside comments/strings; the hidden page paints the matching
pinned `@strudel/draw` / analyser painter on a bounded hidden 960×540 canvas
and emits `visual_image` frames with `presentation = 'background'` and key
`<method>:background`. `runtime-helper/events.mjs` forwards the optional
presentation field and `lua/strdl/visual/runtime.lua` routes it through
`native_img.render`'s window-sized negative-z-index `background_placement`,
shared with Hydra (ADR-0060). Teardown on stop/pause/hush/re-eval/quit.

- `NO_COLOR=1 make verify`: 1026 passed, 0 failed (67 specs), including
  `tests/helper/full-window-options.test.mjs`,
  `tests/helper/full-window-wizard.test.mjs`, and `render_full_window` in
  `tests/visual/runtime_spec.lua`.
- `make real-full-window`: PASS — all nine methods + global form emit valid
  960×540 background PNGs with zero paint/eval errors and no frames after stop.
- `make real-engine-hydra`: PASS — real Hydra frames verified for both inline
  and full-window background presentation.
- Human presentation boundary is owned by the opt-in
  `make full-window-wizard` (`docs/FULL_WINDOW_MANUAL.md`, 18 cases).

## Small security follow-ups and v1.7.0 prep (2026-12-23, R-127–R-129)

- R-127: bounded stdio/log buffers (`MAX_STDIO_LINE_BYTES`,
  `MAX_OUTPUT_BUFFER`, `truncateLogMessage`) with
  `tests/helper/stdio-bounds.test.mjs` and a Lua source guard.
- R-128: redacted `runtime.last_error.message` in `health_report.build()`
  (`tests/unit/health_spec.lua`) and reconciled ADR-0026 / ADR-0008 wording.
- R-129: exact `playwright-core@1.65.1` pin in `runtime-helper/package.json`
  with lockfile/integrity assertions in `tests/helper/deps.test.mjs`.
- Advisory `make perf-scale` now measures a 960×540 full-window temp PNG write
  plus envelope JSON: 0.019 ms median / 0.469 ms p95.
- `NO_COLOR=1 make verify`: 1037 passed, 0 failed (67 specs).

## Hidden-page AudioContext self-close fix (FW003, 2026-12-23)

Operator `make full-window-wizard` recorded `FW003-pianoroll` as `fail` with
"the piano roll does not move or any audio play" in
`tests/fixtures/full-window-wizard/results/2026-12-23T09-12-32-648Z.jsonl`
(FW001/FW002 passed). Diagnosis in the hidden Chromium showed a fresh
`new AudioContext()` is `running` at 48 kHz, while
`@strudel/web@1.4.0`'s shared `web.getAudioContext()` was `closed` after page
load, after `initAudio`, and after `evaluate` with `started: true`. Passing no
options to `web.initStrudel()` made `webaudioRepl` close its own newly created
shared context; upstream `initAudio` does not call `resume()` on a live
context. Pattern evaluation and PNG frames still worked, so FW001 passed, but
Web Audio output was dead.

`runtime-helper/public/index.html` now calls
`web.initStrudel({ audioContext: new AudioContext() })` and exposes
`strudelMirror.audioState()` for real-engine diagnostics.

Regression checks that failed before the fix and passed after it:

- `NO_COLOR=1 node tests/helper/run.mjs tests/helper/engine.test.mjs`: before,
  355/356 with the explicit-live-context source assertion failing; after,
  356/356.
- `make real-full-window`: before, `FAIL: hidden page AudioContext was closed
  during REPL init`; after, `PASS` with `AudioContext state=running` and all
  nine background methods valid.

Additional checks after the fix: `NO_COLOR=1 make verify` 1037/1037 (67 specs),
`STRDL_REAL_AUDIO=1 node tests/integration/real_audio_consent.mjs` PASS
(audibility remains an operator verdict), `make real-engine-hydra` PASS, and
`make real-animate-lifecycle` PASS. A fresh operator
`make full-window-wizard --resume` walk is pending to replace the pre-fix
FW003 failure and complete FW004–FW018. Operator rerun recorded FW003 `pass`
in `tests/fixtures/full-window-wizard/results/2026-12-23T09-35-02-086Z.jsonl`,
confirming audible playback and motion.

## Continuous punchcard sliding window (FW004, 2026-12-23)

Operator `make full-window-wizard` recorded `FW004-punchcard` as `fail` in
`tests/fixtures/full-window-wizard/results/2026-12-23T09-35-02-086Z.jsonl`:
"the next cycle is popping into the visual all at once instead of the notes
appearing one by one as there is space for them". `paintFullWindow` passed the
integer-cycle `haps` array (`queryArc(cycle - 2, cycle + 2)`) to the pinned
punchcard painter while passing continuous scheduler `time`, so the visible
range jumped by a whole cycle at each rollover. The upstream `Drawer` queries
a sliding `[now - 2, now + 2]` arc and keeps only onset haps.

`runtime-helper/public/punchcard-options.mjs` now exports
`punchcardVisibleHaps(pattern, fallbackHaps, time)` and the hidden page uses
it for both full-window and inline `punchcard` / `wordfall` frames before
applying `hideNegativeHaps`.

Regression checks that failed before the fix and passed after it:

- `NO_COLOR=1 node tests/helper/run.mjs tests/helper/engine.test.mjs`: before,
  357/358 with the sliding-window source assertion failing; after, 358/358.
  New pure specs in `tests/helper/punchcard-options.test.mjs` assert the exact
  continuous query bounds (`0.75 → [-1.25, 2.75]`, `1.25 → [-0.75, 3.25]`),
  onset filtering and fallback behavior.
- After the fix: `NO_COLOR=1 make verify` 1039/1039 (67 specs),
  `make real-full-window` PASS (`AudioContext state=running`), and
  `STRDL_REAL_AUDIO=1 node tests/integration/real_audio_consent.mjs` PASS.
  A fresh operator `make full-window-wizard --resume` walk is pending to
  replace the FW004 failure and complete FW005–FW018. Operator rerun recorded
  FW004–FW007 `pass` in
  `tests/fixtures/full-window-wizard/results/2026-12-23T09-48-53-372Z.jsonl`,
  confirming smooth punchcard/wordfall scrolling.

## Full-window analyser attachment (FW008, 2026-12-23)

Operator `make full-window-wizard` recorded `FW008-scope` as `fail` in
`tests/fixtures/full-window-wizard/results/2026-12-23T09-48-53-372Z.jsonl`:
"the base line does not move with the sound". Because `stripFullWindowCalls`
removes `.scope()` / `tscope()` / `fscope()` / `spectrum()` before
`repl.evaluate`, no sounding hap carried the upstream `analyze` control, so
`web.getAnalyzerData('time', 1)` returned `undefined` and the painter always
substituted a flat baseline.

`runtime-helper/public/full-window-options.mjs` now exports
`fullWindowAnalyserSuffix(code)` and `attachFullWindowAnalyser(target, source)`:
the suffix detects those four underscoreless methods outside strings/comments
and the attach helper drops trailing comment/blank lines and appends
`.analyze(1)` to the last code line. The first attempt appended the suffix to
the whole buffer, which placed `.analyze(1)` on a new line after the wizard's
trailing comments and still failed FW008; attaching it to the code line fixed
the regression.

Regression checks that failed before the fix and passed after it:

- `NO_COLOR=1 node tests/helper/run.mjs
  tests/helper/full-window-options.test.mjs tests/helper/engine.test.mjs`:
  before, 358/359 with the analyser-attachment
  source guard failing; after, 360/360. New pure specs assert `.analyze(1)`
  for all four methods, no attachment for comments, strings, inline
  `_scope()` or non-analyser methods, and attachment past trailing comments.
- End-to-end real-page probe evaluating the exact `render_case_buffer` output
  for `FW008-scope` with consent: `getAnalyzerData('time', 1)` yields 4096
  samples with peak magnitude 0.2929 (previously `undefined`). Captured
  960x540 PNG frames show a moving waveform spanning y 190–349 instead of a
  4px flat baseline.
- After the fix: `NO_COLOR=1 make verify` 1041/1041 (67 specs),
  `make real-full-window` PASS, and
  `STRDL_REAL_AUDIO=1 node tests/integration/real_audio_consent.mjs` PASS.
  A fresh operator `make full-window-wizard ARGS='--resume'` walk is pending to
  replace the FW008 failure and complete FW009–FW018.

## Full-window wizard triage and defect fixes (2026-12-23, FW004–FW018)

Operator walk
`tests/fixtures/full-window-wizard/results/2026-12-23T10-05-38-965Z.jsonl`
recorded 5 pass / 10 fail. Reproducible defects were fixed:

- **FW012** (`Unexpected token (7:26)`): `stripFullWindowCalls` computed the
  opening-paren offset relative to the wrong base when a global call followed
  a newline, leaving a dangling `)` in `pianoroll(note(...).gain(0.5))`.
  Now removes the wrapper name and both parentheses; pure spec updated to
  assert valid output, and a real-page probe of `FW012-global-composition`
  evaluates with `ok=true`.
- **FW014** (`osc is not defined`): the wizard case omitted upstream's
  required `await initHydra({ detectAudio: false });`, unlike
  `make real-engine-hydra`. Added to the fixture; real-page probe of
  `FW014-hydra-background` now evaluates with `ok=true`.
- **FW015 / FW016 / FW018** (background persists on `:StrdlStop` and stale
  frames remain after method switches): each method caches a distinct
  `<method>:background` placement; stop/pause/hush/panic keep session state
  `ready` so no `stopped` status event triggers `clear()`. Added
  `clear_backgrounds` to `lua/strdl/visual/runtime.lua` and
  `lua/strdl/visual.lua`,
  called on full-window method switches and from `api.stop` / `pause` / `hush` /
  `panic`; deterministic specs in `tests/visual/runtime_spec.lua` cover both.
- **FW008 right-edge flicker**: `scopeGeometry` divided x by the total sample
  count even after trigger alignment, shrinking the drawn waveform on the
  right as `start` jumped between frames (right-third visible pixels
  oscillated ~1267–3965 while left/middle stayed ~2600–3650). Now divides by
  `values.length - start` so aligned frames span the full width; a new
  `tests/helper/scope-frame.test.mjs` assertion fails before the fix, and
  captured right-third pixel counts now track the other thirds.

A later `FW004-punchcard` report ("the note to the left most flickers out
instead of disappearing pixel by pixel") traced to `punchcardVisibleHaps`
requiring `hasOnset()`, which dropped a note as soon as its onset left
`time - 2` even though its body still overlapped the left edge. The helper now
queries one extra lookbehind cycle and keeps haps whose `whole.begin < time - 2`
while `endClipped >= time - 2`; a real-page probe shows 4 partial left-edge
haps retained on every frame and `tests/helper/punchcard-options.test.mjs`
asserts their survival. The remaining coarse step (~20px per frame at the
default `visual.image.fps = 12`) is a frame-rate fidelity boundary documented
in ADR-0068/R-131 rather than a missing-hap defect.

Remaining reports (FW009/FW010 frame rate and resolution versus the web REPL,
FW011 `.animate()` parity) are documented
fidelity boundaries under ADR-0068 and deferred roadmap item R-131; FW011's
expectation also conflicts with the plugin-side `.animate()` extension
(ADR-0038 amendment). Verification: `NO_COLOR=1 make verify` 1043/1043
(67 specs), `make real-full-window`, `make real-audio-consent` and
`make real-engine-hydra` PASS. A later wizard walk
`tests/fixtures/full-window-wizard/results/2026-12-23T10-33-11-267Z.jsonl`
passed FW004–FW013 and failed `FW014-hydra-background` ("no hydra visuals
where rendered"). Diagnosis: with no `configure_visual` source caps, upstream
Hydra produced 1280×720 frames, exceeding the 1024px `visual_image` bound;
36 `visual_frame` events were emitted but every `visual_image` bridge failed
with `Hydra visual_image requires a bounded integer width`. `visuals.mjs`
now defaults `sources.hydra` to `max_width: 960, max_height: 540` (clients
can still override via `configure_visual`); `tests/helper/visual.test.mjs`
asserts those defaults, and a real-page probe of the FW014 buffer now emits
36 bounded 960×540 `visual_image` frames with zero bridge warnings while
`make real-engine-hydra` stays PASS. An operator focused rerun recorded
`FW014-hydra-background` `pass` in
`tests/fixtures/full-window-wizard/results/2026-12-23T11-06-24-391Z.jsonl`.
The operator also noted that images disappear when leaving terminal focus;
this is intentional `native_img.suspend()` / `resume()` behavior on Neovim
`FocusLost` / `FocusGained` (tmux `focus-events`) plus helper
`pause_when_hidden = true`, now documented in `USER_MANUAL.md` §8. A full
operator wizard walk recorded **18 pass, 0 fail, 0 skip, 0 note** in
`tests/fixtures/full-window-wizard/results/2026-12-23T11-10-42-447Z.jsonl`.

## Multi-method full-window compositing (2026-12-23)

Operator reported bad flicker when appending two full-window visual methods.
Each detected method emitted its own `<method>:background` frame; because
full-window backgrounds share one negative-z layer, `render_full_window`'s
stale-background cleanup deleted the other method's placement on every frame.
`fullWindowCompositeKey()` in `runtime-helper/public/full-window-options.mjs`
now keeps single-method keys unchanged and composites multiple painters onto
one `composite:background` canvas (each painter on its own layer so painters
that call `clearRect` cannot erase earlier ones). A real-page probe evaluating
`note("c4 e4").pianoroll().spiral()` emitted 18 `composite:background` frames
with zero errors and no competing keys. `NO_COLOR=1 make verify` passed
1063/1063 (67 specs), `make real-full-window` and `make real-audio-consent`
PASS.

Operator also reported flicker when pairing Hydra background with `pianoroll()`
(or any full-window draw method): both used the same `<method>:background`
clear rule, so each frame deleted the other layer. Full-window draw frames now
use z-index `-9` over the Hydra base layer at `-10`, and `render_full_window`
clears only other draw backgrounds while preserving `hydra:background`;
`clear_backgrounds()` on stop/pause/hush/panic still removes both. Deterministic
specs in `tests/visual/runtime_spec.lua` and `tests/visual/native_img_spec.lua`
assert the layered z-indices and coexistence; `NO_COLOR=1 make verify` passed
1063/1063 (67 specs), `make real-full-window`, `make real-engine-hydra` and
`make real-audio-consent` PASS.

## Pre-release audit resolutions (2026-12-23)

A four-area audit (code review, security, tests/CI, release docs) preceded the
`v1.7.0` release cut. Resolved before tagging:

- **Consent boundary:** hidden page now creates one `AudioContext` in
  `suspended` state at startup and resumes it only in `strudelMirror.initAudio`,
  called by the helper's `consent` control. `make real-full-window` asserts
  `pre-consent state=suspended`; `real-audio-consent` confirms post-grant
  playback. ADR-0012 and ADR-0026 record the contract.
- **Background layering:** `animate:background` joins `hydra:background` on the
  `-10` base layer; draw backgrounds stay `-9`; `clear_backgrounds` preserves
  base layers during polls and removes all on stop/pause/hush/panic. New specs
  cover animate + painter coexistence and inline row-0 placement stability
  (background records excluded from `stack_offset` / `build_reflow`).
- **Parser/attachment robustness:** `closingParen` scans the non-code mask so
  parentheses in strings or comments cannot break stripping or option
  extraction; nested calls keep only the outermost edit.
  `attachFullWindowAnalyser` skips trailing block comments and refuses to
  append to a declaration or block end; failed evaluations tear down detected
  full-window methods.
- **Security hardening:** `emitLog` bounds console/pageerror messages to the
  8192-char limit (new `stdio-bounds` spec), `native_img` rejects non-negative
  background `zindex`, `package-lock.json` root matches the exact
  `playwright-core@1.65.1` pin (`deps` spec), and `USER_MANUAL.md` §11 warns
  about the operator-only Chromium `launch_args`/`url` escape hatch and inert
  `cdp_port` (R-126 remains proposed).
- **Gate/docs consistency:** added deterministic specs for `api.stop` /
  `pause` / `hush` / `panic` background clearing and the FW014 `initHydra`
  fixture; updated `TEST_PLAN.md` current-gate header, CI advisory job table,
  `RELEASE.md` CI evidence/artifact checklist, `VERSIONING.md`, `ROADMAP.md`
  R-126/R-130 links, `CHANGELOG.md` section structure and R-133 placement,
  `COMMANDS.md` command count, and `USER_MANUAL.md` focus-loss documentation.
  Final local gate: 1063/1063 checks across 67 specs.
- Operator `make dev-nvim` with stale user-config pins (`lsp.pin = 1.5.0`,
  `parser.pin = 2.1.1`) exposed a `:checkhealth strdl` crash on invalid config
  (`health.lua:531` / `:337` / `:257` indexing missing sections). Health now
  merges defaults before inspecting fields and guards completion/network reads;
  a regression spec simulates the invalid config. `:StrdlVisual hydra
  background` while visuals are disabled now emits a notice naming
  `:StrdlVisual on` instead of silently no-oping.
- ADR-0069 added `reference.sidebar.auto_open = true` (default) with a
  `FileType` autocmd on normal Strudel file buffers that opens the sidebar
  without taking focus and coalesces duplicate callbacks; `auto_open = false`
  opts out. `tests/unit/sidebar_spec.lua` asserts the default, validation,
  focus preservation and opt-out. Final local gate: 1063/1063 checks across
  67 specs.
- Unified installation: `:StrdlBootstrap` now includes helper dependency
  installation under its single confirmation (ADR-0023/0056 amendments);
  unwritable plugin directories skip helper deps with a warning, while npm
  failures fail bootstrap. `tests/unit/bootstrap_spec.lua` covers plan,
  summary, combined install, non-fatal prerequisite skip and fatal npm error;
  `:checkhealth strdl` prints one consolidated setup hint. README,
  `USER_MANUAL.md` §3, `doc/strdl.txt`, `PLUGIN_SKELETON.md` and `RELEASE.md`
  were streamlined around the single-command flow, plus fixes for a broken
  `LOCAL_DEVELOPMENT.md` shell fence, ADR-0022's supersession chain, and a
  stale R-36 claim.

## Final pre-release audit and performance (2026-12-23)

Four parallel pre-release audits (code, security, tests/CI, performance) closed
the remaining release-precondition defects:

- `:checkhealth strdl` now survives `config.get() == nil` and malformed
  `report.lsp.cmd` (defaults merge + guards), with `sidebar.setup()` guarding
  uninitialized config; regression spec added.
- Helper `npm ci` now passes `--ignore-scripts`, `bootstrap.summary(plan)`
  honors an injected plan so consent text matches executed commands, and
  stale LSP/parser-only command/API/help descriptions, ADR-0026
  network/filesystem inventory, ADR-0056 alternatives, `Makefile` help,
  `COMMANDS.md`, `SPEC.md`,
  tutorial rows, rollback guidance and `CHROMIUM_PATH` warning were reconciled.
- `docs/adr/0069-sidebar-auto-open.md` wrapped to 80 columns so
  `md-width-check` stays green once the untracked ADR is staged.
- Accepted non-blocking residual risks: R-126 Chromium `launch_args` / `url` /
  `CHROMIUM_PATH` escape hatches (operator-only, documented warning in
  `USER_MANUAL.md` §11), helper readiness checks manifest presence rather than
  `playwright-core` version, and global bootstrap prerequisite checks require
  `tar` + `tree-sitter` CLI even when the parser is already installed.
- Performance (advisory, same host as R-81 baseline, no regressions):
  `make perf-advisory` eval 0.034/0.085 ms median/p95, frame 0.001/0.002 ms,
  135975.3 fps, 0 overruns, peak RSS 18388 KiB; `make perf-scale` medians equal
  to or better than baseline, 960×540 temp write + envelope 0.019/0.583 ms;
  `make real-engine-perf` PASS (140 frames, heavy eval 7 ms observed / 5 ms
  helper-reported median); `make real-full-window` PASS. Sidebar auto-open adds
  ~0.04 ms p50 synchronous and ~1.3 ms p50 deferred first open; unified
  `bootstrap.plan()` ~0.07 ms p50 read-only. Real 960×540 composite frames cost
  ~+1.7–1.9 ms median per additional painter (2-painter 3.9–4.1 ms; 3-painter
  6.9 ms, p99 15.3 ms), within the 12 fps cadence and ADR-0068 bounds.
  Final local gate: 1063/1063 checks across 67 specs.

## Editor-side live slider controls (ADR-0070, 2026-12-23)

- Pure `runtime-helper/public/slider-options.mjs` detects `slider(v, min, max,
  step)` calls outside strings/comments, clamps metadata and rewrites evaluated
  code to `sliderWithID(<utf16-offset>, v, min, max)` so `sliderValues[offset]`
  uses stable buffer-derived ids without mutating buffer text. `tests/helper/
  slider-options.test.mjs` covers detection, offsets, clamping and bounds.
- `lua/strdl/slider.lua` renders virtual-text bars via extmarks, adjusts values
  with `<Left>`/`<Right>` / `<C-Left>`/`<C-Right>` on the slider line, and
  pushes `slider.set` through `strdl.api.set_slider()`. `:StrdlSlider` toggles
  controls; `visual.slider.enable = false` disables them.
  `tests/unit/slider_spec.lua` asserts id alignment, extmarks, clamping,
  unicode prefixes and no buffer edits.
- Additive `slider.set` control validated in `runtime-helper/index.mjs` and
  `strudelMirror.setSlider` in `index.html`; `tests/helper/engine.test.mjs`
  covers validation and hidden-page wiring. Real hidden-engine probe confirmed
  `slider.set` changes queried hap gains from `0.5` to `0.12` without
  re-evaluation. Local gate: 1070/1070 checks across 68 specs.

## Hidden Chromium launch policy (R-126 / ADR-0071, 2026-12-23)

- Two-layer enforcement: `lua/strdl/config.lua` validation and
  `runtime-helper/browser-policy.mjs` called by `createBrowser` before launch,
  rejecting `--remote-debugging-*` / isolation-weakening flags, non-loopback
  `url` values and nonzero inert `cdp_port` with `browser_policy_violation`.
- `tests/helper/browser-policy.test.mjs` asserts no browser is launched for a
  policy violation and checks loopback-only URLs; `tests/unit/config_spec.lua`
  and `tests/unit/runtime_spec.lua` assert Lua validation and safe handshake
  fixtures. `NO_COLOR=1 make verify` 1079/1079 checks across 68 specs.

## Upstream init hooks parity (R-130 / ADR-0072, 2026-12-24)

- `runtime.engine.feed_strudel = true` forwards `?feed_strudel=1` to the hidden
  page and enables `initHydra({ feedStrudel: true })`.
- `runtime.engine.soundfonts = { enable = true, dir }` serves an operator-owned
  directory of upstream soundfont `.js` files on an ephemeral `127.0.0.1` port
  with realpath confinement, `.js`-only and 4 MiB bounds; the hidden page calls
  `setSoundfontUrl(loopback)` and `registerSoundfonts()`. No soundfont assets
  are vendored and no CDN is contacted.
- `audio.capture_consent` / `audio.devices` gate upstream
  `web.getAudioDevices()` behind `:StrdlEnableAudioCapture` /
  `strdl.grant_audio_capture()` with `audio_capture_consent_required` and a
  32-device sanitized list. `tests/helper/engine.test.mjs`,
  `tests/unit/config_spec.lua` and `tests/unit/api_spec.lua` cover both paths;
  `NO_COLOR=1 make verify` 1086/1086 checks across 68 specs;
  `make real-audio-consent` and `make real-engine-hydra` PASS.

## Widget option fidelity (R-131 / ADR-0073, 2026-12-24)

- `runtime-helper/public/spectrum-waterfall.mjs` mirrors upstream `Kx`
  (`speed`, `min`/`max`, `color`, logarithmic column) with explicit
  `persist: true` canvas history for `_spectrum` inline and single-method
  full-window `spectrum`; full-window `fscope` honors `smear` fade.
- `tests/helper/spectrum-waterfall.test.mjs` (5 cases) and
  `tests/helper/engine.test.mjs` cover the pure geometry and hidden-page wiring;
  `NO_COLOR=1 make verify` 1091/1091 checks across 68 specs.
- Opt-in real evidence: `make real-spectrum-matrix` (15 cases, baseline
  `a9568a21ec58`), `make real-spectrum-bars` (36 unique frames per widget),
  `make real-spectrum-waterfall` (30 unique frames per key with speed and
  dB-window divergence on one identical signal), `make real-pianoroll-matrix`
  (42 cases), `make perf-advisory` (eval p95 0.074 ms, frame p95 0.001 ms) and
  `make real-engine-perf` all PASS. The opt-in
  `make spectrum-waterfall-wizard` (7 cases, T1 → STRESS) provides the human
  waterfall walk under `docs/SPECTRUM_WATERFALL_MANUAL.md`; it never gates CI.

## Print log bridge (R-132 / ADR-0074, 2026-12-24)

- `runtime-helper/public/print-sink.mjs` normalizes `%c[print(line:N)]` logger
  output and emulates upstream `et()`'s DOM-shaped sink with 500-line and
  512-character caps; hidden page emits `strudel.log` detail with
  `data.code = 'strdl_print'` and bounded `widget_key`.
- `tests/helper/print-sink.test.mjs` (4 cases), `tests/helper/engine.test.mjs`
  wiring assertions, `tests/helper/reference.test.mjs` and
  `tests/unit/reference_spec.lua` cover the bridge and reference inclusion;
  `markcss` stays excluded. Opt-in `make real-print-bridge` PASS (2 clean
  `strdl_print` lines from `print()` and `_print()` in Chromium).

## Slider refinements (R-134 / ADR-0075, 2026-12-24)

- `lua/strdl/slider.lua` adds `TextChanged` / `TextChangedI` / `FileType`
  refresh, nearest-column selection with leftmost tie-breaking, `M.set_value()`
  finite validation and opt-in `visual.slider.mouse` drag mappings with native
  pass-through on misses.
- `tests/unit/slider_spec.lua` (5 cases) and `tests/unit/config_spec.lua` cover
  text refresh, shared-line targeting, non-finite rejection and mouse drag;
  `tests/helper/slider-wizard.test.mjs` asserts the three new opt-in wizard
  cases (SL009–SL011, 14 total); SL011 uses the
  `STRDL_SESSION_SLIDER_MOUSE=1` session seam. `NO_COLOR=1 make verify`
  1103/1103 checks across 68 specs; `make perf-advisory` and
  `make real-engine-perf` PASS.

## Bounded WebSocket parity (R-135 / ADR-0076, 2026-12-24)

- `runtime-helper/public/websocket-bridge.mjs` mirrors upstream
  `websocket(addr)` when `runtime.network.websocket = true`, with arbitrary
  `ws:`/`wss:` hosts, scheme/credential/fragment validation, 8 connections,
  64 KiB messages, 5 reconnects per address, bounded `websocket_event` logs,
  and cleanup on stop, hush and re-evaluation. Default-off policy fails loudly
  with `ADR-0076`.
- `tests/helper/websocket-bridge.test.mjs` (5 cases), config/browser-URL specs
  and `tests/helper/engine.test.mjs` wiring assertions; `NO_COLOR=1 make verify`
  1110/1110 checks across 68 specs. Opt-in `make real-websocket-bridge` PASS
  against a dependency-free loopback RFC6455 server with verified close on
  `:StrdlStop`.

## Composite layer reuse (R-136 / ADR-0077, 2026-12-24)

- `runtime-helper/public/index.html` caches one `960×540` layer canvas per
  full-window painter (`compositeLayers` / `acquireCompositeLayer`), clears it
  before each composite frame and clears the map on evaluation. Compositing
  semantics are unchanged.
- Bounded advisory `strudelMirror.compositeMetrics()` feeds the opt-in
  `make real-composite-perf` (60 frames of a 3-painter
  `pianoroll().spiral().punchcard()` composite). Same-host before/after:
  baseline median 3.10–3.20 ms / p95 3.40–3.60 ms → after median 1.70–1.80 ms
  / p95 2.00–2.20 ms (~40–45% reduction). `make real-full-window`,
  `make perf-advisory` and `make real-engine-perf` PASS.

## Labelled-pattern evaluation walk (2026-12-24)

- Operator log
  `tests/fixtures/label-eval-manual/results/2026-12-24T09-29-57-723Z.jsonl`
  recorded L001 pass and L002 fail with the note "when running the probe i get
  a no such file or directory". The exact error text was not captured, so the
  ENOENT source remains unconfirmed; a relative `:luafile` path fails because
  the dev session's working directory is not the repository root, and
  `docs/LABEL_EVAL_MANUAL.md` now spells out the absolute command requirement.
- Reproducing L002 in an interactive pseudo-terminal exposed a real inertness
  defect: `scripts/dev-session.sh` started the runtime on `VimEnter`, so the
  probe reported `state=starting` instead of `state=absent`. The wizard now
  exports `STRDL_SESSION_NO_AUTOSTART=1` and preflights the probe and case
  buffer paths; the dev session suppresses its `VimEnter` start on that flag.
  A headless reproduction after the fix reports
  `LABEL_WALK mode=health state=absent provider=headless`.
- `tests/helper/label-eval-manual.test.mjs` covers the launch seam and generated
  init with a fake Neovim. An operator re-run in
  `tests/fixtures/label-eval-manual/results/2026-12-24T09-38-52-266Z.jsonl`
  passed L001 and L002.
- L003 failed with "the command gave no feedback". Reproduction showed the probe
  called `strdl.eval` from `vim.system`'s fast event callback, where Neovim
  raises `E5560: nvim_buf_is_valid must not be called in a fast event context`;
  `strdl.api.go()` already defers that call with `vim.schedule`.
  `tests/integration/label_eval_probe.lua` now runs eval dispatch and the final
  line count on the main loop. An interactive pseudo-terminal run prints
  `LABEL_WALK mode=eval ok=true eval=1/1`, `lines=21->21` and `stopped=true`.
  A new regression case in `tests/helper/label-eval-manual.test.mjs` uses a
  fast-event stub runtime and fails on the unpatched probe with E5560.
  L003 has not been re-run by an operator; no human verdict is claimed.

- Operator log
  `tests/fixtures/label-eval-manual/results/2026-12-24T10-12-17-178Z.jsonl`
  passed L001–L004 and failed L005–L008, all four with the identical note "no
  such file or directory". Interactive pseudo-terminal runs of L005–L008 with
  the exact absolute `:luafile` command printed in each generated case buffer
  produced `ok=true` for every planned eval, unchanged buffers and
  `stopped=true`; no case-specific ENOENT was reproduced. The probe now prints
  a `stage=loaded` line on load and the wizard and
  `docs/LABEL_EVAL_MANUAL.md` clarify that repeated identical ENOENT notes
  point to probe command entry. A focused operator run in
  `tests/fixtures/label-eval-manual/results/2026-12-24T10-20-14-280Z.jsonl`
  passed L005 with the exact absolute `:luafile` command, confirming the ENOENT
  notes were command-entry errors rather than a case defect. L006–L008 still
  have no operator pass verdict; `--resume --run` will present only those three
  cases.

- Completed operator walk:
  `tests/fixtures/label-eval-manual/results/2026-12-24T10-21-17-405Z.jsonl`
  (7 pass, 0 fail, 0 skip, 1 note). Every case L001–L008 has an operator
  pass verdict across the saved logs. L008 first recorded the note "the output
  tdidn have the ok= line" and then passed on relaunch; three subsequent
  interactive stress-mode reproductions each printed all three
  `LABEL_WALK mode=stress ok=true` lines, unchanged buffer and `stopped=true`,
  so the note is treated as missed screen output rather than a stress defect.

## Slider wizard walk (2026-12-24)

- Operator log
  `tests/fixtures/slider-wizard/results/2026-12-24T10-29-32-755Z.jsonl`
  passed SL001–SL006 and failed SL007 ("the audio and animation doesnt change
  with the gain level changes in the slider as it should even after saving and
  re eval, when re eval the slider resets to the original value").
- Two real defects were found and fixed in `runtime-helper/public/index.html`
  and `runtime-helper/public/slider-options.mjs`: widget-capture patterns used
  unreleased raw `slider()` calls, so full-window visuals ignored live
  `sliderValues`; and `sliderWithID` re-registered initial values on every
  evaluation, resetting live values on re-eval. Captures now use
  `sliderRewrite.code`, and a new pure `restoreSliderValues()` reapplies live
  values for unchanged slider calls after evaluation while letting edited
  initial values win (ADR-0070 amendment, `docs/SLIDER_MANUAL.md` triage).
- `tests/helper/slider-options.test.mjs` and `tests/helper/engine.test.mjs`
  carry regression coverage. A real hidden-Chromium protocol run of the SL007
  buffer confirmed `slider.set` to `0.9` followed by re-evaluation reported
  `SLIDER_VALUES {"26":0.9}`. SL007 has not been re-run by an operator; no
  human verdict is claimed for the fix.

- A second operator log
  (`tests/fixtures/slider-wizard/results/2026-12-24T10-46-29-776Z.jsonl`)
  still failed SL007: "the sound doesnt change if I change the slider, not even
  when I save. When I save and reeval the slider resets to the original
  position with no audio or visual change." End-to-end reproduction with the
  real plugin and hidden Chromium surfaced
  `slider update failed: Provider has no slider.set`. `Session:control()` takes
  provider method names and positional argument arrays, but
  `Session:set_slider()`, `Session:grant_audio_capture()` and
  `Session:audio_devices()` passed dotted protocol names and map arguments, so
  `slider.set`, `audio.capture_consent` and `audio.devices` never reached the
  helper and their control queue stalled. All three now pass the provider
  method name (`set_slider`, `capture_consent`, `audio_devices`) with positional
  argument arrays. `tests/unit/runtime_spec.lua` adds a regression case that
  asserts the wire methods and parameters through the fake helper. An
  end-to-end headless Neovim run of the SL007 buffer no longer reports a slider
  update failure. A focused operator run in
  `tests/fixtures/slider-wizard/results/2026-12-24T10-56-18-033Z.jsonl`
  passed SL007, confirming both fixes. SL001–SL007 now have operator passes;
  SL008–SL014 remain to be walked.

- A later operator run
  (`tests/fixtures/slider-wizard/results/2026-12-24T10-58-08-942Z.jsonl`)
  passed SL001–SL005 (plus a SL004 note about no sidebar hover reference for
  `slider()`, which is an upstream CodeMirror widget helper absent from the
  offline Atlas dataset) and failed SL006 ("the first line with drums didnt
  make sound"). The SL006 fixture used `note("bd sd")`, which Strudel rejects
  with `not a note: "bd"` / `"sd"`; `bd`/`sd` are sample names for `s()`.
  `scripts/slider-wizard.mjs` now uses `s("bd sd").gain(slider(0.4, 0, 1))`,
  with regression coverage in `tests/helper/slider-wizard.test.mjs` and triage
  rows in `docs/SLIDER_MANUAL.md`. A later operator run
  (`tests/fixtures/slider-wizard/results/2026-12-24T11-07-10-774Z.jsonl`)
  passed SL006 and SL007, and failed SL008 with "eval error". The SL008
  fixture used `note("a.slider(0.3)")`, which Strudel parses as mini notation
  and rejects with `[mini] parse error`; it now uses a single-quoted JS string
  `const masked = 'a.slider(0.3)'` so the string still exercises slider masking
  without a mini-notation parse error. `tests/helper/slider-wizard.test.mjs`
  asserts the fixture form and single detected slider; real hidden-engine
  evaluation of the revised fixture returns `ok=true` with no eval error.
  SL008 has not been re-run by an operator.

- Operator log
  (`tests/fixtures/slider-wizard/results/2026-12-24T11-13-39-347Z.jsonl`)
  passed SL001–SL004 and recorded a note on SL005: "on save the parameters
  from the slide reset to the original value, the original value should be
  updated so that the current edited state isnt lost". Current design keeps
  live slider values in extmark state and `sliderValues` and deliberately never
  mutates buffer text (AGENTS.md §3, ADR-0070); restoring values on re-eval
  keeps runtime and editor state in sync without writing to the file. The
  operator then decided saves should mutate source, but a follow-up walk
  rejected that: "the visual feedback of the slider is not synced with what is
  being hear as it should. The values in the args of the slider() should stay
  the same" (`2026-12-24T11-13-39-347Z.jsonl` note, reversed in ADR-0079).
  The save rewrite from ADR-0078 was reverted. The real desync was in
  `M.refresh()`: it computed the preserved live value but stored the fresh
  source descriptor, so `TextChanged`, `StrdlEvalPost` or save-eval reset the
  extmark bar while `sliderValues` kept the live audio value. `M.refresh()`
  now reuses the tracked descriptor and preserves the live value.
  `tests/unit/slider_spec.lua` asserts unchanged source args and a synced bar
  across saves and refreshes; an end-to-end headless run with save-eval enabled
  kept source `slider(0.5, 0, 1)` and bar `0.9` through save and re-eval.
  SL005 has not been re-run by an operator after this change.

- A later operator run
  (`tests/fixtures/slider-wizard/results/2026-12-24T11-32-32-864Z.jsonl`)
  passed SL001–SL004, SL006–SL008 and failed SL009 ("when I edit the slider
  value and save the visual sslider and the audio do not uupdate"). Preserving
  the live value in `M.refresh()` had over-preserved it across explicit source
  edits: editing `slider(0.5, ...)` to `slider(0.8, ...)` left the extmark bar
  on the old live value while hidden-page `restoreSliderValues()` adopted the
  new source value on eval. `find_slider_calls()` now records `initial`
  alongside live `value`, and `M.refresh()` adopts changed source values or
  bounds and forwards them with `slider.set` while keeping live values across
  unrelated edits. `tests/unit/slider_spec.lua` covers the edit path; an
  end-to-end headless run editing `0.5` to `0.8` with save-eval enabled ended
  with source and bar both at `0.8`. SL009 has not been re-run by an operator.

- A later operator run
  (`tests/fixtures/slider-wizard/results/2026-12-24T11-41-03-944Z.jsonl`)
  passed SL005, SL009 and SL010, and failed SL011 ("the slider moving with the
  mouse does work on top of the visual extmark slider, it only works inside
  the slider() call this should be fixed to work on the visual"). Mouse hit
  testing used `slider.col` and `BAR_WIDTH`, placing the drag region inside the
  call text rather than over the EOL virtual-text bar. `M.refresh()` now
  records each bar's EOL display column, `M.hit_test_bar()` targets the visual
  bar and `value_from_col()` maps the bar span to `[min, max]`; clicks elsewhere
  pass through (ADR-0075 amendment). `tests/unit/slider_spec.lua` covers bar
  dragging and pass-through inside `slider()`, and SL011's step now names the
  virtual-text bar. A further operator run
  (`tests/fixtures/slider-wizard/results/2026-12-24T11-48-45-630Z.jsonl`)
  passed SL001–SL004, SL006–SL008 and failed SL011 ("now when I click the
  slider it resets to 0 and does not move anymore with the mouse input"). Two
  coordinate bugs were found and fixed: the bar column was one cell too far
  right, and `getmousepos().column` stays pinned to the last real character
  while the pointer crosses EOL virtual text (the motion lives in `screencol`
  and `coladd`). `M.refresh()` now uses the exact EOL display column, and
  mouse handling maps `screencol` relative to `screenpos(win, line, 1).col`
  into `[min, max]`. A real terminal mouse simulation produced `0`, `0.4`,
  `0.9` across a drag; `tests/unit/slider_spec.lua` covers the mapping.
  SL011 has not been re-run by an operator after this fix.

- Completed slider walk:
  `tests/fixtures/slider-wizard/results/2026-12-24T12-01-54-922Z.jsonl`
  (7 pass, 0 fail, 0 skip, 0 note) passed SL005, SL009–SL014. Every case
  SL001–SL014 now has an operator pass verdict across the saved logs.

- Completed visual-matrix walk:
  `tests/fixtures/visual-matrix/results/2026-12-24T15-21-52-741Z.jsonl`
  (66 pass, 0 fail, 0 skip, 3 note). C025 noted that source-highlight extmarks
  on mini-notation notes inside `note()` seemed short; C027 then noted the
  duration was proper and the earlier observation did not apply, and C032
  carried an empty note. No source-highlight defect is confirmed by this log;
  the notes are recorded as operator observations only.

- Completed browser-policy walk:
  `tests/fixtures/browser-policy-wizard/results/2026-12-24T15-36-18-294Z.jsonl`
  (7 pass, 0 fail, 0 skip, 1 note). BP006 first noted stale and doubled visual
  frames when focus moves to the sidebar or another split while full-window
  visuals are active, then passed on relaunch. The cause is that screen-absolute
  background placements were only cleared on stop/hush/panic, not when leaving
  the window showing their buffer (ADR-0060/0068). `strdl.visual` now clears
  buffer background placements on `WinLeave` via
  `strdl.visual.runtime.clear_backgrounds_for()`, leaving inline frames intact;
  `tests/visual/runtime_spec.lua` covers the hook. BP006 has not been re-run by
  an operator after this fix.

- Multi-call walk log
  (`tests/fixtures/multi-call-wizard/results/2026-12-24T15-54-03-451Z.jsonl`):
  20 pass, 1 fail, 2 note. M023-nested-add and M030-stack-two noted that
  source-highlight extmarks appeared on ghost reflow virtual text rather than
  the normal source line; no failure verdict was recorded for either. M031
  failed ("the second punchcard is rendering three notes instead of just one
  on the visual"): `_punchcard` capture evaluated its entire enclosing logical
  statement, so sibling `stack(...)` arguments leaked into the widget pattern.
  A pure `argumentOfCall()` helper in `logical-source.mjs` now isolates the
  call's own stack argument while retaining later chained transformations;
  `runtime-helper/public/index.html` uses it for `_punchcard` and
  `tests/helper/logical-source.test.mjs` covers the isolation. M031 and the
  two extmark notes have not been re-run by an operator. A later operator run
  (`tests/fixtures/multi-call-wizard/results/2026-12-24T16-21-25-969Z.jsonl`)
  passed 21/21, confirming M031; M023 and M030 still noted that source-highlight
  extmarks appear only on some mini-notation occurrences or on ghost reflow
  text, recorded as an unresolved source-highlight observation.

- Completed completion walk:
  `tests/fixtures/completion-wizard/results/2026-12-24T16-13-42-852Z.jsonl`
  (9 pass, 0 fail, 0 skip, 0 note); C001 now has an operator pass.
- Hydra visual walk log
  (`tests/fixtures/hydra-visual-manual/results/2026-12-24T16-08-11-935Z.jsonl`):
  7 pass, 2 fail. H002-baseline failed with ENOENT on an earlier bridged PNG
  path: the helper unlinks replaced frames for the same stream, while
  `tests/integration/visual_engine_baseline.mjs` read `images.slice(0, 24)`
  paths after later frames had removed them. The baseline now snapshots PNG
  bytes on `visual_image` arrival and writes stable manifest files; a real
  `make visual-engine-baseline` run passes. H007-edit-cleanup failed because
  its printed clear command passed literal `0` as `bufnr` to
  `native_img.clear()`, targeting `0:hydra:0` instead of the rendered
  `bufnr:hydra:0`. H007 and H009 clear commands now resolve
  `vim.api.nvim_get_current_buf()`, with regression coverage in
  `tests/helper/hydra-visual-manual.test.mjs`. H002 and H007 have not been
  re-run by an operator after these fixes.

- Option-key completion (`lsp.completion.widget_options`, default true)
  and single documentation float on `(`: `scripts/build-reference.mjs` now
  generates `lua/strdl/data/widget-options.json` from curated visual widget
  params and documented option-object params in `reference.json` (including
  Hydra's `initHydra`); `lua/strdl/completion.lua` detects `{ ... }`
  option blocks for `_method` and bare method spellings and feeds option keys
  to Neovim's built-in `complete()`, excluding keys already used in the block
  so a comma after an option value reopens the dropdown with remaining keys.
  Typing `(` closes the completion popup so only signature help shows
  documentation. `tests/unit/completion_spec.lua`,
  `tests/unit/lsp_spec.lua` and `tests/helper/reference.test.mjs` cover the
  schema, detection, popup suppression and candidate items.

- Full-window background readability (ADR-0080): opt-in `visual.background`
  adds a translucent dark scrim PNG at `zindex = -1` above the `-10`/`-9`
  background visuals and a saved/restored high-contrast `winhighlight` profile.
  `tests/visual/scrim_spec.lua`, `tests/visual/native_img_spec.lua` and
  `tests/unit/config_spec.lua` cover the embedded PNG, placement reuse and
  cleanup, highlight restore, and config validation. The incidental
  `stress-five.strudel` line committed in `a25cd07` was removed after it broke
  `tests/visual/widgets_spec.lua` corpus counts.

- Completed Hydra visual walk:
  `tests/fixtures/hydra-visual-manual/results/2026-12-24T17-18-00-923Z.jsonl`
  (9 pass, 0 fail, 0 skip, 0 note), confirming H002, H007 and H009 after the
  baseline PNG snapshot, clear-command and background readability fixes.

- Hydra starter snippets `snippets/23`–`30` add eight on-the-fly templates
  (starter oscillator, modulated oscillator, shapes, voronoi, noise/gradient,
  kaleidoscope, o0 feedback, `H(pattern)` bridge). Function signatures and
  defaults follow the official Hydra API/docs (`hydra.ojack.xyz`), the official
  Strudel Hydra page (`strudel.cc/learn/hydra/`), and the vendored
  `hydra-synth@1.4.0` GLSL definitions; each file carries `// Source:` lines and
  `snippets/README.md` records the provenance table and AGPL-3.0 attribution.
  All eight evaluate cleanly against the real hidden engine. The `stress-five`
  fixture underscore prefixes were restored after a concurrent edit broke the
  widget corpus spec, `widgets_spec.lua` now registers the pinned parser, and
  ADR-0080's title was wrapped to 80 columns.
- Background geometry fix: `native_img.background_placement()` used
  `screenpos(window, 1, 1)` (first text cell after signcolumn/numbercolumn),
  shifting Hydra/full-window backgrounds right by the gutter width and spilling
  into adjacent splits. It now uses `win_screenpos(window)` for the window's
  screen origin while keeping `nvim_win_get_width()` so the visual and scrim
  stay inside the code window. `tests/visual/native_img_spec.lua` covers the
  gutter-offset regression.

- Neovim 0.11 CI: the helper `labelled-eval probe schedules buffer work out of
  fast event callbacks` spawned a nested headless Neovim and relied on an async
  `vim.system` stdout callback firing before exit; CI 0.11 jobs produced empty
  probe stdout while stable passed. Replaced it with
  `tests/unit/label_eval_probe_spec.lua`, which loads the real probe with a fake
  `strdl` module and controlled `vim.in_fast_event`/`vim.schedule` stubs, plus a
  structural guard check in `tests/helper/label-eval-manual.test.mjs`. The Lua
  spec fails on the pre-fix probe and passes on the current one without version
  dependence.

- Chord-audio walk log
  (`tests/fixtures/chord-audio-parity/results/2026-12-25T09-47-30-426Z.jsonl`):
  A001 and A002 passed; A003-chord-symbols failed with "extmark is happening
  on sawtooth word". A real hidden-engine probe showed voiced-chord haps report
  a computed note label (`"A3"`, `"C4"`) that spells no source token, so
  `selectMiniLocation()` picked the first named range — the chained
  `.s("sawtooth")` argument — over the chord symbol locations (with the first
  symbol reported as a coarse `<C` range). `selectMiniLocation()` now skips the
  chained synth argument for `.voicing()` chains, picks the hap's chord range,
  and snaps a coarse `<C` range to the exact `Cmaj7` miniLocation. A real
  A003 probe now emits chord-symbol ranges `(8,11)`, `(12,15)`, `(16,18)`
  rather than `(34,42)`; `tests/helper/mini-location.test.mjs` covers all four
  symbols. A003 has not been re-run by an operator. Before that rerun, the
  operator flagged uncommented manual steps in the generated
  `chord-audio-parity` buffers; `render_case_buffer()` now prefixes every step
  with `//   N. ` and `tests/helper/chord-audio-parity.test.mjs` asserts no
  uncommented instruction lines exist in any generated buffer. The next
  operator run still failed A003 ("Cmaj7 is failing to play audio or render
  extmark"): a real hidden-engine probe showed pinned `@strudel/web@1.4.0`
  `voicing()` produces zero events for `Cmaj7` (and `Cmaj9`) while voicing
  `C7`, `Cm7`, `Am7`, `Dm7` and `G7`. Active chord cases in
  `scripts/chord-audio-parity.mjs` and `scripts/extmarks-wizard.mjs` now use
  `C7` instead of `Cmaj7`, and `selectMiniLocation()` skips any chained method
  argument (not only `.s()`) for `.voicing()` chains so `.color("#ff0000")` in
  A004 cannot take the mark. Real probes of A003/A004/A008 emit exactly
  `["C7","Am7","Dm7","G7"]`, `["C7","Am7"]` and `["C7","Am7"]`.
- Completed chord-audio parity walk: 11 pass, 0 fail, 0 skip, 0 note, attested
  by the operator on 2026-12-25 (operator-held log
  `chord-audio-parity/results/2026-12-25T10-41-42-980Z.jsonl`, gitignored like
  all wizard results). The operator confirmed audible chords and exact source
  marks across T1–T4 and STRESS, including A003-chord-symbols,
  A004-chord-colour and A010-chord-variable with `C7` voicings, closing the
  chord-symbol failures recorded above.
- Completed extmarks-wizard walk: 30 pass, 0 fail, 0 skip, 0 note, attested by
  the operator on 2026-12-25 (operator-held log
  `extmarks-wizard/results/2026-12-25T10-51-16-132Z.jsonl`). Confirms the `C7`
  chord cases E021 and E034 and the full extmark catalog after the
  `selectMiniLocation()` and `Cmaj7` → `C7` fixes above.

- Pre-release audit remediation (2026-12-25): deterministic regressions added
  for boolean capture consent, capture-gated `audio_device_name`, WebSocket
  teardown and address normalization, same-origin soundfont serving, print
  emission cap, loopback URL parity, H002 PNG byte-snapshotting, Hydra starter
  provenance, and late duplicate call-paren documentation. Final
  `NO_COLOR=1 make verify` passed 1142/1142 checks across 71 specs with 340
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean; `make shell-check` and `sh -n` over tracked test
  scripts also passed.

## LSP 1.8.0 pin upgrade (2026-12-25, ADR-0081)

- `npm view strudel-lsp-server@1.8.0` reports `dist.integrity`
  `sha512-hopMUTjgLQOTTXsv0/wKuKadFXJRjbXYIDRiMmTicZ5dQXMqRyjppGhRL6ZA7E35Pb5DO4RGsgcn+e/Grx90hQ==`,
  unchanged engines (`node ^24 || ^26`, `npm >=11 <12`), and unchanged
  dependencies (`tree-sitter-strudel@2.2.1`, `strudel-formatter@0.2.0`).
- Direct tarball comparison against installed `1.7.0`: `initialize` capability
  matrix, `strudelLsp` settings keys and diagnostic codes are identical;
  `1.8.0` adds language-database facts and bounded stdio handling. Post-v1
  negotiated capabilities remain unconsumed (ADR-0007).
- Silent-error remediation (2026-12-25): user commands, keymaps, save/auto
  eval, protocol callbacks, schema/preview/decoration/slider/sidebar errors and
  hidden-page/helper startup, visual, MIDI, OSC and status failures now emit
  titled non-modal notices, rate-limited `StrdlLog` warnings, or protocol
  errors; benign cleanup and null-available probes remain best-effort.
  Regression
  coverage in `tests/unit/error_visibility_spec.lua` (5 checks) and
  `tests/helper/error_visibility.test.mjs` (5 checks).
- `NO_COLOR=1 make verify` passed 1169/1169 checks across 72 specs with 344
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean. After an approved opt-in bootstrap on 2026-12-26,
  `make health` reports LSP `1.8.0` with no version-mismatch warning and the
  opt-in real LSP smoke passed (`PASS: published-v1 server attached with exact
  settings and answered documentSymbol`). Opt-in real engine checks passed:
  `real-engine-smoke`, `real-print-bridge`, `io-fake-peers`,
  `real-audio-consent`, `real-export-wav`, `real-composite-perf`,
  `real-engine-inline` and `real-websocket-bridge` (the latter caught and
  fixed a suppressed `disconnected` lifecycle log on intentional teardown).
- Post-release MCP guide-doc integration (R-137 Phase 3, 2026-12-26):
  `lua/strdl/mcp.lua` adds `resources/list`, `resources/read` and `doc()` with
  bounded JSON and explicit error codes (`mcp_invalid_uri`,
  `resource_not_found`, `mcp_timeout`, `mcp_unavailable`), exposed through
  `strdl.mcp_doc` and `:StrdlMcpDoc <id|uri>` in a read-only number-free float.
  `tests/unit/mcp_spec.lua` and `tests/unit/api_spec.lua` cover the wire
  contracts and delegation; a headless real-binary check against locally built
  `strudel-mcp` listed 13 resources, read `concept.mini-notation`, and mapped a
  missing entity to `resource_not_found`. A `make dev-nvim` check rendered
  `concept.learn.accumulation.echo` with prose, sources and attribution.
  Operator `make mcp-manual` passed 11/11 (M001–M011, 0 skip, 0 note) across
  `tests/fixtures/mcp-manual/results/2026-12-26T12-02-29-152Z.jsonl` (M001–M002)
  and `tests/fixtures/mcp-manual/results/2026-12-26T12-10-26-753Z.jsonl`
  (M003–M011); earlier `reason=no_command` results were environment misses of
  `STRDL_MCP_COMMAND`, fixed in the probe's observation line.
- Full opt-in real-check sweep on 2026-12-26: all 26 catalog entries in
  `scripts/menu.mjs --menu real-checks` passed (hidden engine, Hydra capture,
  inline/full-window visuals, visual matrices for pianoroll, punchcard, scope,
  spectrum, waterfall, spiral, pitchwheel and animate, composite performance,
  print/WebSocket bridges, audio consent, WAV export, fake I/O peers,
  sample-network gate, scaffold, native `vim.ui.img` and baseline).
  Advisory `make perf-advisory` (eval median 0.037 ms / p95 0.086 ms; frame
  median 0.001 ms / p95 0.002 ms; 0 budget overruns) and `make perf-scale`
  passed with no regressions.

## R-138 acceptance and muted runtime gate fix (2026-12-28)

- Operator accepted R-138 on 2026-12-28, closing the R-137 status
  reconciliation: `docs/PLAN_MCP_GUIDE_DOCS.md` and `docs/ROADMAP.md` now agree
  with the recorded 11/11 `make mcp-manual` operator walk (2026-12-26,
  `docs/TEST_PLAN.md` and `docs/MCP_MANUAL.md`; JSONL logs operator-held and
  gitignored). R-138's full record is archived in
  `docs/archive/ROADMAP-2026-12-28-r138.md`.
- Fixed a macOS-only `killBrowser` teardown race in
  `runtime-helper/mcp_runtime.mjs`: `alive()` now treats `EPERM` on
  `process.kill(-pgid, 0)` as still alive so SIGKILL escalation waits for
  `ESRCH` instead of returning while a SIGTERM-ignoring group member is still
  terminating. The existing regression spec
  `killBrowser reaps group members that ignore SIGTERM`
  (`tests/helper/mcp-runtime.test.mjs`) failed before the fix (12/15 failures
  in a focused reproduction) and passed 5/5 consecutive
  `NO_COLOR=1 STRDL_HELPER_TESTS=mcp-runtime node tests/helper/run.mjs` runs
  after it.
- `NO_COLOR=1 make verify` passed 1216/1216 checks across 74 specs, with 359
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean; `git diff --check` clean.
- R-140 agent audit (2026-12-28): located `lua/strdl/context_writer.lua` and
  verified its wiring in `lua/strdl/init.lua` against ADR-0082. Expanded
  `tests/unit/context_writer_spec.lua` from 5 to 10 checks covering default-off
  behaviour, allow-listed fields and diagnostic keys, UTF-8 excerpt and
  diagnostic message bounds, `0600` atomic write failure and temp cleanup,
  pending-event/re-setup cleanup and the five ADR-0082 autocmd events.
  `NO_COLOR=1 make verify` passed 1221/1221 checks across 74 specs with all
  coverage gates clean; operator `make mcp-context-manual` verdicts remain
  pending.
- Wizard continuation fix (2026-12-28): `scripts/mcp-context-manual.mjs` and
  `scripts/mcp-runtime-manual.mjs` stopped after C001/R001 because `run_case()`
  conflated a recorded verdict with operator quit, and creating a fresh
  readline interface per case dropped buffered stdin. Both now return false
  only on `q` and share one `readline/promises` async iterator;
  `scripts/check-doc-comments.mjs` allows the `AsyncIterableIterator` JSDoc
  token. Regression specs in `tests/helper/mcp-context-manual.test.mjs` and
  `tests/helper/mcp-runtime-manual.test.mjs` failed before the fix and passed
  after it. `NO_COLOR=1 make verify` passed 1223/1223 checks across 74 specs.
- Live context probe fix (2026-12-28): `tests/integration/context_probe.lua`
  no longer forces the cursor to `{1, 2}` when an operator has already moved it,
  and emits actual `cursor_line`/`cursor_utf16` read from the written snapshot.
  `lua/strdl/context_writer.lua` now uses `vim.uv.gettimeofday()` for
  millisecond epoch `captured_at_ms`. Regression specs in
  `tests/unit/context_writer_spec.lua` failed before the fix (probe reported
  `cursor_line=0 cursor_utf16=2` for a moved cursor) and pass after it.
  `NO_COLOR=1 make verify` passed 1225/1225 checks across 74 specs.
- R-140 operator walk (2026-12-28): `make mcp-context-manual` passed 5/5
  (C001–C005, 0 skip, 0 note) with a locally built `../strudel-mcp` binary and
  the pinned helper tooling. Logs: `2026-12-28T16-34-41-450Z.jsonl` (C001),
  `2026-12-28T16-55-35-216Z.jsonl` (C002 plus an earlier C003 `f` caused by a
  missing `strudel-mcp` binary), `2026-12-28T17-33-26-085Z.jsonl` (C003 `p`,
  C004 `p`) and `2026-12-28T17-50-44-527Z.jsonl` (C005 `p`) under
  `tests/fixtures/mcp-context-manual/results/` (operator-held, gitignored).
  R-140 is archived in `docs/archive/ROADMAP-2026-12-28-r140.md`.
- Main/dev reconciliation (2026-12-28): `tests/integration/context_probe.lua`
  now combines `writer.start()` (autocmds, 15-second heartbeat and
  `VimLeavePre` cleanup) with an immediate `writer.write_now()` and the actual
  snapshot cursor values, preserving the live-snapshot fix from `main` and the
  cursor-precision fix from `dev`. Both structural specs pass, and
  `NO_COLOR=1 make verify` passed 1227/1227 checks across 74 specs on the
  reconciled tree.

## LSP 1.9.4 pin upgrade (2026-12-28, ADR-0085)

- `strudel-lsp-server@1.9.4` is published from tag `v1.9.4` with
  `tree-sitter-strudel@3.0.2` and `strudel-formatter@0.3.1`, closing the former
  `%`, `??`, `&&`, `||`, `?.` and non-ASCII identifier parser gaps (real corpus:
  484 clean parses, 0 parser gaps).
- `lua/strdl/lsp.lua` drops `GAP_OPERATORS`, `is_grammar_gap_snippet` and
  `SYNTAX_ERROR_SNIPPET`; `M.filter_diagnostics` is an identity pass-through.
  `tests/unit/lsp_spec.lua` asserts all diagnostics pass through and adds a
  regression case that `syntax-error` diagnostics for `%`, `??`, `&&`, `||`,
  `?.`, `é` and `café` are no longer suppressed. Curated R-117 severity defaults
  and the three-key settings whitelist are unchanged.
- `NO_COLOR=1 make verify` and `NO_COLOR=1 make check` passed 1218/1218 checks
  across 74 specs with 359 documented files, strict JS types, 80-column Markdown
  width, whitespace and structured health clean. `STRDL_ABI_CHECK=1 sh
  tests/integration/abi_check.sh` passed (ABI 15, parser `3.0.2`, both official
  queries, 14 highlight captures).
- Structured health reports an expected WARN for the locally installed `1.8.0`
  server versus the `1.9.4` pin; no dependency was installed by this change.
  A real-server `1.9.4` smoke and local bootstrap refresh remain opt-in checks.

## Tree-sitter mini-notation span ownership (2026-12-29)

- `lua/strdl/editor/editing.lua`: `M.mini_spans` now walks `strdl.ts.root`
  for `string` and `template_string` nodes carrying a `mini_pattern` field,
  removing the second lexical quote scanner (`quoted_spans`) from the editing
  helpers. `scan_line` remains only for bracket matching.
- Regression specs in `tests/unit/editor_editing_spec.lua` using the shared
  `tests/harness/cst_fake.lua` CST fake fail against the previous scanner
  (single-quoted false positives, untagged template literals ignored, and an
  off-by-one inner start column) and pass against the Tree-sitter-backed
  implementation. `tests/unit/editor_advanced_spec.lua` and
  `tests/unit/editor_providers_spec.lua` use the same deterministic seam.
- `NO_COLOR=1 make verify` passed 1228/1228 checks across 74 specs with 360
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean. Structured health reported the expected local
  parser-version query warning against the `3.0.2` pin; no dependency was
  installed by this change.

## Offline reference provenance check (2026-12-29)

- `lua/strdl/data/reference.json` currently holds 633 entries from the
  vendored Strudel 1.3/1.4 REPL `live-docs.json`, plus curated visual-widget,
  send-surface, mini-notation and LSP-sourced facts (ADR-0039). The historical
  629/631 counts in archived records describe earlier refreshes.
- `node scripts/build-reference.mjs` reproduced `lua/strdl/data/reference.json`
  and `lua/strdl/data/widget-options.json` byte-for-byte with no working-tree
  diff; 24 widget option sets were emitted. Provenance and consolidation with
  `strudel-atlas` remain an operator decision (new ADR overriding ADR-0039).

## Atlas-derived offline reference (2026-12-29, ADR-0086)

- `node scripts/build-reference.mjs` now reads
  `../strudel-atlas/generated/live-docs-normalized.json`,
  `../strudel-atlas/generated/dataset.json`, `dataset.meta.json` and
  `scripts/data/editor-runtime-facts.json`, producing 633 entries and 24 widget
  option sets with byte-for-byte parity on core function prose (`fm`, `note`,
  `s`, `transpose`), examples, params, tags and returns against the prior
  vendored-docs generator.
- `tests/helper/reference.test.mjs`, `tests/unit/reference_spec.lua` and
  `tests/unit/sidebar_spec.lua` assert Atlas provenance, editor-owned runtime
  facts and position-independent sidebar column lookup.
- `NO_COLOR=1 make verify` passed 1228/1228 checks across 74 specs with 360
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean.

## Reference cleanup and Atlas A-14/A-16 alignment (2026-12-29)

- Atlas verified all 13 previously absent entities against `uzu/strudel` main
  tree `e1928d26` and added `function.kabelsalat-s` (ADR-201); the local Atlas
  dataset is now 985 entities / 45 sources, with `dataset_version` still
  `0.2.0` pending a separate release decision.
- Retired `scripts/data/lsp-api-facts.json` and
  `runtime-helper/public/vendor/@strudel/reference/dist/live-docs.json` with
  operator approval; `PROVENANCE.md` now records ADR-0086. Atlas's `S` fact is
  not mirrored into the case-insensitive offline index to avoid an `s`/`S`
  collision; LSP `1.9.4` hover remains authoritative.
- `NO_COLOR=1 make verify` passed 1228/1228 checks across 74 specs with 360
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean.

## R-144, R-145 and protocol/code-list drift checks (2026-12-29)

- R-144: operator chose to keep the broad `unknown-global` /
  `unknown-pattern-method` hint defaults; `config.lua` comments,
  `docs/USER_MANUAL.md` §5.1 and `README.md` now cite server
  ADR-188/200/201/202.
  R-144 is archived in `docs/archive/ROADMAP-2026-12-29-r144.md`.
- R-145: `SPEC.md`, `docs/USER_MANUAL.md`, `docs/ROADMAP.md` and
  `tests/harness/fake_lsp.lua` now state that pull diagnostics and
  semantic-token range/delta are published additively since server `1.1.0`
  (server ADR-138/198) but are not requested or depended on by this plugin;
  negative capability assertions remain intact. R-145 is archived in
  `docs/archive/ROADMAP-2026-12-29-r145.md`.
- `lua/strdl/mcp.lua` now offers MCP protocol `2026-07-28`;
  `tests/unit/mcp_spec.lua` asserts the handshake version.
- `tests/unit/lsp_spec.lua` pins the server's seven frozen diagnostic codes
  and asserts this client's severity map has no unknown or missing keys.
- `NO_COLOR=1 make verify` passed 1229/1229 checks across 74 specs with 360
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean.

## v1.9.0 candidate preparation (2026-12-29, R-139)

- Operator chose `v1.9.0` minor under `docs/VERSIONING.md`; `CHANGELOG.md`
  `[1.9.0]` section, `docs/RELEASE.md`, `doc/strdl.txt` and `docs/VERSIONING.md`
  candidate rows are aligned with published `v1.8.0`.
- Residual-risk acceptance for ADR-0083 is signed by Zedro on 2026-12-28 in
  `strudel-mcp/docs/development/RUNTIME_A1_THREAT_MODEL.md`;
  `make mcp-runtime-manual` recorded 5/5 operator verdicts (R001–R005) and
  `make mcp-context-manual` recorded 5/5 (C001–C005, with C003–C005 on
  2026-12-29 in
  `tests/fixtures/mcp-context-manual/results/2026-12-29T11-11-17-147Z.jsonl`,
  closing `strudel-mcp` R-18/R-25); the independent security re-review found
  no High/Critical issue.
- `NO_COLOR=1 make verify` passed 1229/1229 checks across 74 specs with 360
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean. That candidate was later folded into the published
  `v1.10.0` release at `a8a44f3` (2026-12-31).

## R-142 latency baseline harness (2026-12-29)

- Added the opt-in `make perf-latency` harness (`tests/advisory/perf.lua`
  extended with auto-eval percentiles and `scripts/latency-baseline.mjs` for
  the ADR-0083 muted endpoint). It lives outside `tests/run.sh`, `make check`,
  `make verify` and CI; its thresholds are advisory warnings only (see
  "R-142 advisory latency thresholds" below).
- Measured on this machine (Linux 7.3.9-arch1-1 x64,
  12th Gen Intel Core i9-12900KF, Neovim 0.13.0, Node v26.15.1),
  `composition_corpus_v1`, seed 20261129: evaluation and auto-eval against
  the fake runtime (120 samples) and `evaluate_muted` against the real minimal
  ADR-0087 Chromium entrypoint (5 fresh loopback connections,
  `note("bd hh [~ sd]").slow(2)`, `max_events=20`, `max_ms=200`):
  | Workload | p50 (ms) | p95 (ms) | p99 (ms) |
  | --- | --- | --- | --- |
  | evaluation (fake runtime) | 0.042 | 0.100 | 0.136 |
  | auto-eval (fake runtime) | 0.061 | 0.105 | 0.138 |
  | muted endpoint `evaluate_muted` (real Chromium) | 103.47 | 439.49 | 439.49 |
  These are advisory baselines on one machine, not budgets; the operator should
  run `make perf-latency` on the target machine and approve any threshold before
  it gates anything.

## Audit remediation (2026-12-29)

- Full static code and security audit of HEAD `c5b8b9f` found no High/Critical
  defects. All four Low and three Medium findings plus three Low robustness
  items were fixed with regression tests: `tokenMatches` byte lengths and
  invalid-token backoff, rate budget before parse/validation, late browser
  launch kill, narrowed evaluation-only vendor allowlist, `O_EXCL|0600`
  context snapshot temp files, retryable MCP startup respawn, multi-row
  mini-span containment and whitespace steps, `ts.root()`/`mini_spans` pcall
  guards, reference generator dedupe with unique-name assertion, and opt-in
  latency/advisory harness cleanup.
- `NO_COLOR=1 make verify` passed 1237/1237 checks across 74 specs with 362
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean; `make perf-latency` and `make perf-advisory` passed.

## Operator R-142 latency baseline run (2026-12-29)

- Operator ran `make perf-latency` on the target machine: `[SUCCESS] Latency
  baseline completed`, with `muted endpoint evaluate_muted: n=5 p50=102.43ms
  p95=404.00ms p99=404.00ms`. This confirms the advisory muted-endpoint range
  recorded above on the operator's own machine (no threshold approved; no
  performance gate added).

## MCP runtime grant-path fix (2026-12-29)

- Operator reported T3 passing (`RT_WALK mode=grant ok=true`) while T4
  returned `backend_unavailable` / `cannot inspect runtime grant: No such
  file or directory (os error 2)`. On Neovim 0.13 `stdpath("run")` is
  `/run/user/1000`, so the grant is written to
  `/run/user/1000/strdl-mcp-runtime/grant.json`, whereas `strudel-mcp`'s
  default assumes `$XDG_RUNTIME_DIR/nvim/strdl-mcp-runtime/grant.json`.
- `scripts/mcp-runtime-query.mjs` now resolves `stdpath("run")` from headless
  Neovim when no grant file is supplied, and `scripts/mcp-runtime-manual.mjs`
  embeds the explicit grant-path commands in the R003/R004 case buffer
  comments.
  Live probes of both T4 commands returned `network_samples_blocked` and
  `sandbox_failure` with the explicit grant path; the test grant was revoked.
- Operator re-ran `make mcp-runtime-manual` after the fix on 2026-12-29:
  5/5 pass (R001–R005, 0 fail, 0 skip, 0 note) in
  `tests/fixtures/mcp-runtime-manual/results/2026-12-29T17-30-08-291Z.jsonl`.
  The independent security re-review is recorded below.

## R-143 independent security re-review (2026-12-29)

- Fresh read-only review of the minimal entrypoint (`muted.html`,
  `muted-entrypoint.mjs`), the evaluation-only asset allowlist, and HEAD
  `3482817` listener controls: no High/Critical or new Medium finding. CSP,
  `--mute-audio`, egress-abort routes, grant checks, rate budget, token
  comparison, generation epoch and process-group teardown remain intact; no
  editor/visual/Hydra module is served to the muted page.
- Scope and residual risks recorded in
  `strudel-mcp/docs/development/RUNTIME_A1_PLAN.md` and
  `RUNTIME_A1_THREAT_MODEL.md`; R-143 archived in
  `docs/archive/ROADMAP-2026-12-29-r143.md`. Publication remains a separate
  operator decision.

## R-142 advisory latency thresholds (2026-12-29)

- Operator approved warn-only thresholds on the recorded baselines (agent
  p50 103.47 / p95 439.49 ms; operator p50 102.43 / p95 404.00 ms, both
  `n=5`). `scripts/latency-baseline.mjs` now defaults to `n=30` fresh loopback
  connections (`STRDL_LATENCY_ITERATIONS` override), reports the cold first
  request separately from warm samples, and prints `[ADVISORY WARN]` lines
  when warm muted `evaluate_muted` exceeds p50 250 ms or p95/p99 1000 ms.
- `tests/advisory/perf.lua` prints `[ADVISORY WARN]` when fake-runtime eval or
  auto-eval p99 exceeds 2 ms. Both warnings are advisory: exit code stays 0,
  and `make perf-latency` / `make perf-advisory` remain outside `check`,
  `verify`, `tests/run.sh` and CI. No performance gate is set; revisit only
  after repeated runs on more than one machine.
- First `n=30` run on this machine: cold first request 393.09 ms (explaining
  the earlier `n=5` p95 near 404 ms), warm `n=29` p50 102.34 / p95 103.05 /
  p99 103.16 ms; fake-runtime eval p99 0.092 ms, auto-eval p99 0.113 ms.
  No advisory warning was emitted.

## Completion-doc D002 false failure (2026-12-29)

- Operator's first `make completion-doc-wizard` run recorded 1 pass, 1 fail;
  D002-window-inventory: "no floating windows are showing after typing note("
  (`tests/fixtures/completion-doc-wizard/results/2026-12-29T17-52-40-261Z.jsonl`,
  probe `*-probes.jsonl`: `clients=["strudel_lsp"]`, `pumvisible=0`,
  `complete_items=0`, `floats=[]`).
- A live LSP 1.9.4 check confirmed bare `note(` has no signature help while
  `gain(` returns one markdown signature float. The case's steps only named
  `<C-space>` / `<C-x><C-o>` (completion), never `<C-s>` / `<leader>si`
  (signature help). Updated D002–D009 triggers and
  `docs/COMPLETION_DOC_MANUAL.md` triage; D002 now states that 0 floats with
  `strudel_lsp` attached is the
  expected baseline. No plugin source changed; deterministic regression added
  in `tests/helper/completion-doc-wizard.test.mjs`. A follow-up operator run
  confirmed `<C-s>` after `note(` produces no float (probe: 0 documentation
  floats, `clients=["strudel_lsp"]`); D002 now states that explicitly and
  offers `<leader>si` in normal mode for terminals that swallow `<C-s>`.
- Operator re-ran `make completion-doc-wizard` after the instruction fix on
  2026-12-29: 9/9 pass (D001–D009, 0 fail, 0 skip, 0 note) in
  `tests/fixtures/completion-doc-wizard/results/2026-12-29T18-12-26-997Z.jsonl`.

## Save eval resets visuals like `:StrdlGo` (2026-12-29)

- `lua/strdl/visual.lua` exposes `M.reset()`, re-applying the current enabled
  state to clear and reattach inline images, full-window backgrounds, slider
  extmarks and source-highlight marks without changing the enabled flag.
- `lua/strdl/eval.lua`'s `BufWritePost` save-eval handler calls
  `require('strdl.visual').reset()` before `M.eval`, matching the reset that
  re-sending `:StrdlGo` performs. Documented in `docs/USER_MANUAL.md` and
  `doc/strdl.txt`; regression in `tests/unit/eval_spec.lua` asserts the reset
  precedes eval and is skipped when save eval is disabled or the buffer is not
  a Strudel file.

## Musical song setup wizard (2026-12-29)

- `lua/strdl/scaffold.lua` gained `M.defaults()`, `M.options()`,
  `M.normalize_opts()`, `M.generate(opts)` and `M.configure(bufnr, ui, done)`.
  Generated source carries `@strdl` metadata, `SCALE` / `BPM` / `BEATS`
  constants with `setcpm(BPM/BEATS)`, decoupled per-section mini-notation
  `*Notes` strings and `*Voice` instrument bindings
  (`sine`/`triangle`/`sawtooth`/`square`), optional `drums` / `bass` / `synth`
  layers (each with its own `*Notes` string; bass uses `.transpose(-12)` so
  `SCALE` remains the single key constant), named section expressions and one
  `arrange` timeline. `M.validate` rebuilds the canonical declaration order
  from bounded expression grammars without running Strudel; `M.apply` accepts
  generated `opts.lines` in one undo step with no evaluation, consent or
  session start.
- `:StrdlScaffoldWizard` / `<leader>sW` drives Neovim `vim.ui.select` /
  `vim.ui.input` prompts for root, mode, motif style, BPM, beats per cycle,
  section cycles, per-section instruments and layer combination, then confirms
  before insert. Three real-engine-verified motif styles: `simple` (scale
  degrees), `syncopated` (rests `~`, nested groups `[...]`, stretch `@`), and
  `polyrhythmic` (euclidean `(3,8)`, `*<1 2>` tempo modulation, simultaneous
  `[2,4]` events). `n(mini(...))` produced 0 events and bare `|` alternation
  inside `n("...")` raised `eval_error`, so both were excluded. Choices are
  ephemeral per insert; no config key was added.
- Deterministic specs in `tests/unit/scaffold_spec.lua` cover option bounds,
  generated grammar and order, all motif styles, layered output, prompt flow,
  cancellation and invalid input. `STRDL_REAL_ENGINE=1 make real-scaffold`
  evaluated `basic.strudel` (4 events), `layers.strudel` (12 events) and
  `advanced.strudel` (18 events) with no `eval_error`; `NO_COLOR=1 make verify`
  green.

### Retune, arrangement arcs, density and style bundles (2026-12-29)

- `M.retune` locates a valid scaffold block anywhere in a Strudel buffer via
  `find_scaffold` and replaces only `SCALE` / `BPM` / `BEATS` in one undo step,
  preserving hand-edited motifs, voices, layers and `arrange`.
  `:StrdlScaffoldRetune` / `<leader>sU` drives the four-prompt retune wizard.
- `M.generate` resolves per-section layer masks for `flat`, `build`, `drop`
  and `breakdown` arcs, so sections can build and release instead of sharing
  one flat layer set. `M.validate` accepts any subset of declared layers in a
  section's `stack(...)`.
- Density presets (`sketch`, `duo`, `band`, `custom`) and bundled starting
  styles (`minimal`, `house`, `breakbeat`, `ambient`) set motifs, arcs, layer
  patterns and tempo; explicit options win over bundle or density defaults.
  A bundled style asks only for style, root, mode and BPM (5 prompts total).
- Added `arc-build.strudel`, `style-house.strudel` and
  `style-ambient.strudel` fixtures. `STRDL_REAL_ENGINE=1 make real-scaffold`
  evaluated all six fixtures with no `eval_error`; deterministic specs cover
  retune, arcs, densities, styles, layer-pattern validation and prompt flows.

### E1 — ensemble counter-melody (2026-12-29)

- Added `counter` as a fourth optional layer with decoupled `counterNotes`
  (`<7 6 4 2>`) and `counterVoice` (`triangle`) bindings and a slowed, quiet
  expression `n(counterNotes).scale(SCALE).sound(counterVoice).gain(0.35).
  slow(2)`. Because it uses scale degrees, `M.retune` needs no chord update.
- `ensemble` density enables drums, bass, synth and counter; `LAYER_CHOICES`
  adds counter combinations and `M.validate` accepts `counterVoice` and the
  counter expression in canonical order. `scripts/scaffold-wizard.mjs` reached
  15 cases with `S044-ensemble-counter`.
- `tests/fixtures/scaffold/ensemble.strudel` added; all seven fixtures pass
  `STRDL_REAL_ENGINE=1 make real-scaffold` with no `eval_error`.

### E2 — chords harmony and chord-aware retune (2026-12-29)

- Added `chords` as a fifth optional layer: `chordsNotes` (root/mode chord
  progression), `chordsVoice` (`sine`), and
  `chord(chordsNotes).voicing().sound(chordsVoice).gain(0.2).slow(2)`.
  `M.chord_progression(root, mode)` derives four chord symbols from
  semitone/quality tables for all ten supported modes; explicit
  `layer_patterns.chords` overrides the derived progression.
- `M.retune` updates key-derived `chordsNotes` automatically in the same
  contiguous edit; hand-edited chord symbols are preserved by default
  (`chords_kept = true`). `opts.update_chords = true` or the wizard's
  `Keep` / `Update` prompt rewrites them explicitly.
- Custom wizard mode gained a `Harmony (off / chords)` prompt;
  `M.layers_for_density` lets density and harmony compose without one
  overriding the other. `scripts/scaffold-wizard.mjs` reached 16 cases.
- Added `harmony.strudel` and `harmony-full.strudel`; all nine real-engine
  fixtures pass with no `eval_error`.

### E3 — stylistically complete bundles (2026-12-29)

- **Research sources:** official `strudel.cc` workshop/first-sounds and
  learn/mini-notation guides (pinned in `sources/strudel-guides-current.json`
  of `strudel-atlas`), `strudel-docs-current.json` JSDoc for
  `chord`/`voicing`, and the pinned `@strudel/web` default voicing dictionary.
  Supported suffixes: `''`, `m`, `o`, `aug`, `m7`, `7`, `^7`, `69`, `m7b5`,
  `7b9`, `7b13`, `o7`, `7#11`, `7#9`, `mM7`, `m6`.
- Seven bundled styles (`minimal`, `house`, `techno`, `breakbeat`, `ambient`,
  `jazz`, `cinematic`) now set genre-specific drum/bass/synth/counter grooves,
  arrangement arcs, tempos and mode-family chord progressions. Official guide
  patterns adopted: classic house `bd*4, [- cp]*2, [- hh]*4`, euclidean
  reggaeton `bd(2,8), rim(3,8)`, `0(3,8)` bass pulse, jazz ii-V-I-vi with
  `^7`, ambient major-seventh bed, cinematic modal i-bVI-bIII-bVII.
- `@strdl tags` records the bundle token, so `M.retune` recovers the style and
  updates key-derived chords using that style's harmonic formula.
- `real_scaffold.mjs` discovers `style-*.strudel` fixtures; all 14 real-engine
  fixtures evaluate with no `eval_error`; `scripts/scaffold-wizard.mjs` reached
  17 cases.

### Live-coding usability pass (2026-12-29)

- **Retune resilience:** `locate_scaffold` replaces full-grammar validation
  for retune with a bounded prefix scan of the `@strdl` header, `SCALE` /
  `BPM` / `BEATS`, style tag and optional `chordsNotes`, so hand-written
  declarations and extra sections survive retune.
- **Prompt-free commands:** `:StrdlScaffoldTempo {bpm}`,
  `:StrdlScaffoldLayer {layer} [on|off|toggle]` (`<leader>s1`..`s5`),
  `:StrdlScaffoldHarmony` and `:StrdlScaffoldSection [cycle]` edit or inspect
  one thing in one undo step without evaluation or config changes. Layer mute
  appends/removes `.gain(0)` on the layer binding, keeping `stack(...)` valid.
- **Per-section motif mixing:** `motif_arc` (`flat`, `progressive`, `climax`)
  or an explicit section-to-style table assigns different motif styles across
  `intro` / `verse` / `chorus` / `outro`.
- **Opt-in hints and preview:** `hints = true` inserts one verified
  transformation comment line; `M.configure` displays generated lines in a
  temporary scratch buffer before the `Insert` / `Cancel` confirmation.
- **Timeline lookup:** `M.arrange_sections` / `M.section_at` resolve the active
  `arrange` section for a zero-based cycle; `M.live_section` derives the
  current cycle from a transport `cps * time` snapshot and returns nil when
  the clock is unavailable (never guesses zero).
- Verified with `NO_COLOR=1 make verify` (1256/1256 checks) and 15
  `STRDL_REAL_ENGINE=1 make real-scaffold` fixtures with no `eval_error`.

### S010 source-highlight fix (2026-12-30)

- Operator's `make scaffold-wizard` run recorded 4 pass, 1 fail:
  `S010-section-eval` — "ext marks are appearing on the synth name instead of
  on the mini notation pattern"
  (`tests/fixtures/scaffold-wizard/results/2026-12-30T10-17-38-853Z.jsonl`).
- Real-engine hap inspection showed scale-degree patterns emit locations
  `["sine", "major", "c", "0"]` and a computed note label (`C3`) that spells no
  source token, so `selectMiniLocation` fell back to the named `.sound()`
  argument. `runtime-helper/public/mini-location.mjs` now recognises a numeric
  scale degree inside `<...>` (excluding repeat, speed, stretch and euclidean
  counts) and prefers it over the synth argument; primary `n(...)` arguments
  are also recognised when a chained `.sound()` matches the label.
- Deterministic regression added in `tests/helper/mini-location.test.mjs`; real
  engine now resolves `n(introNotes)` to the `"0"` degree token at 45..46.
- Operator re-ran `make scaffold-wizard ARGS="--only S010"`: 1/1 pass in
  `tests/fixtures/scaffold-wizard/results/2026-12-30T10-43-55-766Z.jsonl`,
  confirming the mini-notation token is highlighted in a real terminal.
- Operator then requested REPL parity for synth highlighting:
  `selectVoiceLocation` in `runtime-helper/public/mini-location.mjs` selects
  the voice/synth range,
  emitted as `voice_range` on pattern events (validated in `visuals.mjs`),
  normalized to `voice_start`/`voice_end` in `core/events.lua`, and applied as
  a second extmark spec by `source_highlight.lua`. Real engine confirms both
  `source_range` (degree token) and `voice_range` (`"sine"`) on decoupled
  scaffold events; regression specs added in `mini-location.test.mjs`,
  `visual.test.mjs`, `engine.test.mjs`, `core_spec.lua` and
  `source_highlight_spec.lua`. Full gate: 1260/1260 checks.

### Wizard prompt clearing and ordering (2026-12-30)

- Operator's `make scaffold-wizard` run recorded 6 pass, 1 fail:
  `S031-motif-styles` (`2026-12-30T10-48-05-950Z.jsonl` in
  `tests/fixtures/scaffold-wizard/results/`), reporting stale option
  accumulation and
  no `syncopated` option visible at the first prompt.
- `M.configure` now runs `messages clear` plus a blank `echo` (injectable as
  `ui.clear`) before every prompt and confirmation. `vim.ui.select` uses
  `vim.fn.inputlist`, which echoes option lists into message history; a blank
  echo alone left the previous list stacked above the next prompt.
  Custom prompt order moved `Motif style` (simple / syncopated /
  polyrhythmic / progressive / climax) to immediately after
  `Root note` and `Scale / mode`; prompt labels were shortened. Bundled styles
  prefill their preset BPM in the tempo prompt.
- S031/S032/S045/S046 steps in `scripts/scaffold-wizard.mjs` were updated to
  match the prompt flow; regression added in `tests/unit/scaffold_spec.lua`
  asserting a clear per prompt and `Motif style` at prompt four.

### Floating fuzzy setup picker (2026-12-30)

- Replaced `vim.ui.select` / `vim.ui.input` in the scaffold wizard with a
  built-in two-float fuzzy picker (`lua/strdl/scaffold_picker.lua`), requiring
  no Telescope or external dependency. A focusable query float fuzzy-filters
  option labels (subsequence match) beside a live preview float; `<Up>` /
  `<Down>` / `<C-p>` / `<C-n>` navigate, `<CR>` confirms and `<Esc>` cancels.
- Numeric prompts (BPM, section cycles) use the same float in `input` mode.
- `M.preview_for_step` generates provisional source from the answers so far
  plus the highlighted choice, giving a live preview of the resulting motifs,
  voices, layers, harmony and tempo on every prompt including confirm.
- Pure matching/filtering helpers, float lifecycle and previews are covered by
  `tests/unit/scaffold_picker_spec.lua` and `tests/unit/scaffold_spec.lua`.
- Preview highlighting starts the pinned Tree-sitter parser via `strdl.ts.start`
  on the preview buffer without setting `filetype`, avoiding ftplugin keymaps
  and folds inside the read-only float.
- Operator reported intermittent stuck floats on the scale/mode step and BPM
  input not accepting the typed value. `finish` now reads the prompt line
  directly before closing (so the final keystroke is committed even if
  `TextChangedI` has not fired yet), defers `on_choice`/`on_cancel` with
  `vim.schedule` so the next float enters insert mode cleanly, and adds
  normal-mode `<CR>`/`<Esc>`/`q` mappings. Headless chained-float check drove
  all 16 prompts including BPM/cycles with no stuck state.
- Operator reported the float cursor jumping left while typing and characters
  landing out of order. `render()` no longer calls `nvim_win_set_cursor` from
  `TextChangedI`; the cursor is placed once before `startinsert!`, and prompt
  text preserves typed spaces (trimming only for preview and final value).
  Deterministic regression in `scaffold_picker_spec.lua` asserts the cursor is
  untouched by render and that space-separated values survive.
- Full gate: 1267/1267 checks across 75 specs; 15 real-engine fixtures.

### Multi-layer voicing extmark glitch (2026-12-30)

- Operator reported extmarks lighting the synth name and `"pentatonic"` on
  `SCALE` during section transitions in a multi-layer house buffer containing
  `chord(...).voicing()` and `SCALE = "c:major:pentatonic"`.
- Two causes: `index.html` computed `sourceLabel` from numeric `note` only, so
  named notes like `"C3"` fell back to `s` (`"sine"` / `"pentatonic"`); and
  `selectMiniLocation`'s `.voicing()` branch hijacked **every** hap whenever
  `.voicing()` appeared anywhere in the buffer, selecting the first non-`<`
  candidate. Fixed by preferring string `noteLabel` over `s` and restricting
  the voicing branch to haps whose locations actually carry chord-symbol text
  (including coarse `<C` ranges).
- Real-engine check of the exact reported buffer: 0 `source_range` values on
  synth/scale words across 40 pattern events; all source ranges are mini-degree
  tokens with separate `voice_range` extmarks on synth bindings. Regressions
  added in `mini-location.test.mjs` and `engine.test.mjs`.
- Full gate: 1269/1269 checks across 75 specs; 15 real-engine fixtures.

### Arrange section highlight and commented instrument stacks (2026-12-30)

- `strdl.scaffold.arrange_sections` now records each entry's zero-based `row`
  and `name_col`. `strdl.visual.source_highlight` marks only the active section
  name token inside `arrange(...)` with a distinct `StrdlVisualArrange` group,
  driven by the helper's global playhead (wrapping modulo the timeline
  length). Sparse
  passages keep the section bar visible; `playing = false` clears everything.
  Parsed entries are cached by buffer changedtick to avoid per-frame rescans.
- Generated scaffolds now label each optional layer group (`// drums`,
  `// bass`, `// synth`, `// counter`, `// chords`) and format multi-instrument
  `stack(...)` section expressions one instrument per line with trailing
  ` // lead` / ` // <layer>` comments. `M.validate` accepts both the commented
  multi-line form and hand-edited single-line stacks while rejecting malformed
  comment blocks; `MAX_LINES` raised to 96, byte cap unchanged.
- Regressions in `tests/visual/source_highlight_spec.lua` and
  `tests/unit/scaffold_spec.lua`; `layers.strudel` and `harmony-full.strudel`
  fixtures updated to the commented format and evaluated by `real-scaffold`.

### Sounding-only voice extmarks (2026-12-30)

- Operator reported voice-name string extmarks lighting up when that synth was
  not actually playing in a custom G aeolian scaffold with bass and four
  `*Voice` bindings. `current_token.select_all_at` now requires `[begin, end)`
  to contain the interpolated playhead, so finished haps and historical onsets
  from the four-cycle query window cannot leave stale motif or voice extmarks;
  `source_highlight.event_ranges` handles motif and voice ranges uniformly,
  including voice-only events. A real-engine location probe confirmed each
  hap's `voice_range` points at its own synth literal (`introVoice`,
  `verseVoice`, bass inline `"sine"`, etc.).
- Operator then reported inconsistent voice-name extmarks on a D dorian
  scaffold with drums, bass and a slow synth layered under a faster lead.
  `select_all_at` still selected only the latest-onset group, so sustained
  layers stayed unmarked while their synth was making sound. It now returns
  **all** haps whose `[begin, end)` contains the playhead, sorted by source
  offset, so every sounding voice lights its own binding and clears when that
  voice ends. A real-engine probe of the reported buffer confirmed distinct
  `voice_range` offsets for `chorusVoice`, bass inline `"sine"`, `synth`
  inline `"sawtooth"` and the other section voices.
- Regressions in `tests/visual/source_highlight_spec.lua` assert both marks
  clear as soon as the note ends, stale onsets never light, and a sustained
  synth stays lit alongside a faster lead then clears individually.

### S044 fixture cleanup (2026-12-30)

- Operator failed `S044-ensemble-counter` with the note that `counterNotes` was
  unused and wizard cases should not start with Strudel code already in the
  buffer. Root cause: every case fixture preloaded `SCAFFOLD_LINES`, so wizard
  inserts produced duplicate `const` declarations and the original `arrange`
  masked the newly generated layers.
- `scripts/scaffold-wizard.mjs` now uses `BLANK_LINES` for wizard/insert cases
  (`S030`–`S032`, `S040`–`S046`), `SOURCE_LINES` (one minimal `note("bd")`
  line plus a comment) for cursor-preservation/undo cases (`S001`–`S004`), and
  `SCAFFOLD_LINES` only for cases that edit or evaluate an existing scaffold
  (`S010`, `S011`, `S020`). A real-engine check of the generated ensemble
  scaffold confirms `counterNotes` produces `triangle` haps in the four-voice
  stack; regression added in `tests/helper/scaffold-wizard.test.mjs`.

### Voiced chord extmarks (2026-12-30)

- Operator reported `chordNotes` symbols had no extmarks while playing. Real
  engine probe of `harmony-full.strudel` showed chord hap locations containing
  the chord symbol (`Dm`) and the const `chordsVoice` binding (`"sine"`); the
  `.voicing()` branch in `selectMiniLocation` picked the first non-chained
  candidate (`"sine"`) because a const voice binding is not a chained method
  argument. Restricted `chordPool` to ranges that actually spell chord symbols
  before snapping onto the miniLocation token.
- Real-engine checks now mark chord symbols (`Dm`, `Dm7`) with `source_range`
  and `chordsVoice` `"sine"` with a separate `voice_range`. Regression in
  `tests/helper/mini-location.test.mjs`.

### Jazz preset rework (2026-12-30)

- Operator failed `S046-style-bundles` with the note that the jazz preset did
  not sound like jazz. Reworked `STYLE_PRESETS.jazz` around swing feel and
  jazz voicings: ride cymbal pattern (`ride*4, [~ ride]*2, hh*2`) with
  `.swing(4)`, quarter-note walking bass arpeggiating the ii-V-I-vi chord
  tones (`<[1 3 5 7] [4 6 1 3] [0 2 4 6] [5 0 2 4]>`), `gm_acoustic_bass`,
  `gm_tenor_sax` / `gm_trumpet` lead voices, `gm_electric_piano_1` comping in
  time with the bass (no `.slow(2)`), and swung section leads.
- Added bounded `swing` and `layer_voices` generator options plus a restricted
  `STYLE_VOICES` allow-list; `M.validate` accepts the optional `.swing(4)`
  suffix and style voice literals while still rejecting unknown expressions.
- Real-engine check of the chorus window confirmed all six jazz voices
  (`gm_trumpet`, `ride`, `hh`, `gm_acoustic_bass`, `gm_tenor_sax`,
  `gm_electric_piano_1`) with swung ride offbeats and quarter-note walking
  bass; `style-jazz.strudel` fixture and unit regressions updated.

### Technical / stylistic wizard split (2026-12-30)

- Operator asked for a separate opt-in wizard for stylistic assessment of the
  generated scaffold styles, leaving `scaffold-wizard` strictly technical.
- Added `scripts/scaffold-style-wizard.mjs` and
  `docs/SCAFFOLD_STYLE_MANUAL.md` (`make scaffold-style-wizard`): 10 cases in
  T1 bundled feel (one per style), T2 readability (instrument comments and
  arrange section tracking) and STRESS style contrast. Fixtures come from the
  committed generated style files.
- Removed the stylistic `S046-style-bundles` case from `scaffold-wizard` (now
  16 technical cases); wired the new wizard into `scripts/menu.mjs`, `Makefile`
  and `tests/helper/run.mjs`, with deterministic catalog specs in
  `tests/helper/scaffold-style-wizard.test.mjs`.

### `--resume` verdict aggregation (2026-12-30)

- Operator reported `make scaffold-wizard ARGS="--resume"` re-offering already
  passed cases. Root cause: every wizard read only `result_files().slice(-1)`;
  the latest log held a single stale `S046` failure, so all passes from earlier
  logs were invisible.
- Added `scripts/wizard-resume.mjs` (`passed_ids(files)`) aggregating all JSONL
  logs in chronological order with latest-verdict precedence (`pass`/`p` pass,
  later `fail`/`f`/`skip`/`s` override, `note` ignored); wired into all 24
  wizards and aligned the two MCP wizards' local `passed_ids`.
- Regression spec `tests/helper/wizard-resume.test.mjs` covers multi-log
  aggregation, later-fail override, notes and missing logs; `--resume` now
  yields only `S020-edit-reeval` for `scaffold-wizard`.

### Bass mini-notation extmark fix (2026-12-30)

- Operator reported bass extmarks lighting `.sound("sine")` instead of the
  degree in `bassNotes = "[- 0 - 4]*2"` on a legacy single-line house buffer.
  `.transpose(-12)` reports a named note (`D2`) that matches no source token,
  and `scale_degree` previously recognised only `<...>` angle-bracket degrees,
  so `preferred` fell through to the `"sine"` synth literal.
- `scale_degree` now also accepts numeric degrees inside quoted mini-notation
  literals (`[- 0 - 4]*2`, `0 2 4 6`) while keeping the repeat, speed and
  euclidean-count guards. A real-engine check of the reported buffer marks
  `"0"` / `"4"` in `bassNotes` as `source_range` and `"sine"` in `.sound()`
  as a separate `voice_range`; previously-passing buffers remain unchanged.
- Regression in `tests/helper/mini-location.test.mjs`.

### Breakbeat and jazz preset audio fixes; sample audit wizard (2026-12-30)

- Operator failed `ST004-breakbeat` ("more like a kisomba beat than breakbeat,
  should be faster") and `ST006-jazz` ("when there are samples involved other
  than the default drums there is no sound").
- Real-engine probes with audio consent showed `ride` is absent from all seven
  loaded sample maps and `gm_*` soundfonts are never registered
  (`[getSchedule] error: sound gm_tenor_sax not found! Is it loaded?`), while
  `rim` and `cr` do load from `uzu-drumkit`.
- Reworked `breakbeat` to 172 BPM, `build` arc and an offline-safe syncopated
  kick/snare break with sixteenth hats
  (`bd ~ [~ bd] ~ [~ ~ bd], ~ sn ~ [~ sn] ~, hh*16`). Reworked `jazz` to use
  only bundled drums (`hh`, `cp`) and built-in synths (`triangle`, `sine`)
  while keeping triplet swing, walking bass and ii-V-I-vi comping. `M.validate`
  now accepts a bounded set of bass voice literals. Operator then noted the
  jazz arrangement should be fuller from the beginning with minimal drums, so
  `arc` changed from `build` to `flat`: swung hat ride, walking bass, counter
  and comping enter in the intro. Operator then noted execution was laggy;
  profiling the real engine showed `.swing(4)` applied to every layer expanded
  `chord(...).voicing()` ninefold (5 → 45 haps/cycle) and doubled drum/bass
  haps, for 94 haps/cycle and 150 events/poll. Swing is now applied only to
  the drum ride binding: jazz drops to 34 haps/cycle (query 5.90 → 1.40 ms)
  and 88 events/poll with 0 drops, while keeping the swung ride, walking bass
  and ii-V-I-vi comping. Lua-side 30 fps tick cost stayed below 0.01 ms/frame.
- Operator noted extmarks desynced after edits (`ST007-cinematic` note). Cached
  event offsets belong to the evaluated text, so resolving them against an
  edited line until the next helper poll (~80 ms) lit wrong tokens. Added
  `invalidate_stale` on `TextChanged`/`TextChangedI` for the tracked buffer and
  on `StrdlEvalPre`: cached events and the tick scheduler stop immediately,
  note/voice marks clear, and the `arrange` section-name mark is recomputed
  from the edited buffer. Regression in `source_highlight_spec.lua`.
- Operator asked to discuss announcing `arrange()` section changes (`ST011`
  note) and to apply both the virtual-text cue and `vim.notify` option while
  mitigating notice spam. Added
  `visual.source_highlight.arrange_announce` (`'both'` default, plus
  `'virt_text'`, `'notify'`, `'off'`): `◀ <section>` end-of-line virtual text,
  `vim.b.strdl_arrange_section` for statuslines, and a non-modal notice only
  on forward adjacent section changes — never on the first observed section,
  loop wrap-around or seeks/jumps — throttled to 500 ms and emitted with
  `replace = true`. Regression in `source_highlight_spec.lua`.
- Added `scripts/samples-wizard.mjs`, `docs/SAMPLES_MANUAL.md` and
  `tests/helper/samples-wizard.test.mjs` (`make samples-wizard`): 16 independent
  listening cases across T1 default drums, T2 extra samples, T3 built-in
  synths, T4 GM soundfonts and STRESS kit blend, to isolate silent names from
  style judgement. Wired into `scripts/menu.mjs`, `Makefile` and
  `tests/helper/run.mjs`.
- Operator passed T1/T2 `cr` but failed `SA011-ride` and `SA012-ride-cr`
  ("ride makes no sound"). The loaded `uzu-drumkit` map spells the ride sample
  `rd` rather than `ride`; registered a `ride` alias to
  `uzu-drumkit/main/rd/10_rd_switchangel.wav` in
  `runtime-helper/public/index.html` after upstream sample maps load. A
  real-engine probe with audio consent confirmed the ride wav fetches with
  HTTP 200 and 0 `sound ride not found` errors; regression in
  `tests/helper/engine.test.mjs`.
- Operator then passed `SA011`, `SA012` and all four T3 built-in synths, but
  failed `SA030-gm_tenor_sax` with "no sound". The pinned `@strudel/web` has
  `registerSoundfonts()` commented out and bundles no GM soundfonts. With
  operator approval to add a network soundfont, added
  `runtime-helper/public/soundfonts.mjs`: a bounded GM catalogue registered
  via `web.registerSound`, fetching MIT WebAudioFont presets on demand from
  `felixroos.github.io/webaudiofontdata/sound` with cached decoded buffers.
  Real-engine probes with audio consent confirmed HTTP 200 font loads and 0
  `sound ... not found` errors for `gm_tenor_sax`, `gm_trumpet` and
  `gm_electric_piano_1`; regressions in `tests/helper/engine.test.mjs`.

### Cursor-targeted effect chains (2026-12-30)

- Added `lua/strdl/effects.lua` (9 vetted chains, each with static and
  optional `slider(...)` variants), `lua/strdl/effects_apply.lua` (hybrid
  scaffold-const + Tree-sitter resolution, toggle/swap/clear in one undo step,
  content-keyed slot map surviving hand-edited slider values, and
  `◀ <name>[*]` extmark tags), `:StrdlEffect [chain] [static|sliders]` with
  `<leader>sf`, and a `<Tab>` static/slider toggle in `scaffold_picker.lua`.
- `scaffold.validate` accepts exact registered suffixes on pattern bindings
  and multi-line stack lines; slider bounds stay within safe audio ranges.
- Opt-in `make real-effects` (`tests/integration/real_effects.mjs`) evaluates
  all 18 static/slider chains in headless Chromium; it caught an invalid
  `.feedback()` control in `dub`, replaced with `.delayfeedback()`. All 18
  chains now pass with 0 eval errors.
- Deterministic coverage in `tests/unit/effects_spec.lua` and
  `tests/unit/scaffold_picker_spec.lua`.
- Added opt-in `make effects-wizard` (`scripts/effects-wizard.mjs`,
  `docs/EFFECTS_MANUAL.md`, `tests/helper/effects-wizard.test.mjs`): 9 cases
  across T1 apply/toggle, T2 picker/sliders, T3 resolution and STRESS swap,
  wired into `scripts/menu.mjs`, `Makefile` and `tests/helper/run.mjs`.
- Operator noted that long effect chains should live on their own line named
  after the instrument, so commenting that line turns effects off. Reworked
  `effects_apply.lua` to always emit `let <var> = <base>` plus a separate
  `<var> = <var><chain>` line (extracting `<section>Lead` for `stack(...)` lead
  lines and `let fx_<n>` for arbitrary patterns), leaving `arrange()` untouched.
  `scaffold.validate` accepts `let` declarations, registered effect
  reassignment lines, lead references and commented-out effect lines; caps
  raised to 128 lines / 8192 bytes. Deterministic spec covers commenting off
  an effect line, and a headless command check confirmed 2 slider bars render
  on the separate line.

### Anchored section HUD and default-on slider mouse (ADR-0088, 2026-12-30)

- Replaced the `◀ <section>` end-of-line arrange virtual text with a
  `StrdlVisualArrange` range extmark plus an anchored, non-focusable,
  mouse-transparent top-right HUD float (`lua/strdl/visual/section_float.lua`)
  showing section name and cycle progress. The float keeps a one-column inset
  from the code buffer's right edge whether the sidebar is open or closed;
  its section-name highlight spans exactly the name bytes.
- `arrange_announce` now accepts `'float'` (and legacy `'virt_text'` as an
  alias), and `init.lua` forwards the configured value to source highlighting.
- Enabled `visual.slider.mouse` and `slider.setup()` mouse dragging by default;
  `false` still opts out, and the `STRDL_SESSION_SLIDER_MOUSE=1` wizard seam
  remains explicit.
- Deterministic coverage: `tests/visual/section_float_spec.lua` (sidebar
  open/closed inset equality, positioning, content update and close),
  `tests/visual/source_highlight_spec.lua` (extmark-only arrange spec and HUD
  mode behavior), `tests/unit/config_spec.lua` (defaults and validation) and
  `tests/unit/slider_spec.lua` (default mouse mappings and drag).
- `NO_COLOR=1 make verify`: 1308/1308 checks across 77/77 specs; Lua syntax,
  typed doc coverage, TypeScript types, Markdown width, whitespace and health
  clean.

### Formatted effect-chain preview (ADR-0089, 2026-12-30)

- Replaced the single wrapped line in the `:StrdlEffect` fuzzy picker preview
  with a labelled header (`<name>[*]`, title, target, variant), the assignment
  line, one indented chained call per line, and an aligned slider parameter
  table (`value`, `min..max`, `step`) for slider variants.
- Added pure `effects.calls(suffix)` and `effects.format_chain(suffix)` helpers
  and updated `effects_apply.preview` without mutating buffer text.
- Deterministic coverage in `tests/unit/effects_spec.lua` for parsed slider
  descriptors, formatted call lines, parameter table, toggle-off and clear
  previews; `make effects-wizard` FX010 walks the human-visible formatting.
- `NO_COLOR=1 make verify`: 1309/1309 checks across 77/77 specs (including the
  one-column section HUD inset and exact section-name highlight span).

### Named shared-line slider bars (ADR-0090, 2026-12-30)

- `lua/strdl/slider.lua` resolves each `slider(...)` call's enclosing effect
  method and prefixes the inline EOL bar with that name when a line has more
  than one slider, keeping single-slider bars compact. The name survives live
  `slider.set` updates, and mouse hit testing covers the named prefix.
- Deterministic coverage in `tests/unit/slider_spec.lua` for resolved effect
  names, named extmark labels, live-update preservation and named-bar hit
  testing.

### Dot-aligned slider drag (ADR-0091, 2026-12-30)

- Fixed the mouse coordinate offset reported when dragging a slider: `bar_col`
  now marks the first bar cell after any effect-name prefix and `'['`, so
  `value_from_col` maps the clicked display cell directly to the value that
  placed the `●` dot there. `label_col` keeps the wider hit region around the
  prefix and bracket.
- Deterministic coverage in `tests/unit/slider_spec.lua` walks all eleven dot
  cells on both single-slider and named shared-line bars and asserts that
  clicking each rendered dot reproduces its value.

### Dimmed tag on commented effect lines (ADR-0092, 2026-12-30)

- Added `StrdlEffectInactive` (muted `#2f3540` background, user-overridable)
  and `effects_apply.refresh_tags` so commenting an effect line switches its
  `◀ <name>` virtual-text tag from `StrdlVisualArrange` to the dimmed group
  while keeping the label; uncommenting restores the active group.
- `init.lua` calls `effects_apply.setup()`, which installs `TextChanged`,
  `TextChangedI`, `BufEnter` and buffer-cleanup autocmds for `strudel` buffers.
- Deterministic coverage in `tests/unit/effects_spec.lua` checks active,
  commented and uncommented tag highlight groups and the inactive background.

### Effect-line cursor resolution (ADR-0093, 2026-12-30)

- Operator's `make effects-wizard` walk failed FX002 (toggle-off) and FX022
  (comment-reapply) when the cursor stayed on the active or `//`-commented
  effect line. `resolve_target` now redirects `<var> = <var><registered
  effect>` rows to the variable's declaration, so `:StrdlEffect` toggles or
  swaps the underlying instrument rather than stacking an effect on the chain
  or refusing the buffer.
- Deterministic coverage in `tests/unit/effects_spec.lua` reproduces both
  wizard failures with the cursor left on the effect line, asserting one undo
  step, no `fx_` variable, no residual tag and exactly one active effect line.

### Expanded effects-wizard coverage (2026-12-30)

- Extended `scripts/effects-wizard.mjs` from 12 to 16 cases: FX005
  (dimmed commented tag and bright restore), FX014 (default-on mouse drag
  aligned with the rendered dot), FX015 (named shared-line slider bars),
  FX023 (toggle from the active effect line), plus explicit cursor-on-comment
  wording in FX022, lingering-tag check in FX012 and formatted slider table
  check in FX010.
- Updated `tests/helper/effects-wizard.test.mjs` and `docs/EFFECTS_MANUAL.md`;
  `NO_COLOR=1 make verify` 1312/1312 checks across 77/77 specs.

### Global mixer presets over Strudel buses (R-147 / ADR-0094/0095, 2026-12-30)

- Phase 0 real-engine probe (`tests/integration/real_mixer.mjs`, opt-in
  `make real-mixer`) established pinned bus semantics: numeric bus ids,
  `.bus(id).busgain(level).dry(0)` sends, and `s("bus").n(id)<chain>` bus
  chains. String bus names and `s("bus", { n })` failed with
  `u.set is not a function`.
- Added `lua/strdl/mixer.lua` (built-in `dry`, `studio`, `warm` presets, strict
  JSON extension validation, bounded generated marker block with dry
  compensation, declaration-order `const <name>Mix = stack(...)` strips wired
  into `arrange` in one undo step, one-undo apply/swap/off/toggle, remembered
  preset/variant/live slider values, and `:StrdlMixerBus [effect]` additive
  vetted buses wired to every track at 0.25 with dry compensation),
  `lua/strdl/mixer_virtual.lua` (send-stem effect labels), `effects.mixer`
  config, `:StrdlMixer` / `:StrdlMixerBus` / `<leader>sP`, and mixer block
  acceptance in `scaffold.validate`.
- ADR-0095 amended slider presentation: one aligned virtual row below lines
  whose EOL bars would exceed 80 display columns, bars aligned to parent effect
  method names, exact `v:virtnum` mouse hit rows, live send/dry sliders under
  the `sliders` variant, and dry-only strips for unsent audio tracks.
- ADR-0096 added theme-linked `StrdlSlider<Effect>` groups for each vetted bus
  chain and the send stems feeding it; live `set_value` keeps the group.
- ADR-0097 grouped distortion/modulation buses (`acid`, `lofi`, `pulse`,
  `tape`) under the purple `Statement` link and coloured mixer dry-stem
  `.gain(...)` bars `StrdlSliderWarm`.
- Deterministic coverage: `tests/unit/mixer_spec.lua` (12 cases),
  `tests/unit/mixer_virtual_spec.lua` (2 cases), `tests/unit/slider_spec.lua`
  (10 cases), plus updated command, mapping and surface index specs;
  `NO_COLOR=1 make verify` 1338/1338 checks across 79/79 specs.
- `make real-mixer` passed 6/6 shapes with zero eval errors, including all
  generated built-in presets (`studio` 20 pattern events after the `outro`
  delay send).
- Opt-in `make mixer-wizard` (`scripts/mixer-wizard.mjs`,
  `docs/MIXER_MANUAL.md`, `tests/helper/mixer-wizard.test.mjs`): 10 human cases
  across T1 apply/inspect, T2 swap/extend (including toggle memory, live send
  sliders, added buses and bus slider colours) and STRESS shared-bus playback.
  Operator recorded `pass` verdicts for MX001–MX008 and MX030 (9 of 10 cases)
  in `tests/fixtures/mixer-wizard/results/`; the latest MX002 pass after the
  `outro` delay change is `2026-12-30T20-36-05-799Z.jsonl`. MX009
  (`bus-slider-colors`) was added after that walk and still needs an operator
  verdict before the release cut.

### Pre-release full audit (2026-12-30)

Four-area audit (code, security, tests/CI, release docs) of the next unreleased
minor candidate on `main`, with remediation and regression coverage:

- **Mixer bus wiring defect (Medium, fixed):** after a preset rewrote `arrange`
  entries to generated `<name>Mix` strips, `strdl.mixer.audio_bindings` no
  longer recognized the underlying declared bindings. `:StrdlMixer dry` followed
  by `:StrdlMixerBus warm` produced one bus with zero sends, contradicting
  ADR-0095 and the command contract. Added `arranged_binding` to accept
  `<name>Mix` / `<name>Mix<N>` references and a regression spec in
  `tests/unit/mixer_spec.lua` covering both `dry` and a single-send custom
  preset (red before the fix, green after). Updated the stale `warm` swap
  assertion in the same spec to match the ADR-0095 dry-only strip contract.
- **Release-doc defects (Low, fixed):** repaired a broken Markdown table row in
  `docs/PLUGIN_SKELETON.md` and added the missing `:StrdlMixer` /
  `:StrdlMixerBus` canonical surface rows; removed an undocumented Snacks
  dashboard `S` binding claim from `docs/USER_MANUAL.md`; reconciled the
  ADR-0095 slider key description with `slider_keys`; updated the 9-case counts
  in `CHANGELOG.md` and `docs/TEST_PLAN.md` to the 10-case wizard catalog while
  recording that MX009 has no operator verdict yet; corrected `docs/RELEASE.md`
  status (`v1.9.0` tag at `a9b8b96`), compatibility matrix, stale `v1.8.0`
  checkboxes, and added the next-minor readiness section.
- **Security area:** no High/Critical/Medium security defects found in the
  audited diff. Added effect buses remain restricted to the vetted
  `strdl.effects` catalogue, JSON presets stay bounded and validated, and
  generated identifiers stay within `^[%a_][%w_]*$`.
- **Verification:** `NO_COLOR=1 make verify` 1342/1342 across 79/79 specs,
  386 documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean; `make docs-tags && make clean`, `sh -n` on
  `tests/run.sh` and `tests/integration/*.sh`, `git diff --check`,
  `NO_COLOR=1 make perf-advisory` (eval median 0.034 ms / p95 0.088 ms,
  frame median 0.001 ms, 0 overruns), `NO_COLOR=1 make perf-latency`
  (`evaluate_muted` p50 102.48 ms / p95 103.36 ms, advisory only), and
  `make real-mixer` (6/6 shapes, zero eval errors) all passed.
- **Operator blockers as of 2026-12-30 (all resolved in `v1.10.0`):** walk
  MX009 (`make mixer-wizard ARGS="--only MX009-bus-slider-colors --run"`), run
  required CI on the final candidate commit, reconcile the `main` / `dev`
  branch flow and release grouping, then authorize the tag and GitHub release.
  No Git-mutating command, tag, push or publication was performed by this audit.

### Scaffold studio mixer (2026-12-30)

- `lua/strdl/scaffold.generate` now embeds the shared built-in `studio` mixer
  from `strdl.mixer.generate` by default (`mixer = 'off'` opts out), routing
  `arrange` through dry-compensated `<section>Mix` strips wired to one shared
  `studio` delay-and-hall bus. `scaffold.arrange_sections` maps generated
  `<section>Mix` tokens back to canonical section names so notices, the HUD
  and statuslines keep `intro` / `verse` / `chorus` / `outro`.
- `strdl.mixer.remember_arrange` and `restore_arrange` strip generated `Mix`
  suffixes so `:StrdlMixer off` or toggle on a generated scaffold restores
  bare arrange entries (fixed by `tests/unit/mixer_spec.lua` regression).
- Deterministic gate: `NO_COLOR=1 make verify` 1346/1346 checks across 79/79
  specs, 386 documented files, strict JS types, 80-column Markdown, whitespace
  and structured health clean.
- Opt-in real checks: `NO_COLOR=1 make real-scaffold` (15/15 committed
  fixtures, including the new studio mixer, evaluated with zero `eval_error`)
  and `NO_COLOR=1 make real-mixer` (6/6 bus shapes and built-in presets).

### `v1.10.0` candidate gate (2026-12-31)

- Repaired one 81-column line in `docs/archive/ROADMAP-2026-12-30-r147.md`
  that failed `md-width-check` on the prepared candidate.
- Required CI run `52873819549` at `c6d2c43` had failed on three distinct
  issues, all now fixed:
  1. `md-width-check` on the 81-column archive line above.
  2. `section HUD keeps the same inset with the sidebar open and closed`: on
     Neovim 0.11 `nvim_win_set_config` rejects `noautocmd` for existing
     windows; `lua/strdl/visual/section_float.lua` now passes that key only to
     `nvim_open_win` and reports layout errors explicitly. New regression
     case in `tests/visual/section_float_spec.lua` simulates 0.11's rejection
     and fails before the fix.
  3. `new_buffer sets a window-local vault cwd for default saves` on macOS:
     `vim.fn.tempname()` returns `/var/folders/...` while `:lcd` resolves to
     `/private/var/folders/...`; `tests/unit/api_spec.lua` now compares
     `vim.fn.resolve()` of both paths.
- `NO_COLOR=1 make verify` green at the prepared candidate: 1351/1351 checks
  across 79/79 specs, 386 documented files, strict JS types, 80-column
  Markdown, whitespace and structured health clean. `NO_COLOR=1 make
  shell-check`, `make docs-tags && make clean`, `sh -n` on `tests/run.sh` and
  `tests/integration/*.sh`, and `git diff --check` clean.
- Operator decision: group all post-`v1.8.0` work into one `v1.10.0` minor;
  the local `v1.9.0` tag at `a9b8b96` remains unpublished.
- Wizard count correction: the 2026-12-30 audit section below describes a
  10-case catalog with MX009 pending. ADR-0099 added `MX010-default-sliders`
  and `MX011-default-json-sliders`, so the catalog now has 12 cases
  (`tests/helper/mixer-wizard.test.mjs` asserts 12).
- The operator completed the last three walker cases on 2026-12-31 in
  `tests/fixtures/mixer-wizard/results/2026-12-31T11-54-53-300Z.jsonl`:
  MX009-bus-slider-colors, MX010-default-sliders and
  MX011-default-json-sliders all recorded `pass` (3 pass, 0 fail, 0 skip,
  1 note), completing 12/12 human verdicts with no environment skips or
  failures.
- R-148 (Done 2026-12-31, included in the `v1.10.0` candidate): resolved the
  MX010 note by carrying tuned mixer and bus slider values across `static`
  and `sliders` variant switches. `lua/strdl/mixer.lua` captures live values
  by stable slider position before block replacement and applies them in
  both variants, retaining them in buffer memory across `off`/`toggle` and
  no-argument refresh; `lua/strdl/effects.lua` (`valid_suffix`, `effect_of`)
  and `lua/strdl/scaffold.lua` accept bounded numeric tunes of vetted chains
  while rejecting changed methods, bounds, step or fixed arguments.
  Regression specs: `mixer variant switches carry tuned slider values` in
  `tests/unit/mixer_spec.lua` (red before the fix) and `effect suffix
  validation accepts bounded tunes and rejects drift` in
  `tests/unit/effects_spec.lua`. `NO_COLOR=1 make verify` green after the
  change: 1353/1353 checks across 79/79 specs, 386 documented files, strict
  JS types, 80-column Markdown, whitespace and structured health clean.
- Required CI matrix green: run `52966324712` at `df85a52` (4/4 required jobs:
  `ubuntu-latest` and `macos-latest` × `v0.11.0` and `stable`, node 24).
  The first attempt cancelled the `macos-latest` / `stable` job with no steps
  (runner cancellation); `gh run rerun 52966324712 --failed` completed 4/4
  green. Advisory jobs remain skipped by default.
- Release completed: annotated tag `v1.10.0` created on `main` at `a8a44f3`,
  pushed, and published as the GitHub release on 2026-12-31. Further work
  lands on `dev`; the fresh human wizard verdict for the variant-switch flow
  is tracked below.

### Post-`v1.10.0` wizard extension (2026-12-31)

- Added `MX012-variant-value-memory` to T2 in `scripts/mixer-wizard.mjs`,
  raising the opt-in catalog from 12 to 13 cases and escalating MX030's
  complexity to 14. The case walks the R-148 `static`/`sliders` round trip
  and `off`/`toggle` retention on tuned dry, send and bus chain values.
- `tests/helper/mixer-wizard.test.mjs` asserts 13 unique escalating cases,
  the new T2 selector membership and the case's presence in `--list`;
  `docs/MIXER_MANUAL.md` records the 13-case catalog and the focused rerun.
- The 12 pre-existing human passes remain recorded; MX012 awaits an operator
  verdict (`make mixer-wizard ARGS="--only MX012-variant-value-memory --run"`).

### Anchored live console float and Settings status (ADR-0101, 2026-12-31)

- Removed the sidebar `console` tab; `:StrdlConsole` (`strdl.console()`)
  toggles `lua/strdl/console_float.lua`, a non-focusable, mouse-transparent
  bottom-right float anchored one cell inside the code buffer. It shares
  `strdl.logs.format_entry` with `:StrdlLogs` and refreshes on `User StrdlLog`
  while open; `:StrdlSidebar` and `reference.sidebar.default_section` now
  accept five sections.
- Moved the former console tab's live status, advisory counters and event
  schemas into Settings without duplicating config rows (`runtime.provider`,
  `visual.enable`, `auto-eval mode`). No helper process or network is needed.
- Deterministic coverage: `tests/visual/console_float_spec.lua` (insets with
  sidebar open/closed, live `StrdlLog` refresh, bounded newest-eight lines,
  level highlighting, Neovim 0.11 `noautocmd` rules), plus updated
  `tests/unit/sidebar_spec.lua`, `tests/unit/api_spec.lua`,
  `tests/ux/surface_docs_spec.lua` and `tests/ux/onboarding_spec.lua`
  (five tabs, 60 commands, no duplicated Settings rows).

### R-148 variant-switch hardening (2026-12-31)

Operator-selected follow-ups to R-148, landed on `dev` after `v1.10.0`:

- **Precision (keep as-is):** live slider values are not step-quantized on
  capture; generated literals use six decimals, so off-step values drift by
  at most 1e-6 across a variant round trip, documented in
  `docs/MIXER_MANUAL.md` and `doc/strdl.txt`.
- **Persistent slider-id extmarks:** `strdl.slider` gained a dedicated
  `strdl_slider_ids` namespace and public `bind_slots`, `stable_ids`,
  `stable_ids_by_key`, `stable_values`, `restore_stable_values` and
  `clear_ids` API. Semantic keys prefixed with the preset name reserve
  stable integer extmark ids across variant switches, `off`/`toggle`,
  preset swaps and line insertions above the block; reserved ids stay
  available for rebinding (bounded at `MAX_SLIDERS * 2`) so future
  slider-backed instrument presets can key values by persistent id.
  `slider.refresh` carries live values by stable id when UTF-16 offsets shift.
- **Per-preset memory:** `vim.b[bufnr].strdl_mixer_memory` now holds
  `{ active, order, presets }` capped at `M.MAX_PRESETS`, migrating legacy
  single-preset memory in place. Leaving a preset saves its live tuned
  values under that preset's stable ids.
- **Vetting diagnostics:** `strdl.effects.reject_reason` reports why an
  unvetted chain failed (out-of-bounds value, altered bounds/step, method
  drift, fixed-argument edit, call-count mismatch); `valid_mixer_block`
  propagates that reason into `scaffold.validate` errors.
- **Verification:** new regression specs in `tests/unit/slider_spec.lua`,
  `tests/unit/mixer_spec.lua`, `tests/unit/effects_spec.lua` and
  `tests/unit/scaffold_spec.lua`; `NO_COLOR=1 make verify` green and
  `NO_COLOR=1 make real-mixer` 8/8 shapes (including tuned static and tuned
  slider code generated across a variant round trip) with zero `eval_error`.
- MX012 (`make mixer-wizard ARGS="--only MX012-variant-value-memory --run"`)
  still awaits an operator human verdict.

### Instrument presets in the setup wizard (2026-12-31)

Operator asked for `:StrdlScaffoldWizard` / `<leader>sW` to be more complete
by asking which instrument preset to generate. Previously bundled styles chose
voices silently and `custom` mode asked four separate lead-instrument prompts
restricted to the four built-in superdough synths.

- `lua/strdl/scaffold.lua` gained bounded `INSTRUMENT_PRESETS` (`classic`,
  `warm`, `bright`, `brass`, `keys`) mapping the four section leads and the
  voiced optional layers (`bass`, `counter`, `chords`) across allow-listed
  synths and registered GM soundfonts (`gm_tenor_sax`, `gm_trumpet`,
  `gm_acoustic_bass`, `gm_electric_piano_1`). Bass voices stay within the
  generator's vetted bass allow-list so every preset passes `M.validate`.
- The setup wizard asks how many instrument presets to combine (1-5) and then
  repeatable picks, assigning chosen presets to successive sections and merging
  layer voices in order; `custom` adds a manual per-section lead prompt. See
  "Wizard prompt UX, preset picks and named sections" below for the final
  prompt flow, section naming, opt-in `make scaffold-setup-wizard` walk and
  regressions. `M.defaults()` exposes `instrument_presets`.
- Deterministic specs in `tests/unit/scaffold_spec.lua` cover all five presets
  and their lead/layer voices, `provisional_options` previews, named vs `custom`
  preset prompt sequences, and updated prompt counts.
  `scripts/scaffold-wizard.mjs` case `S042-style-bundle` walks the `house`
  flow with the `brass` preset;
  `docs/SCAFFOLD_MANUAL.md`, `docs/SCAFFOLD_SETUP_MANUAL.md`,
  `docs/USER_MANUAL.md`, `docs/COMMANDS.md`, `README.md` and `doc/strdl.txt`
  document the wizard.
- Verification: `NO_COLOR=1 make verify` green (1380/1380 checks, 81/81 specs,
  docs-check, strict JS types, 80-column Markdown, whitespace, structured
  health). Bundled GM soundfonts require network access at playback time and
  remain silent offline; built-in synth presets are fully offline.

### Mixer preset variant toggle and command evaluation (ADR-0102, 2026-12-31)

Operator reported that `:StrdlMixer studio toggle` did nothing and asked for a
slider toggle that keeps the last value in the parent method (or the live
slider value), rewrites the buffer and evaluates it.

- `:StrdlMixer <preset> toggle` dispatches to `strdl.mixer_toggle_variant(name)`
  and flips that preset's `sliders`/`static` variant. Bare `:StrdlMixer toggle`
  keeps its remove/restore memory contract. Every successful `:StrdlMixer`
  edit calls `strdl.eval({ scope = 'buffer', bufnr = current })`; invalid
  arguments never evaluate. Second-argument completion now offers `toggle`.
- `strdl.mixer.toggle_variant` passes `capture_literals = true` to `M.apply`,
  so static parent-method literals (including hand edits) become slider values
  on the way back, while live tuned slider values take precedence in both
  directions. `M.apply` does not read static literals unless that flag is set,
  so `:StrdlMixerBus` dry compensation is never frozen from an older block.
- Deterministic coverage: `tests/unit/mixer_spec.lua` round-trips tuned dry
  and bus sliders into parent literals and back, and checks a hand-edited
  static literal; `tests/unit/mixer_command_spec.lua` checks command dispatch,
  whole-buffer evaluation, invalid arguments and completion;
  `tests/ux/surface_docs_spec.lua` covers the new API export.
- Verification: `NO_COLOR=1 make verify` green (1365/1365 checks, 81/81
  specs, 389 documented files, strict JS types, 80-column Markdown,
  whitespace, structured health); `NO_COLOR=1 make real-mixer` 8/8 bus-model
  shapes with zero `eval_error`. `tests/unit/scaffold_spec.lua` showed
  intermittent prompt-sequence failures from the uncommitted instrument-preset
  wizard work on some runs, unrelated to the mixer changes.

### Opt-in mixer variant toggle wizard (ADR-0102, 2026-12-31)

- Added `scripts/mixer-variant-wizard.mjs` and `docs/MIXER_VARIANT_MANUAL.md`
  as an opt-in human walk of `:StrdlMixer <preset> toggle`, tuned-value carry,
  evaluation after every edit, edge cases and stress. The frozen catalog has
  three escalating tiers (T1 baseline, T2 edge cases, STRESS churn) and
  thirteen cases; `scripts/menu.mjs` exposes `make mixer-variant-wizard` with
  a hidden alias, never in `check`, `verify` or CI.
- `tests/helper/mixer-variant-wizard.test.mjs` gates unique escalating ids,
  fixture rendering, needle coverage, `--only` / `--tier` / `--resume`,
  versioned JSONL verdicts, deterministic `--list` / `--help` and a loud TTY
  guard for `--run`; `tests/helper/menu.test.mjs` checks catalog/alias agreement
  and local script existence.

### Wizard prompt UX, preset picks and named sections (2026-12-31)

- The default wizard no longer runs `messages clear` plus a blank `echo` before
  each prompt. Those commands were left over from the `vim.fn.inputlist`
  prompts and triggered Neovim's "Press ENTER or type command to continue"
  prompt under `cmdheight = 0`; the built-in fuzzy float picker needs no
  command-area cleanup. Regression in `tests/unit/scaffold_spec.lua` asserts
  the default flow emits no message commands and opens the float directly.
- `create` mode now asks for an instrument-preset count (1-5) and that many
  repeatable preset picks, with `Done` to stop early. Chosen presets supply
  lead voices for successive sections (cycling) and merge layer voices in
  order. `custom` mode additionally asks for a section count (1-8) and one
  name per section; blank input keeps the positional preset name, repeats get
  an id starting at 1, and duplicate or reserved names re-prompt.
- Generator options gained bounded `sections`; motifs, voices, gains and
  arrangement arcs map to built-in slots by section position, and
  `M.validate` derives section names from the `arrange` block.
- Verification: `NO_COLOR=1 nvim --headless --clean -u tests/minimal_init.lua
  -c 'lua dofile("tests/unit/scaffold_spec.lua")' -c 'qa!'` passed 30/31
  checks (the remaining check depends on concurrent mixer fixture work);
  pty reproduction with the operator's real Neovim config showed the float
  opening directly without the hit-enter prompt.
- Added the opt-in `scripts/scaffold-setup-wizard.mjs` and
  `docs/SCAFFOLD_SETUP_MANUAL.md` (`make scaffold-setup-wizard`) with 11
  escalating cases across T1 (direct float entry, single and multiple presets),
  T2 (early Done, blank-name repeat ids, name validation, custom per-section
  voices, cancellation) and STRESS (eight sections, five presets with eight
  sections, repeated runs and undo). `scripts/menu.mjs` exposes the catalog
  entry and `tests/helper/scaffold-setup-wizard.test.mjs` gates case shape,
  escalation, rendered fixtures, selectors, JSONL verdicts and CLI guards.
- Phase 3 extended `How many sections?` and per-section names to bundled
  starting styles (previously custom-only). Both styles now share
  `append_section_steps`; bundled motifs, layers and tempo remain style-driven
  while section names map to built-in slots by position. Added
  `SS012-bundled-named-sections` to `scripts/scaffold-setup-wizard.mjs` (12
  cases) and a bundled named-section regression in
  `tests/unit/scaffold_spec.lua`; 32/32 scaffold specs pass.
