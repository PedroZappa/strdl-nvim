# Hydra inline visuals (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`,
`make verify` and CI never run the wizard. The deterministic structure checks
live in `tests/helper/hydra-visual-manual.test.mjs`.

## 1. Purpose

The deterministic gate and the opt-in real checks prove that a real Hydra frame
is captured and bridged to a bounded local `visual_image`, and that a headless
Neovim renderer accepts it. They use an injected fake `vim.ui.img` backend, so
they cannot prove that a person sees a real picture under the source line in a
terminal. This walk closes that boundary.

The wizard does **not** add a user-facing Hydra source. R-108 was validation;
the Neovim Hydra source and command surface remain R-95. For this walk, real
PNGs come from `make real-engine-hydra`, and a committed probe
(`tests/integration/hydra_visual_render.lua`) renders them through the shipped
`strdl.visual.native_img` backend with the real `vim.ui.img` API. Nothing is
fetched, installed or displayed in a browser.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | scripted capture | 2 | real Hydra PNG and the advisory baseline |
| T2 | terminal backend | 1 | `vim.ui.img` capability in the real TTY |
| T3 | one inline frame | 2 | place one real PNG, then refresh its bytes |
| T4 | stack and cleanup | 2 | two frames on one line, edits and clear |
| STRESS | live redraw | 2 | bounded replay and the opt-in background mode |

Total: **9 cases**. The deterministic test asserts tier order, increasing steps
inside a tier, strictly increasing complexity across the walk and that STRESS
runs last. Do not skip ahead: an early failure makes later verdicts hard to
interpret. Every case's steps and repeatable commands are embedded as comments
in its generated `.strudel` buffer, so the instructions survive Neovim's
alternate screen. Cases that open Neovim put their in-editor commands at the top
of that buffer so they are visible without scrolling.

## 3. Prerequisites (explicit, one-time)

1. Local helper dependencies and vendored Strudel assets. If missing,
   `make install-runtime` can install them, but that modifies the checkout and
   may use the network: run it only with explicit approval.
2. A local Chromium executable, discovered by `scripts/chromium-env.sh` or set
   as `CHROMIUM_PATH`. No visible browser window is expected.
3. A terminal speaking the Kitty graphics protocol (for example Ghostty or
   Kitty), with a real TTY. `vim.ui.img` is experimental and Kitty-only at
   Neovim 0.13; outside that setup T2 is an environment skip.
4. H009 needs a terminal that actually places negative-index `vim.ui.img`
   images behind text. Neovim does not document that behavior yet; if it does
   not work, record `skip`, not `fail`.
5. Run H001 before any Neovim case. It writes `manifest.json` and at least three
   real Hydra PNGs into the wizard's work directory. A later case without that
   manifest is an environment skip, not a widget regression.
6. Confirm setup with `:checkhealth strdl`.

A missing backend, browser or terminal image protocol gives `skip`, not `fail`.
A PNG that never appears while `vim.ui.img` is available, a ghost left after a
new frame, or an unresponsive editor is a real failure.

## 4. Procedure

From the repository root:

```sh
make hydra-visual-manual        # node scripts/hydra-visual-manual.mjs --run
```

T1 cases run their repeatable `make` commands with inherited output. T2–STRESS
open an isolated Neovim dev session on the generated case buffer, not the demo
pattern: the wizard passes it as `STRDL_SESSION_FILE`, together with the real
frame manifest as `STRDL_HYDRA_MANIFEST` and the case's render mode as
`STRDL_HYDRA_RENDER_MODE`. The bounded probe is loaded with
`:luafile tests/integration/hydra_visual_render.lua`; `single`, `stack` and
`edit` place frames immediately, while `refresh` and `stress` replay for a few
seconds so the image change is visible. Case details print before the launch
and again after it closes, because the alternate screen can erase the first
print.

Useful flags:

```sh
node scripts/hydra-visual-manual.mjs --list                  # list cases by tier
node scripts/hydra-visual-manual.mjs --only H004 --run        # one shell case or H001's result
node scripts/hydra-visual-manual.mjs --only H001,H004 --run   # focus a Neovim case with real frames
node scripts/hydra-visual-manual.mjs --tier T3 --run          # inline frame tier
node scripts/hydra-visual-manual.mjs --resume --run           # skip earlier passes
node scripts/hydra-visual-manual.mjs --no-launch --run        # record without launching
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch` and `[q]uit`.
A note may be attached to any case; a failed case asks for a short reason.
Relaunch re-runs the current case without advancing; with `--no-launch` it
repeats the details. Quitting early keeps the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/hydra-visual-manual/results/` (gitignored). Records carry
`version: "strdl/hydra-visual-manual/1"`, an ISO timestamp, `case_id`, `status`
and optional `note` / `title` / `tier`. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test never reads a human verdict as a pass condition.

## 6. Triage

- `fail`: reproduce with the focused `--only` command, then fix with a
  deterministic regression where possible. A missing terminal image protocol,
  browser or captured manifest is a `skip`, not a `fail`.
- `skip`: state the exact environment limitation in the reason. The agent
  separates environment skips from real failures when reading the log. T2 is
  normally skipped outside Ghostty/Kitty; H008 may be skipped for the known
  upstream redraw loss (Neovim issue #43268) when a resize or `CTRL-L` erases an
  image that the backend still reports as placed.
- The probe prints `HYDRA_RENDER ... outcomes=<map>` from
  `native_img.status()`. Reserved rows with no picture and `offscreen` mean the
  source row was outside the window: move the cursor to the top and relaunch.
  `set_failed` means `vim.ui.img` rejected the placement: check the TTY and
  Kitty/tmux passthrough before calling it a plugin defect. `suspended` means
  tmux focus was lost: focus the pane and relaunch. `placed` with no visible
  picture means `vim.ui.img` accepted the PNG, not that the terminal drew it.
  Check the frame first: a fully transparent Hydra capture was the actual cause
  of the 2026-12-21 failures, so rerun H001 and confirm the real check reports
  visible pixels before blaming the terminal. Only after the PNG is confirmed
  non-blank does a `skip` with the terminal name and tmux state apply. H003 only
  proves that `available()` exposes `set` /`del`, not that the terminal draws
  images.
- A request to paint Hydra across the whole buffer background is outside the
  image-only inline contract (ADR-0041 and ADR-0044). Record it as an operator
  expectation needing an explicit decision; do not turn T3–STRESS failures into
  a pass by changing that boundary.
- `note`: useful observation that does not change the verdict, for example the
  terminal name, protocol or observed frame size.
- `r`: relaunch the current case after a transient setup problem, without
  advancing the walk.
- `q`: stop early; earlier verdicts stay in the JSONL log.
