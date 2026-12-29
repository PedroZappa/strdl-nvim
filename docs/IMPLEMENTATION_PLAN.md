# Implementation Plan — `strdl.nvim` (work-package record)

> **Historical record — do not use for current pins.** ADR-0067 (LSP `1.7.0`,
> parser `2.2.1`), ADR-0081 (LSP `1.8.0`), ADR-0084 (parser `3.0.2`) and
> ADR-0085 (LSP `1.9.4`) supersede the pin updates below. Current pins live in
> [`SPEC.md`](../SPEC.md) and `lua/strdl/config.lua`.

**Status:** Work-package record; implementation of WP0–WP13 is complete. This
document is retained as the historical plan and acceptance-criteria record, not
as a backlog. Future improvements are owned by [`ROADMAP.md`](ROADMAP.md).
WP0–WP7 established the documentation baseline, filetype/Tree-sitter/LSP
foundation, the versioned hidden runtime, evaluation/UI core, picker, and
first-release CI gate; required CI passed at the v0.1.0 release commit and that
release is published. WP8–WP11 added advisory observability, data-only workspace
config and trust, and local export/OSC/MIDI behind explicit gates; their visual
portions were superseded by [ADR-0041](adr/0041-image-only-inline-visuals.md).
WP12 added onboarding (tutorial, dashboard, text objects, statusline) and WP13
added named sessions with opt-in local persistence; both have dedicated `ux` and
`session` layers. At the 2026-12-10 increment the deterministic gate passed 385
checks and 0 failures across 51 specs; earlier counts in completed work packages
are historical evidence, not current totals. Current visuals are image-only
inline canvas PNGs placed by `vim.ui.img`
([`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md), [`USER_MANUAL.md`](USER_MANUAL.md)
§8), with the renderer-free core under
[ADR-0042](adr/0042-layered-visualization-engine.md). Real WAV rendering, real
external devices, real browser/server checks, and advisory timing remain opt-in
and are reported in [`docs/TEST_PLAN.md`](TEST_PLAN.md).

This plan supersedes older wording in the repository. Where earlier documents
describe a browser-attach/CDP runtime as the default, that text is historical
prior art and is explicitly overridden here. Completed work packages keep the
verification evidence and pins current at the time of their runs; do not read
those records as present-day compatibility claims or as a list of remaining
work. Current pins and decisions live in `SPEC.md` and `lua/strdl/config.lua`;
future work is in [`ROADMAP.md`](ROADMAP.md).

**Historical decision (ADR-0029, 2026-12-04):** the pins were advanced to
published `strudel-lsp-server@1.3.0` and `tree-sitter-strudel@2.1.1`; the
conservative LSP capability matrix and ABI 15 were unchanged. **Historical
decision (ADR-0022):** the pins were previously upgraded to
`strudel-lsp-server@1.2.1` and `tree-sitter-strudel@2.1.0`. The published
`1.2.1` server is a documentation-only patch over `1.2.0`; its additive
negotiated features remain unused, so the conservative capability gating is
unchanged. The `2.1.0` parser requires the matching official `highlights.scm`
(mini-notation captures). Historical verification records in completed work
packages retain the pins current at the time of those runs; they are evidence,
not current compatibility claims.

**Decision update (ADR-0049):** the current LSP pin is published
`strudel-lsp-server@1.5.0`; the parser stays at `tree-sitter-strudel@2.1.1`.
Upstream `1.5.0` is an additive MINOR: capability matrix, configuration keys,
diagnostic codes, stdio transport and platform floor are unchanged. No new
config key, capability or vendored artifact is introduced.

**Decision update (ADR-0065):** the current LSP pin is published
`strudel-lsp-server@1.6.0`; the parser stays at `tree-sitter-strudel@2.1.1`.
Upstream `1.6.0` is also an additive MINOR: capability matrix, configuration
keys, diagnostic codes, stdio transport and platform floor are unchanged. Its
generated language facts move to the Strudel 1.3.0/1.4.0 family; the plugin's
offline reference data and helper pins are unchanged. The locked decisions below
record the pin at the time this plan was written.

**Historical decision update (ADR-0029):** the pins were published
`strudel-lsp-server@1.4.0` and `tree-sitter-strudel@2.1.1`. Upstream `1.3.0`
/`1.4.0` are additive MINORs: capability matrix, configuration keys, diagnostic
codes, stdio transport and platform floor are unchanged. Parser `2.1.1` keeps
ABI 15 and the same CST; its only query change moves `@function.method` to the
property identifier with an explicit priority, which is the upgrade's shipped
official `highlights.scm`. No new config key, capability or vendored artifact is
introduced.

## Locked decisions (historical inputs to this plan)

- Plugin `strdl.nvim`, Lua module `strdl`, commands `:Strdl*`, filetype
  `strudel`, extensions `.strudel` / `.strdl`.
- Neovim **0.11+** floor. Use built-in `vim.lsp` (`vim.lsp.config()` /
  `vim.lsp.enable()`); **no `nvim-lspconfig` **.
- LSP target: published **`strudel-lsp-server@1.5.0`** over **stdio**. Only
  three settings keys will ever be forwarded: `strudelLsp.diagnostics.enabled`,
  `strudelLsp.diagnostics.severity`, `strudelLsp.inlayHints.enabled`. Capability
  gating stays conservative.
- Tree-sitter: **ABI 15** parser pinned to **`tree-sitter-strudel@2.1.1`**. Only
  the matching official `highlights.scm` and `locals.scm` queries will be
  shipped; no invented upstream query files.
- Runtime: **no visible browser window**. The default provider will be
  **`headless`**: a local Node helper owns a hidden/headless Chromium instance
  running Strudel through `@strudel/web` or `@strudel/repl`, with Web Audio via
  `superdough`. `custom` and `noop` providers remain in scope. The old
  browser-attach/CDP provider is **deferred advanced prior art**, not a
  first-release requirement.
- Explicit **autoplay gesture consent** remains mandatory. Config
  `runtime.engine.autoplay_gesture` defaults to `false` — never simulate a
  gesture; `'prompt'` asks for consent on the first audio start. There is
  deliberately **no ambiguous `true` default**: a per-session grant is explicit
  via `:StrdlEnableAudio` / `strdl.grant_autoplay()`. The helper enforces
  consent independently of Neovim (defense in depth), and health reports the
  current consent state.
- Versioning: root config carries `config_version = 1`; every helper protocol
  envelope carries `version = 'strdl/1'`. The handshake reports
  `helper_version`, `protocol_version`, bundled `@strudel` package versions,
  Chromium version, and capabilities. Config migration from older/unknown
  versions and release pins are in scope; unknown protocol versions are rejected
  rather than assumed compatible.
- Sessions: the default session is `default`. `start` owns helper + Chromium to
  `ready` **without audio**; `connect` attaches the transport; `disconnect`
  detaches the transport **without killing** helper/Chromium; `quit`
  stops/closes/kills. There is **no hidden synced buffer** — evaluation targets
  an explicit `bufnr`. A `VimLeavePre` handler performs cleanup. named sessions
  are implemented in WP13, while `strdl.sessions()` remains an experimental
  listing.
- Visuals are **first class**, with three targets/sources: (1) `@strudel/draw`
  canvas (pianoroll/spiral/scope) captured as PNG frames, (2) Hydra/WebGL output
  captured as PNG frames, (3) a **Neovim-native** pattern-event visualizer
  (`steps`/pianoroll/spiral) using highlights/extmarks and **no image
  protocol**. Frames will be streamed from the hidden engine to Neovim over the
  helper JSON-lines protocol. Visual windows are named `strdl://visual/draw`,
  `strdl://visual/hydra`, and `strdl://visual/native` with filetype
  `strdl-visual`. Terminology uses the `steps` token, never `step-grid`.
- Image rendering auto-detect will be planned as: `vim.ui.img` on Neovim 0.13+
  (experimental, PNG/Kitty protocol), optional `image.nvim` or `ueberzugpp`
  backend on 0.11/0.12, then ANSI/ASCII fallback (for example `chafa` /`viu` or
  an internal downsampler). Configurable fps, frame size limit, layouts
  `float|split|buffer|focus`, and pause-when-hidden behavior.
- Telescope is an **optional extension**: register `:Telescope strdl snippets`
  when `telescope.nvim` is installed, with a `vim.ui.select` fallback exposing
  the **same default/insert/preview actions**. Snippet directories are
  configurable. Preview uses syntax highlighting. Pick actions: default = load
  into a **new** `.strudel` buffer with full LSP/Tree-sitter; secondary = insert
  at cursor; secondary = preview only. **No auto-eval-on-pick.**
- Evaluation: a no-argument eval means `buffer` (the canonical whole-document
  path); `<leader>se` uses `auto`. Node/line/selection are explicit fragments
  composed with top-level declarations/imports. Fragments use
  `should_hush = false`; whole-buffer uses `should_hush = true`. Auto-eval uses
  `runtime.eval.auto_eval_mode = 'refresh_only'` (default) or `'autostart'` and
  **cannot start a set** in either mode; in-flight policy is
  `runtime.eval.in_flight = 'latest'` (latest-wins) and history is bounded at
  `runtime.history.max_entries = 200`. Auto-eval is cancelled on `BufLeave`
  /`FocusLost`/panic/stop/error, and tempo mapping prefills the command line.
  Parse/size safety and the `User` autocommands `StrdlEvalPre`, `StrdlEvalPost`,
  `StrdlRuntimeError`, `StrdlLog`, `StrdlStatusChanged` are in scope; the
  runtime error bridge (`evalError` → `StrdlRuntimeError` plus a structured log)
  is promoted into WP3/WP5.
- API/command parity: one canonical Lua API (enumerated in WP5) with thin
  `:Strdl*` command wrappers and no duplicated logic. Mappings use `grr` as the
  plugin operator prefix, never bare `gr`.

**Superseded visual decisions above:** the three visual targets,
`strdl://visual/*` windows/layouts, and the auto-detected backend chain were
retired by [ADR-0041](adr/0041-image-only-inline-visuals.md). The implemented
path is image-only inline canvas frames through `vim.ui.img`; no text renderer,
managed window, or alternate backend exists. See
[`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) and
[`USER_MANUAL.md`](USER_MANUAL.md) §8 for the current contract.

## Status legend

- `[x]` = documentation artifact already present or written by this plan
  revision.
- `[ ]` = pending; no implementation should be assumed.

---

## WP0 — Documentation foundation and decision baseline

**Status:** DONE for documentation only. No code is complete.

**Goal:** Make the repository self-describing and establish the locked decisions
as the source of truth for later implementation.

**Files**
- [x] [`SPEC.md`](../SPEC.md)
- [x] [`README.md`](../README.md)
- [x] [`doc/strdl.txt`](../doc/strdl.txt)
- [x] [`docs/adr/`](adr/)
- [x] [`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md)
- [x] [`docs/IMPLEMENTATION_PLAN.md`](IMPLEMENTATION_PLAN.md)
- [x] [`docs/TEST_PLAN.md`](TEST_PLAN.md)

**Tasks**
- [x] Establish the `strdl.nvim` / `strdl` / `:Strdl*` naming baseline.
- [x] Provide an implementation and test plan before code lands.
- [x] Reconcile older documentation language with the locked decisions above
      (completed in WP7; superseded browser-attach/CDP and `step-grid` wording
      is marked historical in the source docs and ADRs).

**Acceptance criteria**
- Plans describe only planned behavior and do not claim an implementation
  exists.
- Locked decisions are stated explicitly and override superseded runtime
  wording.
- Documentation work is separated from code work.

**Dependencies:** none.

---

## WP1 — Foundation: filetype, Tree-sitter, config, and health

**Status:** DONE (WP1 foundation implemented; remaining items below are not
claimed).

**Goal:** Opening `.strudel` or `.strdl` yields filetype `strudel`, pinned ABI
15 syntax support, official queries, and actionable health output — all without
starting LSP or a runtime process unless enabled.

**Files**
- `ftdetect/strudel.lua`
- `ftplugin/strudel.lua`
- `plugin/strdl.lua`
- `lua/strdl/init.lua`
- `lua/strdl/config.lua`
- `lua/strdl/filetype.lua`
- `lua/strdl/ts.lua`
- `lua/strdl/health.lua`
- `queries/strudel/highlights.scm`
- `queries/strudel/locals.scm`
- `tests/run.sh`
- `tests/testutil.lua`
- `tests/unit/config_spec.lua`
- `tests/unit/filetype_spec.lua`
- `tests/unit/ts_spec.lua`
- `tests/unit/health_spec.lua`

**Tasks**
1. Register `.strudel` and `.strdl` to filetype `strudel` through
   `vim.filetype.add`.
2. Define default config for filetype, parser pin `2.1.1`, LSP, runtime provider
   `headless`, visuals, evaluation, snippets, diagnostics, keymaps, and UI,
   including root `config_version = 1`,
   `runtime.engine.autoplay_gesture = false`,
   `runtime.eval.auto_eval_mode = 'refresh_only'`,
   `runtime.eval.in_flight = 'latest'`, `runtime.history.max_entries = 200`,
   plus the WP8 `runtime.performance` / `debug` and WP9 `visual.accessible`
   defaults. Validate config, ignore unknown settings keys rather than
   forwarding them, and migrate older configs to `config_version = 1`
   reload-safely with a non-modal notice.
3. Resolve/register an existing ABI 15 parser as language `strudel`; build the
   pinned parser only when `parser.auto_install = true` or `strdl.ts.install()`
   is called explicitly; fail loudly on ABI mismatch instead of silently falling
   back.
4. Ship and load only the official `highlights.scm` and `locals.scm`. Map
   capture priorities for overlapping `@function.method` ranges.
5. Set buffer options (`commentstring = '//'`, Tree-sitter folds, incremental
   selection) and start highlighting without mutating buffer contents.
6. Add `:checkhealth strdl` checks for Neovim version/ABI, parser availability
   and path, query load status, Node/npm versions, `strudel-lsp-server@1.5.0`
   executable, hidden-Chromium availability for the headless helper, image
   backend availability, provider state, current autoplay consent state, and
   `config_version` / `protocol_version` compatibility. Health will report that
   **no visible browser window is expected** by design; `:StrdlHealth` is an
   alias for `:checkhealth strdl` (registered in WP5).
7. Add `:StrdlInfo` for current buffer/session/parser/LSP/runtime/visual state.

**Acceptance criteria**
- [x] `.strudel` and `.strdl` map to `filetype=strudel`.
- [x] The pinned `strudel` parser registers with ABI 15 and both official
      queries parse without errors.
- [x] Health distinguishes missing parser, missing queries, ABI mismatch,
      missing server, missing helper, and missing hidden Chromium, and reports
      `config_version`, consent state, and version compatibility.
- [x] WP1 starts no helper or Chromium process in any mode; LSP registration is
      deferred to WP2 and does not block Tree-sitter.

**Dependencies:** WP0.

---

## WP2 — LSP lifecycle and editing UX

**Status:** DONE (published-v1 stdio LSP, capability-gated UX, and deterministic
fake-server tests implemented).

**Goal:** Attach the published-v1 server through built-in `vim.lsp`, with exact
settings and quiet, capability-gated editing UX.

**Files**
- `lsp/strudel_lsp.lua`
- `lua/strdl/lsp.lua`
- `lua/strdl/keymaps.lua`
- `lua/strdl/config.lua` (settings builder; shared with WP1)
- `tests/harness/fake_lsp.lua`
- `tests/unit/lsp_spec.lua`

**Tasks**
1. Export a `vim.lsp.Config` -compatible config with
   `cmd = { 'strudel-lsp-server' }`, stdio transport, and
   `filetypes = { 'strudel' }` (the `.strdl` alias resolves to that filetype).
2. Use plugin-chosen root markers (`package.json`, `.git`) and document that the
   server does not define a marker contract.
3. Keep the conservative capability matrix from the frozen v1 contract. Do not
   rely on additive negotiated features such as pull diagnostics or
   semantic-token delta negotiation, even though the published `1.5.0` server
   offers them.
4. Sync only the three locked `strudelLsp` settings keys on setup and
   configuration change. Unknown keys will be rejected/ignored before they reach
   the server.
5. Configure completion with autotrigger and without `preselect`; gate mappings
   through `client:supports_method()`; avoid overriding Neovim's global `gr*`
   defaults and `K`, and use `grr` as the plugin operator prefix — never bare
   `gr`.
6. Configure conservative diagnostics: no updates in insert mode, current-line
   virtual text, mute/unmute/toggle, and no auto-formatting.
7. Define semantic-token highlights for the published v1 legend only.
8. Add `:StrdlRestartLsp` and attach hooks for buffer-scoped setup.

**Acceptance criteria**
- [x] The server attaches only to `strudel` buffers and is launched over stdio.
- [x] Configuration payloads contain exactly the allowed settings keys — no
      more.
- [x] Completion, hover, signature help, definition, references, symbols,
      rename, code actions, formatting, folds, selection ranges, document
      highlights, call hierarchy, and semantic tokens are requested only where
      the server advertises support.
- [x] Diagnostics remain quiet on incomplete live-coding input; muting does not
      stop the server.

**Dependencies:** WP1.

---

## WP3 — Headless runtime helper and provider state machine

**Status:** DONE — core protocol, Lua session state machine, `headless`
/`custom`/`noop` providers, explicit and prompted consent, and deterministic
Lua/Node tests are implemented and passing. The hardening increment adds bounded
reconnect/backoff after unexpected helper exit, reason-bearing status/log
events, full handshake output in `:checkhealth`, and helper-side reattach after
disconnect. The audit increment makes an unavailable engine fail `connect`
instead of reporting a false ready state, bridges `strudel.log` DOM events,
resolves the Chromium version at handshake time, warns on unresolved handshake
values, and prints capability values. The opt-in real hidden-Chromium smoke
passed `hello` /`connect`/`evaluate`/`quit` with locally vendored Strudel
assets. Helper visual/snapshot/capture methods are WP4/WP9 and OSC/MIDI/I-O is
WP11; none are WP3 DONE criteria.

**Goal:** Provide an optional, non-blocking runtime bridge with **no visible
browser window**, plus `custom` and `noop` alternatives.

**Files**
- `runtime-helper/package.json`
- `runtime-helper/protocol.mjs`
- `runtime-helper/index.mjs`
- `runtime-helper/browser.mjs` (hidden Chromium lifecycle)
- `runtime-helper/engine.mjs` (Strudel bootstrap)
- `runtime-helper/events.mjs` (page event bridge)
- `runtime-helper/public/index.html` (bundled local Strudel page)
- `lua/strdl/runtime/init.lua`
- `lua/strdl/runtime/protocol.lua`
- `lua/strdl/runtime/headless.lua`
- `lua/strdl/runtime/custom.lua`
- `lua/strdl/runtime/noop.lua`
- `lua/strdl/config.lua` (runtime defaults; shared with WP1)

**Tasks**
1. Implement a newline-delimited JSON-lines protocol over helper stdin/stdout
   with envelope `version = 'strdl/1'`: request `id`, `method`, `params`,
   response `ok` /`result`/`error`, and unsolicited events for status, logs,
   runtime errors, and frames. stderr will carry human-readable diagnostics
   only. Unknown envelope versions will be rejected with an explicit error
   event.
2. Implement a handshake on connect in which the helper reports
   `helper_version`, `protocol_version`, bundled `@strudel` package versions,
   Chromium version, and capabilities. Neovim validates `protocol_version`
   against `strdl/1` before entering `ready` and surfaces a mismatch through
   status, health, and a structured log.
3. Implement the default `headless` provider: the Node helper starts/owns a
   hidden or headless Chromium instance that loads Strudel through
   `@strudel/web` or `@strudel/repl`, using Web Audio via `superdough`. No
   visible window will be opened as part of the default path. A missing or
   unusable engine must fail `connect` with `engine_unavailable`, never a false
   `ready`.
4. Keep runtime control asynchronous from Neovim's perspective: `start` (own
   helper + Chromium up to `ready` **without starting audio**), `connect`
   (attach transport), `disconnect` (detach transport **without killing**
   helper/Chromium), `quit` (stop/close/kill), get/set code, evaluate with an
   explicit `bufnr` and metadata, stop, pause, hush, tempo, mute, logs, and
   status will all be callback/event driven with bounded timeouts. The default
   session is `default`; named sessions are implemented in WP13, while
   `strdl.sessions()` remains an experimental listing. There is **no hidden
   synced buffer** — code is supplied explicitly on each eval.
5. Implement an explicit autoplay gesture consent gate.
   `runtime.engine.autoplay_gesture = false` (default) never simulates a
   gesture; `'prompt'` asks on first audio start; `:StrdlEnableAudio` /
   `strdl.grant_autoplay()` grants consent per session. The helper enforces
   consent **independently** of Neovim (defense in depth) and refuses to
   simulate a CDP gesture until it has received an explicit grant; the current
   state is included in health and status.
6. Route runtime log events from the page's structured `strudel.log` DOM custom
   events to `StrdlLog` and bridge page `evalError` events to
   `StrdlRuntimeError` **plus a structured log entry** early in this WP (shared
   with WP5) so every runtime error is recorded exactly once with a stable
   shape; keep a bounded local history.
7. Implement the session state machine (`disconnected`, `connecting`, `ready`,
   `evaluating`, `error`), reconnect/backoff, and coalescing of queued
   evaluations with `runtime.eval.in_flight = 'latest'` (latest-wins). A
   disconnected user-triggered eval will be recorded as failed, never silently
   dropped. A `VimLeavePre` handler will invoke `quit` for owned helper/Chromium
   processes; the autocommand itself is registered in WP5.
8. Implement `custom` (user-supplied adapter) and `noop` (editing-only)
   providers as first-class modes.
9. Treat browser-attach/CDP against a user-visible page as **deferred advanced
   prior art**: no first-release provider, command, or default config will
   depend on it. Do not ship a visible-browser launch path in WP3.
10. Emit `StrdlStatusChanged` on provider/session state transitions, including
    `start`, `connect`, `disconnect`, `quit`, consent changes, and
    version-handshake failures.
11. Add bounded internal exponential backoff triggered only by an **unexpected
    helper exit** when the existing `runtime.reconnect = true` is set: re-run
    the `strdl/1` handshake and reattach the engine on the replacement helper.
    Cap delay and attempt count internally; do not add a new public config key.
    Explicit `disconnect`, `quit`, and `VimLeavePre` never schedule a retry.
12. Give runtime-emitted `StrdlStatusChanged` payloads a `reason` while keeping
    `version = 'strdl/1'` and the existing fields. Use the stable reasons
    `helper_exit`, `reconnect_attempt`, `reconnected`, `reconnect_retry`,
    `reconnect_exhausted`, `handshake_failed`, `protocol_version_mismatch`,
    `connect_failed`, `protocol_error`, `consent_granted`, `consent_denied`, and
    `eval_rejected`; emit a matching structured `StrdlLog` entry with the same
    reason in `data.reason`. Report protocol errors by code/message only, never
    payload data.
13. Print the full negotiated handshake (`helper_version`, `protocol_version`,
    bundled `@strudel` package versions, Chromium version, `capabilities`) in
    `:checkhealth` after a successful start, and keep the helper-side engine so
    `connect` reattaches after an intentional disconnect instead of relaunching
    Chromium.

**Acceptance criteria**
- A fake helper speaking the versioned JSON-lines protocol will complete the
  handshake and drive the provider to `ready` without any real browser; an
  unknown protocol version will be rejected without entering `ready`. A page
  that exposes only an unavailable mirror will fail `connect` with
  `engine_unavailable` instead of reaching `ready`.
- Consent denial will be enforced on both sides: with
  `runtime.engine.autoplay_gesture = false` and without a grant, the fake helper
  will record zero simulated gestures and audio start will be refused.
- `start` reaches `ready` without audio; `disconnect` leaves helper/Chromium
  alive; `quit` and `VimLeavePre` stop/close/kill owned processes; each
  transition emits `StrdlStatusChanged`.
- No provider call will block Neovim; timeouts, reconnect behavior, and
  latest-wins eval cancellation will be bounded and observable.
- Logs and eval errors will surface as `User` autocommands and in the log
  buffer/quickfix path planned in WP5, with `evalError` producing one
  `StrdlRuntimeError` plus one structured log entry.
- Disabling runtime or selecting `noop` will leave editing, Tree-sitter, and LSP
  unaffected.
- Documentation and health output will describe the hidden engine, not a visible
  browser attach, and will report the full negotiated handshake and consent
  state after start.
- Unexpected helper exit with `runtime.reconnect = true` produces bounded
  exponential retries, a fresh handshake, and engine reattach; explicit
  disconnect/quit produce no retry. No new public config key appears.
- Each runtime status transition listed in task 12 emits `StrdlStatusChanged`
  with the matching reason and a structured `StrdlLog` entry; both keep
  `version = 'strdl/1'`, and protocol errors contain no payload data.
- Visual, snapshot, capture, and OSC/MIDI/I-O protocol methods are explicitly
  out of WP3 DONE scope; they are owned by WP4/WP11.

**Verification note (WP3):** `tests/unit/runtime_spec.lua` covers the Lua
protocol, version rejection, lifecycle/cleanup, explicit and prompted consent,
latest-wins eval coalescing, the single `StrdlRuntimeError` plus structured
`StrdlLog` bridge, and `custom` /`noop` modes. `tests/helper/` covers the
matching Node protocol, dispatcher consent gate, hidden-browser launch options
with a fake browser, validated control methods, eval-error events, and
helper-side coalescing. Both suites run through `tests/run.sh` without a real
browser, network, or installed helper dependencies. The hardening increment
extends these fakes to cover unexpected-exit reconnect, reason-bearing
status/log payloads, handshake health output, and helper-side reattach. The
audit increment extends `tests/helper/engine.test.mjs` and
`tests/helper/events.test.mjs` for the unavailable-engine guard, pre-navigation
log binding, handshake Chromium resolution, and `strudel.log` bridge, and
extends `tests/unit/runtime_spec.lua` and `tests/unit/health_spec.lua` for
handshake engine options, capability values, and unresolved-version warnings.
Real hidden-Chromium startup is checked only by the opt-in
`tests/integration/real_headless_engine.sh` (`STRDL_REAL_ENGINE=1`), which is
excluded from required gates; it passed here with local Chromium, pinned
`playwright-core`, and vendored `@strudel/web@1.3.0`, `@strudel/repl@1.3.0`, and
`@strudel/draw@1.2.6`. The default page is served over loopback HTTP, and the
regression suite asserts that mirror code is set before Strudel evaluates it.
The planned `get_code` /`set_code` protocol methods are intentionally not
implemented because the locked no-hidden-buffer decision makes each eval carry
its code and source `bufnr`; the page sets its internal mirror code from that
explicit payload.

**Dependencies:** WP1. WP2 may proceed in parallel. WP4 depends on the protocol
established here.

---

## WP4 — Visual frame pipeline and native visualizer

**Status:** DONE — the deterministic core is implemented: helper visual
protocol/frame validation, bounded Lua stream/state/backends/native renderer,
fake-based tests, and thin commands. The opt-in real hidden-Chromium smoke
captures a valid PNG `visual_frame` for `draw` /`pianoroll` from bundled Strudel
assets; WP9 adds the full draw-view/accessibility behavior and helper
`visual.snapshot`; real Hydra capture was later verified in WP9 with locally
vendored assets.

**Goal:** Make visuals a first-class feature across all three targets, with no
image protocol required for the Neovim-native target.

**Files**
- `runtime-helper/visuals.mjs` (frame capture and event normalization; feeds
  WP3)
- `runtime-helper/protocol.mjs` (frame events; shared with WP3)
- `lua/strdl/visual.lua`
- `lua/strdl/visual/backend.lua`
- `lua/strdl/visual/image.lua`
- `lua/strdl/visual/stream.lua`
- `lua/strdl/visual/state.lua`
- `lua/strdl/visual/native.lua`
- `lua/strdl/config.lua` (visual defaults; shared with WP1)

**Tasks**
1. Stream PNG frames from the hidden engine to Neovim as JSON-lines events,
   including frame **source** (`draw` canvas, Hydra/WebGL), sequence/timestamp,
   dimensions, and bounded base64 payload. Visual windows are named
   `strdl://visual/draw`, `strdl://visual/hydra`, and `strdl://visual/native`
   and use filetype `strdl-visual`.
2. Capture `@strudel/draw` canvases (pianoroll, spiral, scope) as PNG frames
   from inside the hidden page. Capture Hydra/WebGL output as PNG frames. Keep
   capture opt-out-able per source. WP4 validates and streams normalized
   payloads from injected fakes; the opt-in smoke also verifies real `draw`
   /`pianoroll` capture; Hydra vendoring and real Hydra capture were completed
   in WP9.
3. Implement bounded frame decoding/queueing with configurable fps, maximum
   frame size, and drop/backpressure policy so a slow renderer cannot starve
   editing.
4. Implement backend auto-detection: `vim.ui.img` on Neovim 0.13+ (experimental,
   PNG/Kitty protocol); `image.nvim` or `ueberzugpp` on 0.11/0.12; ANSI/ASCII
   fallback via `chafa` /`viu` when available or an internal downsampler
   otherwise. Detection will be feature-based, not version-string guessing
   alone, and will allow explicit override.
5. Implement layouts `float|split|buffer|focus` for rendered frames, with
   pause-when-hidden behavior and the helper method `visual.visibility` (alias
   `visual_visibility`) exposed through `strdl.visual.visibility` and the
   `visual_visibility` event. Visual windows are cleaned up on stop, disconnect,
   quit, and `VimLeavePre`; no new user autocommand is required.
6. Implement the **Neovim-native** pattern-event visualizer using
   highlights/extmarks: `steps`, pianoroll, and spiral views (token `steps`,
   never `step-grid`) driven by pattern-event data from the helper. It will
   require no image protocol and no external renderer.
7. Implement the visual API surface — `visual.show`, `visual.stop`,
   `visual.status`, `visual.summary`, `visual.snapshot`, and `visual.visibility`
   — plus start/stop capture and source/view selection, registered alongside
   WP5's command registry. `:StrdlVisual [source] [layout]`, `:StrdlVisualStop`,
   `:StrdlVisualSummary`, and `:StrdlVisualSnapshot [path]` are thin wrappers;
   WP4 snapshot writes a local PNG from buffered `draw` /`hydra` frames, while
   WP9 adds helper `visual.snapshot` with buffered-frame fallback, the extended
   draw-view set, and accessibility fallbacks.

**Acceptance criteria**
- All three targets are represented in the implemented surface: `@strudel/draw`
  and Hydra PNG frame schemas plus native highlights/extmarks views, with
  source-tagged windows named `strdl://visual/draw|hydra|native`, filetype
  `strdl-visual`, and the `steps` token. Real `draw` frame capture from bundled
  assets is verified by the opt-in smoke; Hydra vendoring and real Hydra capture
  were completed in WP9.
- Frame transport is rate-limited, size-bounded, and non-blocking; malformed
  frames are discarded with `frame_invalid`, oversize frames with
  `frame_oversize`, and frames are never truncated.
- Backend selection follows the feature-detected order (`vim.ui.img`,
  `image.nvim`, `ueberzugpp`, `ansi`, `ascii`); explicit override failures
  report a diagnostic without fallback, while `auto` failures may fall through
  with a diagnostic. `float|split|buffer|focus` layouts and `visual_visibility`
  signaling are honored.
- Older queued frames are dropped under backpressure so the newest queued frame
  wins.
- Visual windows and native extmarks are removed on stop, disconnect, quit, and
  `VimLeavePre` without affecting sessions.
- The native visualizer renders in a headless Neovim path without any image
  backend installed. Disabling visuals does not disable audio evaluation or
  editing.

**Dependencies:** WP3 (protocol and hidden engine). WP1 for config and
buffer/window conventions.

---

## WP5 — Evaluation, feedback, commands, and UI

**Status:** DONE — deterministic Lua core, API, commands, keymaps, and feedback
are covered by local specs. WP8 counters are advisory local measurements, opt-in
real hidden-Chromium evaluation/stop/panic-control verification passed, and the
local advisory latency/fps measurement is recorded in `docs/TEST_PLAN.md`. Full
dashboard/tutorial/glossary/troubleshooting UX is owned by WP12.

**Goal:** Safe whole-buffer evaluation by default, explicit fragment
composition, and non-modal performance feedback including autocommands.

**Files**
- `lua/strdl/eval.lua`
- `lua/strdl/logs.lua`
- `lua/strdl/ui.lua`
- `lua/strdl/commands.lua`
- `lua/strdl/api.lua`
- `lua/strdl/keymaps.lua` (eval/visual mappings; shared with WP2)

**Tasks**
1. Implement scope resolution: a no-argument `eval()` resolves to `buffer` (the
   canonical whole-document path); explicit scopes are `buffer`, `node`, `line`,
   `selection`, and `auto`. `<leader>se` maps to `auto`; `<leader>sE` maps to
   `buffer`. Every eval targets an explicit `bufnr`.
2. Compose explicit fragments with top-level declarations and imports included
   once; preserve `$:` labels. Use `should_hush = false` for fragments and
   `true` for whole-buffer evaluation. Auto-eval honours
   `runtime.eval.auto_eval_mode` (`refresh_only` default / `autostart`) and
   **cannot start a set** in either mode; `runtime.eval.in_flight = 'latest'`
   cancels superseded evals (latest-wins, no concurrent eval), and auto-eval is
   cancelled on `BufLeave`, `FocusLost`, panic, stop, and error. Tempo mapping
   prefills the command line rather than evaluating immediately.
3. Add parse-error and size safety checks with an explicit override path. Unsafe
   composition falls back to whole-buffer evaluation with a non-modal notice. No
   buffer mutation will occur.
4. Record every eval attempt in bounded history (`runtime.history.max_entries =
   200`) with timestamp, `bufnr`, range, scope, provider, code, success,
   latency, and error, exposed through `:StrdlHistory` / `strdl.history()`.
5. Emit `StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`, and
   `StrdlStatusChanged` with stable, documented payload shapes; reuse WP3's
   `evalError` → `StrdlRuntimeError` + structured log bridge so each error is
   emitted once with a consistent shape.
6. Add eval extmarks, statusline fields, log destination (quickfix/scratch), and
   `:StrdlHistory`.
7. Register the canonical Lua API and matching commands as thin wrappers with no
   duplicated logic. API: `setup`, `eval({scope, bufnr})`, `stop`, `pause`,
   `hush`, `panic`, `tempo`, `mute`, `start`, `quit`, `connect`, `disconnect`,
   `grant_autoplay`, `visual.show/stop/status/summary/snapshot`,
   `snippets.pick/available/register_dirs`, `logs`, `status`, `sessions`,
   `perf`, `restart_lsp`, `toggle_auto_eval`, `history`, `info`, `health`,
   `health_report`. Commands: `:StrdlEval`, `:StrdlStop`, `:StrdlPause`,
   `:StrdlHush`, `:StrdlPanic`, `:StrdlTempo`, `:StrdlMute`, `:StrdlStart`,
   `:StrdlQuit`, `:StrdlConnect`, `:StrdlDisconnect`, `:StrdlEnableAudio`,
   `:StrdlVisualSummary`, `:StrdlVisualSnapshot [path]`, `:StrdlPerf`,
   `:StrdlTutorial`, `:StrdlLogs`, `:StrdlToggleAutoEval`, `:StrdlHistory`,
   `:StrdlInfo`, `:StrdlHealth` (alias of `:checkhealth strdl`),
   `:StrdlRestartLsp`, and bare `:Strdl`. The `perf`, `tutorial`, and dashboard
   entry points are registered here and implemented in WP8/WP12; diagnostics
   remain an editor/LSP concern rather than a separate command. Register
   `VimLeavePre` cleanup here, delegating to WP3's `quit`.
8. Add stop/pause/hush/panic controls with a one-key escape hatch and preserve
   cursor/scroll during eval.
9. Integrate visual start/stop actions into the same UI path so pattern events
   can feed the native visualizer without a second engine connection.

**Acceptance criteria**
- A no-argument `eval()` and `<leader>sE` will send the full buffer through the
  canonical whole-document path; `<leader>se` will resolve via `auto` (smallest
  meaningful node with required declarations). Auto-eval will never start a set,
  and `refresh_only` will skip autostart with a non-modal notice rather than
  starting playback.
- Auto-eval cancellation on `BufLeave` /`FocusLost`/panic/stop/error will be
  observable, latest-wins will leave no concurrent eval in flight, and history
  will be capped at 200 entries.
- Fragment evaluation will not wipe named `$:` patterns because `should_hush`
  will be false; tempo mapping will prefill the command line without evaluating.
- Failed evals will be recorded and surfaced non-modally; panic will be
  reachable with one mapping and `grr` will not shadow bare `gr`.
- All five `User` autocommands will fire with documented payloads, including a
  single structured `StrdlRuntimeError` per `evalError`.
- Every command listed above will have a canonical API counterpart with
  identical behavior and no duplicated logic; `:StrdlHealth` will invoke
  `:checkhealth strdl`.

**Implemented in this increment:** `lua/strdl/eval.lua` resolves `buffer`,
`node`, `line`, `selection`, and `auto` with an explicit `bufnr`; composes
definitions/imports once, preserves labels, and falls back to the whole buffer
on unsafe fragments; enforces size/parse safety with an override; records
bounded history with code gated by `debug.include_code`; emits versioned
`StrdlEvalPre` /`StrdlEvalPost`; debounces auto-eval and cancels on buffer
leave, focus loss, stop, quit, disconnect, panic, and runtime error.
`lua/strdl/api.lua` and `lua/strdl/commands.lua` provide the canonical surface,
while `lua/strdl/ui.lua` and `lua/strdl/logs.lua` provide eval marks, the
compact statusline helper, history display, and quickfix/scratch log output. WP5
keymaps resolve the API lazily to avoid a module cycle.

**Verified by:** focused local specs `tests/unit/eval_spec.lua`,
`tests/unit/api_spec.lua`, `tests/unit/config_spec.lua`, and
`tests/unit/lsp_spec.lua`. The full deterministic gate `NO_COLOR=1 make verify`
passed with 155 checks and 0 failures across 19 specs. `make syntax` parsed 63
Lua files; `node --check tests/integration/real_engine_controls.mjs`,
`for script in tests/run.sh tests/integration/*.sh; do sh -n "$script"; done`,
`make docs-tags && make clean`, and `git diff --check` were clean. The
deterministic gate used no real browser, visible window, network, install, real
LSP server, real engine, or telemetry. The opt-in `make real-engine-controls`
check passed against the real hidden Chromium, and `make perf-advisory` and
`make real-engine-perf` results are reported in `docs/TEST_PLAN.md`.

**Scope decision for DONE:** WP5 is complete at its evaluation, command,
feedback, and integration boundary. The opt-in `make real-engine-controls` check
verified no-autostart evaluation, client-visible stop cancellation of an
in-flight eval, and the panic mute/stop/hush control sequence;
`make real-engine-perf` verified real frame bursts, heavier evaluation, and
bounded helper metrics; `make perf-advisory` records local latency and
frame-throughput measurements. All results are in `docs/TEST_PLAN.md`. The full
`:StrdlTutorial`, bare `:Strdl` dashboard, optional text objects, glossary,
troubleshooting, and statusline format are explicitly WP12 onboarding work, not
WP5 exit criteria. The registered tutorial/overview stubs were replaced by the
WP12 tutorial lessons and dashboard.

**Dependencies:** WP2 and WP3; WP4 for visual integration.

---

## WP6 — Optional Telescope extension and snippet library

**Status:** DONE.

**Implemented increment:** WP6 adds deterministic snippet discovery with sorted
paths, `.strudel` /`.strdl` filtering, optional
`// @strdl title|tags|description` metadata, and non-fatal errors for unreadable
or malformed files. `strdl.snippets.pick/available/register_dirs` are exposed on
the canonical API. A Telescope extension is registered only when
`telescope.nvim` is available; its picker and the `vim.ui.select` fallback share
entries, preview content, and the `new_buffer`
/`insert_at_cursor`/`preview_only` actions. Pick actions never evaluate.
New-buffer action sets the canonical filetype, runs filetype attach, and
attaches matching LSP clients; insert is one undoable change; preview-only
leaves the source buffer unchanged. Config validation covers `snippets.dirs`,
and `<leader>sn` opens the picker.

**Verification:**
`STRDL_REAL_TELESCOPE=1 sh tests/integration/real_telescope.sh` passed with a
local Telescope checkout, and
`STRDL_ABI_CHECK=1 sh tests/integration/abi_check.sh` passed with pinned
`tree-sitter-strudel@2.0.2` and 14 active highlight captures. The full
deterministic gate `NO_COLOR=1 make verify` passed with 154 checks and 0
failures across 19 specs; details are in `docs/TEST_PLAN.md`. Snippet
trust/recents/favorites and sample browsing are implemented in WP10.

**Goal:** Provide snippet discovery via Telescope when available, with a
`vim.ui.select` fallback and non-destructive pick actions.

**Files**
- `lua/telescope/_extensions/strdl.lua` (thin Telescope entrypoint)
- `lua/strdl/telescope.lua` (shared picker implementation)
- `lua/strdl/snippets.lua`
- `lua/strdl/config.lua` (snippet dirs and picker settings; shared with WP1)
- `snippets/` (planned example snippet directory)
- `doc/strdl.txt` and `README.md` (documentation pass in WP7)

**Tasks**
1. Register `:Telescope strdl snippets` through
   `lua/telescope/_extensions/strdl.lua` only when `telescope.nvim` is
   installed; delegate the picker to `lua/strdl/telescope.lua`. Without
   Telescope, expose the **same default/insert/preview actions** through
   `vim.ui.select` backed by the same implementation.
2. Make snippet directories configurable, with deterministic discovery and clear
   errors for unreadable or malformed snippet files.
3. Implement syntax-highlighted previews using the `strudel`
   filetype/Tree-sitter setup from WP1.
4. Implement pick actions: default = open the snippet in a **new** `.strudel`
   buffer so full LSP/Tree-sitter attaches; secondary = insert at cursor;
   secondary = preview only.
5. Explicitly omit auto-eval-on-pick; opening or inserting a snippet will not
   start playback.
6. Ensure the fallback path exposes equivalent default/insert/preview actions
   when Telescope is absent, including identical results ordering and preview
   content.
7. Expose `snippets.pick`, `snippets.available`, and `snippets.register_dirs` on
   the canonical API (WP5); both the Telescope and fallback paths call these
   functions rather than duplicating selection logic. Insert actions preserve a
   single undo block (detailed in WP10).

**Acceptance criteria**
- With a Telescope stub installed, the `strdl` extension will register and
  `:Telescope strdl snippets` will list snippets from configured dirs.
- Without Telescope, `vim.ui.select` will offer the same snippets and the same
  default/insert/preview actions with identical ordering and preview content.
- The default action will produce a new buffer with `filetype=strudel`, LSP
  attach, and active Tree-sitter highlighting; no evaluation will be triggered
  by picking.
- Insert and preview-only actions will leave the original buffer intact except
  for the explicit insert action; insert will be a single undo block.

**Dependencies:** WP1 and WP5 (new-buffer/eval conventions). Telescope itself
remains an optional, non-required dependency.

---

## WP7 — Tests, CI, documentation reconciliation, and release

**Status:** DONE — named deterministic test layers, the first-release CI
workflow, opt-in real LSP/Telescope/ABI/engine scripts, compatibility/release
notes, and a changelog are in this increment. Required CI run 46315070324 passed
all four Linux/macOS, Neovim 0.11/stable, Node 24 jobs at candidate commit
`670e07a`; helper lockfile pins, bundled Strudel assets, the real hidden-engine
smoke, and the pinned-v1 real LSP smoke are verified on this machine. Tag
`v0.1.0` and the GitHub release were published after required CI run 46380252373
at release commit `e330338`.

**Goal:** Verify the first release (WP1–WP6) with deterministic fakes, publish a
compatible release, and keep all docs in line with the shipped behavior.
WP8–WP13 extend the same harness and gates for later increments.

**Files**
- `tests/` (per [`docs/TEST_PLAN.md`](TEST_PLAN.md))
- `tests/minimal_init.lua`
- `tests/integration/real_lsp.sh` and `real_lsp.lua`
- `tests/integration/real_telescope.sh` and `real_telescope.lua`
- `tests/integration/abi_check.sh` and `abi_check.lua`
- `tests/integration/real_headless_engine.sh` (existing opt-in script)
- `tests/unit/release_spec.lua`
- `.github/workflows/test.yml`
- [`README.md`](../README.md)
- [`doc/strdl.txt`](../doc/strdl.txt)
- [`SPEC.md`](../SPEC.md)
- [`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md)
- `CHANGELOG.md`
- [`docs/RELEASE.md`](RELEASE.md)

**Tasks**
1. Implement the headless harness, fake LSP, fake headless engine, and fake
   frame source described in [`docs/TEST_PLAN.md`](TEST_PLAN.md).
2. Add unit/integration coverage for config migration, versioned handshake,
   consent gating, session transitions and cleanup, frame decode, backend
   selection and fallback, the native visualizer, Telescope extension with a
   stub API, fallback action parity, snippet actions, eval composition and
   cancellation, autocommand payload schemas, and health.
3. Add opt-in real-server, real-hidden-browser, and real-Telescope integration
   scripts, including `tests/integration/real_headless_engine.sh`
   (`STRDL_REAL_ENGINE=1`: Node/`playwright-core` check plus `hello`
   /`connect`/`evaluate`/`quit` over stdio, local page only). It reports `SKIP`
   when not enabled and is never called by `tests/run.sh`. Required CI will not
   use a real browser, a real Telescope install, a real server, network access,
   or telemetry.
4. Add the CI matrix: Linux (ubuntu) and macOS **required** on Neovim 0.11 and
   current stable with Node 24; Node 26 opt-in; Windows excluded from required
   CI and treated as later/best-effort.
5. Verify [`SPEC.md`](../SPEC.md), [`README.md`](../README.md),
   [`doc/strdl.txt`](../doc/strdl.txt), and
   [`docs/PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) against shipped behavior
   before release; they already reflect the locked headless-runtime and visuals
   decisions, but planned language must become present-tense only when code
   exists.
6. Define release notes, compatibility pins (Neovim 0.11+, ABI 15 parser
   `2.1.1`, LSP `1.5.0`, Node 24, `config_version = 1`, protocol `strdl/1`, and
   pinned bundled `@strudel` / Chromium versions), and known limitations.
   Confirm no telemetry is emitted.

**Acceptance criteria**
- All required gates in [`docs/TEST_PLAN.md`](TEST_PLAN.md) pass in CI without a
  visible browser, real Chromium, real Telescope, a real server, network access,
  or telemetry.
- Opt-in real checks are documented with their prerequisites and are not part of
  required CI; Node 26 and Windows remain opt-in/best-effort.
- Documentation uses planned/present-accurate language and matches shipped
  behavior at release time.

**Implemented in this increment:** `tests/run.sh` accepts `all`, `unit`, `lsp`,
`runtime`, `visual`, `picker`, `SKIP` placeholders for layers implemented in
later work packages, and an explicit `integration` `SKIP`; `make test-layer`
exposes the named layers. The `observability`, `workspace`, `io`, `ux`, and
`session` placeholders were replaced by real specs in WP8–WP13.
`.github/workflows/test.yml` defines required Linux/macOS jobs on Neovim 0.11
and stable with Node 24, plus opt-in advisory nightly/Node 26 jobs.
`tests/integration/real_lsp.sh`, `real_telescope.sh`, and `abi_check.sh` join
the existing opt-in `real_headless_engine.sh`; none are called by the required
gate. `tests/minimal_init.lua`, the real-script Lua helpers, an LSP fixture, and
`tests/unit/release_spec.lua` pin the first-release contract. `CHANGELOG.md` and
`docs/RELEASE.md` record the pins, known limitations, and release blockers, and
the status sections in the source documents were reconciled. The opt-in real LSP
check now blocks for server attach and response, uses the registered client-name
constant, and passed against published `strudel-lsp-server@1.0.0`; an advisory
run with `1.1.0` passed without changing the pin. The WP0
documentation-reconciliation task is closed here: older browser-attach/CDP and
`step-grid` wording is explicitly historical or superseded in `SPEC.md`,
`README.md`, `doc/strdl.txt`, `docs/PLUGIN_SKELETON.md`, and the ADR index.

**Verified:** GitHub Actions run 46315070324 completed successfully at candidate
commit `670e07a`; all four required jobs (Linux and macOS on Neovim 0.11 and
stable, Node 24) passed, while the Node 26 and nightly advisory jobs were
skipped. The lockfile pins, bundled local Strudel assets, exact Chromium pins,
real LSP results, and AGPL compatibility for bundled helper packages are
recorded. WP7 is DONE; the v0.1.0 tag and GitHub release were published later
after required CI run 46380252373 at `e330338`. WP8–WP13 extend this gate before
their own follow-on releases.

**Dependencies:** WP1–WP6 (first-release gate). WP8–WP13 reuse this harness and
extend the gates before their own follow-on release increments.

---

## Sequencing

```text
                         ┌───────────────────────────────┐
                         │ WP0  Documentation baseline  │  [x] docs only
                         └───────────────┬───────────────┘
                                         v
                         ┌───────────────────────────────┐
                         │ WP1  Foundation / TS / health│
                         └───┬───────────┬───────────┬───┘
                             │           │           │
                             v           v           │
                  ┌────────────────┐  ┌────────────────┐│
                  │ WP2  LSP layer │  │ WP3  Headless  ││
                  │                │  │ runtime helper ││
                  └────────┬───────┘  └───────┬────────┘│
                           │                  v         │
                           │        ┌────────────────┐  │
                           │        │ WP4  Visuals + │  │
                           │        │ native view    │  │
                           │        └───────┬────────┘  │
                           v                v           │
                  ┌────────────────────────────────────┐│
                  │ WP5  Eval / commands / UI / autocmd││
                  └───────────────┬────────────────────┘│
                                  v                     │
                  ┌────────────────────────────────────┐│
                  │ WP6  Telescope extension + snippets││
                  └───────────────┬────────────────────┘│
                                  v                     v
                  ┌──────────────────────────────────────────┐
                  │ WP7  Tests / CI / docs / first release   │
                  └───────────────┬──────────────────────────┘
                                  │ first-release gate
                                  v
       ┌──────────────────────────────────────────────────────────────┐
       │ Post-first-release packages (P1/P2; each extends TEST_PLAN)   │
       └──┬──────────┬──────────┬──────────┬──────────┬───────────────┘
          v          v          v          v          v              v
       ┌──────┐  ┌──────┐  ┌──────┐  ┌──────┐  ┌──────┐  ┌──────┐
       │ WP8  │  │ WP9  │  │ WP10 │  │ WP11 │  │ WP12 │  │ WP13 │
       │ perf │  │ vis  │  │ work │  │ I/O  │  │ UX   │  │ sess │
       │ obs. │  │ a11y │  │ snip │  │ exp  │  │ tuto │  │ pers │
       └──┬───┘  └──┬───┘  └──┬───┘  └──┬───┘  └──┬───┘  └──┬───┘
          └─────────┴─────────┴────┬────┴─────────┴──────────┘
                                   v
                  ┌──────────────────────────────────────────┐
                  │ Extended TEST_PLAN gates before each     │
                  │ follow-on release increment              │
                  └──────────────────────────────────────────┘
```

**Notes on sequencing**

- WP2 (LSP) and WP3 (headless runtime) are independent after WP1 and are
  intended to proceed in parallel.
- WP4 (visuals) depends on WP3's versioned JSON-lines protocol and hidden engine
  but can be designed in parallel with WP2.
- WP5 is the first integration point where LSP, evaluation, runtime, and visuals
  meet; it owns the canonical API/command registry used by every later WP.
- WP6 depends on WP5's new-buffer/eval conventions; Telescope remains optional
  throughout, and the fallback exposes the same default/insert/preview actions.
- WP7 is the first-release gate as soon as the first testable packages exist;
  release gating depends on WP1–WP6.
- WP8–WP13 are post-first-release (P1/P2) and may proceed in parallel after WP7,
  subject to their own dependencies: WP9 needs WP4, WP10 needs WP6, WP11 needs
  WP3/WP9, WP12 needs WP5/WP8, and WP13 needs WP3/WP9/WP10. Each extends the
  gates in [`docs/TEST_PLAN.md`](TEST_PLAN.md) before its follow-on release
  increment.
- Windows is excluded from required CI throughout and remains later/best-effort.

## WP8 — Performance and observability

**Status:** DONE (post-first-release, P1) — required CI run 46380252373 passed
all four jobs at release commit `e330338`; tag `v0.1.0` and the GitHub release
are published.

**Goal:** Bound eval/frame work, enforce strict control ordering, and make
behavior observable through structured logs, stable event/status schemas, a
`perf` report, and an exportable health report — without blocking editing.

**Files**
- `lua/strdl/perf.lua`
- `lua/strdl/log.lua` (structured logging; shared with WP3/WP5)
- `lua/strdl/status.lua`
- `lua/strdl/events.lua` (autocommand payload schemas)
- `lua/strdl/health_report.lua`
- `lua/strdl/config.lua` (performance/debug defaults; shared with WP1)
- `runtime-helper/metrics.mjs`
- `tests/` coverage per [`docs/TEST_PLAN.md`](TEST_PLAN.md)

**Tasks**
1. Add
   `runtime.performance = { eval_budget_ms = 16, frame_budget_ms = 4, track_metrics = true }`
   and `debug = { enable = false, level = 'info', include_code = false }`.
   Budgets are **advisory** and measured with the procedure in
   [`docs/TEST_PLAN.md`](TEST_PLAN.md); they are not hard CI gates.
2. Track eval-trigger and frame decode/queue durations against those budgets;
   degrade by coalescing evals and dropping frames rather than blocking the
   Neovim event loop.
3. Define strict control ordering for `stop`, `pause`, `hush`, and `panic`,
   applied deterministically ahead of any queued eval; latest-wins cancellation
   from WP3/WP5 is part of this ordering.
4. Apply explicit backpressure to helper events and eval queues with bounded
   depth, documented drop policy, and observable counters.
5. Emit structured logs with levels (`debug|info|warn|error`) and redaction.
   **Never log full composition text or base64 frames by default**;
   `debug.include_code = true` is an explicit opt-in that emits a one-time
   warning.
6. Document and version stable payload schemas for the five `User` autocommands
   (`StrdlEvalPre`, `StrdlEvalPost`, `StrdlRuntimeError`, `StrdlLog`,
   `StrdlStatusChanged`) plus a status schema, aligned with `config_version` and
   protocol `strdl/1`.
7. Implement `strdl.perf()` / `:StrdlPerf` for collected metrics and
   `strdl.health_report()` for an exportable JSON health report; `:StrdlHealth`
   remains the `:checkhealth strdl` alias registered in WP5.

**Acceptance criteria**
- Required gates stay asynchronous; a slow frame stream or eval queue never
  blocks Neovim, and budget overruns are reported as advisory measurements.
- Control ordering is deterministic and observable in status/events; no eval
  runs after `panic` /`stop`.
- Logs honor levels/redaction; default logs contain no composition text and no
  frame payloads, and enabling `include_code` warns.
- Autocommand and status payload schemas are stable and documented; `perf` and
  `health_report` produce structured, local-only output.

**Implemented:** `lua/strdl/perf.lua` records bounded eval, frame, event, and
control counters with advisory budget comparisons; `lua/strdl/log.lua` emits
leveled, redacted entries and warns once on `debug.include_code`;
`lua/strdl/events.lua` and `lua/strdl/status.lua` expose versioned schemas;
`lua/strdl/health_report.lua` produces local JSON; `runtime-helper/metrics.mjs`
records matching helper-side counters. Runtime event handling uses a bounded
queue with oldest-first drop. `stop` /`pause`/`hush` are prioritized ahead of
default controls, and `panic` enqueues mute/stop/hush as one highest-priority
barrier that blocks new evals; cancellation also reaches the helper through a
cancel epoch, which clears a coalesced pending evaluate, skips a not-yet-started
evaluate, and hides the result of engine work that had already started. `perf()`
and `:StrdlPerf` report counters, bounded duration samples, and observed queue
depths; `health_report()` returns a JSON string. Deterministic specs live in
`tests/unit/observability_spec.lua` and `tests/helper/metrics.test.mjs`; the
`observability` layer runs both and is no longer a `SKIP`.
`tests/advisory/perf.lua` plus `make perf-advisory` run the local timing
procedure on fakes and report median/p95, drops, timer ticks, and peak RSS
outside the required gates. The helper now records dispatched frame events in
`metrics.mjs` counters, and `tests/integration/real_engine_perf.mjs` plus
`make real-engine-perf` verify a real draw frame burst, heavier no-autostart
evaluations, and bounded helper metrics in-process without adding a protocol
method.

**Release verification:** required CI run 46380252373 passed all four
platform/version jobs at release commit `e330338`; tag `v0.1.0` and the GitHub
release were published. The local synthetic timing and opt-in real hidden-engine
verification are recorded in `docs/TEST_PLAN.md`; no timing budget miss gates
CI.

**Dependencies:** WP3, WP4 (frame metrics), WP5 (events/API), WP7 (harness).

---

## WP9 — Visual controls and accessibility

**Status:** DONE (post-first-release increment; deterministic and opt-in real
local verification) — Hydra assets are vendored with approved AGPL pins.

**Goal:** Complete the draw view set, focus/projection layout, helper-side PNG
snapshots, locally vendored Hydra assets, and accessible textual fallbacks that
work without any image backend. WP4 already provides local PNG snapshots from
buffered Lua frames.

**Files**
- `runtime-helper/visuals.mjs` (extend WP4 capture)
- `lua/strdl/visual/views.lua`
- `lua/strdl/visual/focus.lua`
- `lua/strdl/visual/snapshot.lua`
- `lua/strdl/visual/accessibility.lua`
- `lua/strdl/visual/summary.lua`
- `vendor/hydra/` (local assets)

**Tasks**
1. Implement the draw views
   `pianoroll|punchcard|wordfall|spiral|pitchwheel|scope`, selectable through
   `visual.show` per source.
2. Implement the `focus` layout from WP4 as a projection mode for
   `strdl://visual/draw|hydra|native`, with window names/filetype and cleanup
   preserved from WP4.
3. Implement helper-side `visual.snapshot` and extend
   `:StrdlVisualSnapshot [path]` /API export behavior; WP4 already writes local
   PNGs from buffered `draw` /`hydra` frames with a default path under
   `stdpath('data')`.
4. Vendor Hydra assets locally so visuals need no network access at runtime;
   document the vendored version alongside the release pins.
5. Add
   `visual.accessible = { palette = 'default'|'colorblind', no_color = false, reduce_motion = false, ascii_only = false, event_summary = false }`
   and apply it consistently across backends and the native view.
6. Complete accessible `event_summary` behavior on top of the WP4 textual
   `visual.summary` / `:StrdlVisualSummary`, readable with all image backends
   disabled.
7. Refine `visual.visibility { source, visible, window }` pause/resume behavior
   for real capture, and keep the WP4 cleanup on stop, disconnect, quit, and
   `VimLeavePre`.

**Acceptance criteria**
- All six draw views render through the existing bounded frame pipeline; `steps`
  remains the native token.
- Snapshots are valid PNGs written locally, and Hydra operation requires no
  network.
- Each accessibility flag changes rendering/summary output as documented; the
  textual summary works with no image protocol.
- Visibility pause/resume and disconnect/`VimLeavePre` cleanup are covered
  without disturbing session or audio state.

**Implemented in this increment:** canonical draw/native view registries, focus
projection with prior-window restore, helper-side `visual.snapshot` with
buffered-frame fallback, provider adapters, accessibility config validation and
forwarding, native colorblind/no-color/ASCII/discrete-motion rendering,
structured `visual_event_summary` logging, and visibility cleanup assertions.
Hydra assets `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` are now vendored
locally with their AGPL licenses, exposed through the hidden page with a local
`src`, and recorded in [ADR-0021](adr/0021-hydra-local-assets.md).

**Verified by:** `NO_COLOR=1 tests/run.sh visual` (41 checks),
`NO_COLOR=1 STRDL_HELPER_TESTS=visual node tests/helper/run.mjs` (11 checks),
and the later `NO_COLOR=1 sh tests/run.sh unit` (87 checks across 12 specs,
including the new Hydra vendor spec). After vendoring,
`STRDL_REAL_ENGINE=1 node tests/integration/real_engine_hydra.mjs` captured a
real 160x90 Hydra PNG frame from the hidden local engine with no network, and
the existing `STRDL_REAL_ENGINE=1 sh tests/integration/real_headless_engine.sh`
regression smoke still passed. `node --check`, `sh -n` over integration scripts,
and `git diff --check` were clean. The deterministic gates use local fakes only;
the opt-in Hydra check uses a local Chromium, never CI. The completed WP11 gate
is reported with 211 passing checks in `docs/TEST_PLAN.md`.

**Dependencies:** WP4, WP5, WP8 (structured logs).

---

## WP10 — Workspace, snippets, and samples

**Status:** DONE (post-first-release increment; deterministic local
verification).

**Goal:** Add project-local configuration, deterministic snippet discovery with
optional metadata, recents/favorites, trust warnings, safe insert semantics, and
local sample browsing.

**Implemented increment:** `lua/strdl/workspace.lua` loads `.strdl/config.json`
as data only under explicit `setup()` > project > defaults precedence, rejects
executable/unknown keys with a structured `StrdlLog`, ignores unsupported
project versions non-fatally, and resolves roots with `vim.fs.abspath`. Snippet
entries use workspace-relative `snippet:` ids with optional
`// @strdl title|tags|description` metadata (`-- @strdl` is accepted as a legacy
alias); files outside trusted roots require
`strdl.workspace.accept_external(path)` in the current session. Recents and
favorites are bounded, versioned, and written under
`stdpath('data')/strdl/workspace/`, with `workspace.store_state = false` as the
explicit opt-out. `samples('local:')`, `:StrdlSamples [filter]`,
`strdl.samples_available()`, and the `strdl` Telescope `samples` export share
the snippet picker/fallback implementation with `sample:` ids and never fetch
remotely or auto-evaluate.

**Files**
- `lua/strdl/workspace.lua`
- `lua/strdl/snippets.lua` (extend WP6)
- `lua/strdl/samples.lua`
- `lua/strdl/config.lua` (shared with WP1)
- documented `.strdl/config.json` schema (data only; no root config file is
  shipped)

**Tasks**
1. Support project-local `.strdl/config.json` as **data only** (no executable
   config), with precedence explicit `setup()` > project config > defaults and
   migration governed by `config_version`.
2. Make snippet discovery deterministic (sorted, stable ids) with optional
   `// @strdl title|tags|description` metadata; unreadable or malformed files
   produce clear non-fatal errors.
3. Store recents/favorites under `stdpath('data')` with an explicit opt-out.
4. Warn before loading snippets from outside trusted/configured directories;
   require explicit acceptance, never implicit trust.
5. Preserve insert/undo semantics: the insert action is one undo block and does
   not mutate unrelated buffers; default/insert/preview actions stay identical
   between Telescope and the fallback picker.
6. Support a local sample root via `samples('local:')` and expose sample
   browsing through the same picker/fallback path used for snippets.

**Acceptance criteria**
- Precedence and reload/migration behavior are deterministic and covered by
  tests; project config never executes code.
- Snippet ordering/metadata and trust warnings are stable; recents/favorites
  honor the opt-out and live under `stdpath('data')`.
- Insert is a single undoable change; no pick action evaluates; local sample
  roots resolve and browse without network access.

**Verification:** `NO_COLOR=1 tests/run.sh workspace` passed 18 checks across 3
specs for project config precedence/version rejection/logging/reload/opt-out,
workspace snippet ids/metadata/trust, accepted-root loading, strict deny,
symlink escape rejection, state persistence, local sample discovery,
Telescope/fallback parity, command delegation, and status documentation.
`NO_COLOR=1 make verify` passed 190 checks with 0 failures across 26 specs,
including existing insert-undo and no-auto-eval assertions. Opt-in real
Telescope and real LSP checks were not re-run for this increment.

**Dependencies:** WP1, WP5, WP6.

---

## WP11 — Capture, export, and external I/O

**Status:** DONE (deterministic contract; post-first-release, P2; OSC/MIDI
opt-in and default off).

**Goal:** Export audio, images, and event logs locally, and add optional
OSC/WebMIDI plus audio knobs without making any external I/O part of the default
path.

**Implemented increment**
- `runtime-helper/export.mjs` validates the export kind and destination, renders
  WAV bytes through `renderPatternAudio()`, reinitializes audio afterward,
  reuses `visual.snapshot()` for PNG, and writes redacted JSONL from the bounded
  event log.
- `runtime-helper/osc.mjs` and `runtime-helper/midi.mjs` keep OSC and WebMIDI
  disabled until an explicit `configure` request; fake peers prove no socket or
  MIDI access is attempted by default.
- `lua/strdl/export.lua` exposes `wav`, `png`, `events`, `configure_osc`, and
  `configure_midi` through the shared `runtime.io` gates and explicit
  buffer/path handling; commands are thin wrappers.
- `runtime.io` and `runtime.audio` defaults are validated at setup. The headless
  provider sends them in `hello` and `connect`, and the helper maps Lua audio
  names to the Strudel `maxPolyphony`, `multiChannelOrbits`, `audioDeviceName`,
  and `disableWorklets` knobs. The helper applies them only when the
  handshake-reported `@strudel/web` version is at least 1.3.0; otherwise it
  ignores them with an `audio_knobs_ignored` warning and reports the ignored
  names in `hello.result.audio`. `noop` and `custom` providers ignore
  unsupported audio safely.

**Acceptance criteria**
- WAV output is valid, audio is reinitialized after export, and PNG/event-log
  exports are written only to local paths.
- Fake OSC/MIDI peers verify that no connection is attempted unless explicitly
  enabled, and that host/port settings are honored when enabled.
- Audio knobs appear in helper configuration and are ignored safely by providers
  that do not support them.

**Verification:** `NO_COLOR=1 tests/run.sh io` passes 21 checks across 4 specs;
`NO_COLOR=1 make verify` passes 211 checks and 0 failures across 30 specs.
Exports, OSC/MIDI, and audio knobs use local fakes only; no network, telemetry,
external device, or visible browser is part of the gate. Real WAV rendering
against local Strudel assets and real external devices remain opt-in and are not
claimed here.

**Dependencies:** WP3, WP8, WP9.

---

## WP12 — Onboarding and editor UX

**Status:** DONE (post-first-release increment; implemented) — tutorial,
dashboard, optional text objects, statusline helper, and docs entries
implemented. The dedicated `ux` layer verifies them in
`tests/ux/onboarding_spec.lua` and `tests/ux/statusline_spec.lua` with local
buffers and fakes.

**Goal:** Make the plugin discoverable in-editor through a tutorial, a
bare-command dashboard, optional text objects, glossary/troubleshooting docs,
and a documented statusline format.

**Files**
- `lua/strdl/tutorial.lua`
- `lua/strdl/dashboard.lua`
- `lua/strdl/textobjects.lua`
- `lua/strdl/statusline.lua`
- [`doc/strdl.txt`](../doc/strdl.txt) (documentation pass extending WP7)

**Tasks**
1. Implement `:StrdlTutorial` with local, step-by-step lessons covering consent,
   eval, visuals, and controls; no network access.
2. Implement bare `:Strdl` as a dashboard showing session/consent/visual state
   and common actions, using the status schema from WP8.
3. Add optional `ic` / `ac` text objects (inner/around composition fragment)
   behind opt-in keymaps that do not clobber existing mappings.
4. Add a glossary and scenario-based troubleshooting entries to the docs,
   covering denied consent, version mismatch, missing parser/helper, and visual
   backend failures.
5. Document a statusline format using WP8 status fields, with disconnected/error
   states represented.
6. Verify the `commentstring = '//'` default set in WP1 remains effective across
   snippet insertion and project config.

**Acceptance criteria**
- Tutorial and dashboard work headlessly with fakes and never start audio
  implicitly.
- Text objects are opt-in, operate only on `strudel` buffers, and are undo-safe.
- Documentation scenarios map to concrete health/status signals; statusline
  output matches the documented format.

**Dependencies:** WP5, WP7 (docs), WP8.

---

## WP13 — Session persistence and multi-session

**Status:** DONE (post-first-release increment; implemented) — named session
registry, per-session runtime instances, `VimLeavePre` cleanup across sessions,
and opt-in local persistence via explicit `strdl.session.save()`. The dedicated
`session` layer verifies them in `tests/session/session_spec.lua` with a stubbed
data directory and the noop provider.

**Goal:** Graduate `sessions()` from experimental to named sessions with saved
set state, while keeping persistence local and deferring cross-instance
synchronization.

**Files**
- `lua/strdl/session.lua` (extend WP3)
- `lua/strdl/persistence.lua`
- `lua/strdl/config.lua` (shared with WP1)

**Tasks**
1. Support named sessions with `default` preserved as the default;
   `strdl.session.list()` exposes them while `sessions()` remains an
   experimental listing.
2. Persist explicitly supplied set state under `stdpath('data')` only when
   `session.persist = true` and `strdl.session.save()` is called; include
   `config_version` in persisted data. Nothing is saved or restored
   automatically.
3. Do **not** persist or reuse browser profiles; session identity is plugin-side
   only.
4. Keep shared-clock / multi-instance sync explicitly deferred to P2+ and
   document the limitation.
5. Extend `start` /`quit`/`connect`/`disconnect` and `VimLeavePre` cleanup to
   operate per session without leaking helper/Chromium processes.

**Acceptance criteria**
- Named sessions isolate transport, eval `bufnr` targeting, and visual windows;
  default behavior is unchanged for single-session users.
- Persisted state round-trips under `stdpath('data')` when opted in and saved
  explicitly, and never writes browser-profile data.
- No helper/Chromium process survives `quit` or `VimLeavePre` in a multi-session
  scenario; shared-clock sync is documented as not implemented.

**Dependencies:** WP3, WP5, WP9 (visual layout), WP10 (workspace/data
conventions).

---

## Deferred and future scope

Deferred items, known limitations, and production-hardening ideas are no longer
kept here. They are owned by [`ROADMAP.md`](ROADMAP.md). This document records
only what the work packages planned, implemented, and verified.
