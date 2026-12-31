# Song-structure scaffold walk (manual)

**Status:** Opt-in technical operator procedure for R-103. It is **not** a gate:
`tests/run.sh`, `make check`, `make verify` and CI never open Neovim or run this
wizard. Deterministic catalog checks live in
[`tests/helper/scaffold-wizard.test.mjs`](../tests/helper/scaffold-wizard.test.mjs).
This document owns the tier definition, prerequisites, response protocol,
result contract and triage. Human verdicts are recorded locally by the person
running the walk.

## 1. Purpose

`:StrdlScaffold` and `<leader>sC` insert a C major / 120 BPM `intro` / `verse`
/ `chorus` / `outro` template with `@strdl` metadata, `SCALE` / `BPM` / `BEATS`
constants, `setcpm(BPM/BEATS)`, four decoupled `introNotes` / `verseNotes` /
`chorusNotes` / `outroNotes` mini-notation strings, separate `*Voice`
instrument bindings, a marker-delimited `studio` mixer with dry-compensated
`<section>Mix` strips sending to shared delay and hall buses, and one
`arrange` timeline routed through those strips. `:StrdlScaffoldWizard` and
`<leader>sW` additionally offers bundled starting styles (`minimal`, `house`,
`breakbeat`, `ambient`) or custom mode with density (`sketch`, `duo`, `band`,
`custom`), motif style, arrangement arc (`flat`, `build`, `drop`,
`breakdown`), BPM, meter, section cycles, per-section instruments and optional
`drums` / `bass` / `synth` / `counter` / `chords` layers, then inserts on
confirmation;
choices are ephemeral per insert. The deterministic gate proves generation,
validation, insertion, undo, refusal, zero evaluation and the command/keymap
surface. This walk covers the boundary a fake cannot: real buffer ergonomics
and actual whole-buffer playback order at the pinned Strudel packages. The
opt-in `make real-scaffold` check evaluates the default, all-layers,
advanced-motif, build-arc and bundled-style fixtures without an error; this
walk proves human-visible technical behavior. Stylistic judgement of the
bundled starting styles and generated code readability lives in
[`docs/SCAFFOLD_STYLE_MANUAL.md`](SCAFFOLD_STYLE_MANUAL.md)
(`make scaffold-style-wizard`).

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | buffer edits | 4 | insert, one-step undo, non-Strudel refusal, keymap |
| T2 | runtime playback | 2 | section eval, whole-buffer `arrange` with `hush` |
| T3 | decoupled editing | 3 | motif/voice split, syncopated and polyrhythmic styles, optional layers |
| T4 | setup modes | 6 | retune, arcs, density, short prompt flow, ensemble counter, harmony |
| STRESS | stress | 1 | hand edits and repeated re-evaluation |

Total: **16 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity. Do not skip
ahead: an early failure makes later playback results hard to interpret.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+; no terminal image support is required for this walk.
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. The controlled session grants audio consent by default, so the playback
   cases need no extra command. It also sets `mapleader` to Space, so
   `<leader>sC` is pressed as `Space`, `s`, `C`. If you run `--no-launch` in
   your own editor, grant consent with `:StrdlEnableAudio` before
   `S011-arrange` and use your own leader key.

## 4. Procedure

```sh
make scaffold-wizard
make scaffold-wizard ARGS="--only S010"          # focused rerun via Make
make wizard WIZARD=scaffold-wizard ARGS="--tier T4"
node scripts/scaffold-wizard.mjs --list
node scripts/scaffold-wizard.mjs --only S002-undo --run
node scripts/scaffold-wizard.mjs --tier T2 --run
node scripts/scaffold-wizard.mjs --tier T3 --run
node scripts/scaffold-wizard.mjs --tier T4 --run
node scripts/scaffold-wizard.mjs --resume --run
node scripts/scaffold-wizard.mjs --no-launch --run
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. The wizard prints case
details before launching Neovim and again after it closes, because an
alternate screen can erase the first print. With `--no-launch`, no editor is
opened: use the printed steps in your own session and record the verdict.

In the controlled session:

- `:StrdlScaffold` or `<leader>sC` (Space, s, C in the controlled session)
  inserts the template at the cursor;
- `:StrdlScaffoldWizard` or `<leader>sW` opens the fuzzy float setup prompts
  with a live generated-source preview (`<CR>` confirms, `<Esc>` cancels);
- `:StrdlEval node` evaluates the section under the cursor;
- `:StrdlEval buffer` evaluates the whole `arrange` timeline;
- `:StrdlHush` stops the current set;
- `:checkhealth strdl` inspects runtime, consent and helper state;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

At each case the wizard shows the response keys:

- `[p]ass` — the check passed as written.
- `[f]ail` — the check failed; a short reason is requested and stored.
- `[s]kip` — an environment limit, not a regression (no browser, no audio
  device, unsupported platform).
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

Do not record `pass` for a check you could not run. Use `skip` with a reason.

## 6. Result contract

Each response is appended as one JSON line to
`tests/fixtures/scaffold-wizard/results/<timestamp>.jsonl`, or to the path
given by `--results`. Every line carries:

- `version`: `strdl/scaffold-wizard/1`
- `at`: ISO-8601 timestamp
- `case_id`, `title`, `tier`, `status`
- `note` when supplied

The log is the handoff back to the agent. The agent reads it, separates
environment `skip` s from real `fail` s, and decides whether R-103's operator
exit criteria are met. A failure or an unexplained skip keeps the item open.

## 7. Triage

- **Insert or undo fails** — stop; higher tiers are not meaningful.
- **Refusal fails** — check `filetype` handling in `strdl.scaffold.apply`.
- **Section eval fails** — check eval scope and top-level declaration
  composition; do not proceed to whole-buffer playback.
- **Arrange playback fails** — record exactly which section and cycle count
  was wrong; compare with `arrange` in `runtime-helper/public/vendor` and the
  `<section>Mix` strips in `lua/strdl/mixer.lua` before blaming the plugin.
- **T3 motif or layer case fails** — record the chosen style/layers and the
  exact `*Notes` or `*Voice` line; compare with `advanced.strudel` and
  `layers.strudel` in `tests/fixtures/scaffold/` before blaming the generator.
- **T4 setup-mode case fails** — record the chosen style/density/arc or retune
  values and the exact prompt count; compare with `arc-build.strudel` and
  `style-house.strudel` before suspecting the generator.
- **Audio unavailable** — record `skip`; the deterministic and real-engine
  checks still cover evaluation without consent.
- **No Kitty/image support** — irrelevant to this walk; audio and buffer edits
  work without inline visuals.
