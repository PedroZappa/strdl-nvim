# Visual Engine — Phase 0 research


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Status:** Research complete 2026-12-18. The architecture decisions in
[ADR-0057](../../adr/0057-hydra-inline-visual-source.md),
[ADR-0058](../../adr/0058-visual-frame-transport-and-image-lifecycle.md) and
[ADR-0059](../../adr/0059-visual-config-and-command-surface.md) were
**Accepted**
by operator decision on 2026-12-18. This document owns the Phase 0 evidence;
work items are owned by [R-108](../../ROADMAP.md) (validation) and
[R-95](../../ROADMAP.md) (Hydra inline source).

## Sources and method

- Installed Neovim `v0.13.0`: `runtime/lua/vim/ui/img.lua`,
  `runtime/lua/vim/ui/img/_kitty.lua` and `:h vim.ui.img` in
  `/usr/share/nvim/runtime/doc/lua.txt`; checked directly in this checkout.
- Upstream Neovim `v0.13.0` tag and open issues #43134, #43268, #39434.
- Upstream `hydra-synth` / `hydra` repositories (source, README, issue #121 and
  #171), npm registry metadata, and the Regl graphics-protocol notes.
- Local plugin source, helper, tests and accepted ADRs in this repository.

No code was changed and no real browser, terminal image test or network install
was part of this research. Statements labelled *community report* are not
official documentation.

## Verified: Neovim 0.13 `vim.ui.img`

`:h vim.ui.img` marks the API **EXPERIMENTAL** and says *"semantics are not yet
finalized"* and *"Currently supports PNG images via the Kitty graphics
protocol"*. The installed module exposes only `set`, `get`, `del` and the
private `_supported`.

- `set(bytes, opts)` creates an image and returns a placement id;
  `set(id, opts)` merges and re-places options only. Source comment: *"Update
  an existing placement (flicker-free, reuses same IDs)"*. **No image bytes are
  retransmitted on an id update.**
- Consequence: a new frame must be sent as a fresh image and the previous one
  deleted. The existing `lua/strdl/visual/native_img.lua` already implements
  exactly this: if `sent_bytes == bytes` it repositions, otherwise it creates
  the new image and deletes the old one.
- Only PNG bytes are accepted; `_kitty.lua` transmits base64 in 4096-character
  chunks with `nvim_ui_send` and hardcodes Kitty `f=100`. A future
  `t=f` file-path option is noted in its source but is not implemented.
- `row` and `col` are 1-indexed **screen-cell** coordinates. There is no
  `bufnr`, `winid`, extmark anchor or buffer-relative placement in the API.
  Neovim issue #43134 confirms this is undefined/ambiguous and proposes
  changing it in 0.13.1.
- `zindex` maps to Kitty `z`. Kitty documents negative values as *"drawn under
  the text"*; Neovim does not document this in `:help`, and maintainers flag
  the semantics as unsettled for 0.13.1. There is no opacity field and no
  documented editor/window background facility.
- `_supported(opts)` is `@private`, not in `:help`, and blocks on an APC query
  requiring a UI with `stdout_tty`. It returns false in headless Neovim.
- `del(math.huge)` deletes all images; `VimLeavePre` calls it automatically.
- Open upstream issue #43268 (2026-12-16): images disappear after `CTRL-L`,
  `:mode` or resize on Ghostty; `get()` still reports them and re-placing the
  same id cannot restore them because bytes are not retained. This is a real
  risk for any image-based player and is not solvable by our renderer alone.

Terminal support is Kitty-protocol only in 0.13. iTerm2 and Sixel are not in
`vim.ui.img`. Neovim documents no tmux behavior; `allow-passthrough` is a
*community report*, not official guidance. The plugin's own tmux DCS wrapper in
`native_img.lua` is an explicit workaround.

## Verified: hydra-synth runtime

- Hydra is browser-bound. The source creates a `<canvas>` through
  `document.createElement`, appends it to `document.body`, reads
  `navigator.platform`, uses `requestAnimationFrame`, and builds a Regl WebGL
  context. The README says: *"Right now only works on Chrome or Chromium, on
  machines with WebGL."*
- There is no supported headless Node mode. Upstream issue #121 *"Headless
  Hydra"* remains open; the maintainer described an unfinished
  `shader-generator` idea. `autoLoop: false` and a caller-supplied canvas still
  require a DOM canvas and WebGL.
- State lives in the `HydraRenderer` instance. `eval(code)` re-evaluates
  expressions without restarting; `hush()` empties all outputs and resets
  `update` /`afterUpdate`; `s0.clear()` clears one source. Re-evaluation does
  not reset every other output or variable, so `hush()` remains necessary.
- Capture: `getScreenImage(cb)` schedules `canvasToImage()` on the next rendered
  frame; maintainer guidance in issue #171 says direct out-of-frame capture can
  return a blank or transparent frame. `canvasToImage` uses
  `canvas.toBlob(cb, 'image/png')`; there is no `toDataURL` call in Hydra
  itself. WebGL `preserveDrawingBuffer` is not configured by Hydra, so capture
  must happen inside the render loop (inference from Regl defaults and source).
- No official Hydra documentation endorses Playwright/Puppeteer headless
  rendering. Generic WebGL-in-headless-Chromium knowledge exists but is not
  Hydra-specific evidence.
- Both `hydra` and `hydra-synth` are GNU AGPL v3, matching this project's
  AGPL-3.0 license; vendored copies are already pinned by ADR-0021.

Consequence: the existing hidden Chromium helper is the appropriate runtime. A
second `visual-runtime/` npm package or a new browser process per update would
add packaging and lifecycle cost without evidence of benefit.

## What already exists

| Capability | Current implementation |
| --- | --- |
| Native image display | `lua/strdl/visual/native_img.lua`, sole `vim.ui.img` renderer |
| Image lifecycle | create/reposition/delete, reflow, virtual-line row reservation, tmux wrapper, `VimLeavePre` cleanup |
| Frame transport | `runtime-helper/events.mjs` writes a bounded local PNG and emits `visual_image` with `path`, `seq`, bounds and `source='canvas'` |
| Frame scheduling | helper `VISUAL_CONTROLLER` rate limit and coalesced flush; `visualization/core/scheduler.lua` (~12 fps); `source_highlight` 30 fps |
| Renderer-free calculations | `lua/strdl/visualization/**` with backend interface and fakes; deliberately no presentation adapter (ADR-0042) |
| Hydra runtime | vendored `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0`; hidden page exposes `initHydra`, `clearHydra`, `H` and tags the WebGL canvas |
| Source detection | `lua/strdl/visual/widgets.lua` (Tree-sitter plus text detection) |
| Controls | `:StrdlVisual on|off|toggle`, `strdl.set_visual`, `strdl.toggle_visual`, `strdl.visual.status()` |
| Tests | `tests/visual/**`, `tests/visualization/**`, `tests/helper/visual.test.mjs`, opt-in `real_engine_hydra.mjs`, native-image and matrix wizards |

The missing piece is the last hop: Hydra frames exist inside the hidden page and
can be captured by the helper, but no `visual_image` path delivers them to
Neovim. This is R-95.

## Specification conflicts

| Proposed item | Status | Owner evidence |
| --- | --- | --- |
| Dedicated visualization area, window background, floating window, z-index config, layering | Rejected as written | ADR-0041 removes managed windows/layouts; ADR-0044 retains the no-window contract; Kitty negative `zindex` is undocumented and unsettled upstream |
| Alternate backends, text fallback, iTerm2/Sixel | Rejected | ADR-0044: config accepts only `false` or `'vim.ui.img'`; dual fallback and Sixel/iTerm2 explicitly rejected |
| Separate `visual-runtime/` package with its own `package.json` | Rejected as written | No new package boundary justified; ADR-0006/0008/0021 and existing helper already own the runtime |
| `visuals.*` config namespace and new top-level start/stop/restart commands | Rejected as written | Stable surface is `visual.*` and `:StrdlVisual`; ADR-0024 and `config_version = 1` apply to additions |
| Default 10 FPS | Not adopted without measurement | ADR-0028 forbids default fps changes without real terminal measurements; current default is 12 |
| Persistent Hydra session captured into Neovim | Missing, reversible only by new ADR | R-95; ADR-0041's no-Hydra-stream must be reversed explicitly |
| Consumer backpressure and `seq` rejection on the Lua side | Partly missing | Helper rate-limits and drops stale frames; `native_img.render` ignores `opts.seq` |
| Presentation adapter for the renderer-free core | Deferred | ADR-0042 intentionally keeps the core renderer-free |

## Technical risks

1. `vim.ui.img` is experimental; `zindex` and screen-cell coordinates may
   change in 0.13.1 (issue #43134).
2. Upstream issue #43268 can erase images on redraw/resize; our refresh handles
   scroll and resize but cannot force Neovim to retransmit retained bytes.
3. Private `_supported()` is blocking and unavailable headless; capability
   detection must remain advisory and must not gate audio or editing.
4. Hydra capture must happen inside its render loop; out-of-frame capture is
   unreliable without `preserveDrawingBuffer`.
5. Hydra uses direct `eval`; source is editor-authored code with the same trust
   level as evaluated Strudel code, never network-fetched.
6. Real terminal verification requires Ghostty with a TTY UI; headless tests
   can only use an injected fake `vim.ui.img`.

## Proposed roadmap integration

- **R-108** (new, P1, `Proposed`) — Phase 0 validation: accept ADR-0057/0058/
  0059, prove Hydra capture from the hidden page, measure PNG transport and
  image update cost, and record a performance baseline. Gates R-95.
- **R-95** (existing, P2, planned v1.5.0) — Hydra inline visual source. Its
  phases map to the supplied spec: native image lifecycle (Phase 1), frame
  transport hardening (Phase 2), Hydra backend (Phase 3), editor integration
  (Phase 4). Phase 5 remains explicitly out of scope.
- Deferred future items (GPU/WebGL in Neovim, multiple layers, audio-reactive
  visuals, presets, inspector sync, dedicated layouts) stay deferred and need
  their own ADRs.

## Decisions recorded 2026-12-18

1. ADR-0057 Accepted: ADR-0041's no-Hydra-stream boundary is reversed for an
   opt-in inline Hydra source; no window or text fallback.
2. The hidden Chromium helper and `strdl/1` remain the only rendering runtime
   and transport; no second npm package is created.
3. ADR-0058 Accepted: local bounded PNG frames and create-new/delete-old image
   updates stay; sockets and shared memory wait for measurement.
4. ADR-0059 Accepted: `visual.*`, `:StrdlVisual` and `strdl.visual.*` are the
   surface; no `visuals.*` namespace or new top-level commands.
5. The 12 FPS default and fixed `zindex = 10` remain. 10 FPS and configurable
   layering are measured follow-ups, not initial defaults.

## Phase 0 exit criteria

- [x] This research document is accepted and linked from R-108 (2026-12-18).
- [x] ADR-0057, ADR-0058 and ADR-0059 are Accepted by explicit operator
  decision (2026-12-18).
- [x] A minimal proof of concept captures a real Hydra canvas frame from the
  existing hidden page and emits a bounded `visual_image` event; no new
  dependency or package boundary is introduced. Verified 2026-12-21 by
  `make real-engine-hydra` through the opt-in dispatcher seam.
- [x] A local performance baseline records frame generation, PNG encoding,
  transport, Neovim image update and editor responsiveness in idle and active
  editing scenarios. Verified 2026-12-21 by `make visual-engine-baseline`;
  results are in [`TEST_PLAN.md`](../../TEST_PLAN.md).
- [x] No required gate, `setup()`, CI or test installs a browser, contacts a
  network, or opens a visible window. `NO_COLOR=1 make verify` stayed green
  with 918 checks across 61 specs on 2026-12-21.

R-108 is complete as validation only. It does not add a Neovim Hydra source,
a config key or a command; R-95 owns that implementation.

A follow-up on 2026-12-21 confirmed technical risk 4 in practice: an
out-of-frame
WebGL read produced a structurally valid but fully transparent Hydra PNG. The
hidden page now retries capture across animation frames and rejects transparent
reads, and the opt-in checks assert visible pixels. This corrected the evidence
behind the proof of concept; see [`TEST_PLAN.md`](../../TEST_PLAN.md).
