# Audio sample audit (manual)

**Status:** Opt-in operator procedure to test each drum sample, built-in synth
and GM soundfont independently. It is **not** a gate: `tests/run.sh`,
`make check`, `make verify` and CI never play audio. Deterministic catalog
checks live in
[`tests/helper/samples-wizard.test.mjs`](../tests/helper/samples-wizard.test.mjs).
Human listening verdicts are recorded locally by the person running the walk.

## 1. Purpose

Some sample names evaluate without an `eval_error` yet produce no sound,
because the pinned engine loads sample maps on demand and GM soundfonts are
not registered by default. This walk isolates every sound used by bundled
presets so silent names can be distinguished from musical style problems
(`docs/SCAFFOLD_STYLE_MANUAL.md`) and implementation bugs
(`docs/SCAFFOLD_MANUAL.md`).

## 2. Tiers

| Tier | Name | Cases | What it tests |
| --- | --- | --- | --- |
| T1 | default drums | 5 | `bd`, `sd`, `hh`, `cp`, `rim` |
| T2 | extra samples | 3 | `cr`, `ride`, and both together |
| T3 | built-in synths | 4 | `sine`, `triangle`, `sawtooth`, `square` |
| T4 | soundfonts | 3 | `gm_tenor_sax`, `gm_trumpet`, `gm_electric_piano_1` |
| STRESS | kit blend | 1 | combined drums and synth with no missing voices |

Total: **16 cases**. Complexity increases strictly across the catalog; the
deterministic test asserts tier order, step order and complexity.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+, audio output available, and a local Chromium discoverable by
   `scripts/chromium-env.sh` (or `CHROMIUM_PATH` set).
2. Helper dependencies and vendored Strudel assets already installed. Run
   `make install-runtime` only with explicit approval; it may use the network.
3. Network access to the published sample maps is needed for `rim`, `cr` and
   `ride`, and to `felixroos.github.io/webaudiofontdata/sound` for `gm_*`
   instruments (MIT WebAudioFont data, fetched on demand by
   `runtime-helper/public/soundfonts.mjs`). If a sample cannot be heard because
   of missing assets or blocked network, record `skip` with the reason (or
   `fail` if a preset depends on it).

## 4. Procedure

```sh
make samples-wizard
make samples-wizard ARGS="--only SA011-ride"
make samples-wizard ARGS="--tier T4"
make samples-wizard ARGS="--resume"
node scripts/samples-wizard.mjs --list
```

Each case writes a temporary `.strudel` buffer containing one short pattern,
the numbered listening steps, the expected check and a repeatable `--only`
command. In the controlled session, audio consent is granted by default:

- `:StrdlEval buffer` plays the case pattern;
- `:StrdlHush` stops the set;
- `:q` returns to the wizard so you can record the verdict.

## 5. Response protocol

- `[p]ass` — the sample or synth is clearly audible.
- `[f]ail` — the sound is silent or broken in a preset that uses it; a short
  reason is requested and stored.
- `[s]kip` — an environment limit such as missing audio output or blocked
  sample-map network, not a preset defect.
- `[n]ote` — free-form context that does not change the verdict.
- `[r]elaunch` — reopen the current case buffer and try again.
- `[q]uit` — stop early; verdicts already recorded remain saved.

## 6. Result contract

Each response is appended as one JSON line to
`tests/fixtures/samples-wizard/results/<timestamp>.jsonl`, or to the path
given by `--results`, carrying `version` (`strdl/samples-wizard/1`), ISO-8601
`at`, `case_id`, `title`, `tier`, `status`, and optional `note`.

## 7. Triage

- **Default drum fails** — check the runtime audio consent and offline drum
  map before changing any preset.
- **`ride` or `cr` fails** — `ride` is registered as an alias for the
  `uzu-drumkit` `rd` ride sample in `runtime-helper/public/index.html`; if the
  wav cannot be fetched, this is a network/asset issue rather than a preset
  defect. `cr` comes directly from `uzu-drumkit`.
- **GM soundfont fails** — `runtime-helper/public/soundfonts.mjs` registers a
  bounded GM catalogue on demand; check that `webaudiofontdata` is reachable
  and that the instrument name is in `GM_FONTS`, or keep presets on built-in
  synths.
- **Built-in synth fails** — investigate superdough synthesis, not the preset.
