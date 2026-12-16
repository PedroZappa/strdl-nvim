# Progressive inline scope parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog and wizard are
committed; the visual verdicts are recorded locally by the person running them.
This document owns the tier definition, response protocol, and result contract.
It is **not** a required gate: `tests/run.sh`, `make check`, `make verify`, and
CI never open Neovim or run the wizard. The deterministic structure checks live
in `tests/helper/scope-parity.test.mjs`.

## 1. Purpose

`_scope()` is the hardest inline widget because it is driven by live analyser
data, not by haps. The opt-in `make real-scope-matrix` proves that 13 settings
produce real canvas PNGs with forwarded options and separate widget keys. It
cannot prove that a waveform looks right in a live terminal, that two scopes
read their own signals, or that editing and stress do not leave stale images.
This walk closes that human-visible boundary one step at a time.

The hidden page now draws the waveform itself from bounded analyser samples
using `runtime-helper/public/scope-frame.mjs`, mirroring the pinned REPL
widget's defaults (`pos: 0.5`, `scale: 1`) and the time-scope painter's
geometry. `assignAnalyserIds` gives each graphics call a numeric analyser id in
both the playing and captured patterns, so two scopes no longer both read
analyser 1. With no set playing an unusable analyser yields a flat baseline;
that is the expected baseline result, not a failure. The wizard grants audio
consent by default but keeps its opening evaluation refresh-only, so the first
frame is still a baseline until you run `:StrdlEval`.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline rendering | 2 | no-widget negative case and one baseline frame |
| T2 | single options | 8 | colour, thickness, scale, pos, trigger, align, smear, trigger boundary |
| T3 | option combinations | 3 | style, window/alignment, and colour with alignment disabled |
| T4 | multiple widgets | 3 | two scopes, scope plus spectrum, two calls on one line |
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
   not need to run `:StrdlEnableAudio` for waveform cases (T2 onward). The T1
   baseline case (`S002-baseline`) opts out automatically because its check
   requires audio *not* to be granted; that is the documented no-consent
   fallback. You can also opt any session out with `STRDL_VISUAL_AUDIO=0`.

Confirm the setup with `:checkhealth strdl`. A missing backend gives one
non-modal notice and zero visuals; record that as `skip`, not `fail`, because
it is an environment limitation rather than a widget regression. A flat line
with audio granted and audible sound is a real failure.

## 4. Procedure

From the repository root:

```sh
make scope-parity            # node scripts/scope-parity.mjs --run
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
node scripts/scope-parity.mjs --list                 # list cases by tier
node scripts/scope-parity.mjs --tier T2 --run         # one tier only
node scripts/scope-parity.mjs --stress --run          # stress tier only
node scripts/scope-parity.mjs --only two-scopes --run # one case
node scripts/scope-parity.mjs --resume --run          # skip previously passed cases
node scripts/scope-parity.mjs --no-launch --run       # record verdicts without Neovim
```

Responses are `[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, and
`[q]uit`. A note can be attached to any case; a failed case asks for a short
reason. Relaunching reopens the current case without recording a verdict or
moving on; with `--no-launch` it repeats the case details. Quitting early keeps
the results already recorded.

## 5. Result contract

Each verdict is appended as one JSON line under
`tests/fixtures/scope-parity/results/` (gitignored). Every record carries
`version: "strdl/scope-parity/1"`, an ISO timestamp, `case_id`, `status`, and
optional `note` / `title` / `tier` fields. Use `--results <path>` to write to a
specific file and `--resume` to continue from the latest log. The deterministic
test only checks that the result-log helpers are exported; it never reads a
human verdict as a pass condition.

## 6. Triage

- **No image at all:** check the backend notice and `:checkhealth strdl`;
  record `skip` for an environment issue, `fail` for a missing frame with a
  healthy backend.
- **Flat line with audio granted and audible sound:** first run
  `make real-scope-waveform`. If it prints `frame never changed` while the audio
  context is running, the browser's Strudel analyser returns all-zero samples;
  record `skip` with that reason rather than `fail` (see `TEST_PLAN.md`, 2026-12-15
  and 2026-12-16). Only treat it as a plugin failure when the canonical check
  passes and this case alone stays flat — then the per-occurrence analyser id or
  option forwarding regressed; report the case id.
- **Source mark in a no-audio baseline case:** expected to be absent. If one
  appears, check that the batch carries `playing = false`; stopped sets clear the
  current-note mark. Report the case id and the `:StrdlExtmarkProbe` line if it
  persists.
- **Two scopes show the same trace:** per-occurrence analyser id plumbing regressed;
  attach both frames to the result note.
- **Options ignored:** capture the HTML contract failure from
  `tests/helper/engine.test.mjs` and the case id.
- **Stale frame after edit or toggle:** lifecycle cleanup regressed; note how
  many frames remained and on which source row.

## 7. Relationship to other checks

- `make test` / `make check` / `make verify`: deterministic Lua and Node helper
  specs only. They cover pure scope geometry, analyser ids, the operator
  catalog structure, and hidden-page contract strings.
- `make real-scope-matrix`: opt-in hidden Chromium run that validates 13 frames,
  distinct widget keys, and option-driven PNG differences without audio.
- `make real-scope-waveform`: opt-in live check with session audio consent. It
  evaluates `tests/fixtures/inline/widgets/widget-scope.strudel` (two
  self-contained chord-based synth scopes with explicit `~` rests, no sample
  maps or network) and requires both to flatten during silence and animate
  independently while sounding. This is the automated guard for the live-waveform
  boundary; the wizard below is the human-visible verdict.
- `make visual-matrix`: broad 7-widget coverage, including baseline scope; this
  walk is the deeper scope-specific follow-up.
- `make real-engine-inline`: includes the no-consent baseline scope assertion.
