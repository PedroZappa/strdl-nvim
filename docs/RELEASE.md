# Release notes and checklist — `strdl.nvim`

**Status:** `v1.8.0` is the current published release (2026-12-26, `0844381`).
By operator decision on 2026-12-31, all post-`v1.8.0` work is grouped into a
single `v1.10.0` minor release. That includes the local `v1.9.0` tag at
`a9b8b96` (2026-12-29, unpublished and superseded): the opt-in ADR-0082
context writer and ADR-0083 muted runtime endpoint, the
`strudel-lsp-server@1.9.4` / `tree-sitter-strudel@3.0.2` pins
(ADR-0084/0085), the Atlas-derived offline reference (ADR-0086), and the
R-137/R-138/R-140/R-141/R-144/R-145 closures, plus the subsequent
R-147 / ADR-0088–0100 mixer, scaffold and slider work. R-139's residual-risk
acceptance is signed in `strudel-mcp/docs/development/
RUNTIME_A1_THREAT_MODEL.md`; GitHub release publication remains
operator-gated. See
[`v1.10.0` candidate readiness](#v1100-candidate-readiness).
`config_version = 1` and `strdl/1` are unchanged. `v1.7.0` was the
preceding published release (2026-12-23, `5ea3d45`; required CI run
`51343236625`). This is the sole authority for current release status and
compatibility pins; earlier release records below are historical.
`v1.5.1` was the preceding patch release (LSP pin refresh), tagged on
2026-12-21; its gate evidence is recorded below.
`v1.5.0` was tagged
and pushed at `751ce54` on 2026-12-21 after the local gate passed 959 checks
across 63 specs and required CI was green at pre-release commit `f7ca481` in run
`50799367971` and candidate `ee97643` in run `50800465710`. `v1.4.0` is tagged
at `870eb85` and published on 2026-12-21; `v1.3.0` is tagged at `d5a97c2` on
2026-12-19, `v1.2.0` at
`993436f` on 2026-12-18. `v1.1.1` is a patch off `v1.1.0`. `v1.0.1` is tagged at
`13af3af`; v0.1.0 is published and v0.2.0 is tagged. The local gate and required
CI matrix must be green at each release commit before tagging. No tag, push or
publication is automatic; each is an explicit operator approval.

`v1.0.1` is tagged at release commit `13af3af` and published as a GitHub
release. Required CI at that commit passed in run `50051505024` (all four
Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory skipped). The
deterministic local gate passed 845/845 checks across 58 specs. No tag, push
or publication was automatic; each was an explicit operator approval.

`v1.1.0` is tagged at release commit `a9dc84d` and published as a GitHub
release. Required CI at that commit passed in run `50118389859` (all four
Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory skipped). The
deterministic local gate passed 859/859 checks across 59 specs. No tag, push
or publication was automatic; each was an explicit operator approval.

`v1.1.1` is tagged at release commit `f93e73d` and published as a GitHub release
on 2026-12-18. It ships the hidden-runtime browser discovery fix with no
stable-surface change (see `VERSIONING.md` for the deviation from the then-
planned `v1.0.2`, whose R-106 slot was later folded into `v1.4.0`). The
deterministic local gate passed 860/860 checks across 59
specs, with documentation coverage, JavaScript types and Markdown width clean.
Required CI at the release commit passed in run `50256211439` (all four
Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory skipped), with the same
tree green in PR runs `50177993382` and `50178061002`. No tag, push or
publication was automatic; each was an explicit operator approval.

`v1.2.0` is tagged at release commit `993436f` and published as a GitHub release
on 2026-12-18. It ships two additive editor commands, `:StrdlMetadata` (R-102)
and `:StrdlScaffold` (R-103), each with a completed operator walk. The
deterministic local gate passed 873/873 checks across 60 specs, with
documentation coverage, JavaScript types and Markdown width clean. Required CI
at the candidate commit passed in run `50282810172`, and at the release commit
in run `50284832683` (all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs;
advisory skipped). No pins or support floors change in this release, so the
compatibility matrix below is unchanged. No tag, push or publication was
automatic; each was an explicit operator approval.

`v1.3.0` is tagged at release commit `d5a97c2` and published as a GitHub release
on 2026-12-19. It closes R-79, R-94, R-99, R-111 and R-114: a sixth sidebar
export tab, bounded WAV render knobs, a documented pinned MIDI/OSC send surface,
and a source-highlight flicker fix. The deterministic gate passed 893/893
checks across 61 specs, with documentation coverage, JavaScript types and
Markdown width clean. Required CI at the release commit passed in run
`50488243302` (all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs; advisory
skipped). The opt-in real WAV check produced a bounded RIFF/WAVE file. No pins
or support floors change in this release, so the compatibility matrix below is
unchanged. No tag, push or publication was automatic; each was an explicit
operator approval.

Planned release grouping and the `dev` / `main` branch flow are owned by
[`VERSIONING.md`](VERSIONING.md); this document owns the gate, pins, upgrade
guide, and release artifact checklist for the version being cut.

## `v1.10.0` candidate readiness

The candidate on local `main` (17 commits past the unpublished `v1.9.0` tag)
groups the `v1.9.0` candidate content with R-147, R-142/R-143 follow-ups and
ADR-0088–0100: anchored arrange HUD, formatted effect-chain preview,
cursor-based effect target resolution, named and aligned virtual slider rows,
opt-in global mixer presets with per-instrument sends and additive vetted
effect buses (`:StrdlMixer`, `:StrdlMixerBus`), `:StrdlNew`, sixteen-bus and
128-slider caps, default live slider presets, and per-effect theme-linked
slider colours. `config_version = 1`, protocol `strdl/1`, the three
`strudelLsp` settings keys, consent states and all pins below are unchanged.

- Local deterministic gate (`NO_COLOR=1 make verify`: 1353/1353 checks across
  79/79 specs, 386 documented files, strict JS types, 80-column Markdown,
  whitespace and structured health clean), help tags, shell syntax, advisory
  performance (`make perf-advisory`, `make perf-latency`) and the opt-in real
  bus-model probe (`make real-mixer`, 6/6 shapes with zero eval errors) are
  recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- All 12 cases of the 12-case `make mixer-wizard` catalog have recorded
  human passes (MX001–MX008 and MX030 earlier; MX009-bus-slider-colors,
  MX010-default-sliders and MX011-default-json-sliders on 2026-12-31 in
  `tests/fixtures/mixer-wizard/results/2026-12-31T11-54-53-300Z.jsonl`, with
  0 fail, 0 skip and 1 note). The MX010 note was resolved before the release
  cut by R-148, which carries tuned mixer and bus slider values across
  `static` and `sliders` variant switches.
- Required CI matrix green: run `52966324712` at `df85a52` (4/4 required jobs;
  one macOS stable runner cancellation with no steps was resolved by rerun).
- Remaining operator gate: authorize the annotated `v1.10.0` tag, its push,
  and GitHub release publication. Version grouping is decided: a single
  `v1.10.0` minor supersedes the unpublished `v1.9.0` tag. No tag, push or
  publication is automatic.

## `v1.8.0` release (published)

`v1.8.0` is a minor release adding upstream REPL parity, live slider controls,
widget option completion, readability aids for full-window backgrounds,
provenance-annotated Hydra starter snippets, and security/performance hardening
(R-126, R-130–R-132, R-134–R-136; ADR-0070–0081). `config_version = 1`,
protocol `strdl/1`, parser pin `2.2.1`, runtime pins and AGPL-3.0-or-later
remain unchanged; ADR-0081 raises the LSP pin to `strudel-lsp-server@1.8.0`
(additive MINOR with unchanged capability matrix, settings keys and diagnostic
codes);
additive config keys are the default-off `runtime.engine.feed_strudel`,
`runtime.engine.soundfonts`, `runtime.network.websocket` and
`visual.slider.mouse`, plus the default-on `lsp.completion.widget_options`
and `visual.background` (`scrim`, `high_contrast`). Local
`NO_COLOR=1 make verify` passed 1164/1164
checks across 72 specs, with 344 documented files, strict JavaScript types,
Markdown width, whitespace and structured health clean. Operator walks passed
11/11 (`make chord-audio-parity`) and 30/30 (`make extmarks-wizard`), attested
by the operator on 2026-12-25; wizard result logs are operator-held and
gitignored rather than committed per [`TEST_PLAN.md`](TEST_PLAN.md). Local
bootstrap refreshed the LSP to `1.8.0` on 2026-12-26; `make health` is warning
free and the opt-in real LSP and hidden-engine checks passed. Required CI passed
all four jobs at release commit `0844381` in run `51935801830` (after reruns of
cancelled macOS runner jobs; advisory skipped). Merged `dev` into `main`,
created annotated tag `v1.8.0` at `0844381`, pushed `main` and the tag, and
published the GitHub release on 2026-12-26.

## `v1.6.0` release (published)

`v1.6.0` is a minor release adding catalog-driven opt-in menus
(`make wizard` / `make real-check`), colorscheme-linked `Strdl*` UI highlights,
syntax/evaluation fixes, and refreshed pins:
`strudel-lsp-server@1.7.0`, `tree-sitter-strudel@2.2.1` (ABI 15),
`@strudel/web@1.4.0`, `@strudel/repl@1.4.0`, `@strudel/draw@1.3.0`,
`@strudel/hydra@1.3.0`, with `hydra-synth@1.4.0`, `@strudel/reference@1.2.2`,
`config_version = 1` and protocol `strdl/1` unchanged (ADR-0066, ADR-0067).
No capability, configuration key, diagnostic code, platform floor or protocol
changed. The local gate passed 1004 checks across 64 specs and the opt-in real
LSP, ABI and hidden-engine checks passed; evidence is in
[`TEST_PLAN.md`](TEST_PLAN.md). Required CI passed all four jobs in run
`51053376542` (Linux/macOS × Neovim 0.11/stable, Node 24; advisory skipped)
after reruns of a cancelled macOS stable runner job. Merged to `main`,
annotated tag `v1.6.0`, pushed and published on 2026-12-22 at `bdbfc2b`
(required CI `51065263788` passed all four required jobs).

## `v1.7.0` release (published)

`v1.7.0` is a minor release adding built-in completion-on-typing
(`lsp.completion.identifier_trigger`), curated LSP diagnostic defaults and
parser-gap filtering, `:StrdlPreview [path]` for exported PNG/WAV, a network
sample-map notice and `runtime.network.sample_maps = false` offline switch,
full-window `vim.ui.img` backgrounds for the nine underscoreless REPL draw
methods plus Hydra (ADR-0068), sidebar auto-open (ADR-0069), unified one-step
bootstrap (ADR-0023/0056 amendments), and local security/performance hardening.
`config_version = 1`, protocol `strdl/1`, pins and AGPL-3.0-or-later remain
unchanged; sidebar auto-open adds one additive boolean key (ADR-0069). Local
`NO_COLOR=1 make verify` passed 1063/1063 checks across 67
specs, the opt-in real full-window, Hydra, sample-network, WAV export,
animate-lifecycle and I/O-peer checks passed, and the operator
`make full-window-wizard` walk passed 18/18 with 0 skip and 0 note
(`tests/fixtures/full-window-wizard/results/2026-12-23T11-10-42-447Z.jsonl`).
Required CI passed all four jobs at release commit `5ea3d45` in run
`51343236625` (after reruns of cancelled macOS runner jobs; advisory skipped).
Merged `dev` into `main`, created annotated tag `v1.7.0` at `5ea3d45`, pushed
`main` and the tag, and published the GitHub release on 2026-12-23. Evidence is
in [`TEST_PLAN.md`](TEST_PLAN.md).

## `v1.5.1` release

`v1.5.1` is a patch release for the LSP compatibility pin refresh recorded in
ADR-0065. It contains the pin change at `9f322a9` and the release-preparation
commit `e7cd45b`, with required CI green at the latter. No stable-surface,
configuration-version, protocol, capability or platform-floor change is
included; the compatibility matrix below applies.

## Pin refresh details

At the `v1.5.1` release the LSP pin was `strudel-lsp-server@1.6.0` (ADR-0065;
the current pin is `1.9.4` per ADR-0085). This is an additive MINOR over the
`1.5.0` candidate; no capability, configuration key, diagnostic code, platform
floor or protocol changed. The `v1.5.1` release records the tag and
publication. After an approved opt-in local install on 2026-12-22, `:checkhealth
strdl` reports `1.6.0` with no version-mismatch warning and the real-server
smoke passed against the installed `1.6.0` binary; evidence is in
[`TEST_PLAN.md`](TEST_PLAN.md).

## `v1.5.0` candidate record (historical)

The notes below were prepared before the `v1.5.0` tag and fast-forward push to
`main` at `751ce54` on 2026-12-21; they are retained as candidate evidence.
GitHub release publication for `v1.5.0` is not claimed here.

- `v1.5.0` — visual sources, offline discovery and MCP lookup: R-108, R-95,
  R-109, R-110, R-112, R-113 and R-115. R-108's PoC and baseline are recorded;
  R-95 has operator verdicts for inline and negative-z background presentation;
  R-109/110/112 add documented opt-in APIs with deterministic specs; R-113
  defers the Strudel 1.4.0 pin refresh by ADR-0063; R-115 adds the default-off,
  read-only MCP client accepted by ADR-0064, with all ten operator wizard cases
  passed. ADR-0060/0061/0062 accept the earlier surfaces.

Local deterministic gate: `NO_COLOR=1 make verify` passed 959 checks across 63
specs with documentation coverage, JavaScript types, Markdown width and
whitespace clean. Required CI was green at pre-release commit `f7ca481` in run
`50799367971` and at candidate commit `ee97643` in run `50800465710` (all four
required jobs; advisory skipped), after earlier transient and width-gate
failures were resolved. No tag or release artifact is claimed here.
Compatibility pins
are unchanged: Neovim 0.11+, ABI 15 parser `2.1.1`, LSP `1.5.0`, helper Strudel
packages `1.3.0` / `1.2.6`, `config_version = 1` and protocol `strdl/1`.

## Compatibility pins

| Item | Pin |
| --- | --- |
| Neovim | Neovim 0.11+; `vim.ui.img` backend requires 0.13+ |
| Lua | Lua embedded in the tested Neovim versions (LuaJIT on the required matrix); CI prints `jit.version` / `_VERSION`; no standalone Lua toolchain in the gate |
| Tree-sitter | ABI 15 |
| Parser | `tree-sitter-strudel@3.0.2`, language `strudel`, scope `source.strdl` (ADR-0084) |
| LSP server | `strudel-lsp-server@1.9.4` over stdio |
| Node | Node 24 required in CI; Node 26 opt-in |
| JS type checker | `typescript@6.0.3` and `@types/node@22.20.1` pinned in `runtime-helper/package-lock.json`; `make types-check` gates `make verify` and required CI (ADR-0054 amendment) |
| npm | `>=11 <12` for the published LSP server |
| Root config | `config_version = 1` |
| Helper envelope | `strdl/1` |
| Helper package | `strdl-runtime-helper` 0.1.0 (see `runtime-helper/package.json`) |
| Helper browser dependency | `playwright-core@1.65.1` (pinned exact; optional) |
| Helper Strudel packages | `@strudel/web@1.4.0`, `@strudel/repl@1.4.0`, `@strudel/draw@1.3.0` (exact optional dependencies; transitive `@strudel/core@1.3.0`, `@strudel/pattern@1.3.0` and `fraction.js@5.3.4` vendored locally) |
| Helper Hydra packages | `@strudel/hydra@1.3.0`, `hydra-synth@1.4.0` (exact optional dependencies, vendored locally) |
| Platforms | Linux and macOS required; Windows later/best-effort |

The helper lockfile and local Strudel/Hydra ESM assets are present in the
repository. Exact versions come from `runtime-helper/package-lock.json` and the
vendored `package.json` files; each vendored package includes its upstream
license file (AGPL-3.0-or-later, except MIT `fraction.js`). See
[ADR-0020](adr/0020-local-strudel-assets.md) and
[ADR-0021](adr/0021-hydra-local-assets.md) for the accepted provenance
decisions. Chromium remains a locally discovered executable and is reported by
the handshake, so no machine-specific version is fabricated as a release pin.

### Compatibility matrix (tested vs advisory)

| Combination | Status | Evidence |
| --- | --- | --- |
| Linux x64, Neovim 0.11 / stable, Node 24, npm 11 | Required and passed | CI runs 46315070324, 46315665788, 46380252373 |
| macOS arm64, Neovim 0.11 / stable, Node 24, npm 11 | Required and passed | Same CI runs |
| Node 26 / Neovim nightly | Advisory / opt-in | Kept non-gating: Node 24 is the published server's baseline CI version and nightly Neovim can change APIs between runs. Both run via `workflow_dispatch` with `advisory=true`. |
| Windows | Best-effort, advisory | Opt-in `windows-latest` job with `continue-on-error`; audio/graphics behavior is not validated enough to gate `v1.0.0` (ADR-0017). Run `49879615761` at `22ebff7` failed before the gate because PowerShell cannot parse `NO_COLOR=1 make verify`. Run `49884022309` at `dff6b3a` reached the gate with 781/791 checks passing; ten Windows-specific failures were fixed. Run `49890215585` at `fe446b4` left one failure: `nvim-dev.sh` passed Git Bash MSYS paths to native Neovim. That conversion is fixed. Run `49897561478` at `be8283a` found a Windows symlink fixture and an empty LuaLS runtime, both fixed. Run `49898874612` at `8bc5e45` had the Windows gate green; the LuaLS advisory job then exposed the full annotation baseline, now fixed locally to zero Warning findings. A fresh advisory dispatch is pending operator approval. |
| Chromium for the hidden engine | Auto-detected from macOS app paths or PATH when no path is configured; an explicit path or `CHROMIUM_PATH` wins; version reported in handshake | No exact release pin; opt-in real smoke passed on this machine (see `TEST_PLAN.md`) |
| `vim.ui.img` backend | Requires Neovim 0.13+, experimental | Stub-tested; no real terminal protocol in CI |
| `vim.ui.img` terminal support (Ghostty+tmux, Kitty, WezTerm, iTerm2) | Best-effort; no text fallback | Native backend and tmux passthrough recorded in [`TEST_PLAN.md`](TEST_PLAN.md) (R-85); R-21 is archived. Full-window backgrounds for underscoreless draw methods and Hydra (ADR-0060/0068) use the same backend; ADR-0068 documents fidelity deviations |
| `v1.7.0` additive surface | `lsp.completion.identifier_trigger = true`, `runtime.network.sample_maps = true`, `reference.sidebar.auto_open = true`, `:StrdlPreview [path]` | `config_version = 1` and `strdl/1` unchanged; curated LSP diagnostic severity, one-step bootstrap, sidebar auto-open and buffered full-window PNG frames; 18/18 operator full-window wizard verdicts in `tests/fixtures/full-window-wizard/results/2026-12-23T11-10-42-447Z.jsonl` |
| `v1.8.0` additive surface | live `slider()` extmarks, `runtime.engine.feed_strudel`, `runtime.engine.soundfonts`, `runtime.network.websocket`, `visual.slider.mouse`, `visual.background`, `lsp.completion.widget_options`, `:StrdlEnableAudioCapture` | `config_version = 1`, `strdl/1` and pins unchanged; bounded websocket signals, Chromium launch policy, waterfall `_spectrum` parity, composite layer reuse and chord-mark fixes; 11/11 chord-audio and 30/30 extmarks operator walks passed |
| `v1.10.0` additive surface (candidate) | `effects.mixer` config, `:StrdlMixer`, `:StrdlMixerBus`, `:StrdlNew`, `StrdlSlider<Effect>` highlight groups, aligned virtual slider rows, 16-bus and 128-slider caps | `config_version = 1`, `strdl/1` and pins unchanged; vetted-bus model only, dry-only strips for unsent tracks, tuned gain retention across `static`/`sliders` switches (R-148), and 12/12 recorded `make mixer-wizard` operator passes |

See [ADR-0024](adr/0024-v1-api-stability.md) for the stable, opt-in-stable, and
experimental surface tiers.

## Release notes summary

This first release provides editing and runtime integration for Strudel:
filetype and Tree-sitter support for `.strudel` /`.strdl`; published-v1 stdio
LSP
support with conservative, capability-gated UX; an optional hidden/headless Node
and Chromium runtime with explicit per-session audio consent; bounded
visual-frame and pattern-event pipelines; whole-buffer-default
evaluation with bounded history and non-modal feedback; and an optional
Telescope snippets picker with an action-identical fallback.

Inline visuals are image-only: evaluating code with a graphics call
(`_pianoroll`, `_punchcard`, `_spiral`, `_scope`, `_pitchwheel`, `_spectrum`, or
the plugin-specific `_animate`) makes the hidden page render a real
`@strudel/draw` canvas frame and emit a bounded local PNG as `visual_image`,
placed inline under its source line by `vim.ui.img`. A missing or failed image
backend gives one non-modal notice and zero visuals; audio is unaffected. The
renderer-free visualization core (ADR-0042) computes event, geometry, and
analyser data without a renderer. There is no text fallback, visual window, or
new dependency; see [`USER_MANUAL.md`](USER_MANUAL.md) §8 and
[ADR-0041](adr/0041-image-only-inline-visuals.md).

No telemetry is emitted. Composition text, frames, logs, and metrics stay
local. Performance numbers are advisory and are never sent anywhere.

## Required local checks

Run from the repository root:

```sh
NO_COLOR=1 make verify
make docs-tags && make clean
for script in tests/run.sh tests/integration/*.sh; do sh -n "$script"; done
git diff --check
```

`NO_COLOR=1 make verify` runs Lua syntax parsing, all deterministic Lua and
Node helper specs, and the structured health report. It never starts a real
browser, real server, real Telescope, network operation, or parser install. CI
uses the equivalent `node scripts/ci-make.mjs verify`, which sets `NO_COLOR=1`
in Node's environment and works in PowerShell as well as POSIX shells.

For v1.0.0 the required matrix first passed at candidate code commit `4637d1c`
in run `50034124982`. The release commit `9ac5298` passed the same four
Linux/macOS, Neovim 0.11/stable, Node 24 jobs in run `50039003366` (attempt 2);
the first attempt's macOS stable job was cancelled after about 15 minutes with
no logs, so the full matrix was re-run at that commit. Advisory jobs were
skipped in both runs. The tag waited for the green release-commit run.

Named deterministic layers are available through `make test-layer LAYER=<name>`
for `all`, `unit`, `lsp`, `runtime`, `visual`, `picker`, `observability`,
`workspace`, `io`, `ux`, and `session`. The `ux` layer covers tutorial,
dashboard, text objects, statusline, and history views; the `session` layer
covers opt-in persistence, named sessions, and `VimLeavePre` cleanup with a
stubbed data directory and the noop provider. The `integration` layer is opt-in
only.

## Required CI

The workflow in `.github/workflows/test.yml` defines required jobs on Linux and
macOS with Neovim 0.11 and current stable, using Node 24. Nightly Neovim and
Node 26 are advisory/opt-in. Windows, real Chromium, real Telescope, real LSP,
real image protocols, network access, and telemetry are excluded.

CI must be run and green on the release commit before tagging. The local
checks above do not substitute for a workflow run. Required run 46315070324
passed all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs at candidate
commit `670e07a`, run 46315665788 passed the same matrix at code commit
`1c44c25`, and required run 46380252373 passed the same matrix at release
commit `e330338`; advisory jobs were skipped. The v0.1.0 tag and GitHub release
were published after the release-commit run.

## Opt-in checks

These are local, explicit, and never part of the required gate:

```sh
STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh
STRDL_REAL_ENGINE=1 node tests/integration/real_engine_perf.mjs
STRDL_REAL_ENGINE=1 node tests/integration/real_engine_controls.mjs
STRDL_REAL_ENGINE=1 node tests/integration/real_engine_hydra.mjs
STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh
STRDL_REAL_TELESCOPE=1 sh tests/integration/real_telescope.sh
STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh
```

Each script prints `SKIP` unless its opt-in variable is set and required local
prerequisites are present. No script installs software or contacts a network
service.

### DAW audio send workflow (R-96)

Strudel audio is Web Audio in the hidden Chromium, so sending it to a DAW uses
the system output device rather than a protocol message. Both knobs default
off and are session-only:

- Linux: create a PulseAudio/PipeWire null sink (for example
  `pactl load-module module-null-sink sink_name=strdl_daw`), pick `strdl_daw`
  in the sidebar's Audio Output Device row, and record its monitor in the DAW;
  with JACK, route Chromium's output ports into the DAW.
- macOS: install BlackHole or Loopback, pick that device in the sidebar, and
  set it as an input in the DAW (add Chromium as a Loopback source).
- Set `runtime.audio.multi_channel_orbits = true` to map orbits to output
  channels and confirm the channel count in the DAW.

`audio_device_name` drives Web Audio `setSinkId()` from read-only local device
discovery; a failed selection warns and falls back to system output. No
dependency, protocol version, network path or implicit device change is added.
See `USER_MANUAL.md` section 10.2 for detail and `TEST_PLAN.md` for the opt-in
operator result.

## Release blockers

- Required CI passed on candidate commit `670e07a` in run 46315070324, on
  code commit `1c44c25` in run 46315665788, and on release commit `e330338` in
  run 46380252373 for Linux and macOS with Neovim 0.11 and current stable and
  Node 24. That release-commit run cleared tagging; tag `v0.1.0` and the GitHub
  release are published.
- A later required run `48486240634` passed all four jobs at commit `867f376`
  (Linux and macOS, Neovim 0.11 and stable/0.13, Node 24) after the LSP
  diagnostics namespace fix; the advisory jobs were skipped. This closes
  roadmap R-72; see [`TEST_PLAN.md`](TEST_PLAN.md).
- Real hidden-Chromium startup, draw-canvas PNG capture, no-autostart
  evaluation,
  stop cancellation, and the panic control sequence are verified locally with
  bundled local Strudel assets. WP9 adds verified opt-in real Hydra PNG capture
  from the same local origin with no network fetch.
- The opt-in real LSP smoke passed against the installed `1.5.0` server during
  the v1.5.0 candidate and against installed `1.6.0` on 2026-12-22: client
  attach, exact settings keys, and a `textDocument/documentSymbol` response.
  The ABI check passed against the installed `2.1.1` parser. These are dated
  point-in-time results; the current pins are `1.9.4` (ADR-0085) and `3.0.2`
  (ADR-0084),
  and post-v1 negotiated capabilities remain unconsumed. Real Telescope
  registration and action verification passed locally. See
  [`Known limitations`](#known-limitations) for the dated evidence.
- The pinned parser is installed locally and active Tree-sitter highlighting was
  confirmed with `:checkhealth strdl` and `STRDL_ABI_CHECK=1`.
- `runtime-helper/package-lock.json`, vendored `package.json` files, and
  `LICENSE` files exist and provide the exact `@strudel` pins and provenance.
- The formal AGPL-3.0 license and provenance audit is complete in
  [ADR-0025](adr/0025-license-and-provenance-audit.md); every vendored package
  keeps its upstream `LICENSE`. `strudel-atlas` is AGPL-3.0-or-later but is not
  vendored. Privacy and security boundaries are recorded in
  [ADR-0026](adr/0026-privacy-and-security-boundaries.md).

## Known limitations

- Real audio playback still requires a local Chromium and the optional runtime;
  the opt-in smoke verified startup, connect, no-audio evaluate, draw-canvas PNG
  capture, stop cancellation, panic controls, and quit. The 2026-12-15 opt-in
  consent check granted session audio, started a short set without an eval error
  and stopped cleanly; on 2026-12-15 an operator confirmed audible output from
  that check, closing R-76. A real local WAV export produced a valid RIFF/WAVE
  file, so offline rendering is
  verified; real external OSC/MIDI devices remain opt-in and unverified, and
  R-79 was explicitly deferred to post-v1.0.0 by the operator on 2026-12-16.
  WP9's
  opt-in `make real-engine-hydra` verified a real local Hydra PNG frame without
  network access; WebGL capability still depends on the local Chromium. The real
  control check verifies client-visible suppression; an already-started
  `page.evaluate` cannot be aborted, and Lua panic barrier ordering remains
  covered by deterministic fakes.
- WP9 is DONE with approved AGPL Hydra pins and vendored local assets. WP10's
  deterministic project config, snippet trust/recents/favorites, and local
  sample browsing are implemented and locally verified; opt-in real Telescope
  and real LSP checks were not re-run for that increment. WP11's exports,
  OSC/WebMIDI configuration, and audio knobs are implemented and locally
  verified with fakes; real WAV rendering against local Strudel assets and real
  external devices remain opt-in. WP12 onboarding and WP13 named sessions with
  opt-in local persistence are implemented, with dedicated `ux` and `session`
  test layers in the required gate.
- WP8 metrics are advisory; `make perf-advisory` records local synthetic
  median/p95 timing and frame-throughput fps, while `make real-engine-perf` and
  `make real-engine-controls` verified real hidden-engine frame bursts, heavier
  no-autostart evaluation, stop cancellation, panic controls, and bounded helper
  counters. All results are in `docs/TEST_PLAN.md`; no timing budget gates CI.
- `strudel-lsp-server@1.1.0` passed the same opt-in smoke as an advisory
  compatibility check while the pin was still `1.0.0`. The current pin is
  `1.9.4` (ADR-0085); post-v1 negotiated capabilities remain unconsumed. On
  2026-12-10 the opt-in real LSP smoke passed against the installed `1.4.0`
  binary (exact settings keys and `documentSymbol`) and the ABI check passed
  against the installed `2.1.1` parser with both official queries; evidence is
  in [`TEST_PLAN.md`](TEST_PLAN.md). On 2026-12-13 the opt-in real LSP smoke
  also
  passed against the installed `1.5.0` binary after an approved bootstrap, and
  the ABI check passed against the rebuilt `2.1.1` parser. Upstream records
  additive-only changes and the deterministic gate asserts the new pins and
  official query.
- The advisory Windows job in dispatch run `49879615761` (commit `22ebff7`,
  2026-12-16) failed in its first step: PowerShell treats `NO_COLOR=1` as a
  command name, so `NO_COLOR=1 make verify` never ran and no Windows test result
  was produced. This was a CI shell-syntax limitation, not a plugin failure. CI
  now uses `node scripts/ci-make.mjs verify` with `shell: bash` on that job, so
  the variable is set in Node's environment and make recipes keep a POSIX
  toolchain. Windows stays best-effort with `continue-on-error` and the required
  matrix is unchanged. A second advisory dispatch, run `49884022309` at
  `dff6b3a`, confirmed the shell fix: the Windows job ran the whole gate and
  reported 781 passed / 10 failed across 51 of 55 specs. The ten failures were
  platform assumptions in path assertions, ESM child imports and export
  containment; they were fixed afterwards and have not yet been re-dispatched.
  In that run the required macOS 0.11 job was cancelled after about 15 minutes
  with no logs, so the required matrix was not fully green; the other required
  jobs and the nightly/Node 26 advisory jobs passed. A third advisory dispatch,
  run `49890215585` at `fe446b4`, had all four required jobs and both other
  advisory jobs green; the Windows job had a single remaining failure,
  `nvim-dev overrides the published plugin after a manager-style rtp reset`.
  Its log showed Git Bash paths (`/d/a/...`, `/tmp/...`) handed to native
  Windows Neovim. `scripts/nvim-dev.sh` now converts those through `cygpath`
  when available and keeps POSIX paths unchanged otherwise. Windows stays
  best-effort. A fourth advisory dispatch, run `49897561478` at `be8283a`, had
  all required jobs green and two advisory failures: a Windows symlink fixture
  created a directory link without libuv's `dir` flag, and the LuaLS job read
  headless `:echo` messages instead of stdout for `VIMRUNTIME`. Both are fixed.
  A fifth advisory dispatch, run `49898874612` at `8bc5e45`, had the Windows
  gate
  green and the required matrix green except a macOS stable job cancelled by the
  runner. The LuaLS job then reported the full Warning-level baseline: 91
  editor-visible annotation/API defects and 408 test-double and nil-check
  findings. All were fixed without suppressing a diagnostic or changing
  `.luarc.json`; the local Warning-level check is now clean. At that point
  `make verify` passed 811 checks across 55 specs; the deterministic gate at
  that point was 836 checks across 58 specs. A fresh advisory dispatch awaits
  operator approval for the CI verdict.
- R-78 and R-86 were closed on 2026-12-16 operator attestation; their per-walk
  JSONL logs are operator-held rather than committed, so no agent claims to have
  reproduced the browser sessions. The Kitty, WezTerm and iTerm2 rows of the
  native-image matrix remain untested, and the release-candidate advisory
  re-runs
  are tracked under R-81. None of these adds an opt-in command to the required
  gate. See the recorded summaries in [`TEST_PLAN.md`](TEST_PLAN.md).
- WP5 is DONE, and WP12 completed the offline tutorial lessons, dashboard,
  text objects, statusline helper, and docs entries. `:StrdlPerf` reports the
  implemented WP8 counters. Future onboarding polish is tracked in
  [`ROADMAP.md`](ROADMAP.md).

## `v0.1.0` → `v1.0.0` upgrade guide

- **Config:** `config_version = 1` remains current. Legacy `parser.name`,
  `parser.install`, and `parser.filetypes` keys are still migrated in memory
  with
  a warning. No new root config key is required by the pin upgrade or bootstrap.
- **Pins:** update installs to `strudel-lsp-server@1.9.4` and
  `tree-sitter-strudel@3.0.2`. Existing bootstrapped installs can be refreshed
  with `:StrdlBootstrap` after removing the old data-prefix artifacts; see
  [Dependency install, update, and rollback](#dependency-install-update-and-rollback)
  below.
- **LSP behavior:** capability gating is unchanged. Formatter-backed formatting
  and additive negotiated features from newer servers are not enabled by this
  release.
- **Commands/API:** the `:Strdl*` command set and canonical `strdl.*` functions
  are stable per ADR-0024. `:StrdlBootstrap` is additive; no existing command is
  renamed.
- **Helpers/protocol:** `strdl/1` envelopes, consent states, and
  `strdl/health_report/1` are unchanged. Visual source names and window URIs are
  unchanged.

## Dependency install, update, and rollback

`:StrdlBootstrap` / `make bootstrap` installs exact top-level pins from
`lua/strdl/config.lua`: `strudel-lsp-server@1.9.4` into
`stdpath('data')/strdl/npm`, `tree-sitter-strudel@3.0.2` into
`stdpath('data')/strdl/parser`, and hidden-runtime helper dependencies via
`npm ci --prefix runtime-helper` when the plugin directory is writable
(ADR-0023 amendment, ADR-0056 amendment). `:StrdlInstallRuntime` /
`make install-runtime` remains the helper-only subset. npm resolves transitive
dependencies for the LSP; the plugin does not vendor a consumer lockfile. The
helper's own dependencies remain pinned by `runtime-helper/package-lock.json`;
`make helper-refresh` reinstalls them from that lockfile and re-vendors the
Strudel assets. Everything is explicitly opt-in and never part of `check`,
`verify`, or CI.

- **Update:** edit the validated pins in `config.lua` (with an ADR), remove the
  old data-prefix artifacts, and re-run `:StrdlBootstrap`.
- **Rollback:** remove `stdpath('data')/strdl/npm` and
  `stdpath('data')/strdl/parser`, and (if helper deps were installed by
  `:StrdlBootstrap`) `runtime-helper/node_modules`; restore the previous pins,
  then re-run `:checkhealth strdl`. No global npm state is changed.
- **Mismatch:** `:checkhealth strdl` reports installed vs expected versions and
  names the exact directory to remove before re-running the bootstrap.
- **Offline users:** install the published artifacts manually and leave
  `parser.auto_install = false`; health still reports what is missing.

See [ADR-0023](adr/0023-opt-in-tooling-bootstrap.md) for why installation is
opt-in and [ADR-0026](adr/0026-privacy-and-security-boundaries.md) for the
network/filesystem boundaries.

## Release artifact checklist

- [x] `NO_COLOR=1 make verify` green at the candidate code commit `4637d1c`
  (841/841 checks across 58 specs, docs 259 files, types and Markdown width
  clean, health green; `git diff --check` clean — recorded in `TEST_PLAN.md`).
- [x] `make docs-tags` run to verify help-tag generation, then `make clean`;
      `doc/tags` is generated, gitignored and not shipped as a tracked release
      artifact (Neovim refreshes tags on demand).
- [x] Required CI matrix green at the candidate code commit `4637d1c` in run
      `50034124982` (Linux/macOS, Neovim 0.11/stable, Node 24; all four jobs
      green, advisory skipped). The release-commit run is an operator action
      recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- [x] Opt-in `v1.0.0` gate items R-78 and R-86 marked `Done` in
      `docs/archive/ROADMAP-2026-12-17.md` on operator attestation recorded in
      `TEST_PLAN.md` (per-walk JSONL logs operator-held), with R-79 explicitly
      deferred to post-v1.0.0 in `docs/ROADMAP.md`.
- [x] `CHANGELOG.md` contains a `v1.0.0` section with pins and known
      limitations.
- [x] Tag `v1.0.0` created at release commit `9ac5298` and published as a
      GitHub release only after the checklist was complete (run `50039003366`).

Agent-side items were recorded on 2026-12-15 and refreshed on 2026-12-17 with
the green candidate code commit, the deterministic gate, the green
release-commit run and the gate-item closure. The tag, its push and the GitHub
release were operator actions, each with explicit approval.

Do not tag `v1.0.0` while any P0 item in `docs/ROADMAP.md` remains unchecked.

### `v1.1.1` release artifacts

- [x] `NO_COLOR=1 make verify` green at the release candidate: 860/860 checks
      across 59 specs, 261 documented files, JavaScript types and Markdown
      width clean, structured health green, `git diff --check` clean. Recorded
      in [`TEST_PLAN.md`](TEST_PLAN.md).
- [x] `make docs-tags` and `make clean` verified; `doc/tags` is generated,
      gitignored and not a tracked release artifact.
- [x] Required CI matrix green at the release commit `f93e73d` in run
      `50256211439` (Linux and macOS, Neovim 0.11 and stable, Node 24; advisory
      skipped), with the same tree green in runs `50177993382` and
      `50178061002`.
- [x] `CHANGELOG.md` has a `v1.1.1` section with the fix; `VERSIONING.md`
      records the deviation from the then-planned `v1.0.2` and the later
      folding of R-106 into `v1.4.0`.
- [x] Tag `v1.1.1` created at the release commit on `main`, pushed, and
      published as a GitHub release on 2026-12-18 after CI was green. Each step
      was an explicit operator approval.

### `v1.2.0` release artifacts

- [x] `NO_COLOR=1 make verify` green at candidate commit `e636345`: 873/873
      checks across 60 specs, 266 documented files, JavaScript types and
      Markdown width clean, structured health green, `git diff --check` clean.
      Recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- [x] `make docs-tags` and `make clean` verified; `doc/tags` is generated,
      gitignored and not a tracked release artifact.
- [x] Required CI matrix green at candidate commit `e636345` in run
      `50282810172` (Linux and macOS, Neovim 0.11 and stable, Node 24;
      advisory skipped).
- [x] Required CI matrix green at the release commit `993436f` in run
      `50284832683` (Linux and macOS, Neovim 0.11 and stable, Node 24; advisory
      skipped), with the same tree green in run `50282810172`.
- [x] `CHANGELOG.md` has a `v1.2.0` section with both commands; `VERSIONING.md`
      records the published release and CI runs.
- [x] Merged `dev` into `main`, created annotated tag `v1.2.0` at that commit,
      pushed `main` and the tag, and published the GitHub release. Each step
      had explicit operator approval.

### `v1.3.0` release artifacts

- [x] `NO_COLOR=1 make verify` green on candidate commit `f20492c`: 893/893
      checks across 61 specs, 269 documented files, JavaScript types and
      Markdown width clean, structured health green, `git diff --check` clean.
      Recorded in [`TEST_PLAN.md`](TEST_PLAN.md).
- [x] `make docs-tags` and `make clean` verified; `doc/tags` is generated,
      gitignored and not a tracked release artifact.
- [x] Required CI matrix green at the release commit `d5a97c2` in run
      `50488243302` (Linux and macOS, Neovim 0.11 and stable, Node 24; advisory
      skipped). This supersedes the candidate CI check for the same tree.
- [x] Required CI matrix green at the release-prep commit, which is the release
      commit.
- [x] `CHANGELOG.md` has a `v1.3.0` section; `VERSIONING.md` records the
      candidate run and the pending release-commit run.
- [x] Merged `dev` into `main`, created annotated tag `v1.3.0` at that commit,
      pushed `main` and the tag, and published the GitHub release. Each step
      had explicit operator approval.

### `v1.4.0` release artifacts

- [x] R-96 is Done in `docs/archive/ROADMAP-2026-12-20.md`, with operator
      I006/I007/I008 verdicts recorded in `TEST_PLAN.md`.
- [x] `NO_COLOR=1 make verify` green at the release-prep candidate: 933/933
      checks across 62 specs, 284 documented files, JavaScript types and
      Markdown width clean, structured health green, `git diff --check` clean.
- [x] `make docs-tags` and `make clean` verified; `doc/tags` is generated,
      gitignored and not a tracked release artifact.
- [x] `CHANGELOG.md` has a `v1.4.0` section; `VERSIONING.md` records the group
      and its publication.
- [x] Required CI matrix green at the release commit `870eb85` in runs
      `50766143312` and `50766988816` (Linux and macOS, Neovim 0.11 and stable,
      Node 24; all four required jobs green, advisory skipped). Both were
      operator-authorized pushes of `dev` at the candidate commits.
- [x] Merged `dev` into `main` with a fast-forward, created annotated tag
      `v1.4.0` at `870eb85`, pushed `main` and the tag, and published the GitHub
      release on 2026-12-21. Each Git-mutating step had explicit operator
      approval.
- [x] `main` HEAD equals the published `v1.4.0` tag at `870eb85`.

### `v1.5.0` release artifacts (candidate)

- [x] R-108, R-95, R-109, R-110, R-112 and R-113 are archived on 2026-12-21;
      R-115 is archived on 2026-12-21 with all operator wizard verdicts recorded
      in `TEST_PLAN.md`.
- [x] `NO_COLOR=1 make verify` green at the release-prep candidate: 959/959
      checks across 63 specs, 289 documented files, JavaScript types and
      Markdown width clean, structured health green, `git diff --check` clean.
- [x] `CHANGELOG.md` has a `1.5.0` section; `VERSIONING.md` records the group
      and its untagged candidate status.
- [x] Required CI matrix green at pre-release commit `f7ca481` in run
      `50799367971` (Linux and macOS, Neovim 0.11 and stable, Node 24; all four
      required jobs green, advisory skipped).
- [x] Required CI matrix green at candidate commit `ee97643` in run
      `50800465710` (Linux and macOS, Neovim 0.11 and stable, Node 24; all four
      required jobs green, advisory skipped).
- [x] Merged `dev` into `main` with a fast-forward, created annotated tag
      `v1.5.0` at `751ce54`, and pushed `main` and the tag on 2026-12-21. GitHub
      release publication is not verified here.
- [x] Remote `main` HEAD equals the `v1.5.0` tag at `751ce54`.

### `v1.5.1` release artifacts

- [x] `CHANGELOG.md` has a `1.5.1` section; `VERSIONING.md` records the patch.
- [x] `NO_COLOR=1 make verify` green at the pin commit `9f322a9`: 959/959
      checks across 63 specs, 289 documented files, JavaScript types, Markdown
      width and whitespace clean, structured health report completed.
- [x] Required CI matrix green at `e7cd45b` in run `50816831645` (Linux and
      macOS, Neovim 0.11 and stable, Node 24; all four required jobs green,
      advisory skipped after an approved rerun of the cancelled macOS jobs).
- [x] Merged `dev` into `main` with a fast-forward, created annotated tag
      `v1.5.1`, pushed `main` and the tag, and published the GitHub release.
      Each Git-mutating step needed its own explicit operator approval.
- [x] `main` HEAD equals the published `v1.5.1` tag after publication.

### `v1.7.0` release artifacts

- [x] `CHANGELOG.md` has a `1.7.0` section; `VERSIONING.md` records the group
      and its release-commit/CI status.
- [x] `NO_COLOR=1 make verify` green at the release candidate: 1063/1063
      checks across 67 specs, 313 documented files, JavaScript types, Markdown
      width, whitespace and structured health clean.
- [x] `make docs-tags && make clean`, shell syntax (`sh -n`) and
      `git diff --check` verified.
- [x] Opt-in real full-window, Hydra, sample-network, WAV export,
      animate-lifecycle, audio-consent and I/O-peer checks PASS; operator
      `make full-window-wizard` passed 18/18 (0 skip, 0 note) in
      `tests/fixtures/full-window-wizard/results/2026-12-23T11-10-42-447Z.jsonl`;
      evidence in `TEST_PLAN.md`.
- [x] Required CI matrix green at release commit `5ea3d45` in run
      `51343236625` (all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs
      after reruns of cancelled macOS runner jobs; advisory skipped).
- [x] Merged `dev` into `main` with a fast-forward, created annotated tag
      `v1.7.0` at `5ea3d45`, pushed `main` and the tag, and published the GitHub
      release on 2026-12-23. Each Git-mutating step had explicit operator
      approval; `main` HEAD equals the published `v1.7.0` tag.

### `v1.8.0` release artifacts (prepared)

- [x] `CHANGELOG.md` has a `1.8.0` section; `VERSIONING.md` records the group
      and its candidate status.
- [x] `NO_COLOR=1 make verify` green at the prepared candidate on `dev`:
      1164/1164 checks across 72 specs, 344 documented files, JavaScript types,
      Markdown width, whitespace and structured health clean.
- [x] Operator walks attested 2026-12-25: `make chord-audio-parity` 11/11 and
      `make extmarks-wizard` 30/30; wizard result logs are operator-held and
      gitignored per `tests/unit/release_spec.lua`.
- [x] Required CI matrix green at the `v1.8.0` release commit (run
      `51935801830`; Linux and macOS, Neovim 0.11/stable, Node 24; advisory
      skipped), as recorded in the `v1.8.0` release section above.
- [x] Merged `dev` into `main`, created annotated tag `v1.8.0`, pushed `main`
      and the tag, and published the GitHub release on 2026-12-26 with
      explicit operator approval for each Git-mutating step.

### `v1.10.0` release artifacts (prepared)

- [x] Operator decision 2026-12-31: group all post-`v1.8.0` work into a single
      `v1.10.0` minor; the local `v1.9.0` tag at `a9b8b96` stays unpublished.
- [x] `CHANGELOG.md` has a `1.10.0` candidate section containing the former
      `1.9.0` candidate and all unreleased entries; `VERSIONING.md` records
      the grouping.
- [x] `NO_COLOR=1 make verify` green at the prepared candidate on `main`:
      1351/1351 checks across 79/79 specs, 386 documented files, strict JS
      types, 80-column Markdown, whitespace and structured health clean;
      `make docs-tags && make clean`, `sh -n` and `git diff --check` clean.
      Fixes the three issues found in required CI run `52873819549`.
- [x] R-148 implemented before the cut with regression coverage; `NO_COLOR=1
      make verify` green at 1353/1353 checks across 79/79 specs.
- [x] Opt-in `make real-scaffold` (15/15 fixtures) and `make real-mixer`
      (6/6 shapes, zero eval errors) recorded in `TEST_PLAN.md`.
- [x] Operator walks MX009, MX010 and MX011 recorded in
      `tests/fixtures/mixer-wizard/results/2026-12-31T11-54-53-300Z.jsonl`
      to complete 12/12 `make mixer-wizard` passes (0 fail, 0 skip, 1 note
      resolved by R-148).
- [x] Required CI matrix green: run `52966324712` at `df85a52` (4/4 required
      jobs, after a macOS stable runner cancellation with no steps was resolved
      by `gh run rerun --failed`).
- [x] Annotated tag `v1.10.0` created on `main` at `a8a44f3`, pushed, and
      published as the GitHub release; each Git-mutating step received explicit
      operator approval.
