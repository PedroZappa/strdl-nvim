# Progressive chord-audio parity walk (manual)

**Status:** opt-in, human-executed procedure. The catalog, generated buffers and
shared probe are committed; verdicts are recorded locally by the person running
them. This document owns the tier definition, response protocol and result
contract. It is **not** a gate: `tests/run.sh`, `make check`, `make verify` and
CI never open Neovim or run the wizard. Deterministic structure checks live in
`tests/helper/chord-audio-parity.test.mjs`.

## 1. Purpose

An operator run of `make extmarks-wizard` on 2026-12-15 recorded two notes that
were not extmark failures:

- E021 fed chord symbols to `note("<Cmaj7 Am7 Dm7 G7>")`. Strudel's note-name
  regex accepts `G7` as the note G in octave 7 and rejects `Cmaj7`, `Am7` and
  `Dm7`, so the case produced one very high single note instead of four chords.
- E034 put the same kind of string in a variable and passed it to `note(chords)`
  with `.gain(0.02)`, so nothing was audible.

Chord symbols need a voicing path: `"<C7 Am7>".voicing().s("sawtooth")`. The
pinned `@strudel/web@1.4.0` voicing dictionary has no `Cmaj7` entry (it voices
`C7`, `Cm7`, `Am7`, `Dm7` and `G7`), so the active cases use `C7`. The
extmarks cases now use that path, and this walk checks that the sound and the
source marks agree for those cases and their adjacent T3/T4 cases. Marks come
from `:StrdlExtmarkProbe`, shared with the extmarks wizard; sound remains a
human
verdict.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | audible baseline | 2 | plain notes and sample names |
| T2 | chord symbols | 2 | four voiced symbols and a colour chain |
| T3 | chains | 3 | gain with repeat, sample override, comma stack |
| T4 | variables | 3 | note string, fragment offset, voiced chord variable |
| STRESS | stress | 1 | dense line inside the helper event cap |

Total: **11 cases**. Tier order, increasing steps and complexity, voiced chord
syntax, audible gains and stress-last placement are asserted deterministically.
Do not skip ahead; an early failure makes later results hard to interpret.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal; inside tmux,
   `set -g allow-passthrough on`.
2. Local helper dependencies and vendored Strudel assets. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. A local Chromium discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Audio consent is granted by default and the opening evaluation is
   refresh-only. Run `:StrdlEval` to start a set before judging sound.

## 4. Procedure

```sh
make chord-audio-parity
node scripts/chord-audio-parity.mjs --list
node scripts/chord-audio-parity.mjs --only A003 --run
node scripts/chord-audio-parity.mjs --tier T4 --run
node scripts/chord-audio-parity.mjs --resume --run
node scripts/chord-audio-parity.mjs --no-launch --run
```

Each case opens an isolated Neovim through `scripts/visual-session.sh` with a
temporary `.strudel` buffer carrying the expected sound, tokens, steps and
check. The session's opening evaluation is refresh-only. In Neovim:

- `:StrdlEval` starts a set; audio is already granted;
- `:StrdlExtmarkProbe` prints row, columns, covered token and highlight group;
- `:checkhealth strdl` confirms the backend, LSP and image backend;
- `:q` returns to the wizard to record a verdict.

Responses: `p` pass, `f` fail, `s` skip, `n` note, `r` relaunch, `q` quit.
Results are appended as JSONL under
`tests/fixtures/chord-audio-parity/results/` (gitignored). A case passes only
when the expected sound is audible, the expected tokens are marked, and no
forbidden token carries a mark.

## 5. Triage

- **One very high note instead of chords:** chord symbols reached `note()`;
  use `.voicing()` on the string pattern.
- **A silent chord variable:** the variable was passed to `note()` or had no
  `.s(...)` sound; use `chords.voicing().s("sawtooth")`.
- **Sound but all marks on the gain or repeat argument:** the narrowest mini
  location regressed; file a helper/source-mapping failure, not an audio one.
- **No marks at all:** run `:StrdlEval` once; a refresh-only frame still emits
  events. If marks remain absent with a healthy runtime, record `fail`.
- **No sound at all with a healthy engine:** record `skip` for an environment
  issue, `fail` if the pattern is voiced and the runtime reports no error.

## 6. Boundaries

- A human cannot prove byte-identical audio; this walk proves audible chord
  identity and mark placement, not sample-accurate parity with the web REPL.
- The helper emits at most 256 events across a four-cycle window (64 notes per
  cycle), so stress cases stay inside that bound; none may use a repeat that
  overflows it.
- Chord voicing is upstream Strudel behavior. The plugin only passes the code
  through and maps the emitted ranges back to source tokens.
- Any failure here should be reduced to a deterministic regression under
  `tests/helper/` before being fixed.
