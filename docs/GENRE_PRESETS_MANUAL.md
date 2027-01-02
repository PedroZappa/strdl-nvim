# Genre preset and GM soundfont human walk (`genre-presets-wizard`)

This manual owns the opt-in human procedure for Wave 1 genre preset instruments
(R-154) and the on-demand General MIDI soundfont behaviour. Deterministic specs
cover catalogue integrity, voice allow-lists, generated source,
`network_required` tagging, send caps and dry compensation. Neither a passing
gate nor source inspection can establish audible timbre, genre fit, masking,
loudness parity or upstream font availability; this walk covers those
boundaries with a person at the terminal.

`make genre-presets-wizard` is never part of `tests/run.sh`, `make check`,
`make verify` or CI.

## Prerequisites

- A local Chromium and the hidden runtime helper with
  `runtime.network.sample_maps` enabled for GM cases; `warm`, `classic` and
  `bright` work offline.
- Explicit per-session audio consent (`:StrdlEnableAudio`) before any audible
  case. No case grants consent automatically or evaluates on pick.
- For the HTTP and zone probe case, network access to the upstream WebAudioFont
  host declared in `lua/strdl/data/gm-voices.json`; `skip` the case when
  offline.
- Familiarity with `:StrdlLogs`, `:StrdlScaffold`, `:StrdlMixer` and the
  session-only config rows for `runtime.network.sample_maps` and
  `runtime.engine.soundfonts`.

## Tiers and cases

Complexity increases strictly across tiers; do not skip ahead. An early failure
makes later results hard to interpret.

| Tier | Focus | Cases |
| --- | --- | --- |
| T1 | offline baselines and loudness reference | GP001–GP003 (1–3) |
| T2 | on-demand GM fetch, silence diagnostics, local override precedence | GP004–GP006 (4–6) |
| T3 | orchestral, jazz, funk/Latin, cinematic/electronic genre fit | GP007–GP010 (7–10) |
| STRESS | dense GM studio headroom, register hazards, Wave 2 probe and audition | GP011–GP014 (11–14) |
| WAVE2 | one audition and provenance case per ranked Wave 2 candidate | GP015–GP024 (15–24) |

List the catalog with `make genre-presets-wizard ARGS="--list"`. Run one case
with `make genre-presets-wizard ARGS="--only GP008-jazz-family --run"` or a
tier with `make genre-presets-wizard ARGS="--tier T3"`. `--resume` aggregates
passed ids across every result log in
`tests/fixtures/genre-presets-wizard/results/`, with a later `fail` or `skip`
overriding an earlier pass and `note` leaving the verdict unchanged.
`--no-launch` records verdicts without opening Neovim.

## Response protocol

`[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`. Failures ask for
a short reason. `skip` is for environment limits such as a missing upstream
host or no Chromium, not for regressions. `relaunch` reopens the current case.
Quitting early keeps results already recorded.

Case details print before Neovim opens and repeat after it closes, because the
alternate screen erases the first print. Each generated case buffer embeds its
numbered steps, expected check and focused rerun command as comments.

## Result contract

Each verdict appends one JSON line carrying `version`
(`strdl/genre-presets-wizard/1`), an ISO `time`, `case_id`, `status`, and
optional `title`, `tier` and `note`. Logs are written to
`tests/fixtures/genre-presets-wizard/results/<timestamp>.jsonl` unless
`--results` is given. A failure's reason is preserved in `note`; operator-held
logs stay gitignored per `docs/TEST_PLAN.md`.

## Triage

- **No GM sound audible, no `eval_error`:** check `:StrdlLogs` for a fetch
  failure or `sound gm_* not found`; `registerGmSoundfonts` caches rejected
  promises for the session. Record `skip` for an unreachable host, `fail` for
  a client-side tag or registration defect.
- **Low-register lead sounds thin or pitch-shifted:** compare untransposed and
  `.transpose(12)` forms (GP012). Out-of-zone MIDI throws in `fontPitch` with no
  bank fallback; record the exact voice and degree.
- **Muddy low mids or clustered brass:** identify the overlapping voices, check
  against the one-low-anchor / one-mid-bed heuristic, and record an operator
  note before changing any preset definition.
- **Peak above -1 dBFS or clipped samples:** reduce mixer sends first while
  keeping `sum <= 1`, then individual layer gains one variable at a time. Do not
  add a master limiter without an ADR.
- **Local soundfont override:** record what was actually heard and the
  log/network evidence; `registerGmSoundfonts` currently runs after local
  registration and may overwrite the 21 registered `GM_FONTS` keys.
- **Wave 2 candidates:** run `make real-gm-fonts` (opt-in HTTP and zone probe)
  before registering any new `gm_*` name. The ten ranked candidates stay outside
  `GM_FONTS`; `STRDL_WAVE2_AUDITION=1` registers `WAVE2_CANDIDATES` for one
  listening session only (GP014–GP024), never in shipped defaults, `setup()` or
  CI. Promotion into `GM_FONTS` requires provenance review and human verdicts.
- **Headroom:** `make real-genre-audio` measures peak, RMS, approximate
  K-weighted LUFS and clipped samples for dense GM stacks against a
  `mixer = 'off'` baseline; `make real-genre-presets` evaluates all 23 generated
  presets in the real hidden engine. Both are opt-in and reported as advisory
  evidence.
