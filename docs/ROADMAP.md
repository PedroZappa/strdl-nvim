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
  cycle; [`ROADMAP-2026-12-18.md`](archive/ROADMAP-2026-12-18.md) and
  [`ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md),
  [`ROADMAP-2026-12-20.md`](archive/ROADMAP-2026-12-20.md) and
  [`ROADMAP-2026-12-21.md`](archive/ROADMAP-2026-12-21.md) hold records closed
  later in post-v1.0.0 work, including R-115. Nothing in any archive is
  reopened by this document.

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
- Published artifacts only: `strudel-lsp-server@1.9.4` (ADR-0085) and
  `tree-sitter-strudel@3.0.2` (ADR-0084); no vendored grammar or parser binary.
- Conservative LSP capability gating; no dependence on post-v1 negotiated
  features (ADR-0007, ADR-0022, ADR-0049).
- Linux and macOS first; Windows later/best-effort (ADR-0017).
- AGPL-3.0 project; preserve upstream license provenance.

## Deferred work

These items are explicitly out of scope until an operator reopens them. Their
problem, outcome, dependencies and exit criteria stay with the item so a future
decision can pick them up without rediscovery.

### Explicitly deferred

These remain out of scope and require an explicit decision to reopen:

- Visible browser-attach/CDP provider — superseded by the hidden engine
  ([ADR-0008](adr/0008-hidden-headless-engine.md), non-goal R-24).
- Neo-tree sidebar source — deferred by ADR-0040; needs its own ADR.
- LSP pull diagnostics and semantic-token delta negotiation — published
  additively by `strudel-lsp-server@1.1.0` (server ADR-138/198) but not
  requested or depended on by this plugin;
  [ADR-0007](adr/0007-published-lsp-v1-contract.md), ADR-0029.
- Alternate terminal backends (Kitty/Sixel/canvas) and text fallbacks —
  [ADR-0041](adr/0041-image-only-inline-visuals.md), archived R-71. The
  renderer-free core from ADR-0042 has no presentation adapter.
- Vendoring Strudel samples — network sample maps are accepted under
  [ADR-0031](adr/0031-network-sample-maps.md); `strudel-atlas` is
  AGPL-3.0-or-later but remains unvendored
  ([ADR-0025](adr/0025-license-and-provenance-audit.md)).

## Post-v1.0.0 work

These are planned improvements, not release blockers. They do not gate
`v1.0.0` and require an explicit decision to pull forward into the readiness
work above.

### Active items

Opened 2026-12-28 from a cross-project status review of the Strudel
ecosystem. Items are `Proposed` until their evidence is recorded. Earlier
`v1.8.0` follow-ups are Done and listed under Completed records.

#### R-149 — Bounded visual presets: Hydra and draw widgets (P2, Proposed)

- **Problem:** Only song structures and global mixer buses have bounded,
  vetted, insertable presets. Hydra and draw visuals remain hand-written
  snippets (`23`–`30`, `16` –`22`) with hardcoded parameters, no named slots,
  no instrument linkage, and no shared validation, picker or real-engine check.
- **Outcome:** One bounded preset-registry convention (`id`, `title`, `tags`,
  named slots with musical domains, generator, validator, live preview) plus
  two visual families:
  1. **Hydra** — `osc`, modulated osc, shapes, voronoi, noise+gradient,
     kaleidoscope, `o0` feedback and `H()` pattern bridge, grounded in the
     full `hydra-synth@1.4.0` input vocabulary. Every preset declares a
     named variable for **every argument** of every Hydra function it uses,
     with prefix-disambiguated names for repeated sources (for example
     `MOD_FREQUENCY`) and no numeric literals in the chain. Slot domains
     map to musical values: cycle/subdivision patterns, scale-degree or
     step patterns via `Pattern#range`, live `H(slider(...))` extmark bars,
     or `H(<instrument binding>.range(lo, hi))` so audio and visual retune
     together. Visual effects live in a vetted `VISUAL_LIBRARY` with
     static/slider variants and bounded tuned-value validation mirroring
     `strdl.effects`. Exposed as
     `:StrdlHydra [preset|off|toggle] [static|sliders]` with a fuzzy
     slot/instrument-binding picker and live preview; marker-delimited
     block with `clearHydra()` on swap and
     `await initHydra({ detectAudio: false })`, inline or
     `:StrdlVisual hydra background`, and `feedStrudel` / `s0` presets
     gated on `runtime.engine.feed_strudel = true` (R-130, ADR-0072).
  2. **Draw widgets** — `@strudel/draw` `_pianoroll`, `_punchcard`, `_spiral`,
     `_scope`, `_pitchwheel`, `_spectrum`, `_animate` with named option slots
     and the same musical value forms where supported, image-only through
     `vim.ui.img`.
- **Dependencies / decisions:** An operator-approved ADR for the shared
  registry contract, full-slot naming and the C + A visual wiring model
  (`H()` pattern bridge plus vetted `VISUAL_LIBRARY`; declarative JSON map
  B and shared visual buses D deferred). ADR-0021, ADR-0041, ADR-0057,
  ADR-0060, ADR-0072, ADR-0094, ADR-0095, ADR-0099, F-09, F-10, R-130.
  `config_version = 1`, `strdl/1` and all pins unchanged.
- **Exit criteria:**
  - [ ] **Operator:** Approve the registry and visual-wiring ADR before
        implementation.
  - [ ] **Agent:** Implement the registry and Hydra family with deterministic
        specs proving every Hydra argument resolves to a declared variable,
        tuned values and instrument bindings are bounded by the vetted
        catalogue, `clearHydra()` runs on swap, and no insert auto-evaluates
        or grants audio consent.
  - [ ] **Agent:** Add an opt-in caveat wizard via `scripts/menu.mjs`, never
        in `make check`, `make verify` or CI, testing `H()` signal arguments
        for every Hydra function used, `H(slider(...))` live `slider.set`
        updates without re-evaluation, `H(<binding>.range(lo, hi))` tracking
        a retuned instrument pattern, and inline/background frame capture.
  - [ ] **Operator:** Walk the caveat wizard and record final verdicts under
        `tests/fixtures/`; if a required caveat fails, defer the affected
        preset family until upstream supports it rather than weakening
        validation or faking support.
  - [ ] **Agent:** Implement the draw-widget family with deterministic specs,
        in-code doc blocks, `doc/strdl.txt` and user-manual updates; verify
        `NO_COLOR=1 make verify` and the opt-in real-engine checks.

#### R-150 — Musical parameter catalogue (P2, Proposed)

- **Problem:** Groove patterns, chord progressions and vetted effect chains
  are embedded in `scaffold.lua` and `effects.lua`, duplicated across
  snippet and wizard surfaces, and not independently selectable.
- **Outcome:** Reuse the R-149 registry convention to promote three bounded
  families:
  1. **Rhythm / groove** — `layer_patterns.drums` out of `STYLE_PRESETS`
     plus the beats in snippets `01` /`04`/`05`, shared by the song wizard,
     effects wizard and snippet picker.
  2. **Harmony / progression** — `PROGRESSIONS` and `STYLE_PROGRESSIONS`
     into a key-aware catalogue driving `chord_progression`,
     `cycle_harmony` and retune, with bounded voicing and register slots.
  3. **Effect racks** — group the ten vetted `effects.LIBRARY` chains into
     named per-pattern racks with static/slider variants, distinct from
     global mixer bus sends.
- **Dependencies / decisions:** The R-149 registry contract (interface only;
  does not require the R-149 visual families to ship), ADR-0094, ADR-0095,
  `config_version = 1` unchanged. Explicitly out of scope here: sample
  banks, OSC/WebMIDI routing, capture/export and live-set session presets.
- **Exit criteria:**
  - [ ] **Agent:** Promote the three catalogues with deterministic specs
        proving existing scaffold and mixer output is unchanged, in-code
        doc blocks, `doc/strdl.txt` and user-manual updates.
  - [ ] **Agent:** Add an opt-in human walk via `scripts/menu.mjs` for
        musical assessment of groove, harmony and rack selections, out of
        `make check`, `make verify` and CI.
  - [ ] **Agent:** Verify `NO_COLOR=1 make verify` and the existing opt-in
        real-engine checks (`real-scaffold`, `real-mixer`, `real-effects`).
  - [ ] **Operator:** Walk the opt-in wizard and record final verdicts under
        `tests/fixtures/`.

#### R-151 — Redesign the Settings pane (P2, Proposed)

- **Problem:** Removing the sidebar's `console` tab (ADR-0101) moved live
  runtime status, advisory counters and event schemas into Settings so no
  information was duplicated. Settings now mixes configuration overview,
  web REPL mirrors, editable session-only paths, safe actions, live runtime
  status, counters and schemas in one long scrollable pane.
- **Outcome:** A deliberate Settings layout that separates configuration from
  live runtime state, keeps every value in exactly one place, and preserves
  the existing hover, keyboard and zen-mode contracts.
- **Dependencies / decisions:** ADR-0101 and `:StrdlConsole` for live log
  output; no config-version, protocol or pin changes.
- **Exit criteria:**
  - [ ] **Agent:** Propose a bounded Settings layout with deterministic specs
        proving no duplicate information and unchanged hover/action behaviour.
  - [ ] **Operator:** Approve the layout and walk the resulting Settings pane
        before closing the item.

#### R-152 — Sample voice handle picker and Sounds folders (P2, Proposed)

- **Problem:** The Sounds tab lists local files, four offline synths and seven
  network map URLs, but not the `s("...")` voice handles those maps register;
  it has no collapsible folders like Reference and no way to swap a voice
  handle in place. R-150 explicitly leaves sample banks out of scope.
- **Outcome:** Two surfaces over one offline, name-only voice catalogue:
  1. **Fuzzy voice picker** — `:StrdlVoices [insert|swap|preview] [filter]` /
     `strdl.voices(opts)` in the built-in rounded fuzzy float from
     `strdl.scaffold_picker` (same two-float prompt and preview layout as
     `:StrdlScaffoldWizard`), filtering by handle name, category and origin.
     The default action follows the cursor (`swap` inside a quoted
     `s`/`sound` literal, `insert` otherwise), a reserved leading command
     keyword or `opts.action` overrides it, and `<Tab>` cycles actions inside
     the float. Actions: `insert` (`s("<voice>")` at the code cursor),
     `swap` (replace the quoted handle under the cursor, preserving quote
     style and trailing chain) and `preview_only` (show the resulting line
     without editing). No Telescope or `vim.ui.select` fallback, no
     evaluation and no audio grant; browsing never fetches.
  2. **Sounds folders** — collapsible category folders reusing the Reference
     tab's `state.expanded` / `node_at` / `o` / `<CR>` / mouse / `/` filter
     mechanics, named after the registered map sources plus offline voice
     groups, gated on `runtime.network.sample_maps`. Legacy local, synth, map
     and custom rows keep their `sound_at` actions.
- **Dependencies / decisions:**
  [ADR-0103](adr/0103-offline-sample-voice-catalogue.md) (accepted
  2026-12-31) owns catalogue ownership, provenance (ADR-0025),
  source-derived category taxonomy, insert/swap semantics and the rejected
  alternatives (live LSP completion, runtime-reported keys). The catalogue is
  generated offline by an opt-in developer script from the pinned
  `strudel-lsp-server@1.9.4` name-only snapshot
  (`strudel-samples-2026-12-25`, 1,059 names with `origin` and `source`),
  mirroring `scripts/build-reference.mjs` → `lua/strdl/data/reference.json`
  (ADR-0086); no map JSON or audio is vendored and no fetch occurs in
  `setup()`, the sidebar or the picker. Folders mirror source-derived map
  categories rather than hand-classified musical roles. ADR-0030, ADR-0031,
  ADR-0043, ADR-0053, ADR-0086; `config_version = 1`, `strdl/1` and all pins
  unchanged; no new dependency.
- **Exit criteria:**
  - [x] **Operator:** Approve the voice-catalogue ADR before implementation
        (ADR-0103 accepted 2026-12-31).
  - [x] **Agent:** Add the opt-in generator and offline dataset with provenance
        metadata; verify zero network access in `setup()` and in
        `NO_COLOR=1 make verify`.
  - [x] **Agent:** Implement the catalogue, a pure `sound_at_cursor` /
        `apply_voice` range resolver and the shared-contract picker with
        deterministic specs proving catalogue integrity, map-disabled gating,
        quote and chain preservation, one undo step, no evaluation and
        Telescope / `vim.ui.select` parity.
  - [x] **Agent:** Implement Sounds folders with deterministic specs proving
        fold state survives refresh, `o` / `<CR>` / mouse and `/` filter work,
        output stays bounded and legacy sound actions are unchanged; add typed
        doc blocks and `doc/strdl.txt`, `docs/USER_MANUAL.md` and
        `docs/COMMANDS.md` updates.
  - [x] **Agent:** Add an opt-in wizard via `scripts/menu.mjs`, never in
        `make check`, `make verify` or CI, for category fuzzy queries, insert
        vs swap in real code, and audible handles with consent granted.
  - [x] **Agent:** Close remaining parity gaps (2027-01-01): Telescope voice
        source checks in `real_telescope.lua`, fallback parity spec, and SV005
        mouse-toggle and hover/`K` steps; real Telescope execution remains
        unverified locally without `telescope.nvim`.
  - [x] **Agent:** Amend ADR-0103 and `:StrdlVoices` to the built-in rounded
        fuzzy float picker (2027-01-01); deterministic specs prove the float
        layout, preview, action prompt and absence of `vim.ui.select`;
        update `doc/strdl.txt`, `docs/USER_MANUAL.md`, `docs/VOICES_MANUAL.md`
        and `tests/integration/real_telescope.lua`. Add cursor-derived default
        action, `[insert|swap|preview] [filter]` command parsing, `<Tab>`
        action cycling, `prompt_action` escape hatch and `preview_only`
        result line, with deterministic specs. Seeded the swap prompt with
        the current handle's source-derived category after the SV003 operator
        failure (2027-01-01), with a regression spec. Added `M.swap_refusal`
        early rejection (WARN before any picker opens) after the SV004
        operator failure, with a regression spec. Added full provenance in
        the voice hover float, derived family subfolders above 60 handles, and
        shared instrument-family context hover for folders and inner handles
        (cited offline notes for all 10 voice categories, compact
        Strudel-highlighted example) with deterministic specs.
  - [x] **Operator:** Walk the opt-in wizard and record final verdicts under
        `tests/fixtures/` (2027-01-02: SV001–SV006 all `pass` across the
        timestamped logs in `tests/fixtures/voices-wizard/results/`; SV004
        carries an operator note about filtered list scrolling in the fuzzy
        float, recorded as a caveat rather than a failure).

#### R-154 — Wave 1 genre preset instruments (P2, Proposed)

- **Problem:** `:StrdlScaffoldWizard` offered only five bundled instrument
  presets (`classic`, `warm`, `bright`, `brass`, `keys`) built from four offline
  synths and four of the 21 registered GM soundfonts; no genre-idiomatic voice
  sets, no single voice allow-list, and no `network_required` tagging.
- **Outcome:** A generated `lua/strdl/data/gm-voices.json` derived from the
  helper's `GM_FONTS` export, a `strdl.gm_voices` accessor, a widened bass
  allow-list including `gm_synth_bass_1`, `strdl.scaffold.instrument_presets()`
  with titles, genre tags and mechanically derived `network_required`, and
  eighteen Wave 1 genre presets built only from already-registered voices.
  Deterministic specs cover catalogue integrity, generation and validation;
  opt-in wizards cover audibility, genre fit, masking, headroom, on-demand font
  fetch, silence diagnostics and register hazards. Gap closure (2027-01-01):
  opt-in real-engine level measurement and evaluation of all 23 generated
  presets, Telescope voice-source parity checks, ten per-candidate Wave 2
  audition cases, and sidebar voice-folder mouse/hover steps; see
  `docs/GENRE_PRESETS_MANUAL.md` and
  [ADR-0104](adr/0104-genre-preset-instruments.md). The level probe measured
  both dense GM stacks over the -1 dBFS / zero-clipped advisory threshold
  through the `studio` chain, so GP011 send/gain triage is an operator verdict.
  Wave 2 GM registrations stay unimplemented until audition and provenance
  checks pass.
- **Dependencies / decisions:**
  [ADR-0104](adr/0104-genre-preset-instruments.md) (Accepted 2027-01-01),
  `GM_FONTS` in `runtime-helper/public/soundfonts.mjs`,
  `make gm-voices-refresh`, `docs/GENRE_PRESETS_MANUAL.md`, R-150's registry
  contract, R-152's offline voice catalogue (ADR-0103). `config_version = 1`,
  `strdl/1` and all pins unchanged; no new dependency.
- **Exit criteria:**
  - [x] **Agent:** Generated voice dataset and accessor, widened bass validator,
        eighteen Wave 1 presets, `network_required` derivation, deterministic
        Lua and Node specs, docs, `make genre-presets-wizard` (24 cases),
        `make real-gm-fonts`, `make real-genre-presets` and
        `make real-genre-audio` opt-in probes, wired via `scripts/menu.mjs`.
  - [x] **Agent:** Closed the coverage gaps with `make real-genre-presets`,
        `make real-genre-audio`, generated Lua-owned fixtures, Telescope voice
        parity checks, GP015–GP024 audition cases and SV005 mouse/hover steps;
        deterministic gate green.
  - [ ] **Operator:** Walk `make genre-presets-wizard` and record verdicts under
        `tests/fixtures/genre-presets-wizard/results/`, including GP011
        send/gain triage for the measured headroom overrun.
  - [ ] **Operator:** Walk GP013–GP024 and decide whether any ranked Wave 2 GM
        registrations proceed.

## Completed records

- R-146 — Server release pin coordination (Done 2027-01-01, no pin change):
  [`ROADMAP-2027-01-01-r146.md`](archive/ROADMAP-2027-01-01-r146.md).

- R-148 — Carry slider values across mixer variant switches (Done 2026-12-31):
  [`ROADMAP-2026-12-31-r148.md`](archive/ROADMAP-2026-12-31-r148.md).

- R-147 — Global mixer preset with per-instrument sends (Done 2026-12-30):
  [`ROADMAP-2026-12-30-r147.md`](archive/ROADMAP-2026-12-30-r147.md).

- R-142 — Measure live-coding responsiveness (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r142.md`](archive/ROADMAP-2026-12-29-r142.md).
- R-143 — Decide on a minimal muted entrypoint (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r143.md`](archive/ROADMAP-2026-12-29-r143.md).
- R-139 — Verify and release the muted runtime path (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r139.md`](archive/ROADMAP-2026-12-29-r139.md).
- R-145 — Reconcile post-v1 capability wording (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r145.md`](archive/ROADMAP-2026-12-29-r145.md).
- R-144 — Reconcile issue #3 diagnostic hint defaults (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r144.md`](archive/ROADMAP-2026-12-29-r144.md).
- R-141 — Reconcile the branch flow (Done 2026-12-29):
  [`ROADMAP-2026-12-29-r141.md`](archive/ROADMAP-2026-12-29-r141.md).
- R-140 — Verify the live context writer (ADR-0082) (Done 2026-12-28):
  [`ROADMAP-2026-12-28-r140.md`](archive/ROADMAP-2026-12-28-r140.md).
- R-138 — Reconcile R-137 status (Done 2026-12-28):
  [`ROADMAP-2026-12-28-r138.md`](archive/ROADMAP-2026-12-28-r138.md).
- R-137 — Read full Strudel guide docs from MCP (Done 2026-12-26):
  [`docs/archive/ROADMAP-2026-12-26-r137.md`](archive/ROADMAP-2026-12-26-r137.md).

All completed, superseded and released items from the v1.0.0 readiness cycle
(including R-75 and R-102, archived here on 2026-12-18) and the v1.1.0
installer release are preserved in
[`docs/archive/ROADMAP-2026-12-17.md`](archive/ROADMAP-2026-12-17.md).
Earlier records (R-01–R-60) are in
[`docs/archive/ROADMAP-2026-12-09.md`](archive/ROADMAP-2026-12-09.md).
Post-v1.0.0 records closed on 2026-12-18, including R-103, are in
[`docs/archive/ROADMAP-2026-12-18.md`](archive/ROADMAP-2026-12-18.md); R-79,
R-94, R-97, R-99, R-100, R-101, R-106, R-111 and R-114, closed on
2026-12-19, are in
[`docs/archive/ROADMAP-2026-12-19.md`](archive/ROADMAP-2026-12-19.md); R-96,
closed on 2026-12-20, is in
[`docs/archive/ROADMAP-2026-12-20.md`](archive/ROADMAP-2026-12-20.md); R-95,
R-108, R-109, R-110, R-112 and R-113, closed on 2026-12-21, are in
[`docs/archive/ROADMAP-2026-12-21.md`](archive/ROADMAP-2026-12-21.md);
R-91, closed by operator decision on 2026-12-22, is in
[`docs/archive/ROADMAP-2026-12-22.md`](archive/ROADMAP-2026-12-22.md);
R-116 through R-125, completed or closed by operator decision on 2026-12-22,
are in
[`docs/archive/ROADMAP-2026-12-22-r116.md`](archive/ROADMAP-2026-12-22-r116.md),
[`docs/archive/ROADMAP-2026-12-22-r117.md`](archive/ROADMAP-2026-12-22-r117.md),
[`docs/archive/ROADMAP-2026-12-22-r118.md`](archive/ROADMAP-2026-12-22-r118.md),
[`docs/archive/ROADMAP-2026-12-22-r119.md`](archive/ROADMAP-2026-12-22-r119.md),
[`docs/archive/ROADMAP-2026-12-22-r120.md`](archive/ROADMAP-2026-12-22-r120.md),
[`docs/archive/ROADMAP-2026-12-22-r121.md`](archive/ROADMAP-2026-12-22-r121.md),
[`docs/archive/ROADMAP-2026-12-22-r122.md`](archive/ROADMAP-2026-12-22-r122.md),
[`docs/archive/ROADMAP-2026-12-22-r123.md`](archive/ROADMAP-2026-12-22-r123.md),
[`docs/archive/ROADMAP-2026-12-22-r124.md`](archive/ROADMAP-2026-12-22-r124.md)
and
[`docs/archive/ROADMAP-2026-12-22-r125.md`](archive/ROADMAP-2026-12-22-r125.md)
and
[`docs/archive/ROADMAP-2026-12-22-r133.md`](archive/ROADMAP-2026-12-22-r133.md);
R-126, closed 2026-12-23, is in
[`docs/archive/ROADMAP-2026-12-23-r126.md`](archive/ROADMAP-2026-12-23-r126.md);
R-130, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r130.md`](archive/ROADMAP-2026-12-24-r130.md);
R-131, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r131.md`](archive/ROADMAP-2026-12-24-r131.md);
R-132, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r132.md`](archive/ROADMAP-2026-12-24-r132.md);
R-134, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r134.md`](archive/ROADMAP-2026-12-24-r134.md);
R-135, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r135.md`](archive/ROADMAP-2026-12-24-r135.md);
R-136, closed 2026-12-24, is in
[`docs/archive/ROADMAP-2026-12-24-r136.md`](archive/ROADMAP-2026-12-24-r136.md);
R-127, R-128 and R-129, closed 2026-12-23, are in
[`docs/archive/ROADMAP-2026-12-23-r127-r129.md`](archive/ROADMAP-2026-12-23-r127-r129.md).
Nothing in any archive is reopened by this document.

## How to add an item

1. Give it an ID (`R-NN`, after the highest ID in this file or its archives),
   priority, status, problem,
   outcome, dependencies, and exit criteria, with `- [ ]` on the status line.
2. Link the ADR or test evidence that justifies it; keep detail in the owning
   document instead of duplicating it here.
3. Do not tick the box or claim completion without recorded validation commands
   and results.
4. On completion, move evidence to `docs/TEST_PLAN.md` or `CHANGELOG.md`, mark
   the item `Done`, then move its full record to the current dated archive and
   remove it from this document.
