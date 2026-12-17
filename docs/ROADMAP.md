# Roadmap — `strdl.nvim`

**Owner:** this document owns outstanding work, its priorities, and its exit
criteria. It is a living document; completed work is archived.

- [`SPEC.md`](../SPEC.md) owns locked decisions and current behavior.
- [`IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md) is the completed WP0–WP13
  record with its historical verification evidence.
- [`TEST_PLAN.md`](TEST_PLAN.md) owns gating policy and CI.
- [`docs/VERSIONING.md`](VERSIONING.md) owns the semver policy, planned release
  grouping, and the `dev` / `main` branch flow.
- [`docs/adr/`](adr/) owns accepted architectural decisions.
- [`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md) is the
  historical roadmap through 2026-12-09: R-01–R-60, the v1.0.0 gate, and the
  recorded deferrals.
- [`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md) holds
  the completed, superseded and released records from the v1.0.0 readiness
  cycle. Nothing in either archive is reopened by this document.

Do not move roadmap items into the implementation plan or duplicate roadmap
detail in `SPEC.md`. Completed items go to `CHANGELOG.md` and
`docs/TEST_PLAN.md` and, when they change the contract, to an ADR.

## Status and priorities

- `P0`: release blocker. `P1`: high value. `P2`: exploratory /
  upstream-dependent.
- Status: `Proposed` (default), `In progress`, `Blocked`, or `Done`.
- `- [ ]` means outstanding; `- [x]` means exit criteria are met and evidence
  is recorded.
- `Done` requires recorded validation commands and results; implementation
  alone is not completion.
- Each open item lists the remaining steps as sub-items tagged **Agent**
  (deterministic code, tests, docs, or commands) or **Operator** (a human at
  the terminal, a human verdict, or an explicit approval). An item's box is
  ticked only when its sub-items are met and their evidence is recorded.

## Guiding constraints

These come from `SPEC.md` and the ADRs and apply to every item:

- No telemetry; no implicit install/download/build from `setup()` or the test
  gate; tooling provisioning is opt-in via `:StrdlBootstrap` (ADR-0023).
- Hidden/headless runtime by default; audio consent is `false` or `'prompt'`
  plus an explicit per-session grant (ADR-0008, ADR-0012).
- Published artifacts only: `strudel-lsp-server@1.5.0` and
  `tree-sitter-strudel@2.1.1` (ADR-0049); no vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0049).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Outstanding work — v1.0.0 readiness

Only items whose exit criteria are not yet met are listed here. Their recorded
validation evidence stays in [`TEST_PLAN.md`](TEST_PLAN.md). Completed records
from this cycle are in
[`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md).

#### R-75 — Complete the v1.0.0 release artifacts

- [x] **Status:** Done (P0, 2026-12-17). The `v1.0.0` changelog section, helptag
  regeneration, deterministic gate (841/841 checks across 58 specs) and green
  required CI at release commit `9ac5298` (run `50039003366`, attempt 2) are
  recorded in [`TEST_PLAN.md`](TEST_PLAN.md) and [`RELEASE.md`](RELEASE.md).
  The tag and GitHub release are published; no tag or push was automatic.
- **Problem (at proposal time):** the release artifact checklist in
  [`RELEASE.md`](RELEASE.md) was entirely unchecked, there was no `v1.0.0`
  section in [`CHANGELOG.md`](../CHANGELOG.md), and `doc/tags` generation had
  not been verified for the release artifact.
- **Outcome:** an auditable release commit with every artifact and the green
  evidence required by the published contract.
- **Depends on:** R-72, R-73, R-74.
- **Exit criteria:**
  - `NO_COLOR=1 make verify` green on the release commit.
  - `make docs-tags` and `make clean` run; `doc/tags` generates cleanly but is
    gitignored and not shipped as a tracked release artifact.
  - Required CI matrix green at that commit (R-72).
  - `CHANGELOG.md` has a `v1.0.0` section with pins and known limitations.
  - The `RELEASE.md` checklist is ticked and v1.0.0 gate items here are `Done`
    with evidence.
  - Tag created only after the above; no tag or push is performed without
    explicit approval.
- **Evidence/owner:** [`RELEASE.md`](RELEASE.md), [`Makefile`](../Makefile),
  [`CHANGELOG.md`](../CHANGELOG.md).
- Sub-items:
  - [x] **Agent** — Added a `v1.0.0` section to
        [`CHANGELOG.md`](../CHANGELOG.md) with pins and known limitations.
  - [x] **Agent** — Ran `make clean` then `make docs-tags`; at that time the
        tracked `doc/tags` was present and unchanged. On 2026-12-17 it was
        removed from version control and gitignored; [`RELEASE.md`](RELEASE.md)
        owns the current artifact contract.
  - [x] **Agent** — Ran `NO_COLOR=1 make verify` at candidate code commit
        `4637d1c`: 841/841 checks across 58 specs, docs 259 files, types and
        Markdown width clean, health green, `git diff --check` clean; recorded
        in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [x] **Operator** — Required CI green at candidate code commit `4637d1c` in
        run `50034124982` (all four Linux/macOS, Neovim 0.11/stable, Node 24
        jobs; advisory skipped), recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
        The release commit and push need explicit approval.
  - [x] **Agent** — Ticked the remaining [`RELEASE.md`](RELEASE.md) checklist
        entries and closed the v1.0.0 gate items after the CI run and operator
        checks were recorded.
  - [x] **Operator** — Created the `v1.0.0` tag at release commit `9ac5298` and
        published it as a GitHub release after the checklist was complete; no
        tag or push without explicit per-command approval.
#### R-102 — `:StrdlMetadata` command and `<leader>sM` shortcut

- [ ] **Status:** In progress (P1). Requested by the operator on 2026-12-17 for
  v1.0.0 readiness. The agent-side implementation and deterministic evidence
  are complete and recorded in
  [`TEST_PLAN.md`](TEST_PLAN.md#r-102-metadata-command-2026-12-17);
  the operator buffer walk remains. This is an editor command over existing
  data; it does not touch the runtime, protocol, consent or evaluation policy.
- **Problem:** `.strudel` / `.strdl` files can carry the `title`, `tags` and
  `description` keys that `lua/strdl/snippets.lua` already parses from
  `// @strdl key: value` headers, but there is no editor command or shortcut to
  add or update them. Users must know and type the dialect by hand, so songs
  are not self-describing and their metadata is not visible to the snippet
  picker without extra work.
- **Outcome:** `:StrdlMetadata` and `<leader>sM` insert or update a bounded
  `@strdl` header in the current buffer using the exact dialect the snippet
  parser reads. Invocation is explicit and undoable, cancellation is a no-op,
  and no evaluation, dependency, config key or protocol change is introduced.
- **Depends on:** the snippet metadata parser in
  [`lua/strdl/snippets.lua`](../lua/strdl/snippets.lua) (`METADATA_KEYS` and
  `parse_lines`), and the thin-command/keymap contract in
  [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5. No ADR is needed: this is a
  buffer edit behind an explicit command, not a runtime or contract change.
- **Exit criteria:**
  - `:StrdlMetadata` is a thin wrapper over `strdl.metadata(opts)`; `<leader>sM`
    calls the same API and is skipped when already bound, like the other
    `<leader>s*` mappings. No logic is duplicated in the command or keymap.
  - In a Strudel buffer the command inserts a `title` / `tags` / `description`
    header as `// @strdl key: value`; an empty optional value is omitted rather
    than written as `key: `, which the snippet parser rejects. A second run
    updates the existing values in place rather than appending a duplicate
    header. Cancelling input changes nothing.
  - Values are bounded and sanitized (no newlines or code injection); the whole
    edit is one undo step; the cursor and Tree-sitter state are preserved;
    nothing is evaluated. A non-Strudel buffer is refused with a non-modal
    notice.
  - A failures-first spec proves the resulting lines are accepted by the
    snippet parser, and covers insert, update, idempotency, cancel,
    sanitization, undo, an occupied `<leader>sM`, and the non-Strudel refusal.
  - [`COMMANDS.md`](COMMANDS.md), [`USER_MANUAL.md`](USER_MANUAL.md),
    [`doc/strdl.txt`](../doc/strdl.txt) and the command table in
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) record the command and mapping.
  - `NO_COLOR=1 make verify` and `git diff --check` are green; no opt-in real
    browser, server, network or install step enters the required gate.
- **Evidence/owner:** [`lua/strdl/snippets.lua`](../lua/strdl/snippets.lua),
  [`lua/strdl/commands.lua`](../lua/strdl/commands.lua),
  [`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua),
  [`COMMANDS.md`](COMMANDS.md).
- Sub-items:
  - [x] **Agent** — Added `strdl.metadata(opts)`, the command wrapper, the
    `<leader>sM` mapping (skipped when taken) and failures-first specs. Fixed
    `has_buffer_map` to expand `<leader>` via `maparg` after the occupied-map
    regression failed. Focused gate: 288 checks across 5 specs, 0 failures;
    final `NO_COLOR=1 make verify`: 830/830 checks, 58/58 specs;
    `git diff --check` clean.
  - [x] **Agent** — Updated the command/keymap reference docs and the snippet
    dialect note in the same change; headless enumeration confirms 39 commands.
  - [ ] **Operator** — Confirm in a real `.strudel` buffer that the header is
    inserted, updated in place and undoable, and that cancelling changes
    nothing; record the walk in [`TEST_PLAN.md`](TEST_PLAN.md).

## Deferred work

These items are explicitly out of scope until an operator reopens them. Their
problem, outcome, dependencies and exit criteria stay with the item so a future
decision can pick them up without rediscovery.

#### R-91 — Animate lifecycle parity and operator walk

- [ ] **Status:** Deferred for v1.0.0 (P2). Upstream `Pattern.animate` is still
  under development, so the operator wizard and matrix coverage are held until
  it is fully implemented and testable. The pure option helper, deterministic
  specs, wizard catalog and real lifecycle check are complete and passed on
  2026-12-13; frames are emitted and cleaned up with one shared `_animate:0`
  key.
  The pinned shim still emits byte-identical refresh-only frames (ADR-0038), so
  the visible-change criterion and human parity verdicts remain outstanding.
- **Problem:** `_animate` is plugin-specific and currently verified by a single
  real-inline frame plus generic detection. There is no operator walk for
  animation over time, edits, stop/disconnect cleanup, or several animated
  widgets in one buffer, and no systematic option checks.
- **Outcome:** documented animation contract and operator-grade evidence that
  frames change over time, stay anchored, and are cleaned up without ghosts.
- **Depends on:** R-86; ADR-0041, ADR-0044; archived animate shim evidence.
- **Exit criteria:**
  - A deterministic spec covers helper parsing and lifecycle guards; a
    progressive operator wizard covers baseline, options, multiple widgets,
    edit/lifecycle, and stress.
  - An opt-in real check records frame changes over a bounded window, one frame
    per call, and cleanup on stop/disconnect/quit.
  - Results and any terminal or upstream limitations recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md).
- **Evidence/owner:**
  [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [`INLINE_ANIMATION_PLAN.md`](INLINE_ANIMATION_PLAN.md).
- Remaining sub-items:
  - [ ] **Agent** — Keep the option-parse and lifecycle spec plus the wizard
        catalog green in the deterministic gate; re-run
        `make real-animate-lifecycle` at the release candidate.
  - [ ] **Operator** — Deferred: run `make animate-parity` only after upstream
        `Pattern.animate` is fully implemented and testable, then record human
        verdicts in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [ ] **Operator** — Decide whether the byte-identical refresh-only frames
        (ADR-0038) satisfy the visible-change exit criterion or must be recorded
        as an explicit limitation; an agent must not relax that criterion alone.
  - [ ] **Agent** — Record the decision, results and any terminal/upstream
        limitation, then mark R-91 `Done` only if the exit criteria are met.

### Explicitly deferred

These remain out of scope and require an explicit decision to reopen:

- Visible browser-attach/CDP provider — superseded by the hidden engine
  ([ADR-0008](adr/0008-hidden-headless-engine.md), non-goal R-24).
- Neo-tree sidebar source — deferred by ADR-0040; needs its own ADR.
- Post-v1 LSP pull diagnostics and semantic-token delta negotiation —
  [ADR-0007](adr/0007-published-lsp-v1-contract.md), ADR-0029.
- Alternate terminal backends (Kitty/Sixel/canvas) and text fallbacks —
  [ADR-0041](adr/0041-image-only-inline-visuals.md), archived R-71. The
  renderer-free core from ADR-0042 has no presentation adapter.
- Hydra visual surface in Neovim — hidden-engine-only
  ([ADR-0021](adr/0021-hydra-local-assets.md), ADR-0041). Planned post-v1 as
  [R-95](#r-95--full-hydra-integration-in-neovim); reopening it needs the new
  ADR and explicit decision recorded there.
- Vendoring Strudel samples — network sample maps are accepted under
  [ADR-0031](adr/0031-network-sample-maps.md); `strudel-atlas` stays excluded
  until its license is resolved
  ([ADR-0025](adr/0025-license-and-provenance-audit.md)).

## Post-v1.0.0 work

These are planned improvements, not release blockers. They do not gate
`v1.0.0` and require an explicit decision to pull forward into the readiness
work above.

#### R-79 — Verify real export and I/O paths

- [ ] **Status:** Deferred to post-v1.0.0 (P2) by explicit operator decision
  2026-12-16; not a release blocker. The opt-in real WAV export and fake-peer
  OSC/MIDI checks are implemented and recorded in `TEST_PLAN.md`, and the
  `make external-io-manual` wizard is prepared. I001–I003 passed on 2026-12-15;
  `I004-osc-loopback` and `I005-midi-device` (or an explicit environment skip)
  remain for a post-v1.0.0 operator walk.
- **Problem:** WAV/PNG/event export and OSC/WebMIDI are covered with fakes; real
  external devices remain opt-in and unverified. Real WAV rendering against
  bundled Strudel assets is already verified.
- **Outcome:** local, opt-in evidence that explicit export and I/O gates work
  end to end, with default-off behavior unchanged.
- **Depends on:** archived R-12/WP11; ADR-0019.
- **Exit criteria:**
  - A local WAV export against bundled Strudel assets produces a valid file.
  - Fake-peer or real-device smoke records OSC/WebMIDI attempts only when
    explicitly enabled.
  - No network service, telemetry, or real device is added to the required gate;
    results recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- **Evidence/owner:** [`tests/io/`](../tests/io/),
  [`tests/integration/`](../tests/integration/).
- Sub-items:
  - [x] **Agent** — Added `make real-export-wav` against bundled Strudel assets
        (valid RIFF/WAVE file), `make io-fake-peers` for OSC/MIDI/export gates
        and the opt-in `make external-io-manual` wizard; none is part of the
        required gate.
  - [ ] **Operator** — Walk `I004-osc-loopback` and `I005-midi-device` (or
        record an explicit environment skip) in a post-v1.0.0 operator session.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) with
        default-off behavior unchanged and mark R-79 `Done` after the operator
        entry.

#### R-94 — Export tab in the sidebar

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** the tabbed sidebar exposes patterns, sounds, reference, console
  and settings (R-84, ADR-0043), but export is reachable only through
  `:StrdlExportWav`, `:StrdlExportPng`, `:StrdlExportEvents` and the
  `strdl.export` API. A user browsing the sidebar cannot see which export kinds
  are enabled, where files go, or the result of an action without leaving that
  surface.
- **Outcome:** a sixth `export` tab that presents the existing WAV/PNG/event
  export gates as a bounded, local view with explicit actions, reusing the
  current provider commands and config. No new dependency, protocol version,
  network path or implicit write is introduced.
- **Depends on:** R-73, R-84, R-92 (sidebar implementation and manual
  checklist); R-79 (real export/IO verification); ADR-0040, ADR-0043, ADR-0047
  (sidebar), ADR-0019 (I/O gates).
- **Exit criteria:**
  - A sixth `export` section is added to `SECTIONS` in
    `lua/strdl/sidebar.lua`, validated by `reference.sidebar.default_section`,
    reachable through the existing tab navigation (`<Tab>` / `<S-Tab>`, `<` /
    `>`, `<CR>`, `<LeftMouse>`), and shown in the help hints and section docs.
  - The tab shows only bounded local data — enabled kinds from
    `runtime.io.export` and the configured `dir` — with no fetch, no implicit
    export on open/selection and no new persistent config keys.
  - Actions delegate to `api.export_wav` / `api.export_png` /
    `api.export_events`; disabled kinds are shown as unavailable and respect
    the existing consent and capability gates.
  - Failures-first specs in
    [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua) cover the
    new tab, bounded rendering and action delegation; the
    `make sidebar-manual` wizard gains export cases with recorded operator
    verdicts before the item is `Done`.
  - [`doc/strdl.txt`](../doc/strdl.txt) and
    [`USER_MANUAL.md`](USER_MANUAL.md) record the tab and ADR-0043's section
    list is amended; `NO_COLOR=1 make verify` and `git diff --check` stay green.
    No opt-in command enters the required gate.
- **Evidence/owner:** [`lua/strdl/sidebar.lua`](../lua/strdl/sidebar.lua),
  [`tests/unit/sidebar_spec.lua`](../tests/unit/sidebar_spec.lua), ADR-0043.

#### R-95 — Full Hydra integration in Neovim

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Hydra runs in the hidden engine with locally vendored AGPL assets
  ([ADR-0021](adr/0021-hydra-local-assets.md)) and the hidden page tags its
  WebGL
  canvas `data-strdl-source=hydra` / `data-strdl-view=hydra`; the opt-in
  `make real-engine-hydra` check captures a real PNG. But ADR-0041 removed the
  `hydra` visual stream and all managed windows, leaving only inline
  `@strudel/draw` frames rendered by `vim.ui.img` (ADR-0044). There is no Hydra
  visual surface in Neovim: `initHydra` output exists only inside the hidden
  page, which the current docs state explicitly
  ([`USER_MANUAL.md`](USER_MANUAL.md), [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md),
  [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md)).
- **Outcome:** a real, opt-in `hydra` visual source that captures the tagged
  WebGL canvas as bounded `visual_image` PNG frames and renders them inline in
  Neovim through `vim.ui.img`, with source selection, snapshot/export, health
  reporting and cleanup. No new dependency, network fetch, protocol version or
  vendored-asset change; failures (no WebGL, unsupported terminal) are explicit
  and never produce text fallbacks.
- **Depends on:** ADR-0009 (in-Neovim visual pipeline), ADR-0021 (local Hydra
  assets), ADR-0041 and ADR-0044 (image-only, `vim.ui.img`); R-85, R-77 (real
  engine evidence), R-79 (export), R-93 (reference entries). This reopens the
  "Hydra visual surface in Neovim" deferral below and therefore needs a new
  ADR amending the no-Hydra-stream/no-managed-window parts of ADR-0041 plus an
  explicit decision before implementation.
- **Exit criteria:**
  - A new accepted ADR records the reversal and confirms `vim.ui.img` as the
    renderer; the deferral bullet below points at this item, and no completed
    ADR is silently rewritten.
  - The helper emits source-tagged `visual_image` frames from the Hydra canvas
    with bounded dimensions, sequence/timestamp and a local PNG path only; no
    network path and an explicit error when WebGL is unavailable.
  - Neovim exposes a `hydra` source in `visual.show` / `:StrdlVisual`, renders
    those frames inline via `vim.ui.img`, supports local PNG snapshot/export,
    and cleans up frames on stop/disconnect/quit; capture is opt-in and off by
    default with the existing visual gating unchanged.
  - Deterministic fakes cover the helper event schema, source selection,
    bounding, gating and cleanup; no real browser, WebGL, window or network is
    added to `make check`, `make verify` or CI.
  - The opt-in `make real-engine-hydra` check is extended to prove a real Hydra
    frame reaches the Neovim inline rendering path; an operator records a manual
    verdict and results in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [`USER_MANUAL.md`](USER_MANUAL.md), [`VISUAL_MATRIX.md`](VISUAL_MATRIX.md),
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md), [`COMMANDS.md`](COMMANDS.md) and
    [`doc/strdl.txt`](../doc/strdl.txt) describe the new source, health reports
    Hydra/WebGL capability, and `NO_COLOR=1 make verify` and `git diff --check`
    stay green with the pins unchanged.
- **Evidence/owner:** [`lua/strdl/visual.lua`](../lua/strdl/visual.lua),
  [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [ADR-0021](adr/0021-hydra-local-assets.md),
  [ADR-0041](adr/0041-image-only-inline-visuals.md),
  [ADR-0044](adr/0044-native-image-backend.md).

#### R-96 — Send Strudel audio to a DAW or external input

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Strudel output is Web Audio inside the hidden Chromium; there is
  no "send audio to a DAW" protocol. In practice the path is the system audio
  device: the plugin already exposes an output-device picker and
  `multi_channel_orbits`, and OSC/WebMIDI are opt-in control outputs, but there
  is no documented, verified workflow for routing Strudel into Ableton or any
  other DAW through a virtual/output device (BlackHole or Loopback on macOS,
  JACK or a PulseAudio sink on Linux), and no guidance on per-orbit
  multichannel routing. The operator identified this as the clearly useful
  half of the DAW-audio request.
- **Outcome:** an opt-in, default-off, documented send path from the hidden
  engine to a DAW or other external input using the existing device and orbit
  config, with one recorded operator result. No protocol version, dependency,
  network path or implicit device change is introduced.
- **Depends on:** R-79 (real export/IO verification), R-94 (sidebar export
  view); [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (audio consent);
  the `audio_device_name` and `multi_channel_orbits` config in
  [`SPEC.md`](../SPEC.md).
- **Exit criteria:**
  - [`USER_MANUAL.md`](USER_MANUAL.md) and [`RELEASE.md`](RELEASE.md) document
    a concrete send workflow for Linux and macOS using the existing output
    device picker and `multi_channel_orbits`, including what is default-off
    and that no audio is routed implicitly.
  - A deterministic text guard in
    [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua) keeps the
    documented workflow consistent with the shipped config keys.
  - An opt-in operator check records audible Strudel output reaching a DAW or
    virtual sink on at least one platform, or an explicit environment skip;
    the result is recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
  - `NO_COLOR=1 make verify` and `git diff --check` stay green; no opt-in
    command enters the required gate.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md), ADR-0019, ADR-0008.
- Sub-items:
  - [ ] **Agent** — Document the send workflow and add the failures-first
    deterministic text guard; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Walk the opt-in check with a DAW or virtual sink and
    record the verdict (or an environment skip).
  - [ ] **Agent** — Record the result in [`TEST_PLAN.md`](TEST_PLAN.md) and
    mark R-96 `Done` only after the exit criteria are met.

#### R-97 — Receive external audio from a DAW into Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Receiving is useful but narrower than sending: Strudel's core
  pattern language has no general audio-in, but its Kabelsalat engine accepts
  external audio as a signal — `K(...)` with `audioin()` is documented in the
  shipped offline reference (`lua/strdl/data/reference.json`) and the pinned
  `@strudel/web@1.3.0` bundle implements `AudioIn` with
  `navigator.mediaDevices.getUserMedia()`. That lets a DAW feed Strudel's
  effects and modular graphs rather than replacing DAW mixing or sequencing.
  In our hidden/headless Chromium this is unverified: it would require a
  capture-device permission and a real or virtual input device, which is a new
  permission surface beyond the existing audio-output grant.
- **Outcome:** an evidence-based decision, and, if feasible, an opt-in,
  consent-gated path that feeds DAW/virtual-input audio into Strudel through
  `K(audioin()...)` in the hidden engine, with explicit platform and latency
  limitations. If the headless path is not viable, document that limitation
  rather than claiming support.
- **Depends on:** R-96 (output/device routing), R-79, R-93/ADR-0039
  (offline reference already carries `K` /`audioin`), pinned
  `@strudel/web@1.3.0`; [ADR-0008](adr/0008-hidden-headless-engine.md),
  ADR-0012 (consent). A capture-consent decision needs an explicit operator
  decision and a new ADR; no completed ADR is silently rewritten.
- **Exit criteria:**
  - An evaluation records, with evidence from the pinned bundle and the
    offline reference, exactly which Strudel constructs accept external audio
    and states that the core pattern language has no general audio-in; the
    finding and its usefulness boundary are recorded in
    [`USER_MANUAL.md`](USER_MANUAL.md) or a new ADR.
  - If implemented: capture is opt-in and default-off with an explicit
    per-session grant, never an implicit `getUserMedia()` call; the hidden
    engine is given a capture device only when enabled; deterministic fakes
    cover gating, cleanup and failure, with no real browser, window, capture
    device or network in `make check`, `make verify` or CI.
  - An opt-in operator check records a signal path from a DAW or virtual input
    into `K(audioin()...)` with audible output, or an explicit environment
    skip/limitation; results are recorded in
    [`TEST_PLAN.md`](TEST_PLAN.md).
  - Platform setup (BlackHole/Loopback, JACK) and headless/latency limitations
    are documented with no new dependency or protocol version;
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md),
  [`reference.json`](../lua/strdl/data/reference.json) (`K`/`audioin`),
  [`vendor/@strudel/web/dist/index.mjs`](../runtime-helper/public/vendor/@strudel/web/dist/index.mjs),
  ADR-0008, ADR-0012.
- Sub-items:
  - [ ] **Operator** — Decide whether headless capture consent is in scope;
    accept the new ADR before any implementation.
  - [ ] **Agent** — Record the supported-construct evaluation and limits, then
    implement only the opt-in, default-off, failure-first path with
    deterministic fakes; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Walk the opt-in capture check or record an explicit
    environment skip/limitation.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-97 `Done` only after the exit criteria are met.

#### R-99 — Send MIDI, OSC and other control data from Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** The plugin already has opt-in OSC output (helper WebSocket to a
  local host/port) and WebMIDI output (`:StrdlConfigureOsc`,
  `:StrdlConfigureMidi`), and R-79 owns their real-device verification. But
  Strudel's wider send surface is undocumented and unverified here: upstream
  documents `.midi()` with `midiport`, `midichan`, `midicmd` (MIDI clock and
  transport), `control` /`ccn`/`ccv`, `midimaps`, `progNum`, `sysex`, `midibend`
  and `miditouch`, plus pattern `.osc()` for SuperDirt/OSC peers; several of
  these appear in the shipped offline reference. The two OSC paths (helper
  WebSocket vs Strudel's `.osc()`) are easily confused, and it is not recorded
  which methods actually run in the hidden engine at the pinned versions.
- **Outcome:** a documented, opt-in, default-off send surface that states
  exactly which MIDI/OSC send methods are reachable at the pinned versions and
  why the others are absent, reusing the existing consent and I/O gates. R-79
  stays the real-device verification item; this item does not duplicate it.
- **Depends on:** R-79 (real export/IO verification), R-93/ADR-0039 (offline
  reference coverage), R-101 (evaluation of sources not yet exposed);
  [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  ADR-0008 (hidden engine), ADR-0012 (consent); the pins in
  [`runtime-helper/package.json`](../runtime-helper/package.json).
- **Exit criteria:**
  - [`USER_MANUAL.md`](USER_MANUAL.md), [`doc/strdl.txt`](../doc/strdl.txt)
    and the offline reference distinguish the helper WebSocket OSC path from
    Strudel `.osc()`, and list the MIDI send methods that are reachable at the
    pinned versions; unavailable ones are labelled with the reason
    (browser-only, needs an external OSC server, not vendored) rather than
    documented as working.
  - MIDI clock/transport and CC send, if reachable, are documented as opt-in
    with their target device; no enable persists across sessions and no device
    or network target is contacted unless explicitly configured.
  - Deterministic fakes and a text guard in
    [`tests/unit/release_spec.lua`](../tests/unit/release_spec.lua) cover the
    documented claims; no real device, browser or network enters the required
    gate. One opt-in operator check records a real MIDI or OSC send (or an
    environment skip) and links to R-79's results instead of repeating them.
  - `NO_COLOR=1 make verify` and `git diff --check` stay green; no opt-in
    command enters the gate.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md),
  [`reference.json`](../lua/strdl/data/reference.json),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  ADR-0019.
- Sub-items:
  - [ ] **Agent** — Evaluate each documented send method against the pinned
    bundle and offline reference, then document the supported set and add the
    failures-first deterministic guard; keep `NO_COLOR=1 make verify` and
    `git diff --check` green.
  - [ ] **Operator** — Record one opt-in real MIDI or OSC send, or an explicit
    environment skip, cross-linking R-79 evidence.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-99 `Done` only after the exit criteria are met.

#### R-100 — Receive MIDI input into Strudel

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** Strudel can receive MIDI upstream: `midin()` exposes MIDI CC as
  a pattern signal and `midikeys()` exposes notes and velocities, while the
  pinned Kabelsalat bundle provides `midifreq`, `midigate`, `midivel` and
  `midicc` ugens that call `initMidi()` on `Midi*` nodes. The plugin's
  `configureMidi` already calls `navigator.requestMIDIAccess()` but only gates
  output; there is no input config, consent path, offline-reference coverage
  or verification. Hidden-engine feasibility (permission, device enumeration,
  fixed note length for `midikeys`) is unverified.
- **Outcome:** an opt-in, default-off, explicitly granted MIDI input path into
  the hidden engine with documented supported constructs and limits, or a
  recorded limitation if it is not viable. No implicit port is opened.
- **Depends on:** R-99 (shared MIDI send/document surface), R-79, R-93/ADR-0039
  (reference provenance rules), pinned `@strudel/web@1.3.0` and its
  `@strudel/midi@1.3.0` dependency in
  [`runtime-helper/package.json`](../runtime-helper/package.json);
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (consent),
  ADR-0019. New config or protocol keys need an explicit operator decision
  and an ADR; no completed ADR is silently rewritten.
- **Exit criteria:**
  - An evaluation records which input constructs actually run in the hidden
    engine at the pins (`midin`, `midikeys`, Kabelsalat MIDI ugens) and their
    limits (no implicit port open, fixed note length, channel filtering); the
    finding is recorded in [`USER_MANUAL.md`](USER_MANUAL.md) or a new ADR.
  - Enabling MIDI never implicitly opens an input port: capture is opt-in,
    default-off and granted per session, with cleanup on stop/disconnect and
    `VimLeavePre`. Deterministic fakes cover gating, failure and cleanup; no
    real device, browser or window enters `make check`, `make verify` or CI.
  - Curated MIDI input entries with upstream provenance are added to the
    offline reference under R-93's rules; no API is invented or guessed.
  - An opt-in operator check records a controller feeding a pattern (or an
    explicit environment skip) with results in [`TEST_PLAN.md`](TEST_PLAN.md).
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`index.html`](../runtime-helper/public/index.html),
  [`reference.json`](../lua/strdl/data/reference.json),
  [`USER_MANUAL.md`](USER_MANUAL.md), [`TEST_PLAN.md`](TEST_PLAN.md),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  ADR-0008, ADR-0012.
- Sub-items:
  - [ ] **Operator** — Decide the input consent/config shape and accept a new
    ADR before any implementation.
  - [ ] **Agent** — Record the supported-construct evaluation and limits, add
    curated reference entries and failures-first fakes, then implement only
    the opt-in path; keep `NO_COLOR=1 make verify` and `git diff --check`
    green.
  - [ ] **Operator** — Walk the opt-in MIDI input check or record an explicit
    environment skip.
  - [ ] **Agent** — Record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
    R-100 `Done` only after the exit criteria are met.

#### R-101 — Evaluate other live-coding data sources

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** The request covers "any other useful data for live coding", but
  support differs sharply by source and version. Upstream documents gamepads
  (`gamepad()`), device motion and MQTT send-only; Kabelsalat exposes
  `mouseX` /`mouseY` and `clock(bpm)` /`cc` controls; MIDI clock and transport
  are documented as **output** (`midicmd`) with no documented slave mode.
  Crucially, upstream documents no OSC receive path, and the plugin's
  [`osc.mjs`](../runtime-helper/osc.mjs) controller is output-only. An OSC
  input bridge or MQTT input would be a new capability, not a config toggle.
- **Outcome:** an evidence-based decision on which additional sources are
  available at the pinned versions and feasible in the hidden/headless engine;
  implement only approved, opt-in, default-off sources, or record the
  limitation explicitly.
- **Depends on:** R-99 (send surface), R-100 (input consent decision),
  [ADR-0019](adr/0019-capture-export-and-external-io.md) (I/O gates),
  [ADR-0008](adr/0008-hidden-headless-engine.md), ADR-0012 (consent);
  pins in [`runtime-helper/package.json`](../runtime-helper/package.json).
- **Exit criteria:**
  - An ADR or evaluation section records, with upstream and pinned-bundle
    evidence, the send/receive status of OSC, MQTT, gamepad, device motion,
    mouse controls and clock sync; it states plainly that OSC receive and MQTT
    receive are not upstream Strudel features and would need a new bridge.
  - Any implemented source is opt-in, default-off, explicitly granted,
    bounded and fakeable, with no new dependency, protocol version, network
    path or real device in the required gate; anything else is recorded as a
    limitation with rationale.
  - The result is reflected in [`USER_MANUAL.md`](USER_MANUAL.md) and
    [`doc/strdl.txt`](../doc/strdl.txt); deterministic checks cover any
    documented catalog or config claim, opt-in evidence for anything
    implemented is recorded in [`TEST_PLAN.md`](TEST_PLAN.md), and
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
- **Evidence/owner:** [`USER_MANUAL.md`](USER_MANUAL.md),
  [`TEST_PLAN.md`](TEST_PLAN.md), [`osc.mjs`](../runtime-helper/osc.mjs),
  [Strudel MIDI/OSC/MQTT docs](https://strudel.cc/learn/input-output/),
  [Strudel Input Devices](https://strudel.cc/learn/input-devices/),
  [Strudel Device Motion](https://strudel.cc/learn/devicemotion/), ADR-0019.
- Sub-items:
  - [ ] **Agent** — Record the source-by-source evaluation and the OSC/MQTT
    receive boundary with evidence from the pinned bundle and upstream docs.
  - [ ] **Operator** — Decide which, if any, sources are in scope and approve
    the ADR for each new bridge or capability.
  - [ ] **Agent** — Implement only approved sources behind opt-in gates with
    failures-first fakes and docs; keep `NO_COLOR=1 make verify` and
    `git diff --check` green, record limits, and mark R-101 `Done` only after
    the exit criteria are met.

#### R-103 — `:StrdlScaffold` song-structure template command

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker). Operator
  decision 2026-12-17: a hybrid `arrange` timeline plus individually evaluable
  sections, a fixed template edited by hand in the buffer, and post-v1 scope.
  This item records the design only; it does not authorize implementation.
- **Problem:** a multi-section composition requires recreating top-level
  pattern declarations and section boundaries by hand. The existing scopes can
  evaluate a chosen section, but fragment eval uses `should_hush = false`, so
  successive manual evals layer rather than replace; a timed sequence of
  sections has to be built from scratch every time.
- **Outcome:** an explicit, undoable buffer edit that inserts a bounded
  scaffold: named top-level sections (`intro`, `verse`, `chorus`, `outro`)
  with placeholder pattern bodies, plus one upstream
  `arrange([cycles, section], ...)` call with editable cycle counts (e.g.
  `arrange([4, intro], [8, verse], [8, chorus], [4, outro])`). One whole-buffer
  eval plays the sections in cycle order; each section stays evaluable on its
  own via `<leader>se` / `:StrdlEval node|line|selection` for live jamming. No
  automatic evaluation, consent grant, config key, dependency or protocol
  change.
- **Depends on:** the `arrange` entry in the pinned offline reference
  (`lua/strdl/data/reference.json`, source `pattern/pattern.mjs`) and the eval
  policy in [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §5 (`buffer` →
  `should_hush = true`, fragments → `false` with top-level declarations
  prepended). Follows the R-102 command/keymap shape; deliberately does not
  read or write `@strdl` metadata. No ADR is needed: this inserts valid
  Strudel source and adds no API. A future channel/transition design would
  need an ADR and real-engine evidence.
- **Design boundary (explored and rejected here):** `d1` / `d2` channel
  switching and a `transition` method are not in the pinned offline reference;
  the `Pattern#set` entry is a field-override combinator (`a.set(b)`), not a
  channel setter. A channel-based scaffold is therefore out of scope for this
  item and must not be documented as working.
- **Exit criteria:**
  - `:StrdlScaffold` is a thin wrapper over `strdl.scaffold(opts)`; `<leader>sC`
    calls the same API and is skipped when already bound. Inserting the
    template never evaluates, never requests consent and never starts a set.
  - The command inserts a fixed, bounded template at the cursor in one undo
    step: four named top-level sections with placeholder bodies and an
    `arrange` block whose cycle counts are plain editable numbers. No prompt;
    a non-Strudel buffer is refused with a non-modal notice.
  - A deterministic safety/parse check proves the template is valid, bounded
    Strudel source at the pins. An opt-in real-engine check records that one
    whole-buffer eval schedules the four sections in cycle order; failure is
    recorded as a limitation rather than claimed as support.
  - Docs state the layering boundary: fragment eval keeps `should_hush = false`,
    so evaluating single sections in sequence stacks them and manual switching
    needs `:StrdlHush`; the `arrange` block is the single-eval timeline.
  - Failures-first specs cover insertion, one-step undo, keymap conflict, the
    non-Strudel refusal, template bounds and the absence of evaluation;
    `NO_COLOR=1 make verify` and `git diff --check` stay green.
  - [`COMMANDS.md`](COMMANDS.md), [`USER_MANUAL.md`](USER_MANUAL.md),
    [`doc/strdl.txt`](../doc/strdl.txt) and the command table in
    [`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) record the command and mapping;
    the opt-in result is recorded in [`TEST_PLAN.md`](TEST_PLAN.md). No opt-in
    command enters the required gate.
- **Evidence/owner:** [`reference.json`](../lua/strdl/data/reference.json)
  (`arrange`), [`lua/strdl/eval.lua`](../lua/strdl/eval.lua) (fragment
  composition), [`lua/strdl/commands.lua`](../lua/strdl/commands.lua),
  [`lua/strdl/keymaps.lua`](../lua/strdl/keymaps.lua),
  [`TEST_PLAN.md`](TEST_PLAN.md).
- Sub-items:
  - [ ] **Agent** — Record the template shape and its parse/safety proof, then
    add the API, command and `<leader>sC` mapping with failures-first specs;
    keep `NO_COLOR=1 make verify` and `git diff --check` green.
  - [ ] **Agent** — Update the command/keymap docs and the section-layering
    note in the same change; keep the channel/transition rejection explicit.
  - [ ] **Operator** — Run the opt-in real-engine check at the pins and walk
    the scaffold in a real `.strudel` buffer; record the verdict or an explicit
    limitation in [`TEST_PLAN.md`](TEST_PLAN.md).
  - [ ] **Agent** — Mark R-103 `Done` only after that evidence exists.

#### R-106 — Joint-pianoroll colour and source-mark parity

- [ ] **Status:** Proposed (P2, post-v1.0.0; not a release blocker).
- **Problem:** `examples/visual-demo.strudel` stacks a coloured `notes` voice
  with `drums` under one `_pianoroll()`. An operator reports that the joint
  roll's colours do not match the web REPL and that the mini notation inside
  the `notes` variable gets no extmarks. The placement half was corrected in
  `ee88967` (offset translation for indented chained lines and the numeric-note
  label hint); the reported colour difference and an end-to-end editor walk
  remain unverified.
- **Outcome:** a joint `stack(...)._pianoroll(...)` shows per-voice colours that
  match the pinned web REPL, and the sounding mini-notation token in each
  variable carries its hap-coloured extmark.
- **Depends on:** ADR-0041, ADR-0044 (image-only inline visuals), ADR-0045
  (source highlight); the pinned `@strudel/draw` painter in
  `runtime-helper/public/vendor/@strudel/draw/`.
- **Exit criteria:**
  - A real hidden-engine capture of the example and a side-by-side web REPL
    render agree on the colour of the `notes` and `drums` bars.
  - `:StrdlExtmarkProbe` in a real Neovim session shows marks on the `0`, `2`,
    `1`, `3` digits with their cyan/magenta groups, and none on `saw`, `cyan`
    or the closing parenthesis of `note(...)`.
  - Deterministic regressions cover the painter's hap set/order and the source
    ranges. No new dependency, visible window, layout or text renderer is
    introduced.
  - An operator verdict is recorded in [`TEST_PLAN.md`](TEST_PLAN.md); mark
    R-106 `Done` only after that evidence exists.
- **Evidence/owner:**
  [`examples/visual-demo.strudel`](../examples/visual-demo.strudel),
  [`runtime-helper/public/index.html`](../runtime-helper/public/index.html),
  [`lua/strdl/visual/source_highlight.lua`](../lua/strdl/visual/source_highlight.lua),
  [`docs/EXTMARKS_MANUAL.md`](EXTMARKS_MANUAL.md).
- Sub-items:
  - [ ] **Agent** — capture both renders, compare per-hap colours, and add
        failures-first coverage for any remaining painter discrepancy.
  - [ ] **Operator** — run the opt-in real-engine session and walk the example
        with `:StrdlExtmarkProbe`; record the verdict or an explicit limitation.
  - [ ] **Agent** — record results in [`TEST_PLAN.md`](TEST_PLAN.md) and mark
        R-106 `Done` only afterwards.

#### R-107 — `:StrdlInstallRuntime` command

- [ ] **Status:** In progress (P1, post-v1.0.0; target `v1.1.0` under
  [`VERSIONING.md`](VERSIONING.md)). Phases 0-3 are complete with recorded
  evidence; the `v1.1.0` release artifacts are prepared and required CI at the
  candidate commit is pending. Implementation followed the phased
  [`STRDL_INSTALL_RUNTIME_PLAN.md`](STRDL_INSTALL_RUNTIME_PLAN.md).
  The decision:
  [ADR-0056](adr/0056-in-editor-runtime-dependency-install.md) is Accepted
  (2026-12-17).
- **Problem:** after `v1.0.1`, a missing `playwright-core` is diagnosed in
  `:checkhealth strdl`, but installing it from inside Neovim still means a raw
  `:!npm ci --prefix runtime-helper` shell escape. Existing installs and
  source checkouts do not get the plugin-manager `build` / `run` hook.
- **Outcome:** an opt-in, confirmed in-editor command that runs the pinned
  helper dependency install, verifies it, reports the result non-modally, and
  never changes the LSP, parser, config, protocol, or consent behavior.
- **Depends on:** acceptance of ADR-0056. The phased design, sub-items, and
  exit criteria are owned by
  [`STRDL_INSTALL_RUNTIME_PLAN.md`](STRDL_INSTALL_RUNTIME_PLAN.md); do not
  duplicate them here.
- **Exit criteria:** all four phases in that plan are complete with recorded
  validation commands and results; `NO_COLOR=1 make verify` and required CI
  are green at the `v1.1.0` candidate; release artifacts in `CHANGELOG.md`,
  `RELEASE.md`, and `VERSIONING.md` are updated before tagging.
- **Evidence/owner:** the installer module
  [`lua/strdl/runtime_deps.lua`](../lua/strdl/runtime_deps.lua) (once
  implemented), [`TEST_PLAN.md`](TEST_PLAN.md), and ADR-0056.

## Completed records

All completed, superseded and released items from the v1.0.0 readiness cycle
are preserved in
[`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md).
Earlier records (R-01–R-60) are in
[`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md).
Nothing in either archive is reopened by this document.

## How to add an item

1. Give it an ID (`R-NN`, starting after R-106), priority, status, problem,
   outcome, dependencies, and exit criteria, with `- [ ]` on the status line.
2. Link the ADR or test evidence that justifies it; keep detail in the owning
   document instead of duplicating it here.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. On completion, move evidence to `docs/TEST_PLAN.md` or `CHANGELOG.md`, mark
   the item `Done`, then move its full record to the current dated archive and
   remove it from this document.
