# Changelog

All notable changes to `strdl.nvim` are recorded here. `v1.8.0` was the last
published release (2026-12-26, `0844381`); `v1.10.0` is prepared on `main`.

## [Unreleased]

No entries; all current work is grouped under the prepared `v1.10.0` candidate.

## [1.10.0] - 2026-12-31

Candidate prepared on `main`; annotated tag and publication pending operator
authorization. The local `v1.9.0` tag at `a9b8b96` is unpublished and is
superseded by this single minor release by operator decision on 2026-12-31.

### Changed

- Offline reference data now derives upstream prose and mini-notation operator
  records from `strudel-atlas` canonical exports
  (`generated/live-docs-normalized.json` and `generated/dataset.json`) under
  ADR-0086, removing the second HTML
  normalizer, vendored live-docs reader, copied LSP fact entries and duplicated
  mini-notation rows from `scripts/build-reference.mjs`. Editor-owned visual
  widget, send-surface and runtime facts remain in `strdl.nvim`; no MCP binary
  or network access is required at runtime.
- MCP `initialize` now offers protocol `2026-07-28`, the latest version
  negotiated by `strudel-mcp`, replacing the older `2025-11-25` client pin.
- R-144 closed: kept the broad `unknown-global` / `unknown-pattern-method`
  hint defaults by operator decision, with user manual and config comments
  reconciled against server ADR-188/200/201/202.
- R-145 closed: documented that pull diagnostics and semantic-token range/delta
  are published additively by server `1.9.4` but are not requested or depended
  on by this plugin.

### Fixed

- Audit remediation across the muted runtime, MCP client, context writer and
  mini spans: UTF-8 byte-length token comparison and backoff, rate budget
  before validation and malformed frames, late Chromium launch teardown,
  evaluation-only vendor allowlist, exclusive `0600` context temp files,
  retryable MCP startup recovery, multi-row mini-span containment,
  `ts.root()`/parser guards, reference generator dedupe, and opt-in harness
  cleanup.
 now derives mini-notation spans from the
  pinned `tree-sitter-strudel@3.0.2` CST (`string` and `template_string` nodes
  with a `mini_pattern` field) instead of a second line-based quote scanner.
  Single-quoted JavaScript strings and comment text no longer produce false
  mini spans, untagged template literals are recognized, and reported columns
  start at the inner mini text rather than the opening quote. The bracket
  matcher keeps its separate comment/quote masking pass.

### Security

- A1 implementation security audit fixes (ADR-0083): `revoke` now sends the
  token-authenticated control message before clearing the `0600` grant file
  and waits for the listener's ack; the listener tracks browser-level blocked
  egress and reports `network_samples_blocked`/`truncated` instead of silent
  success; generation and absolute expiry are rechecked before response
  commit; grant reads use `O_NOFOLLOW|O_CLOEXEC` + `fstat` uid/mode/size;
  process-group kill/reap with exponential respawn backoff; strict request
  key allowlists, invalid-token backoff, pre-concat size cap and strict
  loopback port grammar; explicit error propagation on grant clearing.

### Added

- Opt-in `make mcp-runtime-manual` wizard with 5 escalating cases
  (`docs/MCP_RUNTIME_MANUAL.md`), `scripts/mcp-runtime-query.mjs` and
  `tests/integration/mcp_runtime_probe.lua`; 5/5 human verdicts recorded on
  2026-12-28 (R001–R005: baseline, default-off, muted evaluation, explicit
  failures, revocation stress).
- Opt-in muted runtime evaluation grant (A1 / ADR-0083):
  `:StrdlGrantMcpEval` / `:StrdlRevokeMcpEval` with default-off
  `editor.mcp.runtime_eval`, dedicated muted Chromium listener over raw TCP
  NDJSON on `127.0.0.1:<port>`, `0600` grant in `0700` dir with ≤ 60 s absolute
  TTL and 256-bit token. Never shares the operator's REPL page or audio
  consent.

- Opt-in live editor context writer (ADR-0082): `editor.mcp.context`
  (default off) publishes an allow-listed, `0600` atomic snapshot of the
  active Strudel buffer (`uri`, `version`, UTF-16 cursor/selection, bounded
  excerpt, ≤ 50 diagnostics, timestamp) on throttled edits/cursor/diagnostic
  events with a 15-second heartbeat. Point `STRUDEL_MCP_CONTEXT_FILE` at the
  same path to feed `strudel://session/{buffer,selection,diagnostics}` in
  `strudel-mcp`; cleanup removes the snapshot on disable and `VimLeavePre`.
- Opt-in MCP guide-doc reading (R-137 Phase 3): `lua/strdl/mcp.lua` supports
  `resources/list`, `resources/read` and `doc()` with bounded JSON and explicit
  error codes; `strdl.mcp_doc` and `:StrdlMcpDoc <id|uri>` render full Strudel
  guide prose, sources and attribution in a read-only, number-free float,
  keeping LSP `K` hover authoritative and the offline default unchanged.
  Operator `make mcp-manual` passed 11/11 (M001–M011), including the dedicated
  `M011-mcp-doc` guide-prose case; R-137 completed 2026-12-26.

### Changed

- Upgraded the Tree-sitter parser pin from `tree-sitter-strudel@2.2.1` to
  `3.0.2` (ADR-0084): `parser.pin` validation rejects anything other than
  `3.0.2`, `highlights.scm` captures the twelve new operator tokens, and
  `lua/strdl/eval.lua` narrows `known_parser_gap` to remaining regex and
  mini-notation internals. The `3.0.2` CST adds an
  `assignment_expression.operator` field and widens binary operators.
  Opt-in `make parser-install` / ABI verification against the published `3.0.2`
  package follows its npm release.
- Raised the LSP pin from `strudel-lsp-server@1.8.0` to `1.9.4` (ADR-0085):
  `lsp.pin` validation and `strdl.lsp.M.PIN` now require `1.9.4`. Server `1.9.4`
  bundles `tree-sitter-strudel@3.0.2` and `strudel-formatter@0.3.1`, closing
  the former `%`, `??`, `&&`, `||`, `?.` and non-ASCII identifier parser gaps.
  Removed the server-1.8.0 exact-token `publishDiagnostics` compatibility filter
  (`GAP_OPERATORS`, `is_grammar_gap_snippet`), leaving `filter_diagnostics` as
  an identity pass-through so genuine `syntax-error` diagnostics are no longer
  suppressed; curated R-117 severity defaults for catalog noise remain. Current
  pins, help, troubleshooting and docs were updated while preserving historical
  ADRs and archived records.

### Fixed

- The live context probe used by `make mcp-context-manual` reset the cursor to
  `(0, 2)` on every `:luafile` run, so C005 could never observe a moved cursor.
  The probe now preserves an existing cursor position, reports the actual
  `cursor_line`/`cursor_utf16` from the written snapshot, and the writer's
  default clock uses `vim.uv.gettimeofday()` for millisecond `captured_at_ms`
  freshness.
- The opt-in `make mcp-context-manual` and `make mcp-runtime-manual` wizards
  stopped after the first recorded verdict: `run_case()` returned `false` on
  `p`/`f`/`s`/`n`, which `main()` read as "quit", and each case created a new
  readline interface that dropped buffered input. Both now return false only
  on `q` and share one stdin line iterator across cases; regression specs
  assert every case is recorded and `q` stops early.
- `killBrowser` in `runtime-helper/mcp_runtime.mjs` no longer treats `EPERM`
  from `process.kill(-pgid, 0)` as a gone process group: macOS returns EPERM
  for an orphaned group while members are still terminating. Teardown now
  waits until every group and root-process probe returns `ESRCH`, fixing the
  macOS `killBrowser reaps group members that ignore SIGTERM` gate failure.
- The `mcp-runtime-manual` baseline case (R001) ran
  `node tests/helper/run.mjs mcp-runtime`, but `run.mjs` ignores positional
  arguments and selected suites only from `STRDL_HELPER_TESTS`, so the command
  executed every helper suite. In a colour terminal the launch then failed on
  colour-fragile suites (for example the `menu` suite's `render_menu` output
  assertions). The command now sets
  `STRDL_HELPER_TESTS=mcp-runtime,mcp-runtime-manual` and `NO_COLOR=1`,
  matching the `label-eval-manual` pattern, with a regression spec asserting
  the scoped, colour-free contract. `--resume` now recognizes the wizard's
  single-letter `p` verdict (previously only `pass`), so passed cases are
  actually skipped. Generated `mcp-runtime-manual` case buffers now comment
  all instruction and command lines with `//` (previously `#` or bare text),
  so the Strudel LSP reports no syntax errors on the fixture buffer.
  `scripts/mcp-runtime-query.mjs` now unwraps `structuredContent` (or a JSON
  text block) so `evaluated`, `audible`, `events` and structured error codes
  appear at top level instead of inside the raw MCP `tools/call` envelope, and
  now defaults to the wizard's literal `127.0.0.1:43995` endpoint when unset;
  the R003 step text now names the real `STRUDEL_MCP_RUNTIME_ENDPOINT` variable.
- Independent security re-review fixes (ADR-0083): `evaluateMuted` checks
  `mirror.evaluate` success and returns `sandbox_failure` on evaluation errors
  instead of `evaluated: true` with stale events, while blocked network
  sample-map loads report `network_samples_blocked: true` with
  `truncated: true`; the muted listener's NDJSON framing and request counters
  are now per-connection and serialized, closing a `maxRequestsPerConnection`
  bypass. Non-blocking review follow-ups F-4–F-11 fixed: per-connection
  invalid-token backoff; platform-specific `O_CLOEXEC` and macOS fd/uid checks;
  portable process-group detection and unconditional `SIGKILL` escalation;
  no spurious revoke warning on TTL expiry; revoke ack flushed before shutdown;
  `:checkhealth strdl` reports the muted endpoint and status without the token;
  monotonic listener expiry, grant unlink and parent-death watchdog; cumulative
  blocked-egress counter with delta attribution. Hardened `MUTED_CSP` with
  explicit `object-src`/`base-uri`/`frame-src` `'none'` directives and
  replaced the machine-specific default `strudel-mcp` path in
  `scripts/mcp-runtime-query.mjs` with a portable sibling-checkout default
  and `STRDL_MCP_CONTEXT_SERVER` override. Applied the same `--resume` (`p`
  verdict), commented case-buffer and snapshot-path command substitution fixes
  to `scripts/mcp-context-manual.mjs`. `scripts/mcp-context-query.mjs` now
  unwraps `resources/read` content blocks (including ones without `type`) so
  `pattern_excerpt` and `resource` appear at top level, and uses a portable
  sibling-checkout default binary path; the C003 step now expects
  `resource=strudel://session/buffer` instead of the nonexistent
  `source=editor-context`.

### Added

- `:StrdlNew` / `strdl.new_buffer()` opens a fresh unnamed, listed buffer with
  `filetype=strudel` and sets a window-local `:lcd` to the Strudel Vault so
  `:w <name>.strdl` saves there by default. The path comes from
  `workspace.vault_dir`, `STRUDEL_VAULT_PATH`, or
  `~/C0D3/STRUDEL/strudel.vault`; `:StrdlScaffold`, `:StrdlScaffoldWizard` and
  `:StrdlMixer` work before choosing a file name.
- R-147 / ADR-0094/0095: opt-in global mixer presets over pinned numeric
  Strudel buses, with `:StrdlMixer [preset|off|toggle] [static|sliders]`,
  `<leader>sP`, `:StrdlMixerBus [effect]` (fuzzy picker or explicit vetted
  effect chain), bounded `.strdl/mixer.json` extension presets, live send/dry
  sliders, effect-name virtual text on send stems, toggle memory and a 10-case
  opt-in `make mixer-wizard`.
- ADR-0096: theme-linked `StrdlSlider<Effect>` highlight groups give each
  vetted mixer bus chain and its send-stem sliders a distinct colour, with
  dry stems and non-mixer sliders keeping the default `StrdlSlider`.
- ADR-0088–0093: anchored arrange section HUD, formatted effect-chain preview,
  named shared-line slider bars, dot-aligned slider drag, commented effect tag
  highlighting and cursor-based effect target resolution.

### Fixed

- ADR-0100: the editor and hidden-page slider caps rose from 32 to 128, so
  sixteen-bus default-slider mixers keep every send and bus chain slider live
  (regression coverage above 32 sliders).
- `make dev-nvim` now preloads every `strdl.*` module from the checkout into
  `package.preload`, so plugin-manager Lua loaders cannot mix an installed
  older `strdl.slider` with the checkout's mixer (`:StrdlMixer ... sliders`).
- Neovim 0.11 compatibility: the section HUD no longer passes the open-only
  `noautocmd` key to `nvim_win_set_config`, which rejected it and left the HUD
  anchored to the pre-sidebar edge; layout failures now emit a warning instead
  of being swallowed.
- macOS test portability: the vault cwd spec compares resolved paths so a
  symlinked `/var/folders` temp directory matches `:lcd`'s real path.

### Changed

- ADR-0099: `:StrdlMixer`, `strdl.mixer()`, `strdl.apply_effect()` and
  generated `:StrdlScaffold` templates now render live `slider(...)` controls
  by default; pass `static` explicitly for fixed numeric values.
- R-148: tuned mixer stem and bus slider values now carry across direct
  `static`/`sliders` variant switches in the current buffer, as well as
  `off`/`toggle` and no-argument refresh. Static gains stay within the vetted
  slider bounds (`strdl.effects.valid_suffix` accepts only bounded numeric
  tunes of catalogue chains). The 12-case `make mixer-wizard` catalog now has
  12/12 recorded human passes (2026-12-31).
- ADR-0098: the global mixer bus cap is now 16 (up from 4), with send and
  block/template bounds widened to 128 sends, 192 lines and 32 KiB so
  sixteen-bus presets and added buses validate cleanly.
- Long slider lines now place unnamed bars on one aligned virtual row below
  their definition, aligned to each parent effect method name, with mouse hit
  testing restricted to the rendered virtual row via `v:virtnum`.
- Mixer `s("bus").n(...)` chain lines append their effect name after the last
  slider widget, on the EOL row when it fits and otherwise at the end of the
  extra virtual row.
- Generated mixer tracks declare `const <name>Mix = stack(...)` strips wired
  into `arrange` so only the arranged section plays; unsent instruments get
  dry-only strips.
- `:StrdlScaffold` / `:StrdlScaffoldWizard` now embed the built-in `studio`
  mixer (shared `dub` delay and `space` hall buses with dry-compensated
  `<section>Mix` strips for the four section tracks) and route `arrange`
  through those strips. `mixer = 'off'` opts out of generation;
  `:StrdlMixer off` restores bare arrange section names.

## [1.8.0] - 2026-12-26

### Performance

- Multi-painter full-window compositing reuses bounded `960×540` layer canvases
  per painter, cutting 3-painter composite paint median from 3.1–3.2 ms to
  1.7–1.8 ms and p95 from 3.4–3.6 ms to 2.0–2.2 ms (R-136, ADR-0077).

### Added

- Opt-in `runtime.network.websocket = true` bridges upstream `websocket(addr)`
  as a bounded JSON signal source (arbitrary `ws:`/`wss:` hosts, 8-connection /
  64 KiB / 5-reconnect caps, teardown on stop/hush/re-evaluation, structured
  `websocket_event` logs). Default remains off with a fail-loud ADR-0076
  policy error; `websocket` added to offline reference data (R-135, ADR-0076).
- Upstream init-hook parity (ADR-0072, R-130): opt-in
  `runtime.engine.feed_strudel = true`, user-supplied loopback soundfont
  directory (`runtime.engine.soundfonts = { enable = true, dir = ... }`, no
  vendored assets or CDN fetch), and explicit per-session
  `:StrdlEnableAudioCapture` / `strdl.audio_devices()` bridging
  `web.getAudioDevices()` with `audio_capture_consent_required` enforcement.
- Editor-side live slider controls (ADR-0070): `slider(v, min, max, step)`
  calls render inline virtual-text bars via extmarks without mutating buffer
  text, and `<Left>`/`<Right>` (or `<C-Left>`/`<C-Right>`) push updates through
  an additive `slider.set` `strdl/1` control so a running set responds at query
  time without re-evaluation. `:StrdlSlider` toggles the controls;
  `visual.slider.enable = false` disables them.
- Option-key completion (`lsp.completion.widget_options`, default true) for
  any method with documented object parameters (visual widgets, Hydra's
  `initHydra`, `lfo`, `env`, `print`), with comma-triggered remaining keys, a
  seven-entry cap and a single documentation float on `(`.
- Full-window background readability (ADR-0080): opt-in `visual.background`
  adds a translucent dark scrim and a restored high-contrast `winhighlight`
  profile above full-window visuals.
- Eight provenance-annotated Hydra starter snippets (`snippets/23`–`30`) with
  upstream API sources and AGPL-3.0 attribution.

### Changed

- Raised the LSP pin to `strudel-lsp-server@1.8.0` (ADR-0081), an additive
  MINOR with unchanged capability matrix, settings keys and diagnostic codes;
  offline reference data keeps its `1.7.0` generation provenance.
- Slider controls now refresh on text changes, resolve shared-line sliders by
  nearest cursor column, and support opt-in `visual.slider.mouse = true` mouse
  dragging without buffer edits or weaker `slider.set` validation (R-134,
  ADR-0075).
- Upstream `print()` and `_print()` now route to bounded `:StrdlLogs` entries
  with `strdl_print` log code; `print` is included in the offline reference
  dataset. `markcss` remains excluded (R-132, ADR-0074).
- `_spectrum` now renders the pinned upstream scrolling waterfall (`speed`,
  `min`/`max`, `color`) with persistent canvas history, and full-window
  `fscope` honors `smear`; remaining option no-ops are documented exactly
  (R-131, ADR-0073).
- Sidebar Settings is compact and deduplicated: redundant browser-editor
  placeholders and mirrored editable keys are gone, Editable Settings values
  align in one column, and every sidebar hover/detail float clears the custom
  relative-number `statuscolumn`. Section headers and document titles now link
  to `Statement` instead of `Title`/`Directory`, keeping them distinct from
  `Identifier`-linked setting and console keys in themes that share colours.
- Fixed a save-eval Lua callback error when evaluation failed: the warning
  helper shadowed the `strdl.notify` module, so `notify.warn` indexed a
  function. Eval warnings now use a distinct local helper.

### Security

- Hidden Chromium launch policy (ADR-0071, R-126): `setup()` and the helper
  reject `--remote-debugging-*` / isolation-weakening flags, non-loopback `url`
  values, and nonzero inert `runtime.engine.cdp_port` before any browser launch.

### Fixed

- Voiced chord symbols now anchor source-highlight extmarks to their own chord
  tokens rather than chained synth or colour arguments; active chord wizard
  cases use `C7` because pinned `@strudel/web@1.4.0` does not voice `Cmaj7`.
  Operator walks passed 11/11 (`make chord-audio-parity`) and 30/30
  (`make extmarks-wizard`).
- Full-window backgrounds use the window's screen origin instead of the first
  text cell after the gutter, so visuals and scrim stay inside the code window.
- Silent-error remediation: user commands, keymaps, save/auto eval, protocol
  callbacks, option-schema/preview/decoration/slider/sidebar failures, and
  hidden-page/helper startup, visual, MIDI, OSC and status failures now emit
  titled non-modal notices, rate-limited `StrdlLog` warnings, or protocol
  errors; benign cleanup and null-available probes remain best-effort.
- Pre-release audit fixes: `:StrdlEnableAudioCapture` now sends the boolean
  `grant` required by the helper; `audio_device_name` is withheld until capture
  consent so playback consent cannot trigger upstream `getUserMedia`;
  WebSocket teardown no longer schedules reconnects and normalizes addresses
  before reuse checks; soundfonts are served same-origin under `/soundfonts/`
  with pre-read size checks; `print()` emissions are capped; loopback URL
  validation matches the helper policy; and typing `method(` suppresses late
  duplicate completion documentation beside signature help.

## [1.7.0] - 2026-12-23

### Added

- One-step setup: `:StrdlBootstrap` now installs any missing pinned LSP,
  parser, and hidden-runtime helper dependencies behind one confirmation,
  skipping helper deps with a warning when the plugin directory is read-only.
  `:StrdlInstallRuntime` remains the helper-only subset (ADR-0023/0056
  amendments); `:checkhealth strdl` prints one consolidated setup hint.
- Sidebar auto-open on Strudel filetypes via `reference.sidebar.auto_open =
  true` (default): opening a `.strudel` / `.strdl` file opens the right-hand
  sidebar without taking focus. Set `auto_open = false` to keep `:StrdlSidebar`
  on demand without auto-opening (ADR-0069).
- Full-window `vim.ui.img` background presentation for the nine underscoreless
  Strudel REPL draw methods (`pianoroll`, `punchcard`, `wordfall`, `spiral`,
  `pitchwheel`, `scope`/`tscope`, `fscope`, `spectrum`, `animate`) and global
  `pianoroll(...)` / `pitchwheel(...)` (ADR-0068), alongside the existing Hydra
  background. Underscore-prefixed calls stay inline. Includes the opt-in
  `make full-window-wizard` and `make real-full-window` checks; Hydra background
  verified in `make real-engine-hydra`.
- Local preview of exported PNG and WAV files via `:StrdlPreview [path]` /
  `strdl.preview(path)`: PNG uses `vim.ui.img` only (no text fallback), WAV
  plays through the hidden runtime under per-session audio consent, and both
  paths are confined to `runtime.io.export.dir` (R-120).
- Built-in completion-on-typing without a third-party plugin:
  `lsp.completion.identifier_trigger = true` (default) triggers Neovim's LSP
  omnifunc on bare identifier prefixes of two or more characters outside
  strings and comments, with throttling, `LspDetach` cleanup, health guidance
  and a session-settable opt-out (R-116). Added the opt-in
  `make completion-wizard` (`docs/COMPLETION_MANUAL.md`) for human insert-mode
  verification.

### Changed

- Restored R-126–R-132 to `docs/ROADMAP.md` after accidental removal by the
  R-125 archive cleanup; reconciled ADR-0026 network wording with ADR-0031 and
  ADR-0008 transport wording with the pipe-based implementation.
- Consolidated the documentation surface: 17 historical plans and studies moved
  from `docs/` to `docs/archive/plans/` with all links updated; `docs/README.md`
  now indexes current docs, contracts, opt-in manuals and historical archives
  (R-125).
- Refreshed the offline reference prose to the current `strudel.cc` live REPL
  docs (624 entries, Strudel 1.3/1.4 era) and added 13 provenance-tagged
  1.3/1.4 API facts from `strudel-lsp-server@1.7.0`, keeping the 16 curated
  mini-notation operator entries. `reference.lookup` now prefers exact spelling
  over case-insensitive collisions (for example `H` over `h`). Updated
  [ADR-0039](docs/adr/0039-offline-strudel-reference-data.md) and
  `vendor/@strudel/reference/PROVENANCE.md`.
- `_animate` frames now change over time: the hidden page drives upstream
  `Pattern.animate` from `@strudel/draw@1.3.0` with a monotonic millisecond
  clock and maps note haps to bars via its callback (ADR-0038 amendment).
  `make real-animate-lifecycle` now asserts 3 frames with 3 distinct hashes
  plus cleanup on stop/quit (R-91 closed, see
  [`archive/ROADMAP-2026-12-22.md`](docs/archive/ROADMAP-2026-12-22.md)).
- Confirmed the external audio/MIDI/OSC input limitation at the pinned Strudel
  packages (R-121): upstream `audioin()` and `midin` /`midikeys` rely on fixed
  `getUserMedia` /`requestMIDIAccess` calls with no consent/device/cleanup
  boundary here, so input remains unsupported without a new ADR.
- Confirmed `vim.ui.img` as the permanent sole visual backend (R-119): no
  ASCII/text fallback or alternate graphics protocol; upfront requirements in
  README, Vim help and the user manual state the Neovim 0.13+ / Kitty boundary
  and that audio is unaffected.
- Health, dashboard and tutorial now agree on visual presentation: health names
  the opt-in Hydra background (ADR-0060) instead of claiming no visual windows,
  and both `:Strdl` and `:StrdlTutorial` open with a compact first-set checklist
  covering provisioning, health, consent and visual prerequisites (R-118).
- Network sample-map transparency and offline switch (R-124): the hidden page
  emits one non-modal `sample_maps_network` log entry before registering the
  seven GitHub maps, and `runtime.network.sample_maps = false` (startup-only)
  skips registration and hides network map entries in the picker/sidebar.
- Reduced scale-dependent editor latency (R-123): byte-slice comment/string
  masking and `changedtick` caching in widget detection (~6x faster whole-buffer
  text detection), a line-text index in `source_map.note_eval`, lazy buffer
  reads for `fragment_context = 'none'`, and a short TTL cache on sidebar git
  status refreshed immediately on trusted saves.
- Curated LSP diagnostic defaults downgrade `unknown-global` and
  `unknown-pattern-method` (strudel-lsp-server@1.7.0 catalog noise) to hints,
  and a client-scoped `publishDiagnostics` filter drops exact known
  `tree-sitter-strdl@2.2.1` grammar-gap `syntax-error` tokens while keeping
  real syntax errors and mini-notation diagnostics (R-117).
- Helper `evaluate` now requires an explicit boolean `meta.autostart` and the
  hidden page defaults to `false`, so an omitted flag cannot bypass per-session
  audio consent. WAV export resumes audio only with an explicit grant.
- `visual.snapshot` now reuses `export.png` 's enable gate and symlink-aware
  path confinement; dangling symlinks are resolved before containment checks.
- Inline PNG frames are written to exclusive, unpredictable `0600` temp files,
  validated for PNG signature, and unlinked on replacement and teardown.
- OSC hosts are validated as bare hostnames or IP literals in Lua and Node so
  URL syntax (`@`, `/`, `?`, `#`, embedded ports) cannot redirect the peer.

### Security

- Bounded helper stdio and log lines (8 MiB stdin/stdout buffers, 8192-char log
  messages), redacted `runtime.last_error.message` in exported health JSON, and
  pinned `playwright-core@1.65.1` exactly in `runtime-helper/package.json` and
  its lockfile root (R-127–R-129).
- Hidden Chromium holds one `AudioContext` in `suspended` state until explicit
  per-session consent resumes it; the helper independently gates audible
  autostart and audio preview. Operator-only Chromium `launch_args` / `url`
  escape-hatch risks are documented in `USER_MANUAL.md` §11 (R-126).

### Fixed

- Real audio playback after `:StrdlGo` / `:StrdlEnableAudio`: the hidden page
  holds one explicit `AudioContext` in `suspended` state so upstream
  `@strudel/web@1.4.0` `webaudioRepl` cannot close its shared context before
  consent. Only the helper's consent control resumes it (FW003 regression).
- `punchcard()` / `wordfall()` full-window and inline frames now query haps in
  a continuous sliding window with one extra lookbehind cycle and keep
  partial left-edge haps until their end leaves the canvas, so notes scroll in
  one by one and slide off instead of popping out as whole cycles or whole
  notes (FW004 regression).
- Full-window `scope()` / `tscope()` / `fscope()` / `spectrum()` now keep an
  `.analyze(1)` attachment in the evaluated pattern after their own calls are
  stripped for offscreen painting, so live Web Audio samples reach the painter
  instead of a flat baseline (FW008 regression). Scope geometry now spans the
  full canvas width after trigger alignment, removing a flickering empty gap
  at the right edge.
- Global `pianoroll(expr)` / `pitchwheel(expr)` full-window calls strip both
  wrapper parentheses instead of leaving a dangling `)` that broke evaluation
  (FW012 regression).
- Full-window background frames are cleared on stop, pause, hush, panic and
  method switches, so a stopped pattern or a new method never leaves a stale
  previous-method frame behind (FW015/FW016/FW018 regressions). The
  `FW014-hydra-background` wizard case now calls `initHydra` before `osc()`.
- `:StrdlVisual hydra background` now renders with default configuration:
  helper Hydra capture bounds upstream 1280×720 canvases to 960×540 so they
  pass the 1024px `visual_image` limit without an explicit `configure_visual`
  call (FW014 regression).
- Appending multiple full-window visual methods now composites them onto one
  `composite:background` frame instead of emitting competing per-method
  background placements that cleared each other and flickered. Hydra and
  `animate` backgrounds and any full-window draw method now coexist on ordered
  negative-z layers (`-10` base, `-9` overlay) instead of clearing each other.
- Real local WAV export no longer fails with `InvalidStateError: Cannot close a
  closed AudioContext`: the hidden page resets the vendored audio context via
  `web.setDefaultAudioContext()` before offline rendering, so first and repeat
  exports in one session produce valid RIFF/WAVE files (R-133).
- `:checkhealth strdl` no longer throws when config validation fails (missing
  `lsp`/`runtime` sections); selecting a Hydra visual source while visuals are
  disabled now emits one non-modal notice naming `:StrdlVisual on`.

### Removed

- Retired the unwired `lua/strdl/sync.lua` coordinator/follower shared-clock
  prototype and `tests/unit/sync_spec.lua` after confirming multi-session
  shared-clock / phase-locked playback as a non-goal (R-122; ADR-0037 is now a
  design record only). Named sessions and opt-in `session.persist` remain.
- Removed the opt-in `make animate-parity` wizard, its spec, manual and
  fixtures by operator decision: `_animate` is a plugin-only marker with no
  upstream `@strudel/repl` method to compare against. The deterministic
  option/lifecycle specs and `make real-animate-lifecycle` remain.

## [1.6.0] - 2026-12-22

> Minor release: colorscheme-linked UI highlights, catalog-driven opt-in menus,
> syntax/evaluation fixes, and refreshed Strudel/LSP/Tree-sitter pins.
> `config_version = 1` and protocol `strdl/1` remain unchanged.

### Added

- Catalog-driven opt-in menus: `make wizard` and `make real-check` with
  `scripts/menu.mjs`, `WIZARD=` / `CHECK=` direct launch, `ARGS` forwarding,
  and one-line aliases for documented Make targets.

### Changed

- Sidebar, float, picker and dashboard `Strdl*` UI highlights now link to
  standard Neovim highlight groups (`Title`, `Directory`, `Diagnostic*`,
  `PmenuSel`, `WinSeparator`, …) via `strdl.highlights` instead of hardcoding
  RGB colors, so the plugin follows the active colorscheme. Existing user and
  colorscheme overrides still win; canvas painter colors remain pattern data.
- Upgraded the LSP pin to `strudel-lsp-server@1.7.0` and the Tree-sitter parser
  pin to `tree-sitter-strudel@2.2.1`
  ([ADR-0067](docs/adr/0067-upgrade-lsp-and-parser-pins.md)).
  Both latest published versions align on ABI 15; the capability matrix, three
  forwarded settings keys, official queries, `config_version = 1` and protocol
  `strdl/1` are unchanged. `2.2.1` fixes negative-step Euclidean parsing
  (`c(3, -8)`) and the grammar license metadata; remaining grammar gaps are
  still tolerated by evaluation.
- Advanced the hidden runtime pins to `@strudel/web@1.4.0`,
  `@strudel/repl@1.4.0`, `@strudel/draw@1.3.0` and `@strudel/hydra@1.3.0`,
  reopening ADR-0063 in
  [ADR-0066](docs/adr/0066-refresh-strudel-runtime-pins.md).
  `hydra-synth@1.4.0`, `@strudel/reference@1.2.2`, LSP `1.7.0`,
  `config_version = 1` and protocol `strdl/1` are unchanged. Transitive
  `@strudel/core@1.3.0`, `@strudel/pattern@1.3.0` and `fraction.js@5.3.4`
  (MIT) are vendored locally; the hidden page bridges 1.4.0 widget methods
  onto the active Pattern class and protects the tagged `initHydra` wrapper.

### Fixed

- Source extmarks for patterns with a chained `.s("synth")` no longer land on
  the synth name. A primary `s("...")` mini-notation token wins over the chained
  argument, while sample-only haps still mark their sample.
- Buffers containing Strudel `$:` / `$name:` labels are passed to the REPL
  unchanged instead of being wrapped in `stack(...)`. The hidden page's
  composition helper now lives in a deterministic, tested module, so labelled
  patterns no longer fail with `Unexpected token`.
- The hidden page imports `@strudel/repl` before `@strudel/web` so web's
  evaluation globals are installed last. Labelled buffers no longer resolve
  against a second Strudel core whose Pattern class lacks `.p`, so they no
  longer fail with `s(...).p is not a function`.

- Real Tree-sitter `userdata` node handling in `eval.node_range` and the parse
  safety gate; node and `auto` eval scopes climb to enclosing statements using
  the correct parser 2.2.1 node kinds.
- Visual selection evaluation: 1-based mark rows, unset mark guard, linewise
  `MAXCOL`, adjacent-line range extraction and UTF-8 character boundaries.
- Fragment composition with multi-line imports/declarations, grammar-valid
  `--` comments and regex literals; known upstream parser gaps (`%`, `??`,
  `c!`, `c(3, -8)`, `?.`, Unicode identifiers) no longer cause false
  `parse_unsafe` refusals while broken JavaScript is still rejected.
- Logical-source, editor and widget scanners now skip `/* */` comments and
  backtick templates, keep method chains across comment lines, ignore
  commented/URL-embedded widget calls, and convert UTF-16 ↔ byte columns for
  LSP hover, diagnostics and source-map rows.
- Highlighted backtick template literal text, kept `import` /`export` in the
  widget-capture preamble, and added 16 curated mini-notation operator entries
  to the offline reference.

### Documentation

- Make first-time runtime provisioning explicit: run `:StrdlInstallRuntime`
  once before audio, `:StrdlGo` or visuals unless a package-manager build hook
  already installed the helper. Updated the README, User Manual, Vim help and
  command references.
- Add the opt-in `make label-eval-manual` wizard and
  [`LABEL_EVAL_MANUAL.md`](docs/LABEL_EVAL_MANUAL.md) for human verdicts on real
  labelled-pattern evaluation in Neovim.

### Verified

- `NO_COLOR=1 make verify`: 1004 checks passed with 0 failures across 64 specs
  on the final pins (LSP `1.7.0`, parser `2.2.1`, runtime `1.4.0` /`1.3.0`);
  documentation coverage, strict JS types, Markdown width, whitespace and
  structured health clean.
- Opt-in `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`,
  `STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh`,
  `make real-engine-smoke`, `make real-engine-controls`,
  `make real-engine-inline`, `make real-engine-hydra` and
  `make visual-engine-baseline` all passed; the shipped layered dub snippet
  and single `$:` pattern evaluated in real hidden Chromium with no eval error.

## [1.5.1] - 2026-12-21

> Patch release: LSP compatibility pin refresh. No stable-surface change;
> `config_version = 1` and protocol `strdl/1` remain unchanged.

### Changed

- Upgraded the LSP compatibility pin from `strudel-lsp-server@1.5.0` to `1.6.0`
  ([ADR-0065](docs/adr/0065-upgrade-lsp-pin-to-1.6.0.md)). Upstream `1.6.0` is
  an additive MINOR: capability matrix, configuration keys, diagnostic codes,
  stdio transport and platform floor are unchanged; its generated language
  facts move to the Strudel 1.3.0/1.4.0 family. Parser and helper pins, the
  offline reference, `config_version = 1` and protocol `strdl/1` are unchanged.
  No install or real-server verdict is claimed; evidence is in
  [`TEST_PLAN.md`](docs/TEST_PLAN.md).

## [1.5.0] - 2026-12-21

> Minor release: visual sources, offline discovery and the opt-in MCP client.
> Grouping is owned by `docs/VERSIONING.md`; readiness evidence is in
> `docs/RELEASE.md`. It is prepared on `dev` but not yet tagged or published.

### Added

- An opt-in Hydra `background` presentation that places a window-sized frame
  behind buffer text via a negative `vim.ui.img` z-index, with no window, text
  fallback, config key or protocol change (R-95, ADR-0060). Inline remains the
  default; `:StrdlVisual hydra background` and `strdl.set_visual_source()`
  select it. The Lua renderer also ignores frames older than the last rendered
  `seq`.
- An opt-in helper bridge that turns a real Hydra `visual_frame` into a bounded
  local-path `visual_image` event (R-108). It is off by default, adds no config
  key, config version, dependency or package boundary, and never sends pixel
  bytes over `strdl/1`. The Neovim Hydra source and command surface are part of
  R-95.
- An opt-in `make hydra-visual-manual` wizard with an escalating eight-case
  walk for the human-visible boundary: real capture, terminal backend, inline
  placement and refresh, stacking and cleanup, then live redraw. Its catalog
  is gated by deterministic structural specs; the procedure is in
  `docs/HYDRA_VISUAL_MANUAL.md`. All nine human-visible cases have operator
  verdicts in `docs/TEST_PLAN.md`.
- An opt-in `make visual-engine-baseline` check that records frame generation,
  page PNG encoding, local transport, Neovim image update and editor
  responsiveness in idle and active-editing scenarios. It never gates
  `make check`, `make verify` or CI.

- An opt-in, read-only client for the sibling `strudel-mcp` stdio server
  (`editor.mcp`, R-115, ADR-0064). `setup()` only records settings; the first
  `strdl.mcp.lookup()` / `strdl.mcp.inspect()` call lazily starts the configured
  binary, performs a JSON-RPC `initialize` handshake and calls `strudel_lookup`
  or `strudel_inspect` with bounded ids, timeouts and explicit error tables.
  Thin `:StrdlMcpLookup` / `:StrdlMcpInspect` commands show bounded summaries.
  No install, download, buffer write, evaluation, config-version or pin change;
  the offline reference stays the default.
- An opt-in `make mcp-manual` wizard with an escalating ten-case walk over a
  locally built `strudel-mcp` binary: baseline, real lookup, inspect, failure
  and lifecycle, then concurrent calls. Its catalog and terminal-free CLI are
  gated by deterministic specs; the procedure is in `docs/MCP_MANUAL.md`. All
  ten cases have operator passes in `docs/TEST_PLAN.md`.

### Verified

- `NO_COLOR=1 make verify` passed 959 checks across 63 specs at the release
  candidate; documentation coverage, JavaScript types, Markdown width and
  whitespace were clean. Required CI passed at pre-release commit `f7ca481` in
  run `50799367971`, and at the candidate commit `ee97643` in run `50800465710`
  (all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory skipped).
  No tag or publication is claimed yet.
- Operator MCP walk (2026-12-21): M001 passed, M002 failed with a note that the
  output differed from the expected line. Triage found the status probe depends
  on `STRDL_MCP_COMMAND`; the wizard now uses a placeholder for the inert case
  and records `no_command` as an environment skip. M002 has not been re-run and
  no real-binary verdict is claimed. Required CI at the fix commit `8970b1e`
  passed in run `50781245348` after the width gate failed at `3c19ef7`.
  A later run failed M003 with an uncaptured "file does not exist" error; the
  wizard now prints an absolute probe path and the client tolerates libuv timer
  objects. The captured error was a literal placeholder command path that was
  not executable; spawn failures are now converted to `mcp_unavailable` and the
  wizard preflights the path. An operator then confirmed M003–M005 with real
  hits and a parse tree; M006 failed because an unknown function name is
  syntactically valid, so the case now uses an unclosed call that produces a
  real `missing-syntax` diagnostic. The final operator walk recorded passes
  for all ten cases across two logs, with no failures or skips in the last run.
- Operator Hydra visual walk (2026-12-21): H001–H003 passed; H004–H008 were
  reported as failures because reserved rows appeared with no visible image.
  No skips were recorded. Investigation found the captured Hydra PNG was fully
  transparent: `vim.ui.img` had accepted it, but there were no pixels to draw.
  The hidden page now captures across animation frames and rejects transparent
  reads, the baseline evaluates `initHydra` before timing, and both opt-in
  checks assert visible pixels. A later operator walk passed H001–H006 and H008;
  H007 alone failed because the image did not follow a line inserted above it.
  A deterministic replay showed the anchoring path repositions correctly, and a
  focused rerun with a probe-driven insertion above the anchor passed H001 and
  H007, superseding that failure. Across the third and fourth walks a person has
  now passed all eight human-visible cases. A focused operator walk also passed
  H001 and the new H009 background case, giving a human verdict for the
  negative-z presentation. Evidence is in `docs/TEST_PLAN.md`.
- R-108: `make real-engine-hydra` bridged a visible 160x90 Hydra frame to a
  bounded local `visual_image`; `make visual-engine-baseline` recorded median
  generation 133.00 ms (8 fps cadence), page encoding 0.10 ms, transport 0.14 ms
  and Neovim image update 0.05/0.06 ms in idle/editing scenarios, with no missed
  timer ticks. `NO_COLOR=1 make verify` passed 918 checks across 61 specs;
  evidence is in `docs/TEST_PLAN.md`.
- R-95 closed: Hydra frames reach the Neovim inline path in the extended
  `make real-engine-hydra` check, PNG export forwards the gated `hydra` source,
  and `:checkhealth strdl` reports read-only Hydra/WebGL capability. Operator
  verdicts cover the inline and background presentations. Evidence is in
  `docs/TEST_PLAN.md`.
- R-109: offline reference gained provenance-tagged LSP runtime/Hydra facts,
  docs state that injected names have no `gd` target, and regeneration now
  preserves the pinned send-surface entries. `NO_COLOR=1 make verify` passed
  922 checks across 61 specs; evidence is in `docs/TEST_PLAN.md`.
- R-110: added an opt-in `mini` eval scope and read-only
  `strdl.eval.mini_range()` backed by the pinned Tree-sitter grammar; malformed
  or absent nodes are
  refused with `mini_invalid` / `mini_unavailable`. `NO_COLOR=1 make verify`
  passed 927 checks across 62 specs; evidence is in `docs/TEST_PLAN.md`.
- R-112: added read-only `strdl.transport_info()` / `strdl.transport()` and an
  additive `clock` field on the existing helper status response, with nil/null
  unavailable values and no playback or protocol change. `NO_COLOR=1 make
  verify` passed 932 checks across 62 specs; evidence is in `docs/TEST_PLAN.md`.
- R-113: completed the Strudel 1.4.0 pin study with registry evidence, an
  impact matrix and ADR-0063 deferring the refresh; no pin, vendored asset or
  lockfile changed. Evidence is in
  `docs/archive/plans/STRUDEL_1_4_0_PIN_STUDY.md`.

## [1.4.0] - 2026-12-21

### Added

- A documented, default-off DAW send path in `USER_MANUAL.md` section 10.2 and
  `RELEASE.md`, using the existing `audio_device_name` picker and
  `multi_channel_orbits` knob, plus the opt-in `make external-io-manual` tier
  T4 wizard covering local discovery, the session-only picker and the audible
  send case (R-96). No protocol version, dependency, network path or implicit
  device change.

### Verified

- R-96 operator walk: I006, I007 and I008 passed; `I004-osc-loopback` was an
  environment skip (no upstream compatibility). The first walk's I008 fail was
  diagnosed as a wizard-session artifact: the session-only device did not carry
  into the fresh Neovim case. An isolated I008 re-run with the device set before
  a reconnect passed. Evidence is in `docs/TEST_PLAN.md`.
- `NO_COLOR=1 make verify` passed 933 checks across 62 specs at the candidate
  commit `fa2bcda`; documentation, JavaScript types, Markdown width and
  whitespace gates were clean. Required CI passed in runs `50766143312` and
  `50766988816`. Released as `v1.4.0` at `870eb85` on 2026-12-21; the tag,
  pushes and publication were operator actions recorded in `docs/RELEASE.md`.

## [1.3.0] - 2026-12-19

### Added

- A sixth `export` tab in the tabbed sidebar (`:StrdlSidebar export`) shows
  the configured `runtime.io.export.dir` and the WAV/PNG/event gates as bounded
  local rows, plus actions delegating to the existing export API (R-94). No
  export happens on open or selection; disabled kinds are labelled unavailable
  and the active session gate remains authoritative.
- `strdl.export.wav` and `:StrdlExportWav` accept bounded `cps`, `begin`, `end`
  and `sample_rate` options (R-111). `:StrdlExportWav [path] [key=value ...]`
  parses them after the optional path; invalid values are refused before any
  control request and omitted knobs keep helper defaults.

### Fixed

- Source highlights no longer flicker after hush or on sparse event feeds
  (R-114). Empty batches clear cached events and stop the tick loop, a stranded
  playhead is rebased to the new event window, and the helper preserves the
  `playing` flag so post-hush batches clear instead of reapplying stale marks.

### Verified

- Real export/I/O evidence (R-79): WAV export, fake-peer gates and audible
  consent passed; OSC address controls evaluate without error; WebMIDI was an
  explicit environment skip because headless Chromium exposed no output port.
- The pinned send surface (R-99) was evaluated against the bundled
  `@strudel/web@1.3.0`: MIDI send controls and `oschost` /`oscport` are
  exported,
  `.osc()` is not, and its use fails with `osc is not a function`. The offline
  reference and user docs now label that distinction.

## [1.2.0] - 2026-12-18

### Added

- `:StrdlMetadata` / `<leader>sM` add or update the `// @strdl title|tags|
  description` header in the current Strudel buffer (R-102). The command is a
  thin wrapper over `strdl.metadata()`; values are bounded and single-line,
  prompts are prefilled from existing values, empty optional keys are omitted,
  a second invocation replaces the header in place, and cancelling changes
  nothing. The whole edit is one undo step, never evaluates, and the generated
  lines are accepted by the snippet parser. Regressions cover insert, update,
  cancellation, sanitization, undo, no evaluation, and the command/keymap
  surface. No config key, dependency or protocol change.
- `:StrdlScaffold` / `<leader>sC` insert a fixed intro/verse/chorus/outro
  template plus one `arrange` timeline at the cursor in one undo step (R-103).
  The command is a thin wrapper over `strdl.scaffold()`, never prompts,
  evaluates or starts a session, and refuses non-Strudel buffers with a
  non-modal warning. Cycle counts and pattern bodies are edited by hand.
  `make real-scaffold` evaluates the template in the hidden engine and
  `make scaffold-wizard` walks seven operator cases with a versioned JSONL
  handoff; controlled sessions use Space as `<leader>`. No config key,
  dependency or protocol change.

## [1.1.1] - 2026-12-18

### Fixed

- The hidden runtime now discovers a local Chromium or Chrome automatically
  when `runtime.engine.chromium` is false and `CHROMIUM_PATH` is unset, instead
  of requiring Playwright's bundled browser at its pinned revision. Discovery
  checks the standard macOS application locations and the PATH, and validates
  candidates with `--version`; the bundled browser remains the fallback when
  no system browser exists. An explicit path or `CHROMIUM_PATH` still wins.

## [1.1.0] - 2026-12-17

### Added

- `:StrdlInstallRuntime` / `strdl.install_runtime()` install the hidden-runtime
  helper npm dependencies from inside Neovim. A confirmation names the exact
  command and target; the install is opt-in, idempotent, and reports failures
  explicitly. It never runs from `setup()`, the runtime start path, evaluation,
  or the test gate. `:checkhealth strdl` now names the command when dependencies
  are missing. See ADR-0056 and
  `docs/archive/plans/STRDL_INSTALL_RUNTIME_PLAN.md`.

### Fixed

- `make types-check` no longer fails after a full runtime install: bare `events`
  and `string_decoder` resolve to their `@types/node` declarations instead of
  browserify shims in `node_modules`. No check was disabled.

## [1.0.1] - 2026-12-17

### Fixed

- A fresh install can now tell why the hidden runtime cannot start: a missing
  `playwright-core` names the install command, `:checkhealth strdl` reports
  missing helper dependencies before the first set, and the lazy and packer
  recipes install them on install and update. `:StrdlBootstrap` and `setup()`
  are unchanged; helper provisioning stays opt-in.

## Unreleased

> **Scope note:** these entries were accumulated during the v1.0.0 development
> cycle and are kept as history. Some describe work that was later superseded —
> notably `image.nvim`, native text renderers, managed visual windows, and a
> `<leader>sG` fallback. They describe the state at the time of the change, not
> current behavior; see the `[1.0.0]` section and `README.md` for what ships.

### Added

- The snippet picker now works out of the box: the plugin-shipped `snippets/`
  directory is discovered by default and can be hidden with
  `snippets.builtin = false`. It contains patterns adapted from the official
  Strudel docs, each carrying a `// Source:` provenance comment. Two entries
  demonstrate the official `samples('github:...')` and inline URL sample maps;
  they are tagged `network` and fetch only when the user explicitly evaluates
  them. Picking still never evaluates or fetches. Built-in ids are portable
  `snippet:builtin/<relative-path>` values, and shipped files need no external
  trust grant. Regressions cover default discovery, provenance, trust-free
  loading, the opt-out and config validation. See ADR-0051 and
  `snippets/README.md`.
- The snippet picker now also exposes every distinct example from the bundled
  offline Strudel reference as a virtual row with a stable
  `snippet:reference/<method>-<index>` id, method description, category/tags and
  prepared source lines. Reference rows need no file or trust grant, are hidden
  by `snippets.builtin = false`, and are searchable by code as well as metadata.
  Seven curated snippets were added from `docs/VISUAL_MATRIX.md` and
  `examples/visual-demo.strudel`. Regressions cover deduplication, ordering,
  code filters, trust-free loading and the opt-out. See ADR-0052.
- `:StrdlSamples [filter]` now browses all available sample sources: trusted
  local audio files, the seven runtime network sample maps (inserting
  `samples('<url>')`), sample-focused shipped snippets and sample-tagged offline
  reference examples. Virtual rows need no trust grant and come after local
  files; `strdl.samples('local:', opts)` and `strdl.samples_available(opts)`
  keep the files-only contract. Network map URLs live in one shared
  `strdl.sample_maps.NETWORK` table used by the sidebar and picker. Browsing
  never fetches or evaluates; evaluating a network map row may fetch audio.
  Regressions cover merging, ordering, filters, trust-free loading and the
  `all:` picker spec. See ADR-0053.
- An opt-in `make multi-call-wizard` walks 21 escalating cases where several
  inline graphics calls share one source line: chained and nested calls, mixed
  widget kinds, per-call options, stack and variable-backed calls,
  edit/scroll/toggle lifecycle, and stress. It keeps these dense cases out of
  the one-call-per-line `visual-matrix`, prints expected frame counts and
  per-call widget keys, and records human verdicts in a local JSONL log;
  `docs/MULTI_CALL_MANUAL.md` owns the procedure and
  `tests/helper/multi-call-wizard.test.mjs` gates the catalog without launching
  Neovim.
- An opt-in `make chord-audio-parity` walks 11 escalating cases that pair
  audible sound with source extmarks: the two chord-symbol cases reported by an
  operator plus their adjacent T3/T4 cases. Each case starts a set with
  `:StrdlEval`, asks for an audible verdict, then reuses the extmarks wizard's
  `:StrdlExtmarkProbe` to confirm mark placement.
  `docs/CHORD_AUDIO_PARITY_MANUAL.md` owns the procedure and
  `tests/helper/chord-audio-parity.test.mjs` gates the catalog without launching
  Neovim.
- An opt-in `make extmarks-wizard` walks the current-note source extmarks
  through 30 escalating cases: mini notation directly in calls (plain notes,
  chords, alternation, repeats, rests, subdivision, numeric, samples and chord
  symbols), chained-method location traps, the same forms inside variables,
  edit/scroll/toggle lifecycle, and stress. Each case declares the tokens a mark
  may cover and those it must never cover, and a generated `:StrdlExtmarkProbe`
  prints live extmarks as row, columns, token and highlight group.
  `docs/EXTMARKS_MANUAL.md` owns the procedure;
  `tests/helper/extmarks-wizard.test.mjs` gates the catalog without launching
  Neovim.
- An opt-in `make external-io-manual` wizard walks the external I/O boundary
  through escalating tiers: local WAV and fake-peer checks, audible consent, OSC
  loopback and a real WebMIDI device or environment skip. It records human
  verdicts in a local JSONL log; `docs/EXTERNAL_IO_MANUAL.md` owns the procedure
  and the deterministic catalog checks live in
  `tests/helper/external-io-manual.test.mjs`.
- Opt-in `make real-export-wav`, `make io-fake-peers` and
  `make real-audio-consent` checks cover real local WAV rendering, fake-peer
  OSC/MIDI/export gates, and an explicit session audio grant with a short
  audible set. None is part of the required gate. The consent check reports only
  that the set started; audible output remains an operator verdict. Results are
  recorded in `docs/TEST_PLAN.md`.
- Human-facing terminal output is now coloured: the opt-in interactive wizards
  (case headings, checks, warnings, prompts and summaries), the opt-in
  integration checks (SKIP/INFO/PASS/FAIL labels), the session launchers, the
  documentation check and the reference generator. Node scripts use
  `scripts/wizard-colors.mjs`; shell scripts use `scripts/terminal-colors.sh`.
  Colour is on when stdout is a TTY, `NO_COLOR` or `STRDL_NO_COLOR` disables
  it, and `FORCE_COLOR=1` enables it for captured output. The wizard palette is
  semantic: blue for structure, cyan for identifiers, yellow for checks,
  magenta for notes, and one colour per verdict key. Catalogs, generated
  buffers, generated Lua, paths captured by command substitution and JSONL
  verdicts stay plain.
- Hovering or pressing `K` on a Console row now opens a markdown float beside
  the sidebar explaining that status key, counter, log level or event schema,
  including the event's required and optional payload fields. Regressions cover
  the row-level detail and that other tabs keep their own hover content.
- The sidebar's `Add custom sample map` URL prompt now starts pre-filled with
  `https://` and puts the caret after both slashes, so typing a URL no longer
  inserts between them; `http://` and `github:` URLs are still accepted. A
  regression starts from normal mode and checks the pre-filled value and
  cursor column (it failed with the caret on the second slash).
- `:StrdlInfo` now renders in the read-only `strdl://info` scratch buffer with
  the Dashboard's title, key/value and status highlights instead of the
  quickfix list. `ui.logs` no longer redirects this report, and field
  highlighting now handles indented keys. The sidebar's "Info and health" row
  shows the same report in a guide float beside the sidebar; `S` on that row
  still opens the `strdl://info` scratch buffer in a vertical split.
- The sidebar's `S` key now opens the Dashboard, Info and health, and Tutorial
  scratch buffers in a vertical split from their resource rows, alongside the
  existing pattern-row behavior. `S` no longer resizes the sidebar to make
  room: the code windows share the remaining columns while the sidebar keeps
  its width. Regressions cover all three resource buffers and that the sidebar
  width stays fixed. Enter on the Dashboard, Info and health and Tutorial rows
  shows those reports in guide floats beside the sidebar instead; `S` still
  opens the scratch buffers. The tutorial now also teaches the one-command
  `:StrdlGo` first set and its `<leader>sg` mapping. The `<leader>sG` fallback
  mentioned in earlier development notes was never installed; `<leader>sg` is
  authoritative in Strudel buffers.
- The Reference tab's `## Reference` heading now follows the pinned separator
  directly, with no extra blank row above it.

- The offline reference now documents the seven inline visual widget methods
  (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_spectrum`, `_pitchwheel`
  and the plugin-only `_animate`) in a new Visual category. The sidebar
  Reference tab, `:StrdlReference` picker and opt-in editor reference hover
  resolve them offline, so Current no longer says `no offline reference entry`
  for those calls.
- The offline reference's Visual category now also includes the upstream `draw`
  methods `pianoroll`, `pitchwheel`, `spiral` and `wordfall`, generated from the
  already-vendored Strudel live REPL docs (R-93). They are documented as
  upstream
  REPL visuals; the `_` -prefixed calls remain the inline widgets strdl.nvim
  paints. Console-debugging `print` and CodeMirror-only widgets stay excluded;
  see the ADR-0039 amendment.

- The sidebar now shows relative line numbers by default
  (`reference.sidebar.relative_numbers = true`, session-only). Press `N`, toggle
  the `sidebar relative_numbers` Settings row, or call
  `strdl.sidebar.toggle_relative_numbers()` to turn them off and back on; the
  window options apply immediately and Reset Settings restores the default. The
  `?` key help lists `N`, and regressions cover the default, validation, the
  key, the API, the Settings row and Reset.
- The sidebar minimum width is now 36 columns so the five tab titles wrap into
  at most two rows without splitting a title and single-column reference
  entries, including with double-width icons, never wrap. `setup()`,
  `M.resize()`, mouse drags and `+` /`-` all clamp to that bound; config
  validation rejects narrower widths. Tab clicks, `<CR>`, hover and navigation
  work on either wrapped row.
- After clearing the sidebar filter with `/` and an unedited Enter, cancelling
  the next filter prompt with `<Esc>` or `<C-c>` now restores that last query
  instead of an empty filter. A failures-first regression covers apply, clear
  and both cancel paths.
- Every float the sidebar opens now carries readable, overridable highlights.
  The Inline visuals and Image backend setup guides colour their titles,
  numbered steps, commands, widget calls, dotted config keys and quoted
  literals; sample-map, synth and file-preview floats colour their key hints
  (`q`, `<Esc>`, `y`, `p/P`, `Enter`); the filter and value prompts use the
  float-title colour on their border; and the audio/choice picker colours its
  key legend. Regressions cover the guides, copy and preview floats, both
  prompts and the picker legend. Guide highlights now mark a whole
  `<leader>sE` shortcut sequence instead of colouring only `<leader>`, with a
  regression on the tutorial float.
- The opt-in `make sidebar-manual` checklist now exercises the Dashboard,
  Info and health and Tutorial report floats, their `S` scratch-buffer splits,
  the still-full-window Help reference, whole `<leader>` shortcut highlighting,
  the `sidebar relative_numbers` row and `N`, and a single pinned Current block;
  stale "two-line header" and arrow-reopen steps were corrected.

- Opening a pattern from the sidebar no longer raises E325 when a swap file
  exists: the edit retries with `:noswapfile` and shows a non-modal notice.

- The Reference tab's `## Current` heading now follows the header separator
  directly, with no blank line between them.

- The Reference tab's Current section now stays pinned at the top of the sidebar
  with the tab row, closed off by a second separator; only the catalogue below
  that separator scrolls. Opening or switching back to Reference lands the
  cursor on the first category folder, and `<Up>` /`<Down>` step over the pinned
  Current row instead of stopping under the overlay.

- Keyboard navigation keeps the cursor above the pinned footer by centering a
  row that would land behind an overlay. Hover and scroll events no longer move
  the viewport: see the wheel-scrolling fix below.
- The sidebar content split no longer wraps rows. With relative line numbers on,
  the number gutter made the pinned Current rows wrap below the header overlay,
  so the section appeared twice; failures-first regressions check the content
  window's `wrap` option and the last pinned row's screen position.

- Follow-cursor now pins method calls that have no offline reference entry, so
  plugin-specific widgets such as `_pianoroll()` update Current instead of
  leaving the previous method pinned; the row says `no offline reference entry`
  and still highlights the name.

- The Current row wraps its description to the sidebar width, caps it at three
  rows, and highlights the method name with `StrdlConsoleKey`.
  `reference.word_at`
  now uses the zero-based cursor column and resolves chained methods across dots
  and parentheses, so `note("c4").gain(0.5)` pins `gain` instead of `)`
  /`.gain`.

- The sidebar Reference tab shows a bounded, actionable `## Current` row with
  the word under the code cursor and a short description.
  `reference.sidebar.follow_cursor`
  now defaults to `true`; explicit `false` keeps pin-only updates through
  `strdl.sidebar.pin()`. Dismissed floats reopen only on `K`, not on ordinary
  arrow navigation. Operator findings from the 2026-12-14 sidebar walk were
  fixed with failures-first regressions: highlighted reference docs and buffer
  restoration on `q`, method-row mouse activation, filter-prompt clear, sound
  float detection, settings action/active-choice feedback, two-column hover
  clearance, call-form reference-picker queries, ASCII icons when devicons are
  off, and audio-device filter typing.

- Visual widget coverage now reaches the two calls without dedicated parity
  wizards deterministically: `runtime-helper/public/animate-options.mjs` parses
  and bounds `_animate` smear and strips the plugin marker, with helper specs
  for defaults, clamping, formatted options and evaluable code. Hidden-page
  contract assertions cover `_pitchwheel` (type gate, upstream painter, 200x200
  frame, captured haps) and `_animate` (imports, bounded smear, marker
  stripping).
  The opt-in real inline check now requires real-canvas frames for both widgets.
  `runtime-helper/public/analyser-silence.mjs` makes the baseline-vs-live
  threshold testable without a browser, and the piano-roll parity all-options
  cases now include the deprecated `timeframe` key.

- Non-manual v1 checks were refreshed: opt-in `real-engine-smoke`, `controls`,
  `hydra`, `inline` and `perf` all passed again on Node 26 / Chromium 159;
  new `real-pitchwheel-matrix` (15 cases) and `real-animate-lifecycle` checks
  cover the last two widgets; `make perf-advisory` was repaired for the
  image-only runtime and re-run. Roadmap R-77 is closed, R-81/R-90/R-91 record
  current evidence while human verdicts remain outstanding.

- The opt-in `make sidebar-manual` wizard now walks thirty cases. Seven new
  cases cover pinned overlays, useful-row navigation, two-step float dismissal,
  the one-to-four method-column layout, grouped settings and their fold/hover/
  reset actions, the local audio-device picker and `p` /`P` file preview; the
  older cases were refreshed to match implemented behaviour. The isolated
  session can set screen columns for the wide case, and a helper regression
  asserts the checklist names every case and the coverage keywords it must
  contain. No operator run is claimed for the new cases.

- The sidebar Reference catalogue now uses up to four method columns as the
  sidebar widens (two at the default 54 columns, three at 74 and four at 98),
  falling back to one column when narrow. `<Left>` / `<Right>` step through
  every
  column, and `<CR>`, `K` and `i` act on the entry under the cursor. Long names
  are shortened only when more than one column fits, and resize reflows the
  layout. Regressions cover the width thresholds, a four-column row, navigation
  through all four columns and column-aware `<CR>`.

- Pressing `q` in the sidebar now dismisses an open hover, preview or sound
  float first instead of closing the sidebar; only a second `q` with no float
  open (or `<Esc>`) closes it. A dismissed float stays hidden through ordinary
  cursor movement and returns when the cursor moves with `<Up>` /`<Down>` (or
  `j` /`k`). The `?` help and `doc/strdl.txt` describe the two-step behaviour,
  and `sidebar.status()` reports `float_dismissed`. A regression covers the
  dismissal, the suppressed reopen, the arrow-triggered reopen and the second
  `q`.

- Key/value labels in floating docs now use the existing `StrdlConsoleKey`
  highlight, matching the sidebar's own key rows: detail, hover, popup, sound
  and file-preview floats plus the built-in reference picker preview colour only
  the label while values, typed arguments and example code stay plain. Labels
  wrapped alone on a line by a narrow float are coloured too. Regressions cover
  `source:`, `Synonyms:`, `Config path:`, `Current:`, `Waveform:` and `Alias:`
  labels, that values stay plain, and that typed argument keys keep their
  float-specific groups.
- The Settings section's `runtime:` and `visual:` group labels are no longer
  stops for `<Down>` /`j` and `<Up>` /`k`, so arrow navigation no longer needs
  an extra press to step over them. `Reset Settings` now sits at the bottom of
  the section (including in Zen Mode and with actions hidden), is separated by a
  blank row and right-aligned, and is highlighted in red by the overridable
  `StrdlSidebarReset` group. Regressions cover the skipped labels, the reset
  row's separator, alignment, position and highlight.
- The Settings section's `More Settings` row is now an obvious fold control: it
  uses the same ▸/▾ glyph as the reference tree, reports how many advanced rows
  it hides while collapsed, and is highlighted by the overridable
  `StrdlSidebarFold` group (bold, underlined, yellow). A regression covers the
  glyph states, hidden count, highlight range and colour.
- Every Settings row now opens the same LSP-style hover float that Reference
  rows use when the cursor rests on it (or on `K`). Hover text comes from local,
  docs-derived descriptions: the full config path, value type, current value and
  an explanation of the option, with read-only overview rows labelled
  display-only. Web REPL rows keep their existing explanations. A regression
  covers cursor and `K` hover for an audio row, a config overview row and an
  editable plugin setting.
- The sidebar's `Audio Output Device` row now opens a focusable float picker of
  system audio outputs instead of a typed prompt. Outputs are discovered locally
  with `pactl list sinks` (falling back to `aplay -l`) on Linux and
  `system_profiler SPAudioDataType` on macOS. The float is a normal-mode list:
  `j` /`k`, arrows, `PageUp` /`PageDown` and mouse selection scroll through
  every device, `i` opens a filter row for incremental typing, `<CR>` selects,
  and `Esc` /`q` cancel. It lists `Default` to clear the override and accepts an
  unmatched typed name for sinks the probe cannot see. Discovery is
  asynchronous, bounded and never uses the browser or network, so it works with
  `runtime.enable = false` and `provider = 'noop'`. Regressions cover both
  probes, macOS parsing, filtering, real-key navigation/scrolling, selection,
  custom names, cancellation and the sidebar setting path.
- Sidebar `<Down>` /`j` and `<Up>` /`k` now jump to the next or previous useful
  row in every section, skipping blank lines, the header separator and `## `
  titles. From the pinned header this lands directly on the first category
  folder in Reference, and `k` from that folder returns to the header; a row
  carrying a file, folder, method, sound, setting, resource or key is a stop.
  The in-sidebar `?` help lists the keys. Regressions cover both key pairs and
  all five sections.
- Settings keys in the sidebar now use the existing `StrdlConsoleKey` highlight,
  covering the config overview, web REPL rows and editable settings; values stay
  plain. A regression checks the coloured keys and that values are not
  highlighted.
- The sidebar's Reference category folder icons are now green via the
  overridable `StrdlSidebarFolder` highlight, and the active `filter: <query>`
  row is yellow via `StrdlSidebarFilter`. Pattern folder icons and the other key
  highlights are unchanged. Regressions cover both groups and the extmark range.
- The sidebar's `/` live filter now fuzzy-matches reference entry tags in
  addition to names and synonyms. Searching a tag such as `superdough` or a
  fuzzy subsequence such as `sdo` finds every method carrying it, and the
  offline reference picker uses the same search keys. Help text and the
  in-sidebar hints now say so. Regressions cover tag-only matches,
  case-insensitive fuzzy tag subsequences and the sidebar filter rendering.
- The sidebar Settings section now mirrors the web REPL settings in four groups
  (Audio, Appearance, Editor, Behaviour). Live rows map to existing validated
  session-only config: audio output device, maximum polyphony and multi-channel
  orbits, event highlight, auto-completion, eval flash and auto-eval mode. Those
  three audio paths are now allowlisted for `config.set` and reach the hidden
  engine on the next `hello` /`connect`; the device row clears on empty input.
  Browser-only rows (engine target, theme, font, keybinding scheme, panel
  position, CodeMirror editor toggles, tab sync, CSS animations) are labelled
  read-only and explain the Neovim equivalent. `More Settings`,
  `Hide action buttons` and `Zen Mode` are working local display toggles, and
  `Reset Settings` restores session-only edits to setup() defaults without
  writing a config file. Failures-first regressions cover rendering, folding,
  all three toggles, validated audio edits, device clearing, reset and read-only
  markers.
- The sidebar now has a small footer pinned to the bottom of its window: a
  separator like the header followed by `Press ? for help` right-aligned in
  yellow. It stays visible while the catalogue scrolls and does not depend on
  the user's statusline settings. `StrdlSidebarFooter` is overridable. A
  regression covers the overlay position, text, colour and cleanup.
- The sidebar's tab row, selected-tab marker and ─ separator now stay visible
  while its content scrolls. A two-line overlay shows the buffer's own first two
  lines, so the pinned header is visually identical to the header at the top of
  the buffer; tab clicks work in the overlay and it closes with the sidebar. A
  regression covers the exact lines, the selector extmark, scroll persistence
  and pinned-tab click.
- The `:Strdl` dashboard now color-codes its heading, section titles, field
  labels, status values, commands, and footer for faster scanning. Status values
  use green/yellow/red/gray by meaning, and every `StrdlDashboard*` group is
  overridable. A regression covers the applied extmarks and value
  classification.
- The sidebar console now colours the key in every subsection (status, recent
  log level, advisory counter, event schema) and lists event schemas one per
  line instead of a comma-separated row. A regression covers both.
- Clicking a reference category (or a pattern folder) with the mouse in the
  sidebar now toggles it, matching `<CR>` and `o`. Non-directory rows still just
  place the cursor, and clicking a tab still switches sections. A regression
  covers collapsing and re-expanding the Controls category with mouse clicks.
- In the sidebar Patterns section, `p` or `P` previews the file under the cursor
  in a non-focusing float. The preview follows the cursor as arrow keys keep
  moving through the sidebar, and a second `p` /`P` (or leaving the sidebar)
  closes it. No file is opened or evaluated. A regression covers opening,
  following the cursor, retained focus and arrow motion, and toggling closed.
- Sidebar floats now colour both `#` titles and `##` sub headings (Arguments,
  Examples, Params, Aliases), including the full detail doc and hover previews.
  Example floats request the pinned Strudel Tree-sitter parser so snippets are
  syntax-highlighted when the parser is available; a missing parser leaves the
  plain text intact and the deterministic gate unchanged. The sidebar's default
  width is now 54 columns, which fits all five section titles on one line.
- Sidebar UI polish: `##` section headings now use a bold accent highlight, and
  the top tab row can be navigated with `<Left>` / `<Right>`. Each arrow press
  selects the next/previous tab (wrapping) without switching sections and jumps
  the cursor to it; `<CR>` confirms the selection. Outside the tab row the
  arrows keep their normal character motion. `<Tab>` / `<S-Tab>`, `<` / `>`
  and mouse clicks are unchanged. Regressions cover the header and
  tab highlights, arrow selection and confirmation, and normal motion off the
  tab row.
- The sidebar Reference catalogue now pairs methods into two columns when the
  sidebar is at least 50 columns wide (including the default 54); narrower
  sidebars fall back to the original single column with full names. In the
  two-column layout one `<Left>` / `<Right>` press jumps between the method
  columns, and `<CR>`, `K` and `i` act on the entry under the cursor. Long names
  are shortened to fit a column, while the full name stays available through
  hover; no entry is omitted. Truncation and padding count displayed cells, not
  bytes, so a shortened name (or a double-width devicon) never pushes the right
  column out of alignment. `##` section headings keep their two-line form.
  Regressions cover both layouts, column navigation, long-name alignment and
  column-aware `<CR>`.
- Reference `## Resources` labels and `## Live set` keys now use the existing
  console key highlight, so the key stands out from its value. A regression
  covers both subsections.
- The built-in folder glyph for Patterns folders and Reference categories is
  now the Nerd Font icon `󰉋` (U+F024B) instead of `▣`; a patched font is needed
  to render it. The non-UTF-8 ASCII fallback `[+]` and optional devicons
  override are unchanged. Tests and ADR-0048 follow the new glyph.
- After a save-triggered evaluation settles, the sidebar is refreshed exactly
  as if `R` had been pressed there, so its Live set and recent evaluations
  reflect the run. Disabled or non-Strudel saves do not refresh it. A regression
  covers the enabled, disabled and non-Strudel paths.
- The Reference Live set now shows session, attached, evaluating, auto-eval,
  visuals and muted alongside state, provider and consent, and refreshes on
  runtime status changes and on the auto-eval, visuals and mute toggles. A
  successful recent eval is now labelled `ok` (the old code read a nonexistent
  `ok` field and always showed `error`). Regressions cover the new rows, status
  refresh, toggle refresh and the success label.
- The sidebar Reference catalogue now lists every Controls, Pattern, Samples,
  Signal, Tonal and Web Audio method instead of truncating categories at 12
  entries. Categories are foldable with the existing `<CR>` /`o`, `h` and `l`
  keys, start expanded, and are prefixed by a folder icon; Pattern folders get
  the same folder icon. Method rows use the optional nvim-web-devicons icon
  (or the built-in text icon) just like Pattern file rows. No dependency is
  added and devicons remains optional. Regressions cover all 531 entries,
  folding, and both icon fallbacks.
- Example text in sidebar floats now wraps at complete Strudel calls instead of
  arbitrary whitespace or mid-call character splits. A line with several chained
  methods is formatted one method per line (preview-only, no evaluation and no
  change to the code buffer), and a call wider than the float stays intact.
  Regressions cover chain formatting, mid-call safety, and hover previews.
- The sidebar reference filter now treats every synonym as a search key and
  uses case-insensitive fuzzy (in-order character) matching against names and
  synonyms. `/` opens a one-line floating prompt that refreshes the catalogue
  on every keystroke, so displayed entries narrow as the user types; Enter
  keeps the query and Esc or `<C-c>` restores the previous filter. Regression
  tests cover synonym and fuzzy matching, live updates, apply, and cancel.
- Reference hover now shows the full web-REPL documentation for a function:
  tags (for example `superdough, samples` for `s`), `Synonyms`, argument types,
  return types and every documented example. The generated offline dataset is
  now version 2, built with the user's approval from the newer Strudel REPL docs
  (Strudel 1.2.5) vendored as `live-docs.json` with recorded provenance; the
  pinned `@strudel/reference@1.2.2` artifact stays vendored. The hover float can
  now grow to 30 lines. Dataset v1 remains readable. See ADR-0039 and
  `docs/TEST_PLAN.md`.
- Fixed the sidebar's `?` keybind help: entering the float emitted an initial
  `CursorMoved` that closed it immediately. The help now ignores that event and
  closes only on a real cursor move; a regression covers the bug.

- `_spiral()` now has the same three-layer parity treatment as scope, punchcard
  and spectrum: a pure `runtime-helper/public/spiral-options.mjs` helper that
  bounds and forwards the pinned painter settings and mirrors the REPL wrapper's
  `size` /`size / 5` geometry, deterministic option/geometry and catalog specs,
  a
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
- The sidebar's default width is now 54 columns so the full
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
  Strudel buffers also get an authoritative `<leader>sg` mapping that overrides
  conflicting mappings while that buffer is active; it calls the same API. No
  `<leader>sG` fallback is installed.
- `_spectrum()` now has the same three-layer parity treatment as scope and
  punchcard: a pure `runtime-helper/public/spectrum-frame.mjs` helper mirroring
  the pinned fscope frequency bars, deterministic specs for geometry, option
  bounds and no-ops, a 23-case `make spectrum-parity` wizard, and opt-in
  `make real-spectrum-matrix` / `make real-spectrum-bars` checks. The helper
  respects user `min` /`max` instead of hardcoding `-80..0`, and the silent
  baseline uses the configured colour (white by default). `thickness`, `speed`
  and `smear` are explicitly proven no-ops: the widget renders a fresh
  200×200 snapshot, so it cannot reproduce upstream's scrolling waterfall or
  fscope fade. Measured matrix hashes and the live two-spectrum result are in
  `docs/TEST_PLAN.md`; see `docs/SPECTRUM_PARITY_MANUAL.md`.

### Fixed

- Current-note extmarks and their hap colours now land on the mini-notation
  tokens in `examples/visual-demo.strudel`. `buildSourceOffsetMap` matched only
  the trimmed prefix of each generated line, so the indented chained lines of
  `const notes = note("<0 2 1 3 2>*2").euclid(...).sound("saw")...` had no
  prefix match; their offsets collapsed onto the closing `)` of `note(...)` and
  produced zero-width ranges that Neovim could not decorate. The translator now
  trims both ends before matching, so chained tokens keep their own buffer
  offsets. The hidden page also derived the source-label hint from `s("saw")`
  for numeric notes, so the sample name stole the mark from the sounding note
  digit; a numeric `note` is now the preferred hint while sample-only haps keep
  their sample token. Failures-first specs in `source-offset-map.test.mjs` and
  `engine.test.mjs` cover the indented fixture and the numeric-note hint; a
  real hidden-engine run of the example now reports ranges on `0`, `2`, `1`,
  `3` with their cyan/magenta colours.
- LuaLS now reports zero Warning-level findings. The 91 editor-visible findings
  were wrong annotation prose, mismatched return/parameter tags and deprecated
  API calls; the remaining 408 were deliberate test-double field patches (now
  `rawset`) and nil-able fixtures (now narrowed with asserts or precise types).
  No diagnostic was disabled and `.luarc.json` is unchanged; `make verify`
  passes 811 checks across 55 specs.
- The advisory Windows symlink test now creates directory links with libuv's
  `dir` flag, so its realpath resolves outside the export root on Windows and
  the containment check refuses the escape. Run `49897561478` records the
  failure; `docs/TEST_PLAN.md` records the fix.
- The advisory LuaLS job now prints `VIMRUNTIME` with
  `lua io.write(vim.env.VIMRUNTIME or "")` instead of headless `:echo`, which
  produced an empty value and made LuaLS fail to start. A release spec guards
  the command form.
- `scripts/nvim-dev.sh` now converts Git Bash MSYS paths with `cygpath` before
  handing them to native Windows Neovim. Run `49890215585` had all required jobs
  green and one Windows failure: the dev launcher passed `/d/a/...` and
  `/tmp/...` paths that Neovim could not open. The POSIX path passes through
  unchanged; a failures-first spec guards the conversion and `docs/TEST_PLAN.md`
  records the dispatch.
- Persistence names are now confined to the sessions directory.
  `strdl.persistence.path/save/load/delete` reject names containing separators,
  `..` segments or characters outside `[%w_%-%.]`, so an explicit
  `strdl.session.save(name, state)` cannot write or remove a JSON file outside
  `stdpath('data')/strdl/sessions`. A failures-first session spec covers write,
  read, delete and path refusal.
- Exports now stay inside `runtime.io.export.dir` through symlinks as well as
  lexical paths. Both the Lua gate and the helper resolve symlinks in the
  nearest existing ancestor before the containment check; a symlink planted
  inside the export directory can no longer redirect a WAV/PNG/events write
  outside it, while an in-root symlink still works. Failures-first Lua and Node
  specs cover both cases.
- Text-fallback widget detection now indexes line starts once per scan instead
  of copying and counting the source prefix for every call. On a synthetic
  500-line, 40-call buffer, 20 scans fell from 40.061 ms to 3.342 ms; source
  rows, columns and multi-line chained patterns are unchanged and covered by a
  new spec. History ingest now rebuilds its dedup index once per batch and
  evicts in one bulk shift: 200 bounded batches fell from 49.255 ms to 37.728 ms
  without changing drop accounting. The advisory harness no longer passes the
  removed `visual.image.pause_when_hidden` key.
- The advisory Windows job now runs the deterministic gate instead of stopping
  at a PowerShell parse error. A first confirming dispatch reached the gate and
  exposed ten Windows-only failures, all fixed here: drive-qualified sample
  roots are no longer joined onto the workspace root; export containment
  compares `/` -normalized paths instead of a backslash prefix; Node child tests
  import the colour helper through `pathToFileURL`; and path assertions
  normalize separators before comparison. `docs/TEST_PLAN.md` records both
  dispatch runs; a confirming dispatch of these follow-up fixes is still
  pending.
- CI no longer uses a shell-specific `NO_COLOR=1 make verify` env assignment:
  every workflow step calls `node scripts/ci-make.mjs <target>`, which sets
  `NO_COLOR=1` in Node's environment and spawns make with the forwarded target.
  The advisory Windows job also uses `shell: bash` so make's POSIX recipes have
  a toolchain. A failures-first release spec asserts that no inline
  `NO_COLOR=1 make` step remains and that Windows selects bash; a fresh advisory
  dispatch is pending operator approval.
- Variable-backed graphics calls now render their own frames.
  `captureWidgetPatterns` evaluated each call in an isolated REPL block where
  buffer declarations were out of scope, so `p._pianoroll()` threw
  `p is not defined` and no keyed frame was emitted; declarations are now
  carried into every capture. Both widget detectors also required a quoted
  receiver, so `p._pianoroll()._punchcard()` had no inline anchor; variable
  receivers now yield a descriptor. An opt-in `make real-engine-inline`
  regression asserts distinct non-blank keyed frames, and a failures-first Lua
  spec asserts both anchors.
- Graphics calls nested in `stack(...)` now each produce their own frame, and
  the virtual line break lands just after the comma separating the two
  arguments. `captureWidgetPatterns` truncated a nested call at its own end,
  leaving `stack(` unclosed, so its capture failed and only the untruncated
  punchcard frame was emitted; captured expressions now append missing closing
  delimiters. `native_img.display_dot` treats `stack(...)` as the special
  comma-separated case while chained wrappers such as `.add(...)` still break at
  their own dot. An opt-in `make real-engine-inline` regression asserts
  distinct, non-blank frames, and a failures-first spec asserts the second
  argument and conceal column.
- A graphics call nested inside another call now starts its display line at the
  enclosing call. The M023 operator verdict showed
  `.add(note(...)._pianoroll())` breaking inside `.add(...)`, leaving only
  `._pianoroll())` on the virtual line; `native_img.display_dot` now scans left
  to the innermost unmatched `(` and uses that method's dot for the virtual code
  line, its segment boundary and the conceal mark. A failures-first spec asserts
  the full enclosing call, the conceal column and an unchanged source buffer.
- A `_spiral()` chained after another graphics call now paints a real frame.
  `captureWidgetPatterns` truncated the spiral's captured expression at its own
  call site, leaving a preceding `._punchcard()` wrapper in the pattern; that
  wrapper tagged the haps for the punchcard widget, so the spiral painter
  attached by the hidden page received no visible haps and emitted a fully
  transparent PNG. The operator's M012 verdict ("space reserved, no PNG", and
  "spiral first works") and a real-engine payload comparison isolated it: the
  blank PNG was 2,627 bytes versus 8,976 bytes for the working order. Spiral
  capture now strips earlier graphics wrappers while keeping non-graphics
  transforms, so both call orders emit the same non-blank frame. An opt-in
  `make real-engine-inline` regression asserts the frame is non-blank in both
  orders, and `:checkhealth strdl` now reports why a frame was not placed
  (`offscreen`, `no_buffer`, `set_failed`, `suspended`) via
  `strdl.visual.status().frames`.
- Several graphics calls on one source line no longer render on top of each
  other. The first operator M001 verdict showed both piano-roll frames at the
  same screen row; `native_img` now renders each later call on a display-only
  virtual line and places its frame below that line, using a window-local
  conceal override that is restored on clear. The source buffer is never edited,
  and a failures-first spec proves the virtual line, the frame rows, and the
  unchanged buffer text through a refresh. The virtual code line now carries
  real Strudel syntax highlighting from the Tree-sitter capture query, with a
  token-scan fallback when no parser is installed, instead of an unhighlighted
  placeholder.
- Required CI passes again. The deterministic session-history and audio-consent
  specs ran the real session launchers, whose prerequisite checks require
  locally installed runtime assets that CI does not have. The launchers now
  accept a test-only `STRDL_SESSION_SKIP_PREREQS=1` that skips asset and demo
  checks while keeping the generated init and command history contract intact;
  production sessions still verify every prerequisite. A spec guards the flag,
  and a CI-like copy without `runtime-helper/node_modules` passes
  `NO_COLOR=1 make verify`.
- Large pitchwheel stroke widths now reach the painter as they do in the web
  REPL. `pitchwheelOptions` dropped `thickness` above 32, so `55` silently fell
  back to the default stroke; the bound is now 200 (the canvas size), the N014
  case uses `55`, and the offline reference entry matches. Failures-first specs
  cover the large value, and a real-engine capture shows the thick hook.
- Pitchwheel frames now follow the sounding note instead of drawing every
  mini-notation note at once. The raw painter does not apply upstream
  `Pattern#pitchwheel` 's `isActive(time)` filter, so the hidden page was
  passing all haps from its four-cycle query window; it now passes only haps
  active at the current time. A page-contract spec guards the filter, and a
  real-engine capture shows one arm toward a single note.
- The spiral option-overload case no longer renders a blank frame. `padding: 1`
  exceeded a note's cycle fraction, and the pinned painter subtracts padding
  from each arm's end, producing segments with negative length and a fully
  transparent PNG (the web REPL renders nothing for the same line). S053 and the
  real-matrix padding case now use `padding: 0.05`; a failures-first spec
  asserts every arm has positive length.
- Source highlighting now marks simultaneous notes on every source line. The
  single-token tie-break always chose the earliest range, so two stacked lines
  shared an onset and only the first line was marked; `select_all_at` marks all
  tokens at the latest onset with dedupe and the existing entry cap. A
  failures-first spec covers two lines.
- Two analyser widgets chained on one source line now each get their own
  analyser signal. `captureWidgetPatterns` captured the full chained statement
  for both `_scope` /`_spectrum` calls, so the later `analyze` control overwrote
  the earlier one; analyser expressions are now truncated at their own call
  site, guarded by a page-contract spec.
- Scope and spectrum frames use real analyser data again. The hidden page
  defined a local `analyserSilent` that shadowed the imported pure helper and
  recursively called itself with the sample buffer, so every analyser was
  classified silent and every frame stayed a flat baseline. It now reads samples
  through a small `timeSamples(id)` helper and passes them to the imported
  `analyserSilent`, for both scope and spectrum. `tests/helper/engine.test.mjs`
  guards against the shadowing, and `make real-scope-waveform` now prints
  `PASS: two scopes animate independently`. The earlier "analyser environment
  limitation" diagnosis is superseded.
- Source marks no longer jump onto the analyser id injected into widget calls.
  `assignAnalyserIds` rewrites `_scope()` to `_scope(1)`, and a bare numeric
  range could win the mini-location fallback when the note label hint was
  absent; `selectMiniLocation` now skips numeric ranges in favour of a named
  token. The same rule keeps repeat counts from stealing marks. Failures-first
  specs cover injected ids and repeat counts.
- The current-note highlight no longer fluctuates when event batches arrive
  irregularly. It now advances an absolute cycle playhead at a smoothed rate
  instead of interpolating from each batch's relative phase and re-estimating
  speed from every arrival, so the mark progresses monotonically through the
  pattern and across cycle boundaries. A deterministic spec uses absolute event
  onsets and would fail with the old phase-based selector.
- Refresh-only evaluations with no playing set no longer leave a current-note
  extmark on an arbitrary token. The hidden page now reports the REPL's
  `started` state as `playing`, the helper forwards the flag, and source
  highlighting clears its marks and stops the update loop while stopped. A
  failures-first Lua spec and page/helper contract assertions cover the flag.
- The one-token source highlight now actually runs in real sessions. The hidden
  page's `patternEvents()` mirror wrapper was dropping `time` and `phase` from
  the hook result, so every batch looked untimed and the editor fell back to the
  multi-onset path that lit two adjacent notes (for example `g2` and `a2` in a
  36-note pattern). The mirror now forwards both fields; a page-contract
  regression guards the forwarding.
- A fast pattern now lights exactly one note at a time, and the highlight
  advances at 30 fps instead of the 12 fps event poll. Timed `pattern_events`
  batches carry every onset in their four-cycle window, so
  `visual.source_highlight` caches them and resolves the latest onset at the
  current phase; no extra protocol traffic or polling is added.
  `visual.source_highlight.fps` (default 30) controls the update rate, and the
  cycle rate is estimated from consecutive batch times. A deterministic spec
  checks one mark per batch and the hand-over to the next note. Also fixed the
  shared frame scheduler to cancel `vim.defer_fn` uv timer handles on Neovim
  0.13 instead of passing userdata to `timer_stop`.
- The current-note highlight no longer clears and reapplies identical extmarks
  on every event poll. `source_highlight.ingest` compares the resolved entries
  with the last applied set and skips the decoration call when they match, so a
  token that keeps sounding does not flicker between polls; empty batches still
  clear stale marks. A failures-first spec covers the repeated-batch case.
- The current-note highlight no longer misses fast notes between event polls. An
  operator reported that the last note of a 36-note pattern lit up only
  intermittently: at Strudel's default cps each note lasts ~56 ms while
  `pattern_events` are polled at 12 fps (~83 ms), so `isActive(time)` sampled
  only a fraction of the onsets. `runtime-helper/public/active-onset.mjs` now
  marks a hap as current when it is sounding at the poll or its onset happened
  since the previous poll, and the page resets the previous time on each
  evaluation. Every note gets at least one highlight frame without extra polling
  or event traffic; 1–2 adjacent tokens may briefly share the mark in fast
  patterns. Failures-first pure specs cover recent, stale, future, sustained and
  malformed events.
- Source highlighting now marks every token in long note patterns instead of
  stopping at 16 notes. A 2026-12-16 operator parity walk passed all 27
  piano-roll cases but noted that an 18-note pattern lost marks on the last two
  notes: the hidden page capped its four-cycle `pattern_events` batch at 64
  events, and the Lua source-highlight provider capped decorations at 64
  entries. The page now emits up to 256 events (64 notes per cycle, matching
  Lua's event normalizer and below the helper's 512-event batch limit), and
  `visual.source_highlight.max_entries` / `M.MAX_ENTRIES` are 256. P050 keeps
  its 18-note stress pattern and now asks for marks on all 18. Failures-first
  helper, catalog and Lua specs cover the raised caps; the operator result is in
  `docs/TEST_PLAN.md`, and a focused P050 rerun is pending.
- The extmarks wizard's chord-symbol cases now produce real chords. E021 used
  `note("<Cmaj7 Am7 Dm7 G7>")`, where Strudel reads `G7` as the note G in octave
  7 and rejects the other symbols, so the operator heard one very high single
  note; it now voices the string pattern with
  `"<Cmaj7 Am7 Dm7 G7>".voicing().s("sawtooth")`. E034 passed the same kind of
  string to `note(chords)` with `.gain(0.02)` and made no sound; it now uses
  `chords.voicing().s("sawtooth").gain(0.4)`. Failures-first specs cover both
  cases, the audible gain and the audible-step prompts, and the new chord-audio
  walk guards them and their adjacent cases.
- Current-note extmarks no longer freeze while the command line is open. Neovim
  does not repaint buffer extmark changes in command-line mode, so typing `:`
  used to leave the sounding-token highlight (and any other moving decoration)
  at its last position until `Esc` or `Enter`. Decoration updates now force a
  `redraw` when `vim.fn.mode()` reports command-line mode; outside it API-driven
  extmarks already repaint, so there is no extra work. A failures-first
  regression covers both the cmdline repaint and the normal-mode no-op, and a
  PTY probe confirmed row updates now render while `:` is open.
- A 2026-12-15 operator extmark walk found three failures. Source anchors now
  use row-following extmarks, so inserting lines above evaluated code moves
  current-note extmarks and the resolved source range with it instead of leaving
  marks on the old row until a re-evaluation. A bounded set of per-code-line
  marks also resolves helper offsets against the code text recorded at
  evaluation time, so a line inserted *inside* the evaluated range no longer
  shifts later tokens onto the inserted comment. The E052 stress case no longer
  exceeds the helper's bounded four-cycle 64-event window: `c4*7 e4*9 [g4 b4]*5`
  filled every batch with the first two notes and dropped g4/b4 before
  placement; it now uses `c4*3 e4*3 [g4 b4]*2`, where all four notes are
  emitted. Failures-first specs cover both fixes, and a real hidden-engine probe
  confirmed the truncation.
- A 2026-12-15 operator sidebar walk found four failures and four notes. The
  36-column minimum is now enforced on the window itself from `WinResized`, so a
  native separator drag cannot leave the sidebar narrower than `M.resize`
  allows. The built-in reference picker marks the selected result with a
  dedicated reverse-video `StrdlPickerSelected` group after Enter, so navigation
  has visible feedback once the query is committed. File previews highlight
  Strudel captures on the actual wrapped float lines instead of the unwrapped
  source rows, and leaving the sidebar now closes an open sound float. Hover
  floats were confirmed to keep line numbers off, and a second save with clean
  git status now has coverage for clearing a stale marker. Regressions cover the
  clamp, selection mark, wrapped highlighting, float dismissal and both save
  transitions.
- Current-note source highlighting now marks the mini-notation token that is
  actually sounding. Chained calls such as `.color()` add their own source
  ranges to a hap, and the hidden page used to take the first one; it now
  chooses the narrowest range, which is the mini-notation leaf. Fragment
  evaluations that prepend variable definitions now anchor source offsets to the
  first composed line, so mini notation stored in variables is no longer shifted
  left. Failures-first helper and visual specs cover both cases, and a
  real-engine check confirmed ranges land on the note digits instead of the
  colour argument.
- The sidebar is closed for v1.0.0. R-73, R-84 and R-92 are marked `Done` with
  the 2026-12-15 operator walk in which every S001–S030 case has a passing
  human verdict; roadmap and sidebar plan statuses were reconciled and the
  stale-status guard in `tests/unit/release_spec.lua` was updated with them.
- A follow-up operator pass confirmed S017-resize, S030-file-preview and
  S013-sounds. Two findings were fixed: wrapped continuation rows of `//`
  comment lines in a preview now carry a `StrdlFloatComment` mark instead of
  picking up Strudel code captures, and `<C-i>` in the fallback reference picker
  inserts the selected example while the query prompt still has focus as well as
  after Enter. Regressions cover both behaviors.
- `<C-i>` in `:StrdlReference` now inserts a generated chain call when the
  selected method has no documented example, matching the sidebar's `i`
  behavior. Previously the picker only showed an INFO notice and appeared to do
  nothing, which an operator recorded as an S018-reference-picker failure.
  Picker rows carry the declared parameters so the call uses type-derived
  placeholders; regressions cover both row shapes, the `M.load` path and the
  picker mapping.
- The sidebar manual wizard now checks every implemented capability. It no
  longer asks for `n` /`h`/`l`/`1` as relative-number, fold or tab keys (they
  are `N` /`o`/column motion and no digit shortcuts); it adds the Snippets and
  Samples resource rows, `s` /`S` splits, the auto-eval and audio-consent action
  rows, custom-map/value-prompt cancellation, save-refresh of the tree, devicons
  on reference rows, navigable-row statuscolumn numbering, and the full
  `strdl.sidebar` open/focus/entry-point contract. The generated fixture,
  sidebar setting prose, help and stale-token regressions were updated with it.
  No operator verdict is claimed.
- Sidebar relative numbers now count only rows that `j` /`k` actually visits. A
  custom statuscolumn labels navigable rows with their distance from the cursor,
  leaves layout rows blank, and makes a counted jump land on the row with that
  number. The built-in digits are replaced and the custom column refreshes on
  cursor movement.
- A second operator sidebar pass fixed the reference picker and tree findings.
  The fallback picker now treats Enter as "finish filtering" and leaves the
  picker open in normal mode, where `j` /`k` or `<Up>` /`<Down>` scroll results,
  `<CR>` shows an entry and `<C-i>` inserts it without being swallowed by the
  prompt. The active filter row is skipped by `j` /`k`; `h` /`l` step between
  reference method columns instead of folding folders (`o` still folds).
  Inserting a sound now closes its hover or sound float. A pattern opened from
  the tree maps `q` back to the buffer it replaced so closing it no longer
  leaves the sidebar as the only split, and file previews highlight their
  Strudel source. `n` and `d` create a pattern file or folder in the current
  folder; the relative-numbers toggle moved to `N`. Regressions cover each
  behavior.
- The Settings note and the `Reset Settings` row no longer clip at the right
  edge. The non-wrapping content split reserves four columns for relative line
  numbers, so both now use the measured text width: the note wraps within it and
  the action is right-aligned inside it. A regression asserts both rows fit the
  text area at the default width.
- The sidebar's red Reset Settings button now stays in view at any window size.
  It is pinned in the footer above the help hint, so scrolling or shrinking the
  sidebar no longer hides it; on short windows the separator and hint are
  dropped before the button. Clicking the pinned button resets session-only
  settings with no config write, just like Enter on the Settings row.
  Regressions cover the three-row footer, button highlights, visibility across
  sidebar heights, scrolling and the click handler.
- The sidebar Settings note no longer has a hard line break between "apply
  immediately" and "persistent changes": both clauses are one wrapped note, so
  the text reflows as a single paragraph when the split is resized. The
  regression checks the three wide rows and that no row ends at "immediately".
- Typing in the Audio Output Device filter no longer hides every device. `i`
  now appends after the `> ` prompt and the re-filter cursor returns to the end
  of the line, so the query keeps the typed characters in order with no stray
  trailing space. A regression types a full device name at the prompt and
  checks it stays in the list and can be selected.

### Removed

- The sidebar's `1` -`5` section-switching mappings are gone so digits stay
  available as motion counts: `5j` and `3k` now jump that many useful rows using
  the relative line numbers. Tabs still switch with `<Tab>` /`<S-Tab>`, `<`
  /`>`, a click on the tab row, `:StrdlSidebar <section>` and
  `strdl.sidebar.set_section()`. The `?` help and manual checklist no longer
  advertise digit shortcuts; regressions assert the mappings are absent, counted
  jumps land on the right rows and no section change occurs.
- The sidebar's static `## Current` section is gone; the Reference tab now
  starts at `## Reference`. It showed a short preview of a pinned word but had
  no actionable rows and, with `follow_cursor` off by default, mostly displayed
  a stale hint. `strdl.sidebar.pin(word)` and `reference.sidebar.follow_cursor`
  remain as the default word for `strdl.sidebar.detail()` /
  `strdl.sidebar.example()` when called without a word; no config key or public
  API was removed. A regression asserts the section is absent.
- [ADR-0041](docs/adr/0041-image-only-inline-visuals.md): removed all
  ASCII/native text pattern rendering, managed draw/hydra/native visual windows
  and layouts, `visual_frame` /`visual_geometry` frames, visual
  snapshots/summaries, and backend fallbacks. Visuals are now only `image.nvim`
  inline renders of real `@strudel/draw` canvas PNG frames emitted during
  evaluation of graphics calls (`_pianoroll`, `_punchcard`, `_spiral`, `_scope`,
  `_pitchwheel`, `_spectrum`, `_animate`). If `image.nvim` is unavailable or a
  render fails, one non-modal notice is shown, zero visuals are drawn, and audio
  is unaffected. Config is reduced to `visual.enable`,
  `visual.inline.image_backend`, `visual.image.fps`, and
  `visual.image.max_frame_bytes`; removed keys are ignored with warnings.
  `:StrdlVisual` was later repurposed to enable/disable/toggle inline frames,
  while `:StrdlVisualStop`, `:StrdlVisualSummary`, `:StrdlVisualSnapshot` and
  `strdl.visual.show/stop/summary/snapshot/visibility` remain retired no-ops
  that print guidance; `strdl.visual.status()` reports inline image state. The
  helper keeps its `native` source only as a transport-only event pump. Audio
  consent, LSP, parser, snippets, export, and session behavior are unchanged.

### Changed

- The sidebar's Reference category folders now start closed instead of expanded.
  Press `o`, `<CR>` or a mouse click to open a category. While a filter is
  active, only the categories with matching entries open automatically; the
  stored fold state is untouched, so clearing the filter restores the previous
  folds. Regressions cover the closed default, on-demand opening, filter-driven
  opening and fold restoration; help, the user manual and the sidebar manual
  checklist were updated.
- The v1.0.0 visual-matrix walk now combines six inline graphics calls:
  `_animate` is deferred while upstream `Pattern.animate` is still under
  development, and the `make animate-parity` wizard is held until it is fully
  implemented and testable. `E003-options` uses `_spiral({ size: 220 })` instead
  of `_animate`, the generated case count drops from 123 to 66 (62 combinations
  plus 4 extras), and the deterministic catalog test guards against an early
  return of `_animate`. Regenerate the committed fixtures before the next run.
- The dev, visual and sidebar test sessions now share one local Ex command
  history, so `<Up>` at Neovim's command line recalls commands such as
  `:StrdlEval` from earlier wizard cases and runs. The launchers use a dedicated
  shada under `${XDG_STATE_HOME:-$HOME/.local/state}/strdl-nvim/wizard-shada`
  instead of `-i NONE`, and each generated init restricts shada to up to 100
  command lines; registers, search history, marks, global variables and buffer
  lists are not stored, and the operator's own viminfo is never read. Set
  `STRDL_SESSION_SHADA=NONE` to disable the history or another path to relocate
  it. Deterministic helper specs cover the shared path, the cmdline-only option,
  the stable path across launches and both overrides.
- Opt-in visual and parity wizard sessions now grant per-session audio consent
  at startup, so `:StrdlEnableAudio` no longer has to be typed for every case.
  `scripts/visual-session.sh` calls `strdl.grant_autoplay()` after the runtime
  is ready and keeps its opening evaluation refresh-only (`autostart = false`),
  so the first frame is still a baseline until `:StrdlEval` starts a set.
  Baseline cases whose checks require no playing set (scope `S002`, spectrum
  `X002`, spiral `S002`, animate `A002`, pianoroll `P002`, punchcard `C002`,
  pitchwheel `N002`) opt out through `no_audio: true`, which their launchers
  forward as `STRDL_VISUAL_AUDIO=0`; any manual run can use the same variable.
  The dev and sidebar sessions and the external-I/O consent check are unchanged.
  Wizard docs and case steps were updated, and a deterministic helper suite
  covers the default grant, the opt-out and the baseline-case coverage.
- The sidebar's `Reset Settings` action now appears only as the red row at the
  bottom of the Settings section. The pinned footer button and its click handler
  are gone; the footer keeps the `Press ? for help` hint above a separator,
  dropping the separator on short windows. `Enter` on the Settings row still
  restores session-only edits without a config write. Regressions cover the
  footer's two-row layout, the missing button and click handler, and that the
  Settings row remains.
- The sidebar default width is now 54 columns, two wider than before. `config`
  defaults, the sidebar module's fallback and the opt-in dev session helper all
  use 54; explicit `setup({ reference = { sidebar = { width = ... } } })` values
  and the 20-100 validation range are unchanged. Tests, help and docs that
  described the old default were updated.
- Scroll-wheel scrolling in the sidebar no longer loops over a few rows.
  `WinScrolled` now only repaints the pinned overlays, and neither the hover
  path nor `K` re-centers the viewport; the old `zz` clamp fought every wheel
  event and pulled the window back to the cursor. Keyboard `j` /`k`/`G` still
  center rows near the footer through `reveal_row`. Regressions assert repeated
  scroll events leave the viewport and cursor untouched and that hover does not
  undo a scroll.
- Sidebar horizontal rules (tab separator, the rule closing pinned Current and
  the footer rule) now share the split-edge colour through the overridable
  `StrdlSidebarSeparator` group, linked to `WinSeparator` with a neutral
  fallback. Unselected tab titles get the muted, overridable
  `StrdlSidebarTabInactive` group (linked to `Comment`), while the active tab
  keeps `StrdlSidebarTab`; the highlight swaps with the selected tab.
  Regressions cover both groups, their links, the separator rows and the swap.
- Sidebar `j` /`k` and `<Down>` /`<Up>` now honour a typed count:
  `jump_useful_row` steps one buffer row at a time and counts useful stops, so a
  count jumps exactly that many actionable rows instead of sampling rows at a
  wider stride. Counts are gated on the digits no longer being mapped to section
  switches; the help lists `<count>j/k`.
- The sidebar's `?` keybind float now colours each leading key with
  `StrdlConsoleKey`, so the key stands out from its description. Wrapped rows
  keep their description plain; the regression checks both the highlighted keys
  and that description words stay unmarked.
- Sidebar tab labels are now capitalized (`Patterns | Sounds | Reference |
  Console | Settings`); the lowercase section identifiers used by `1` -`5`,
  `<Tab>` /`<S-Tab>`, mouse clicks and the API are unchanged. Regressions were
  updated for the new tab text.
- Sidebar `## ` section headings now use title case (`Live Set`, `Recent Logs`,
  `Advisory Counters`, `Event Schemas`, `Offline Synths`, `Network Sample Maps`,
  `Custom Sample Maps (Session-Only)`, `Editable Settings (Enter to Change)`,
  `Actions (Enter to Apply)`). The tab labels and the `Web REPL — ...` headings
  are unchanged. Existing regressions were updated for the new heading text.
- Switching sidebar sections now resets the cursor to the top of the newly
  opened tab (the active tab on the header row), so changing tabs after `G` no
  longer leaves the cursor where the previous section was scrolled. Switching
  back also starts at the top. A regression covers both directions after a
  bottom jump.
- `G` in the sidebar now jumps to the last useful row instead of the buffer's
  final line, and a cursor landing on one of the last two rows is centred so it
  stays visible above the pinned footer. This keeps the right-aligned
  `Reset Settings` row readable when jumping to the bottom; `j` /`k` and `<Up>`
  /`<Down>` use the same reveal. A regression checks the landing row and
  on-screen position for both `G` and `j`.
- The sidebar's `logs target`, `sidebar default_section` and `auto-eval mode`
  rows now open the same normal-mode float picker as `Audio Output Device`, with
  the current value highlighted and only the validated choices selectable; the
  read-only `Audio Engine Target` opens a picker listing the single `webaudio`
  target and changes nothing. The shared picker now accepts fixed choice lists
  (`include_default = false`, `allow_typed = false`), an optional note line and
  a current value. Regressions cover all four rows, the picker options,
  current-value selection and typed-input rejection.
- The sidebar's general settings overview now puts each key/value pair on its
  own row instead of packing pairs such as `enable: true  width: 52` or
  `runtime: enable=...  provider=...` together. `runtime` and `visual` become
  group rows with indented nested keys, highlighted by the new overridable
  `StrdlConsoleSubKey` group while top-level keys keep `StrdlConsoleKey` and
  values stay plain. Regressions cover the row layout, both highlight groups,
  and unchanged editable/web REPL key highlighting.
- The sidebar's `## Live set` moved from the Reference tab to the Console tab.
  It keeps the same rows (state, provider, consent, session, attached,
  evaluating, auto-eval, visuals, muted and bounded recent evaluations), key
  highlighting, and status/toggle refresh behavior; only its location changed.
  Reference now ends at `## Resources` and Console starts with status followed
  by the Live set. Regressions assert the section is absent from Reference,
  present in Console, and still refreshes there.
- [ADR-0049](docs/adr/0049-upgrade-lsp-pin-to-1.5.0.md): upgraded the LSP
  compatibility pin from `strudel-lsp-server@1.4.0` to `1.5.0` in config
  defaults and validation, the LSP/health modules, tests, user-facing help, and
  current-state documentation. Upstream `1.5.0` is an additive MINOR:
  capabilities, settings keys, diagnostic codes, stdio transport and platform
  floor are unchanged, and the parser pin stays `tree-sitter-strudel@2.1.1`.
  Conservative capability gating, opt-in bootstrap and no-telemetry behavior are
  unchanged. The deterministic gate asserts the new pin. With explicit approval,
  the opt-in bootstrap installed `1.5.0` and rebuilt parser `2.1.1`; the real
  LSP smoke and ABI check both passed on 2026-12-13.
- Focusing the sidebar now starts on the first Reference category folder instead
  of the tab row, so `:StrdlSidebar` and `<leader>sb` skip the section headings.
  Other sections still start on the active tab. `strdl.sidebar.open()` remains
  non-focusing; a regression covers the landing row.
- `<leader>sb` now moves the cursor into the sidebar after opening it, matching
  `:StrdlSidebar`. The `strdl.sidebar.open()` API still leaves focus in the
  calling window, so callers that want to stay in code can keep using it
  directly. No config, protocol, or consent change; a regression covers the
  open-then-focus order.
- The sidebar's built-in fallback icon for `.strudel` /`.strdl` files and
  Reference method rows is now the `🌀` (U+1F300 CYCLONE) swirl used by Strudel
  itself, replacing `◆`. The non-UTF-8 ASCII fallback remains `*`, and
  nvim-web-devicons still takes precedence when installed. This is cosmetic: no
  config, protocol, or consent change. 🌀 renders double-width in most
  terminals, so those rows' names shift one cell without devicons.
- `runtime.timeout_ms` now defaults to 10000 instead of 2000. Real evaluations
  with several widget captures exceeded two seconds and produced "request timed
  out: evaluate" even though the helper completed and rendered; the longer
  timeout removes the false failure while remaining configurable.
- `_punchcard()` no longer blanks its frame when the source supplies an `id`:
  the hidden page drops the REPL tag before calling `getPunchcardPainter`,
  matching the pianoroll path, because captured per-line haps carry no tag.
  Added the pure `runtime-helper/public/punchcard-options.mjs`, deterministic
  option and hidden-page contract specs, an operator-run `make punchcard-parity`
  wizard with a 27-case escalating catalog (`docs/PUNCHCARD_PARITY_MANUAL.md`),
  and the opt-in `make real-punchcard-matrix` 28-case check. `cycles`
  /`playhead` are documented no-ops because the pinned painter derives its
  window from a fixed `[-2, 2]` timeframe. None of these enter `make check`,
  `make verify`, or CI.
- `_scope()` now draws a live waveform instead of only a flat baseline. The
  hidden page reads bounded analyser samples by a numeric id assigned per
  graphics-call occurrence, uses the pinned wrapper defaults (`pos: 0.5`,
  `scale: 1`) and upstream time-scope geometry, and falls back to a styled
  baseline when audio is not granted or samples are silent. `web.initStrudel()`
  does not inject the REPL's widget tags, so without the per-occurrence id every
  scope reads analyser 1 and stays flat; an explicit `id` in the call is
  respected. Added the pure `runtime-helper/public/scope-frame.mjs`,
  deterministic geometry/contract/catalog specs, an operator-run
  `make scope-parity` wizard with a 23-case escalating catalog
  (`docs/SCOPE_PARITY_MANUAL.md`), the opt-in `make real-scope-matrix` 13-case
  hidden-engine check, and `make real-scope-waveform`, which grants session
  audio consent and verifies that two scopes animate independently. The manual
  fixture now uses two self-contained chord-based synth scopes with explicit
  rests, so a flat line is not caused by a sample bank that needs network maps,
  silence is visible between notes, and the waveform is a complex joined-peak
  trace rather than a single oscillator shape. None of these enter `make check`,
  `make verify`, or CI.
- The current-note source decoration now fills the sounding mini-notation
  token's background with the hap's colour instead of underlining it, matching
  the highlighted element in the web REPL. Text turns black or white by WCAG
  relative luminance so bright and dark note colours stay readable; colourless
  haps use a neutral `StrdlVisualSource` background. Highlight groups remain
  overridable. Added [ADR-0046](docs/adr/0046-filled-source-highlight.md), which
  amends the presentation choice in ADR-0045; event filtering, exact ranges, and
  lifecycle are unchanged.
- `visual.image.fps` now defaults to `12` instead of `6`, doubling the inline
  frame rate for analyser widgets such as scope and spectrum while keeping the
  value configurable and session-editable.
- The Strudel sidebar is now enabled by default (`reference.sidebar.enable =
  true`, authorized in ADR-0043); `:StrdlReference` still opens it explicitly,
  and `setup()` can disable it. The original off-by-default decision in ADR-0040
  is superseded.
- `:StrdlVisual` now enables (`on`), disables (`off`), or toggles
  (`toggle`/bare) inline image frames instead of being a retired no-op;
  `:StrdlVisualStop`, `:StrdlVisualSummary`, and `:StrdlVisualSnapshot` remain
  compatibility no-ops. `visual.enable` defaults to `false`, so `:StrdlEval` is
  audio-only until inline visuals are enabled; disabling clears active images.
- Opt-in verification was refreshed on 2026-12-10: the real LSP smoke passed
  against the installed `strudel-lsp-server@1.4.0` (exact three settings keys
  and `documentSymbol`) and the ABI check passed against the installed
  `tree-sitter-strudel@2.1.1` parser (ABI 15, both official queries, 14 active
  captures). No pin or config changed; evidence is in `docs/TEST_PLAN.md`.
- [ADR-0029](docs/adr/0029-upgrade-language-tooling-pins.md): upgraded the
  compatibility pins to published `strudel-lsp-server@1.4.0` and
  `tree-sitter-strudel@2.1.1`. The LSP releases are additive, the parser keeps
  ABI 15 and the same CST, and the shipped `highlights.scm` now matches the
  official 2.1.1 query (which includes the method-call priority fix).
  Conservative LSP capability gating, the three-key settings payload, stdio
  transport, opt-in bootstrap, and no-telemetry behavior are unchanged. On
  2026-12-04 an approved opt-in bootstrap refreshed the artifacts to `1.3.0` /
  `2.1.1` and the real LSP and ABI checks passed; that evidence is point-in-time
  for those versions. This change installs or vendors nothing, and the opt-in
  checks have not been re-run against `1.4.0`.
- LSP keymaps now follow conventional Neovim bindings: `K` for hover and `gd`
  for definition are added as buffer-local, capability-gated mappings. Existing
  leader mappings remain as aliases; Neovim built-ins (`grr`, `grn`, `gra`,
  `gO`, `<C-s>`) are unchanged. This is an editor-side change in `strdl.nvim`,
  not in the language server.

### Added

- Hovering a network sample map row (or pressing `K` /`<CR>`) now opens the map
  float, which is focusable so its text can be selected and copied with the
  mouse; `y` also copies the `samples('<url>')` call, and moving off the row
  closes the hover instance. Regressions cover cursor hover, `K`, the focusable
  window config, the `y` mapping and clipboard contents.
- Offline synth rows (`sine`, `saw`, `triangle`, `square`) now show the same
  kind of focusable, mouse-copyable float on hover or `K`, with the oscillator
  waveform, alias, a playable example and pointers to the bundled `s`, `note`,
  `partials` and `phases` docs. The details come from a curated table based on
  the pinned engine's `registerSynthSounds` list, avoiding the misleading
  same-named signal-function entries; `<CR>` still inserts a snippet in the code
  window. Regressions cover the float content, focusability, `y` copy and float
  swapping.
- The `## Example` heading in map and synth hover floats now routes their code
  lines through the pinned Strudel Tree-sitter query, so the snippets are
  syntax-highlighted like reference examples instead of plain prose. The range
  stops at the next blank line so surrounding text stays plain. A regression
  injects a query capture and checks both floats receive it.
- `i` on a sound row now inserts the map's `samples('<url>')` call or the
  synth/local snippet at the cursor of the code window the sidebar was opened
  from, matching the reference example behavior. A regression checks focus
  returns to that window and both snippet forms are inserted.
- The sidebar Sounds section now highlights every sound name (local samples,
  synths, built-in and custom maps, and the add row) with the existing
  `StrdlConsoleKey` group. A regression checks the extmark range on a map row.
- A `Custom sample maps (session-only)` group and an `Add custom sample map` row
  now sit below the built-in network maps in the Sounds section. Enter prompts
  for a URL and optional display name, lists the result for the current Neovim
  session, and shows the same map float when selected. Nothing is fetched,
  registered, or written to config; `strdl.sidebar.add_custom_map()` exposes the
  prompt. Regressions cover adding, listing, floating, and session cleanup.

### Fixed

- Reference descriptions no longer break sentences at the vendored docs' JSDoc
  soft wraps. The generator joins those wraps into spaces while preserving
  paragraph, list and `<br>` breaks, and the dataset was regenerated (`fm` and
  `s` now read as single sentences per paragraph). `reference.detail()` no
  longer pre-wraps at 72 columns, and float wrapping rebalances short trailing
  rows so a lone word such as "is" is not orphaned. A stray doubled space from
  call-like atoms in the float wrapper is also fixed. Regressions cover the
  generated data, `fm` /`fmdecay` floats and narrow float output.
- Opening a pattern with `S` after widening the sidebar no longer leaves a
  one-column code window. The split now reserves at least 20 columns for each
  code pane, taking the space back from an overly wide sidebar before the edit.
  A regression covers both pane widths after a wide sidebar drag.
- Setting-value and custom-map input prompts now use a sidebar-owned one-line
  float with `<Esc>` /`<C-c>` cancel and `<CR>` confirm, instead of relying on
  the user's `vim.ui.input` provider. Cancelling at either custom-map prompt now
  adds nothing (previously Esc on the display-name prompt accepted the default).
  Regressions cover both cancel paths and an unchanged setting.
- Clicking the sidebar's pinned header overlay no longer focuses its two-line
  window. The overlay is now non-focusable with mouse events passing through to
  the real split, and a click still reported against it is routed to that split,
  so scrolling cannot move the tab row out of a two-line float while the sidebar
  sits frozen behind it. Pinned tab clicks and content scrolling still work. A
  regression covers the overlay config, a separator click, and scrolling.
- Selecting a network sample map in the sidebar now opens only a non-focusing
  float beside the sidebar instead of a code-window scratch buffer. The float
  shows the map's `samples('<url>')` call and closes with `q` or `<Esc>`; local
  samples and synths keep the code-window snippet behavior. A regression checks
  no scratch buffer is created, focus stays in the sidebar, and the float
  carries the copyable call.
- Selecting a sound in the sidebar's Sounds section no longer replaces the
  sidebar window with a dead scratch buffer. The snippet now opens in the code
  window with a `q` mapping back to the sidebar, and each row inserts something
  usable: local samples and offline synths get a playable pattern, and network
  sample maps get `samples('<url>')` plus a note that the map is already
  registered by the hidden runtime (ADR-0031). Nothing is evaluated or fetched
  by the sidebar. A regression checks the sidebar window keeps its buffer, the
  snippet lands in the code window, map names are not pasted as sound names, and
  `q` returns to the sidebar.
- The sidebar Settings section no longer mirrors the Web REPL `Appearance` group
  (theme, font family, font size, keybindings and panel position). Only the
  Audio, Editor and Behaviour groups remain; `More Settings`, `Reset Settings`
  and the other controls are unchanged. A regression checks the group and its
  rows are gone.
- The sidebar no longer draws a second `Press ? for help` footer at the end of
  its content. Only the overlay pinned to the bottom of the window remains, so
  the help hint does not follow the last line as the catalogue changes. A
  regression checks the content buffer has no footer rows while the pinned
  overlay is unchanged.
- Clicking another window while the cursor is in the sidebar now moves focus and
  the cursor to the clicked line, as Neovim does normally. Neovim resolves mouse
  mappings from the buffer holding the cursor, so the sidebar's buffer-local
  `<LeftMouse>` mapping intercepted clicks aimed at other windows and suppressed
  the default mouse action; it now forwards those clicks to the window under the
  pointer. A regression covers clicking a code buffer while the sidebar is
  focused.
- `:StrdlInfo` (the sidebar's "Info and health" row) no longer shows a
  notification that vanishes before it can be read. The report now goes to the
  quickfix list by default — opened automatically, like `:StrdlLogs` — or to a
  named scratch buffer when `ui.logs = 'scratch'`. A regression checks the
  report is persistent and that the info table is still returned.
- The "Inline visuals" and "Image backend setup" sidebar guides now open in the
  code area to the left of the sidebar instead of covering it. They are
  editor-relative, capped at the space beside the sidebar, and wrap at that
  width; focus and `q` behaviour are unchanged. A regression checks both floats
  stay clear of the sidebar.
- The sidebar's "Help reference" row no longer fails with
  `E149: No help for strdl.txt`. `doc/strdl.txt` now declares the `*strdl.txt*`
  tag, and the action regenerates the plugin's helptags on demand (dev checkouts
  have none) before opening `:help`, with a direct-file fallback for read-only
  installs. A regression covers opening the reference as a help buffer without
  an error.
- Reference floats now colour dotted argument names such as `options.onSchedule`
  (the REPL `repl` entry) and `config.*` keys, instead of only the first
  argument
  line. The argument-key pattern accepts dots; a regression covers every entry
  with dotted parameters.
- The current-note mini-notation extmarks work again for plain patterns. The
  native helper stream that carries `pattern_events` source ranges was started
  only when the evaluated code contained a graphics widget, so a buffer with
  just
  `note("c4 e4")` never produced the events the highlight consumes. The stream
  now starts on every evaluation while visuals are enabled, before the image
  backend check, since the decoration needs neither a widget nor an image
  backend. A regression checks that a widget-free evaluation still starts the
  native stream; a real helper run confirms two token extmarks on
  `note("c4 e4 g4 b4")` (previously zero).
- Four sidebar manual-checklist failures are addressed. Resources guides open
  in non-focusing floats (q returns to the sidebar) instead of repurposing the
  code window; dragging the sidebar's left edge now resizes it; methods with no
  documented example get a minimal generated chain call from their argument
  types when `i` is pressed; and `:StrdlReference` uses a built-in incremental
  fuzzy float picker with a method-detail preview when Telescope is absent,
  keeping `<CR>` and `<C-i>` actions. Regressions cover all four paths.
- Sidebar tab clicks now work in a real Neovim session. `getmousepos()` returns
  `line` /`column`, not `lnum` /`col`; the handler accepts both and a regression
  uses the real keys. Opening `/` and pressing Enter without editing now clears
  the filter instead of reapplying the last query; filter changes refresh the
  method hover immediately, and leaving the prompt leaves insert mode so the
  sidebar no longer stays editable after a search.
- Reference float fields are easier to scan: entry tags now sit right-aligned
  and coloured on the same line as the `# title` (falling back to their own line
  when they do not fit), a blank line follows `Synonyms:`, `## Arguments` keys
  and value types use distinct highlight groups while descriptions stay plain,
  and a blank line separates the arguments from `Returns`, whose label and type
  are coloured like an argument key and value. Regressions cover the tag
  placement and colour, both separators, and the coloured argument and return
  ranges.
- Examples shown under `## Examples` in sidebar detail, hover, and reference
  popup floats now receive Strudel Tree-sitter highlighting, not just the
  dedicated example float. The prose around them is still parsed as
  documentation; when the pinned parser is unavailable the snippets stay plain
  text. A regression covers the captured highlight group on the example line.
- Strudel files in the sidebar now show the `🌀` swirl even when
  nvim-web-devicons is installed. devicons has no `strudel` /`strdl` entry, so
  the previous `default = true` lookup returned its generic file icon and masked
  the built-in glyph. File and method rows now use a strict lookup, so a real
  user icon override still wins, `.mjs` reference methods keep their devicons
  icon, and the built-in swirl is used only when devicons has no specific entry.
- Offline reference entries no longer render as malformed run-on text. The
  v2 generator now converts the REPL's HTML prose into structured plain text:
  paragraphs and list items keep their line breaks, inline `<code>` tags no
  longer leave spaces before commas (for example `c, bb` instead of `c , bb`),
  and HTML entities are decoded. Code examples are kept verbatim so Strudel
  alternation such as `.n("<0 1>")` survives, and the renderer wraps each source
  line separately instead of reflowing the whole description. Regressions cover
  the generated data and the Neovim detail view.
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
  stopped through a helper that accepts both numeric ids and `vim.defer_fn` 's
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
- Two notes from the first sidebar manual run are addressed. The word popup now
  uses a markdown heading and blank-line-separated Params, Aliases, and Examples
  sections instead of a flat list. Selecting a Resources entry now opens its
  guide in the code window instead of replacing the sidebar buffer, and guide
  buffers have `q` / `<Esc>` mappings that close them and return focus to the
  sidebar. Failures-first regressions cover both: the focused sidebar spec moved
  from 15 passed / 2 failed to 17 passed / 0 failed. Human re-review of S002 and
  S004 is still pending.
- Fixes from the fourth `make spectrum-parity` human run (5 pass, 1 fail): the
  silent spectrum baseline now uses the configured `pos` instead of mid-canvas,
  so it agrees with the bar reference line when audio starts. The default
  baseline sits at 0.75, matching the pinned fscope geometry; `pos` now changes
  the silent PNG hash in the opt-in matrix.
- Fixes from the third `make spectrum-parity` human run (3 pass, 1 fail): the
  `min` /`max` operator case now uses a `-120..-60` dB window inside the signal
  range, so it visibly raises bar heights and reveals more bins instead of
  producing no bars. A deterministic regression test asserts the height change;
  a live probe measured 22 active bars at 50px versus 3 at 19px for the default
  window.
- Fixes from the second `make spectrum-parity` human run (21 pass, 2 fail):
  invalid `scale`, `pos`, `lean`, `min` or `max` now fall back to documented
  defaults instead of producing zero-height invisible bars, and the dense-signal
  case uses two explicit chords with rests so its check matches the
  frequency-snapshot contract instead of a note-event waterfall. Deterministic
  regression tests cover the fallback geometry; live probes and both opt-in real
  checks are green.
- Analyser widgets with options now attach their analyser. The pinned REPL
  widget wrapper takes `(id, options, pattern)`, but the source rewrite injected
  `id` into an options object left in argument one, so upstream used the object
  as the analyser id and rendered only a baseline. Options-only `_scope()` and
  `_spectrum()` calls are now rewritten to `(numericId, options)`; explicit
  numeric and object ids are honoured. A deterministic regression test asserts
  the exact rewrites, and both spectrum opt-in real checks were re-run green.
- Fixes from the first `make punchcard-parity` human run (23 pass, 3 fail, 1
  skip): `hideNegative` is now applied to punchcard haps by the hidden page,
  matching the piano-roll wrapper; the fill/stroke parity cases now set explicit
  bright colours because the pinned painter uses `active` /`inactive` for stroke
  colour and `stroke` only enables stroking; and the smear case now states that
  its trails require a running set, which this refresh-only walk does not start.
  The hidden page also keeps a persistent canvas per widget when `smear` is set
  (reset on each evaluation), so trails accumulate in live sessions rather than
  being discarded with each frame. Real captures confirm outlined notes and a
  filled active note.
- Fixes from the first full `make pianoroll-parity` human run. Images now
  disappear when their source line scrolls out of view and reappear when it
  returns, instead of piling up at the top of the buffer. Widget capture
  truncates the expression at the graphics call for the piano-roll only, so a
  trailing `.color()` no longer recolours its frame while painter-based widgets
  such as punchcard still honour it. Reserved-row extmarks now track line
  insertions above the pattern, so frames follow their source line after edits
  without a re-evaluation. The option-stress case uses a Strudel-valid quoted
  colour (upstream rejects commas/parentheses inside quoted object values), the
  parity session disables soft wrap so long option calls do not put a frame on
  top of their own continuation, and `:StrdlStart` after `:StrdlQuit` now builds
  a fresh session instead of reusing a permanently closed provider. The command
  comment explains the quit/start ordering.
- Native images no longer leak into another tmux window. Kitty placements belong
  to the outer terminal, so switching tmux windows left frames visible there; on
  `FocusLost` the renderer now deletes only its own image ids and keeps the
  frame records, and on `FocusGained` it retransmits them. Renders while
  suspended are held until focus returns. Requires tmux `focus-events on` (the
  default here).
- Parity note visuals are now visible and outlined. The case patterns applied
  `gain(0.02)`, which the painter maps to `globalAlpha` and made every note 2%
  opaque; because parity cases are refresh-only, the gain was unnecessary and
  has been removed from all three parity catalogs. A shared test config now
  fills notes in high-contrast colours with a bright stroke and leaves the
  active note unfilled (`fillActive: false`), so its outline is visible against
  filled neighbours after downscaling to terminal cells. Deterministic catalog
  tests assert both properties, and a real hidden-engine capture was inspected
  visually.
- Inline image placement now aligns with the pattern text. `placement()` used
  column one instead of `screenpos().col`, so line numbers and sign columns
  shifted frames several cells left of their source line (verified in a real
  tmux TUI: `screenpos().col = 5`, CUP column now 5). Parity case buffers now
  put the pattern on the first line and the instructions after it, so a short
  terminal window no longer scrolls the pattern out of view before the first
  render; all three parity scripts and their deterministic catalog tests cover
  this. The user re-ran `P002-baseline` and `P010-cycles` and both passed.
- LSP-formatted `.strudel` buffers no longer break graphics calls. The formatter
  turns a chained call into several physical lines, but the hidden page and the
  text detector scanned line by line:
  `note(...)\n  .gain(...)\n  ._pianoroll({ ... })` produced an invalid
  `stack(...)`, failed evaluation, and lost options such as `vertical`. Added
  the pure `runtime-helper/public/logical-source.mjs` scanner, made
  `combinePatternLines`, widget capture, analyser-id assignment, and Lua text
  detection work on whole logical statements, and added deterministic and
  real-engine regressions. `make real-pianoroll-matrix` now asserts that a
  formatter-style multi-line call renders the same PNG as its single-line
  equivalent.
- Current-note highlighting now works in multi-line buffers and in real
  sessions. Three causes were fixed: `source_map.setup()` was never called by
  `setup()`, so no eval anchor was ever recorded; helper `source_range` offsets
  referred to the generated `stack(...)` program rather than the buffer, so they
  landed in comments or the wrong columns (now translated by
  `runtime-helper/public/source-offset-map.mjs`); and `pattern_events` arrive in
  a fast event where `source_map` buffer lookups are forbidden, so ingestion is
  deferred to the main loop. Verified end to end with
  `tests/fixtures/inline/multiple.strudel`: seven extmarks on `c4`, `d3`, `bd`,
  `hh`, `a4`, `e3`, `d3` at their exact source columns.
- The currently sounding note is now highlighted like the Strudel REPL. A
  standalone `visual.source_highlight` bridge (on when visuals are enabled, no
  Editor Engine requirement) underlines and bolds the exact mini-notation token
  in the note's colour; it filters to active haps, uses the helper's precise
  per-token source ranges, picks the earliest onset per token, and clears on
  stop/disconnect. The hidden page also emits active sustained haps and leaves
  `fillActive` at the pinned painter default so the sounding canvas note is
  outlined instead of filled. Added
  [ADR-0045](docs/adr/0045-current-note-source-highlight.md) and deterministic
  coverage in `tests/visual/source_highlight_spec.lua`; `:StrdlVisual off`
  clears the decoration.
- `_pianoroll()` now applies the upstream wrapper options that the raw
  `@strudel/draw` painter skips. `cycles`, `playhead` and `overscan` derive the
  helper's query window (instead of a fixed four-cycle span), and `hideNegative`
  drops negative-onset haps before the frame is painted. The `id` tag filter
  stays deliberately unused because each widget already has its own captured
  pattern. Added the pure `pianoroll-window.mjs` helper with deterministic unit
  tests, hidden-page contract assertions, and a `hide-negative` pixel-hash case
  to the opt-in 41-case matrix.
- `_pianoroll()` settings now reach the captured frame. The hidden page
  re-invoked painters with only `{ id }`, so every settings case produced the
  same PNG; per-widget capture now keeps the options object and forwards it to
  the raw draw painter, with a 41-case opt-in matrix asserting visible settings
  change the frame. The painter's `id` tag filter is deliberately not forwarded
  because captured haps carry no matching tag. Option parsing also handles
  quoted commas and parentheses, and no longer truncates a call body at a `)`
  inside a quoted color. Off-screen widget frames stay tracked and place on
  scroll instead of emitting a failure notice.
- Native inline visuals now render inside tmux. Neovim's `vim.ui.img` sends bare
  Kitty APC sequences, which tmux consumes even with `allow-passthrough on`; the
  renderer now wraps its own `set` /`del` UI sends in tmux DCS passthrough.
  Cursor-anchored placements are also shifted by `#{pane_left}` /`#{pane_top}`,
  so images appear inside the Neovim pane instead of at the terminal's top-left,
  and a failed pane query keeps the last known offset instead of snapping to
  column one. A top `pane-border-status` title row is also added so frames sit
  below their source line rather than on top of it. The wrapper stays installed
  for the session so `vim.ui.img` 's own `VimLeavePre` delete-all is forwarded
  too; earlier sessions could leave unwrapped ghosts in the outer terminal.
- Animated widgets now actually update their pixels. `vim.ui.img.set(id, opts)`
  only repositions an existing image and never transmits new bytes, so changed
  frames were silently showing the first frame forever; the renderer now
  transmits changed PNG bytes as a new image and deletes the previous one, while
  unchanged frames only reposition. Multiple graphics calls in one buffer now
  reserve virtual rows below their own source line, so a later source line is
  pushed down instead of being covered by the previous image; extmarks are
  released when an image is cleared. New corpus fixtures cover two piano-rolls,
  two calls on one line, mixed widget heights, and blank/comment spacing. The
  opt-in `make real-native-img` check validates the wrapped bytes. Outside tmux
  the native API is unchanged; direct Ghostty/Kitty sessions never take this
  path.
- Scope and spectrum widgets now emit a flat baseline frame without audio
  consent or when their analyser is silent, so a stale buffer cannot keep
  drawing a waveform after the set stops. Each occurrence gets a stable analyser
  id in both the playing and captured patterns, and the upstream painter
  receives it as an options object, so each widget reads its own line rather
  than sharing analyser 1.
- Every pianoroll visual now highlights the note playing at the current cycle.
  Captured haps are shifted into the current cycle and the painter receives the
  cycle position, replacing the fixed four-cycle window that left the active
  note off-canvas except by coincidence.
- Editing a pattern and re-evaluating now refreshes the same inline image in
  place. Reusing a stable image.nvim id keeps the backend object and its
  reserved rows, and a new frame sequence invalidates only the backend transmit
  cache instead of clearing the placement, so pixels update without the
  delete/display gap that caused flicker; the previous recreate path could leave
  an old pianoroll frame after notes were removed.
- Multi-widget `.strudel` buffers no longer show the same mixed frame under
  every graphics line when evaluation is refresh-only: the hidden page now
  captures each graphics line's own pattern regardless of `autostart`, and uses
  the pattern returned by `repl.evaluate`. This also keeps each frame's canvas
  height tied to its own notes instead of the stacked buffer. Repeated calls to
  the same widget now route each frame only to its matching occurrence anchor
  instead of repainting every anchor of that type. The opt-in real inline check
  asserts per-line and per-occurrence widget keys.
- `:StrdlVisual on` now enables the runtime image and source-range bridges that
  `visual.enable = false` left disabled at startup. Previously `:StrdlVisual on`
  after `:StrdlStart` only installed autocmds, so no `visual_image` events were
  subscribed and no inline frames rendered; disabling now shuts both bridges
  down and clears images.
- Inline canvas frames no longer cover the Strudel line that calls
  `_pianoroll()` or `_punchcard()`: `image.nvim` placements now use
  `render_offset_top = 1`, shifting the frame below its source row while
  reserving the matching virtual row.
- The sidebar tab row no longer raises
  `attempt to perform arithmetic on field 'col'` when `getmousepos()` returns no
  position fields, and every row now has an immediate LSP-style markdown hover
  on cursor movement or `K`, placed beside the left edge of the sidebar instead
  of on top of it: reference methods show their description, params, aliases,
  and examples, while patterns, sounds, resources, toggles, and tabs show their
  own details. The hover title omits the `strdl reference:` prefix and is
  bold/colored with the `StrdlHoverTitle` highlight. Reference rows now show
  method names only; descriptions appear in the hover. The sidebar is a normal
  right-hand vertical split, resizable with `:vertical resize`, `<C-w>>`
  /`<C-w><`, mouse drags, and `+` /`-`.
- `:StrdlReference` no longer fails with `attempt to index field 'sidebar'`: the
  public `strdl.sidebar` namespace is exported and the command delegates through
  it, matching the rest of the command/API surface.
- The Strudel sidebar now follows the image-only visual contract: its Resources
  entry opens current inline-visual guidance instead of the retired
  `:StrdlVisual*` command, the image-backend guide no longer claims a
  native-text default or recommends Kitty/Sixel/ueberzugpp/tmux placeholders,
  and the Live set section shows up to three recent evaluations. No default
  mapping was added; the later default-on decision is recorded separately above.
- LSP diagnostics now resolve the client namespace safely on Neovim 0.13:
  namespace lookup is guarded and falls back to the registered `nvim.lsp.*` /
  `vim.lsp.*` name, so a failed `vim.lsp.diagnostic` load cannot break attach or
  leave later requires poisoned. The deterministic fake LSP client now includes
  the fields Neovim 0.13 touches while loading that module.
- `:StrdlBootstrap` / `make bootstrap` now detects a stale installed LSP by
  reading its package version and reinstalls the pinned build; previously any
  existing executable was reported ready even when it was 1.3.0 versus the 1.4.0
  pin.
- Hidden Chromium is no longer launched with Playwright's default `--mute-audio`
  flag. Audio still requires an explicit per-session grant via
  `:StrdlEnableAudio` / `strdl.grant_autoplay()`, but once granted the Web Audio
  output is no longer silenced at the browser level. Restart an already-running
  session so the helper relaunches Chromium with the corrected launch options.
- Dev launchers (`make dev-nvim`, `make dev-session`, `make visual-session`) now
  validate browser candidates with `--version` before setting `CHROMIUM_PATH`,
  so a broken `chromium` wrapper or a missing inherited env var no longer leaves
  the runtime in `browser_unavailable` / `state: error`.
- The hidden engine now reports Strudel evaluation failures back to the client
  instead of returning `ok: true` with a silent no-op; full sample support is
  provided by network sample maps while synth sounds still work offline.
  Multi-line buffers now stack their standalone expression lines, so every
  pattern line plays instead of only the last one.
- Inline visuals now use Neovim 0.13's built-in `vim.ui.img` instead of
  `image.nvim`; [ADR-0044](docs/adr/0044-native-image-backend.md) supersedes the
  renderer choice in ADR-0041. `image.nvim` code, config values, docs, tests,
  and the local dotfiles fork were removed. Neovim 0.11/0.12 keep audio and
  editing with one notice and no visuals. The renderer uses PNG bytes,
  screen-row placement with refresh on scroll/resize/window changes, and
  per-widget image ids. The earlier stabilization work (fps 6,
  `fillActive: true`, per-line patterns, per-widget keys, note-scaled canvas
  height) is retained.

### Added

- Added the opt-in `make pianoroll-parity` progressive human test walk: 27 cases
  in six tiers (baseline, single options, combinations, multiple widgets,
  edit/lifecycle, and a final stress tier), driven by
  `scripts/pianoroll-parity.mjs` and documented in
  `docs/PIANOROLL_PARITY_MANUAL.md`. It opens each case in the controlled visual
  session, records pass/fail/skip/note verdicts in a gitignored local JSONL log,
  and supports `--only`, `--tier`, `--stress`, `--resume`, and `--no-launch`.
  `tests/helper/pianoroll-parity.test.mjs` gates the catalog, ordering,
  filtering, case buffers, and deterministic listing without a terminal or
  browser. The visual checks themselves are executed by the user, never by
  `make verify` or CI.
- Added two buffer-local quick-start mappings in Strudel buffers: `<leader>ss`
  starts the runtime and grants audio consent in sequence, and `<leader>sl`
  additionally enables inline visuals. Both wait for the runtime to reach ready
  before requesting consent, and the keypress itself is the explicit gesture;
  `<leader>sE` and save-triggered eval remain the evaluation paths. The mappings
  are installed on Strudel `FileType`, so they work even when the language
  server does not attach; LSP attach only adds the capability-gated mappings.
  Enabling visuals from the chained consent callback is deferred to Neovim's
  main loop, because helper control callbacks are fast events where autocmd APIs
  are forbidden.
- Added a curated `tests/fixtures/inline/widgets/` corpus: one case per graphics
  method, simple two- and three-widget combinations, and stress cases with five,
  seven, and repeated widgets. Deterministic specs assert method coverage,
  combination descriptors, and per-occurrence source rows; the files are also
  available for manual checks with `make dev-nvim <file>` or
  `make visual-session`.
- Save-triggered evaluation is on by default (`runtime.eval.on_save = true`;
  `:StrdlToggleSaveEval` disables it). Saving a Strudel buffer evaluates the
  whole buffer with manual eval semantics, so consented playback updates on save
  while typed auto-eval remains refresh-only. Added
  `strdl.set_save_eval/toggle_save_eval/save_eval_enabled` and tests for the
  gate, non-Strudel buffers, and command delegation.
- [ADR-0043](docs/adr/0043-tabbed-native-sidebar.md): the Strudel sidebar, now
  enabled by default, has a clickable five-tab row for `patterns`, `sounds`,
  `reference`, `console`, and `settings`. Patterns lists trusted local
  `.strudel` /`.strdl` files without evaluating them; sounds lists local
  samples, offline synths, and display-only network sample maps registered by
  the hidden page (never fetched by the sidebar); console aggregates status,
  logs, counters, and event schemas; settings exposes a validated, allowlisted,
  session-only `config.set(path, value)` writer: boolean rows toggle, other rows
  prompt, width and `visual.enable` apply immediately, and nothing writes
  config. Switching works with `1` –`5`, `<Tab>`, `<CR>`, or a mouse click on a
  tab. `:StrdlSidebar` is the sidebar command: bare toggles it, `<section>`
  switches tabs, and `<word>` shows a compact bottom-right reference popup.
  `:StrdlReference [filter]` is now the offline reference picker (Telescope or
  `vim.ui.select`) with a method-detail preview and a `<C-i>` mapping that
  inserts the selected method's first example. Hovering a reference row and
  pressing `<CR>` no longer opens a redundant detail window; the hover closes
  with the sidebar and when a pattern is opened. No new dependency, network
  call, config persistence, or default mapping was added.

The following are earlier additions recorded for history. Visual-specific
items are superseded by the image-only removal at the top of this section.

- Full Strudel sample support: the hidden engine registers upstream sample maps
  over the network and evaluates patterns through the `@strudel/web` playback
  instance, so `s("bd sd")` loads samples and renders real audio. Sample files
  are fetched on demand; none are vendored or packaged, and no composition data
  is sent externally. See [ADR-0031](docs/adr/0031-network-sample-maps.md); this
  supersedes the synth-only direction in ADR-0030.
- Inline visual layout: `:StrdlVisual native inline` renders native pattern text
  as extmark virtual lines below the evaluated code line, with
  `visual.inline.max_lines` and `visual.inline.show_header` configuration. It is
  a code-derived native approximation, not pixel or full web-REPL parity
  (ADR-0033); it never mutates the source buffer or opens a window, and rejects
  PNG sources that cannot render in virtual lines. The widget is derived from
  the evaluated mini-notation on `StrdlEvalPost`, with live `pattern_events`
  replacing it when available.
- Animated inline graphics parity for Strudel's six REPL widget methods: ABI 15
  parser detection with a text fallback, a bounded event/analyser contract under
  `strdl/1`, a playhead and active-step renderer for `_pianoroll` /`_punchcard`,
  pitch-class and spiral views, analyser text views for `_scope` /`_spectrum`,
  labels and colour mapping, and per-event source-range highlighting.
  `editor.runtime_visual` is on by default; `reduce_motion` freezes sweeps. See
  ADR-0033, ADR-0034, and
  `docs/archive/plans/INLINE_ANIMATION_PLAN.md`. No new dependency or
  image backend was added.
- Inline look parity with the pinned Strudel REPL: helper-derived cycle/phase, a
  four-cycle keyboard-style `_pianoroll` / `_punchcard` grid, C2 pitch-wheel and
  time-derived spiral views, analyser-driven `_scope` / `_spectrum`, and
  expression-end widget placement with an outline-style source highlight. Under
  ADR-0035 the hidden page calls the pinned Strudel painters through a bounded
  fake 2D context and emits an additive `visual_geometry` event; no pixels,
  visible browser, image backend, or new dependency is introduced, and the local
  renderer remains the fallback. See
  `docs/archive/plans/INLINE_LOOK_PARITY_PLAN.md`; pixel
  fidelity and canvas antialiasing remain non-goals.
- Inline draw images now actually render. Helper stdout callbacks are fast
  events where `nvim_buf_is_valid` is forbidden; the runtime visual handler now
  defers those events to Neovim's main loop, so `image.nvim` is called instead
  of silently failing with E5560 and leaving only ASCII frames. A regression
  test covers the deferred path.
- A manual `:StrdlEval` without an audio grant now falls back to refresh-only
  instead of failing outright, so inline pattern events, motion, and
  `@strudel/draw` canvas frames work without `:StrdlEnableAudio`. Audio still
  requires explicit per-session consent; see the ADR-0012 amendment.
- Draw canvas frames are now the default inline visual when `image.nvim` is
  available (`visual.inline.image_backend = 'image.nvim'`); native ASCII text is
  used only as a fallback. A rendered pixel frame suppresses the quantized text
  for that widget, so images and ASCII no longer overlay. No float window is
  used by evaluation-driven visuals; managed draw windows remain explicit via
  `:StrdlVisual draw <layout>`. See the ADR-0036 amendment.
- [ADR-0040](docs/adr/0040-strudel-resource-sidebar.md): opt-in native
  right-hand Strudel resource sidebar via `:StrdlReference [word]`, with
  Current, Reference, Resources, and Live set sections. It reads the offline
  reference data directly, needs no third-party plugin, never takes focus when
  opened, and copies examples to scratch buffers without evaluating them.
  Optional `follow_cursor` is off by default.
- [ADR-0039](docs/adr/0039-offline-strudel-reference-data.md): opt-in offline
  Strudel function reference for editor hover. `@strudel/reference@1.2.2` is
  vendored with its AGPL license, a filtered 451-entry dataset is generated by
  `make reference-refresh`, and `editor.providers.reference = true` appends
  bounded context to `strdl.editor.hover()` without replacing LSP hover,
  contacting the network, or adding a required dependency. No `strdl/1` change.
- Real-canvas inline frames for draw-backed widgets, under
  [ADR-0038](docs/adr/0038-real-canvas-inline-frames.md): the hidden page calls
  pinned painters on a real offscreen 2D canvas and emits the additive
  `visual_image` event with a local PNG path plus `width`, `height`, and
  `source = 'canvas'`. `image.nvim` is the only opt-in backend; native text
  stays the default and the fallback, `reduce_motion` /`no_color` suppress
  pixels, and no pixel bytes enter `strdl/1`. A new plugin-specific `_animate`
  inline widget drives upstream `Pattern.animate` from the helper frame clock
  with a bounded native fallback. No new dependency or visible browser. See
  `docs/archive/plans/REAL_CANVAS_INLINE_PLAN.md`.
- Developer workflow: `make dev-session` opens an isolated interactive Neovim
  session with a local Hydra/draw demo, and `make install-runtime` is the opt-in
  install for helper dependencies and vendored Strudel/Hydra assets. Neither
  runs during `setup()` or the required gate.
- Developer workflow: `make sidebar-manual` (`scripts/sidebar-manual.mjs`) walks
  the seventeen-case R-73 sidebar UX checklist, opening each case with
  `scripts/sidebar-session.sh` and logging human pass/fail/skip/note responses
  locally. It is opt-in and never part of the required gate.
- Developer workflow: `make dev-nvim` (`scripts/nvim-dev.sh`) launches Neovim
  with the user's own config while forcing this checkout's `strdl.nvim` over a
  published copy; plugin managers still call `setup()` with their configured
  options. `NVIM_ARGS` forwards extra Neovim arguments, and no config or data
  file is changed.
- Dedicated `ux` and `session` test layers: `tests/ux/` covers the tutorial,
  dashboard, text objects, statusline tokens, and history presentation, while
  `tests/session/` covers opt-in persistence, named-session isolation, and
  `VimLeavePre` cleanup with a stubbed data directory. `tests/run.sh` now runs
  both layers in the required gate; the full deterministic suite passes 251
  checks across 36 specs.
- P1/P2 scope expansion for `v1.0.0`: documented statusline tokens (R-10),
  fresh-install health hints and quick start (R-07), lazy/packer recipes and
  migration policy (R-08), `make helper-refresh` (R-09),
  real-I/O/cleanup/consent decisions (R-12–R-14), and ADR-0027/ADR-0028 for
  language-tooling and visual/export evolution (R-15–R-23). A fresh advisory
  perf run is recorded in `docs/TEST_PLAN.md`; deferred non-goals R-24–R-33
  remain out of scope.
- Phase 4 (v1.0.0 gate): opt-in advisory Windows CI job added; required
  Linux/macOS Node 24 matrix unchanged. Node 26 and nightly remain advisory with
  a documented rationale in `docs/RELEASE.md` (R-04).
- Phase 3 (v1.0.0 gate): ADR-0025 completes the license/provenance audit (atlas
  excluded until licensed), and ADR-0026 records privacy/security boundaries.
  `docs/RELEASE.md` adds dependency install/update/rollback guidance; health
  reports version mismatches with recovery steps (R-03, R-35, R-36).
- Phase 2 (v1.0.0 gate): `tests/run.sh` isolates `XDG_CONFIG_HOME`
  /`XDG_DATA_HOME` and uses `-i NONE` (R-06). A real `make bootstrap` installed
  the pinned LSP/parser under `stdpath('data')/strdl`; opt-in real LSP and ABI
  checks then passed against the installed `1.2.1` /`2.1.0` artifacts (R-02,
  R-01), with evidence in `docs/TEST_PLAN.md`.
- Phase 1 (v1.0.0 gate): ADR-0024 defines stable, opt-in-stable, and
  experimental API tiers with deprecation rules. `docs/RELEASE.md` adds a
  tested-vs-advisory compatibility matrix, a `v0.1.0` → `v1.0.0` upgrade guide,
  and a release artifact checklist. Health now reports editor conflicts without
  auto-fixing (R-37); docs consistency is guarded by
  `tests/unit/release_spec.lua` (R-05).
- [`docs/ROADMAP.md`](docs/ROADMAP.md) now owns all future improvements,
  deferred items, and production-readiness exit criteria.
  [`docs/IMPLEMENTATION_PLAN.md`](docs/IMPLEMENTATION_PLAN.md) is the completed
  WP0–WP13 record; `SPEC.md` and `AGENTS.md` point to the roadmap instead of
  duplicating it. Stale "tutorial stub"/"WP12 pending" wording in current-state
  docs was corrected.
- [ADR-0023](docs/adr/0023-opt-in-tooling-bootstrap.md): opt-in
  `:StrdlBootstrap` / `strdl.bootstrap()` and `make bootstrap`. With
  confirmation, they install the pinned LSP into `stdpath('data')/strdl/npm` and
  build the pinned parser; a bootstrapped server is then found automatically. No
  install happens in `setup()`, nothing is bundled, and deterministic specs use
  injected runners.
- Portable dev workflow: `make dev-config` (`scripts/local-dev.sh`) generates a
  standalone init file using published npm packages and pins read from
  `config.lua`; no sibling checkout, install, build, or vendoring is required.
  `docs/LOCAL_DEVELOPMENT.md` documents the fresh-machine steps and optional
  manual checkout overrides. `tests/unit/dev_config_spec.lua` guards against
  local paths returning.
- [ADR-0022](docs/adr/0022-upgrade-package-pins.md): upgraded compatibility pins
  to published `strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`, kept
  conservative LSP capability gating, and synced `highlights.scm` to the
  official 2.1.0 captures with the local method-call priority tweak.
  `strudel-formatter@0.1.0` and `strudel-atlas@0.1.0` are documented as related
  versions only.
- WP11: local-only WAV, PNG, and redacted JSONL event-log export behind explicit
  `runtime.io.export` gates, with client/helper path containment and WAV audio
  reinitialization.
- WP11: opt-in OSC/WebMIDI configuration, validated `runtime.audio` knobs gated
  on the handshake-reported `@strudel/web` version, public `strdl.export_*` /
  `strdl.configure_*` APIs, and thin `:StrdlExport*` / `:StrdlConfigure*`
  commands. All external I/O is off by default.
- WP10: data-only `.strdl/config.json` discovery with explicit `setup()` >
  project > defaults precedence, non-fatal rejection of unsupported versions and
  executable/unknown keys, and structured `StrdlLog` reasons.
- WP10: deterministic snippet entries with stable `snippet:` ids, `// @strdl`
  metadata (`-- @strdl` compatibility alias), session-scoped external-path trust
  via `strdl.workspace.accept_external(path)`, and bounded versioned
  recents/favorites under `stdpath('data')` with `workspace.store_state = false`
  as the opt-out.
- WP10: local sample browsing with stable `sample:` ids through
  `strdl.samples('local:', opts)`, `strdl.samples_available(opts)`,
  `:StrdlSamples [filter]`, and the `strdl` Telescope `samples` export, sharing
  the snippet picker/fallback with no remote fetch or auto-evaluation.
- WP9: vendored `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` locally with
  their AGPL licenses, mapped the hidden page to local assets, exposed
  `initHydra` /`clearHydra`/`H` with a same-origin `src`, and tagged the Hydra
  canvas for source-aware capture. See
  [ADR-0021](docs/adr/0021-hydra-local-assets.md).
- WP9: added `make real-engine-hydra` and `tests/unit/hydra_spec.lua`; the
  opt-in real check captured a 160x90 Hydra PNG frame from the hidden local
  engine with no network fetch.

### Fixed

- Native inline visuals now receive live `pattern_events`: the bundled page
  stores the pattern returned by the REPL on evaluation, and the helper queries
  it on each capture tick. The inline widget updates its cycle header over time
  and anchors below the last line of the evaluated range.
- Autoplay consent now calls `initAudio()` in the hidden engine, so Web Audio is
  initialized when `:StrdlEnableAudio` is granted. Actual audible output still
  requires a working system audio device.
- Runtime events and eval UI cleanup emitted from the helper's stdout callback
  are deferred when Neovim is in a fast event context, avoiding `E5560` during
  `start()` and `:StrdlEval`.
- `:StrdlEnableAudio` now reports runtime-not-ready and other errors instead of
  silently discarding them; the controlled dev session exports `CHROMIUM_PATH`
  for a system browser and starts the hidden runtime automatically.
- Health reporting resolves the configured `lsp.cmd` executable and reads the
  server version from package metadata instead of invoking `--version`, which
  the published server does not implement and which could start a stdio session
  that never exits.
- WP10: accepted directories now authorize descendant files, `deny` mode refuses
  explicit acceptance, and symlinks resolve before trust comparison.

## [1.0.0] - 2026-12-15

Published on 2026-12-17 at release commit `9ac5298` (run `50039003366`) after
green required CI and explicit approval (ROADMAP R-75). Prepared from the
v0.1.0 baseline; no tag, push or publication was automatic.

### Added

- Native `vim.ui.img` inline visuals for real `@strudel/draw` canvas frames on
  Neovim 0.13+, with tmux DCS passthrough and no visible browser window. The
  `image.nvim` renderer, pins and local patches are removed (ADR-0044).
- A five-section tabbed sidebar (`patterns`, `sounds`, `reference`, `console`,
  `settings`) with a folded workspace tree, local git and diagnostic markers,
  non-focusing file previews, display-only network sample-map names, web-REPL
  settings parity, optional devicons and bounded recent-eval lines. The full
  S001–S030 operator checklist has passing verdicts (R-73/R-84/R-92).
- The offline reference catalogue covers the seven implemented inline visual
  widget methods; the reference picker falls back to a generated chain call for
  methods without a documented example.
- Optional local WAV/PNG/event exports, OSC/MIDI device configuration, named
  sessions with opt-in persistence, onboarding tutorial and dashboard,
  statusline
  helper, and bounded metrics.

### Changed

- Pins advanced to `strudel-lsp-server@1.5.0`, `tree-sitter-strudel@2.1.1`
  (ABI 15), Node 24 in CI with Node 26 advisory, and the vendored
  `@strudel` /Hydra helper assets. `config_version = 1` and the `strdl/1`
  envelope are unchanged; no telemetry is emitted.
- Generated `doc/tags` is no longer tracked or shipped in the release artifact.
  `make docs-tags` regenerates it locally and the sidebar's Help reference
  refreshes tags on demand.
- Sidebar resize now enforces the 36-column minimum on native drags, leaving
  the sidebar closes an open sound float, file previews highlight wrapped source
  without recolouring wrapped comment lines, and the fallback picker marks the
  selected row and inserts with `<C-i>` before the query is committed.

### Known limitations

- Audible playback after `:StrdlEnableAudio` still needs a local Chromium and
  working system audio. The opt-in consent check granted session audio, started
  a short set and an operator confirmed audible output on 2026-12-15 (R-76).
- `vim.ui.img` requires Neovim 0.13+ and has no text fallback. Ghostty+tmux is
  verified; Kitty, WezTerm and iTerm2 remain untested on this machine.
- Windows stays best-effort/advisory. The v1.0.0 visual-matrix and opt-in
  operator
  checks were closed on 2026-12-16 operator attestation (R-78/R-86); their
  per-walk JSONL logs are operator-held. The parity walks for scope, spectrum,
  spiral and pitchwheel have recorded verdicts (R-88/R-89/R-90), while animate
  parity is deferred while upstream `Pattern.animate` is under development
  (R-91). Real external OSC/MIDI device validation was deferred to post-v1.0.0
  under R-79.
- Performance figures are advisory only; no timing budget gates CI. Chromium is
  discovered locally rather than pinned, and post-v1 LSP capabilities remain
  unconsumed.

## [0.1.0] - 2026-11-30

### Added

- WP0/WP1: documentation baseline, `.strudel` /`.strdl` filetype support,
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
- WP4: the opt-in real-engine smoke now asserts a real `draw` /`pianoroll` PNG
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
- WP4: the same smoke captured a valid PNG `visual_frame` for `draw`
  /`pianoroll`
  from bundled local assets, with matching dimensions and byte count, then
  stopped the stream cleanly.
- WP5: `NO_COLOR=1 make real-engine-controls` verified a real no-autostart
  evaluation, client-visible stop cancellation with `control_cancelled`, and the
  `mute` /`stop`/`hush` panic sequence against hidden Chromium; no `eval_error`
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
  and opt-in real hidden-engine verification are recorded in
  `docs/TEST_PLAN.md`.
  WP9–WP13 are post-first-release work and are not claimed here.
