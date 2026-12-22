# Native image backend migration plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Owner:**
[R-85 (archived)](../../archive/ROADMAP-2026-12-17.md#r-85--make-vimuiimg-the-first-class-inline-visual-backend)
and [ADR-0044](../../adr/0044-native-image-backend.md). This document owns the
phases,
dependencies and exit criteria; `ROADMAP.md` owns the priority and status.

**Status (2026-12-10):** All six phases (0–5) are complete. Neovim 0.13.0 is
installed locally. `vim.ui.img` sends bare Kitty APC, which tmux consumes even
with `allow-passthrough on`, so the renderer DCS-wraps its own sends when
`$TMUX`
is set, targets Neovim's own pane with `-t "$TMUX_PANE"`, adds the pane and
top-title-row offsets, and reserves virtual rows so later source lines are not
covered. Changed frames retransmit new pixels; unchanged frames only reposition.
The opt-in `make real-native-img` check passes inside this tmux harness, and the
user confirmed visible, animated, correctly placed images for two graphics
calls in Ghostty+tmux. Kitty, WezTerm, iTerm2 and Neovim 0.11 rows of the manual
matrix were not available and remain untested.

## Verified starting point (2026-12-10)

- Neovim 0.13.0 is installed locally and `vim.ui.img.set/get/del` exist.
- Official runtime source: `vim/ui/img.lua` documents an experimental,
  PNG/Kitty-only API with `row` /`col` (1-indexed), `width` /`height` (cells)
  and
  `zindex`; `set(id, opts)` updates in place; `del(math.huge)` clears all; all
  images are deleted on `VimLeavePre`; `_supported()` blocks up to a timeout.
- There is no buffer/window binding. The plugin must recompute screen placement
  after scroll, resize, folds and window changes.
- Neovim 0.11/0.12 remain supported for audio/editing; they get one notice and
  no visuals.

## Phase 0 — Contract lock (blocking)

- Confirm the exact 0.13 API shape from the installed runtime source, including
  the experimental marker and `_supported` behavior.
- Record the renderer contract: `setup/render/clear/clear_all/status`, local PNG
  paths from `visual_image` events, bounded cell sizes, and no pixel bytes in
  `strdl/1`.
- Record terminal support expectations: Kitty protocol with tmux passthrough;
  Ghostty/Kitty/WezTerm first, iTerm2/Sixel out of scope.

**Exit:** ADR-0044 accepted; this phase's evidence recorded here.

## Phase 1 — Native renderer with fakes

- Add `lua/strdl/visual/native_img.lua` implementing the renderer contract using
  `vim.fn.readblob(path)` and `vim.ui.img.set`.
- Map image ids by widget key; update in place with `set(id, opts)`; delete on
  clear and `VimLeavePre`.
- Compute screen row/col from the anchored buffer line/window; refresh on
  `WinScrolled`, `VimResized`, `WinClosed`, `BufWinEnter`, `TextChanged`, and
  `CursorMoved` (coalesced in `vim.schedule`).
- Keep all calls injectable so deterministic tests use a fake `vim.ui.img`.

**Exit:** `tests/visual/native_img_spec.lua` covers create/update/clear, bounded
geometry, placement refresh, and cleanup; required gate passes without a real
terminal.

## Phase 2 — Config, health and cutover

- Config accepts only `false` or `'vim.ui.img'`; default `'vim.ui.img'` when
  Neovim 0.13+ is detected, `false` on older versions.
- Health reports native API availability, terminal capability guidance, and a
  clear "visuals require Neovim 0.13+" notice on 0.11/0.12. Capability probing
  must never block startup.
- `:StrdlVisual` and `strdl.visual.status()` report native image state. No text
  fallback and no managed window are introduced.

**Exit:** config/health/visual specs updated; `make verify` green; no
`image.nvim`
key or module path remains in `lua/`.

## Phase 3 — Real 0.13 validation (opt-in)

- Add `tests/integration/real_native_img.sh` (or `.mjs`) that checks Neovim
  0.13,
  `vim.ui.img._supported`, a local PNG, placement, update and cleanup.
- Record a manual matrix in `TEST_PLAN.md`: Ghostty+tmux, Kitty, WezTerm, iTerm2
  (expected unsupported), Neovim 0.11 (expected notice).
- Keep these scripts outside `tests/run.sh` and CI required gates.

**Exit:** real check evidence with commands, results and limitations recorded in
`TEST_PLAN.md`.

## Phase 4 — Sunset image.nvim

- Remove `lua/strdl/visual/inline_image.lua`, its specs, config option values,
  docs, release notes, and the local dotfiles fork/patch.
- Mark ADR-0041 superseded by ADR-0044 and update `SPEC.md`, `README.md`,
  `doc/strdl.txt`, `USER_MANUAL.md`, `PLUGIN_SKELETON.md`, and `CHANGELOG.md`.
- Remove `image.nvim` from health guidance and plugin-manager docs.

**Exit:** no current-state code or config references `image.nvim`; remaining
mentions are historical in ADRs, archive, CHANGELOG, and plan records; `make
verify` and `git diff --check` green.

## Phase 5 — Release readiness

- CI matrix includes Neovim 0.13 for required jobs while retaining 0.11 for the
  audio/editing compatibility claim.
- `RELEASE.md` records the visual floor (0.13+) separately from the plugin floor
  (0.11+).
- Manual visual widget matrix and opt-in real-engine checks recorded before the
  next release is called `v1.0.0`.

**Exit:** R-85 marked Done with recorded evidence; no known visual blocker.
