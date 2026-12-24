# Progressive inline spectrum parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; the visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol, and result contract.
It is **not** a required gate: `tests/run.sh`, `make check`, `make verify`, and
CI never open Neovim or run the wizard. The deterministic structure checks live
in `tests/helper/spectrum-parity.test.mjs`.

## 1. Purpose

`_spectrum()` is driven by live frequency analyser data, not by haps. The
opt-in `make real-spectrum-matrix` proves that each documented setting produces
a real 200×200 canvas PNG with a distinct widget key and option-driven pixel
changes. It cannot prove that the bars look right in a live terminal, that two
spectra read their own analysers, or that editing and stress leave no stale
images. This walk closes that human-visible boundary one step at a time.

The hidden page draws the bars itself from bounded frequency data using
`runtime-helper/public/spectrum-frame.mjs`. That helper mirrors the pinned
`drawFrequencyScope` painter (`@strudel/webaudio@1.3.0`, reached through the
vendored `@strudel/web` bundle), with `min: -80`, `max: 0`, `scale: 0.25`,
`pos: 0.75`, `lean: 0.5`, and `color: 'white'` as defaults. `assignAnalyserIds`
gives each graphics call a numeric analyser id in both the playing and captured
patterns, so two spectra no longer both read analyser 1. With no set playing an
unusable analyser yields a flat baseline at the configured `pos` (0.75 by
default), matching the bar reference line; that is the expected baseline result,
not a failure. The wizard grants audio consent by default but keeps its opening
evaluation refresh-only, so the first frame is still a baseline until you run
`:StrdlEval`.

**Contract update (R-131 / ADR-0073, 2026-12-24):** `_spectrum` now renders the
pinned upstream scrolling waterfall using
`runtime-helper/public/spectrum-waterfall.mjs`; `speed`, `min`/`max` and
`color` reach the frame, while `thickness` and `smear` remain exact upstream
`Kx` no-ops. Cases X015–X017 and X021 in this older wizard still assert the
pre-R-131 no-op contract for `speed`; use the dedicated opt-in
`make spectrum-waterfall-wizard` and
[`SPECTRUM_WATERFALL_MANUAL.md`](SPECTRUM_WATERFALL_MANUAL.md) for current
waterfall verdicts. The measured boundaries are documented in
[`USER_MANUAL.md`](USER_MANUAL.md) §8.3.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | no-widget negative case and one baseline frame |
| T2 | single options | 8 | colour, min/max, scale, pos, lean, thickness/speed/smear no-ops |
| T3 | option combinations | 3 | style, no-op combination, invalid numeric fallbacks |
| T4 | multiple widgets | 3 | two spectra, explicit ids, spectrum plus scope |
| T5 | edit and lifecycle | 3 | re-evaluation, visual toggle, scrolling |
| STRESS | stress | 4 | dense signal, seven widgets, rapid eval, option overload |

Total: **23 cases**. The deterministic test asserts that tier order is
`T1 → T2 → T3 → T4 → T5 → STRESS`, that steps increase inside each tier, that
the complexity annotation increases strictly across the whole walk, and that
every stress case is more complex than every earlier case. Do not skip ahead:
a failure in an early tier makes later results hard to interpret.

Each case's printed steps are also embedded as comments in the temporary
`.strudel` buffer, so the instructions survive Neovim's alternate screen.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.13+ with `vim.ui.img` support and a Kitty-protocol terminal.
   Inside tmux, `set -g allow-passthrough on` is required.
2. Local helper dependencies and vendored Strudel assets. If missing, run
   `make install-runtime` — this modifies the checkout and may use the
   network, so run it only with explicit approval.
3. A local Chromium executable discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. **Audio consent is granted by default** in every wizard session, so you do
   not need to run `:StrdlEnableAudio` for bar cases (T2 onward). The T1
   baseline
   case (`X002-baseline`) opts out automatically because its check requires
   audio
   *not* to be granted; that is the documented no-consent fallback. You can also
   opt any session out with `STRDL_VISUAL_AUDIO=0`.

Confirm the setup with `:checkhealth strdl`. A missing backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression. An empty
baseline with audio granted and audible sound is a real failure.

## 4. Procedure

From the repository root:

```sh
make spectrum-parity            # node scripts/spectrum-parity.mjs --run
```

The wizard prints the current tier, case id, title, and every check step before
Neovim opens, then repeats them after it closes. `scripts/visual-session.sh`
opens an isolated Neovim session, enables `vim.ui.img`, starts the hidden
runtime, grants audio consent (unless the case opted out), and evaluates the
temporary buffer once with `autostart = false`. In Neovim:

1. Wait for the "hidden runtime ready" notice and inspect the inline frames.
2. Follow the numbered steps printed for the case. Run `:StrdlEval` when a step
   needs a playing set; consent is already granted, so no grant command is
   needed. Some cases also ask you to edit the pattern or run
   `:StrdlVisual off` / `on` and `:StrdlEval` again.
3. Return with `:q`. The wizard then asks for a verdict.

Useful flags:

```sh
node scripts/spectrum-parity.mjs --list                  # list cases by tier
node scripts/spectrum-parity.mjs --tier T2 --run          # one tier only
node scripts/spectrum-parity.mjs --stress --run           # stress tier only
node scripts/spectrum-parity.mjs --only color --run       # one case
node scripts/spectrum-parity.mjs --resume --run           # skip previously passed cases
node scripts/spectrum-parity.mjs --no-launch --run        # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, and
`[q]uit`. A note can be attached to any case; a failed case asks for a short
reason. Relaunching reopens the current case without recording a verdict or
moving on; with `--no-launch` it repeats the case details. Quitting early keeps
the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/spectrum-parity/results/` (gitignored). Every record carries
`version: "strdl/spectrum-parity/1"`, an ISO timestamp, `case_id`, `status`, and
optional `note` / `title` / `tier` fields. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test only checks that the result-log helpers are exported; it never reads a
human verdict as a pass condition.

## 6. Triage

- **No image at all:** check the backend notice and `:checkhealth strdl`;
  record `skip` for an environment issue, `fail` for a missing frame with a
  healthy backend.
- **Empty baseline with audio granted and audible sound:** the analyser key or
  consent path is wrong. Confirm audio is granted in this session (not an opted
  out baseline case) and report the case id.
- **Two spectra show the same bars:** per-occurrence analyser id plumbing
  regressed; attach both frames to the result note.
- **Bars look scrolled or faded:** `speed` or `smear` unexpectedly acquired
  frame history; this walk requires a fresh snapshot, not a waterfall.
- **Silent baseline sits mid-canvas despite `pos` :** the baseline drawing lost
  the `pos` setting; it must use `spectrumOptions(options).pos` so it agrees
  with
  the bar reference.
- **Options-only call shows only a baseline with audio granted:** the analyser
  id
  rewrite regressed. The REPL wrapper needs `(id, options)`, so an options
  object
  must not occupy the first argument; capture the case id and the rewritten
  source from `assignAnalyserIds`.
- **Options ignored:** capture the HTML contract failure from
  `tests/helper/engine.test.mjs` and the case id.
- **Stale frame after edit or toggle:** lifecycle cleanup regressed; note how
  many frames remained and on which source row.

## 7. Relationship to other checks

- `make test` / `make check` / `make verify`: deterministic Lua and Node helper
  specs only. They cover pure spectrum geometry, no-op proofs, the operator
  catalog structure, and hidden-page contract strings.
- `make real-spectrum-matrix`: opt-in hidden Chromium run that validates the
  documented settings and distinct widget keys without audio.
- `make real-spectrum-bars`: opt-in live check with session audio consent. It
  evaluates `tests/fixtures/inline/widgets/widget-spectrum-live.strudel` (two
  self-contained chord-based synth spectra with explicit `~` rests, no sample
  maps or network) and requires both to empty during silence and animate
  independently while sounding. This is the automated guard for the live-bar
  boundary; the wizard above is the human-visible verdict.
- `make visual-matrix`: broad 7-widget coverage, including baseline spectrum;
  this walk is the deeper spectrum-specific follow-up.
- `make real-engine-inline`: includes the no-consent baseline analyser
  assertion.
