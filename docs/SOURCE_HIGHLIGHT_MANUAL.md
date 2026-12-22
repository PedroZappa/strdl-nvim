# Source-highlight stability walk (manual)

**Status:** Opt-in operator procedure for R-114. It is **not** a gate:
`tests/run.sh`, `make check`, `make verify` and CI never open Neovim or run this
wizard. Deterministic catalog checks live in
[`tests/helper/source-highlight-wizard.test.mjs`](../tests/helper/source-highlight-wizard.test.mjs).
This document owns the tier definition, prerequisites, response protocol,
result contract and triage. Human verdicts are recorded locally by the person
running the walk.

## 1. Purpose

Source extmarks should stay on a sounding token for the note's full duration.
The deterministic gate covers validation, empty-batch clearing and playhead
rebasing with fakes; it cannot prove the visual result in a real terminal. This
walk observes marks with `:StrdlExtmarkProbe` during short patterns, a long
`arrange` timeline, overlapping haps and rapid re-evaluation. It supplies the
visible-stream evidence that R-114 still needs.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline marks | 2 | one note, sequential notes, probe output |
| T2 | long arrange | 3 | section duration, overlap, sparse/rest events |
| STRESS | stress | 2 | rapid re-evaluation, hush, hand edits |

Total: **7 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity. Do not skip
ahead: an early mark failure makes later timing results hard to interpret.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+; the controlled session sets `mapleader` to Space.
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. The controlled session grants audio consent by default so sets can play.
   With `--no-launch`, grant it yourself with `:StrdlEnableAudio`.

## 4. Procedure

```sh
make source-highlight-wizard
node scripts/source-highlight-wizard.mjs --list
node scripts/source-highlight-wizard.mjs --only H001-one-note --run
node scripts/source-highlight-wizard.mjs --tier T2 --run
node scripts/source-highlight-wizard.mjs --resume --run
node scripts/source-highlight-wizard.mjs --no-launch --run
```

Each case writes a temporary `.strudel` fixture containing the numbered steps,
the expected check and a repeatable `--only` command. Case details print before
Neovim opens and again after it closes, because an alternate screen can erase
the first print. With `--no-launch`, no editor is opened: use the printed steps
in your own session and record the verdict.

In the controlled session:

- `:StrdlEval` / `:StrdlEval buffer` evaluates and starts a set;
- `:StrdlExtmarkProbe` prints current source-highlight marks;
- `:StrdlHush` stops the current set;
- `:checkhealth strdl` inspects runtime, consent and helper state;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

At each case the wizard shows the response keys:

- `[p]ass` — the mark behaved as written.
- `[f]ail` — a mark disappeared early, flickered or stuck; a short reason is
  requested and stored.
- `[s]kip` — an environment limit, not a regression (no browser, no audio
  device, unsupported platform).
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

Do not record `pass` for a mark you could not observe. Use `skip` with a reason.

## 6. Result contract

Each response is appended as one JSON line to
`tests/fixtures/source-highlight-wizard/results/<timestamp>.jsonl`, or to the
path given by `--results`. Every line carries:

- `version`: `strdl/source-highlight-wizard/1`
- `at`: ISO-8601 timestamp
- `case_id`, `title`, `tier`, `status`
- `note` when supplied

The log is the handoff back to the agent. The agent reads it, separates
environment `skip` s from real `fail` s, and decides whether R-114's visible
evidence criterion is met. R-114 stays open until that evidence exists.

## 7. Triage

- **A single note flickers** — stop; higher tiers are not meaningful.
- **Sequential notes leave gaps** — check `current_token.select_all_at` and
  playhead interpolation before checking the browser event feed.
- **A long section loses its mark** — record the section and cycle count;
  compare with the four-cycle `patternEvents` window.
- **Overlapping haps** — the onset-only rule is intentional; record expected
  behavior, do not treat it as a regression without a new decision.
- **Rests or sparse events flicker** — this is the empty-batch path fixed in
  `source_highlight.lua`; report a failure if it recurs.
- **A mark survives hush** — a successful hush now clears source highlights;
  report a failure if a probe still shows a mark after `:StrdlHush`.
- **No marks at all** — check `:checkhealth strdl` and the helper `source_range`
  feed; skip if the environment cannot run the hidden engine.
