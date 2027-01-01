# Voice handle picker and Sounds folder human walk (`voices-wizard`)

This manual owns the opt-in human procedure for R-152 (ADR-0103): `:StrdlVoices`
fuzzy queries, insert vs swap inside real code, refusal paths, Sounds folder
mechanics and audible handles with explicit consent. Deterministic specs cover
catalogue integrity, provenance, `sound_at_cursor` / `apply_voice` ranges, one
undo step, picker parity and sidebar fold/filter state. Only a person at the
terminal can confirm picker ergonomics and whether a handle actually sounds.

`make voices-wizard` is never part of `tests/run.sh`, `make check`,
`make verify` or CI.

## Prerequisites

- The pinned `strudel-lsp-server@1.9.4` snapshot installed locally so
  `lua/strdl/data/sound-voices.json` stays aligned (regenerate opt-in with
  `node scripts/build-sound-voices.mjs` after a pin change only).
- A local Chromium and hidden runtime with the seven registered network maps
  reachable for audible map-derived handles; offline groups work without maps.
- Explicit per-session audio consent (`:StrdlEnableAudio`) before any audible
  case. No case grants consent automatically.

## Tiers and cases

Complexity increases strictly across tiers; do not skip ahead.

| Tier | Focus | Cases |
| --- | --- | --- |
| T1 | browse, category queries, insert action | SV001–SV002 (1–2) |
| T2 | token swap, quote/chain preservation, refusal | SV003–SV004 (3–4) |
| STRESS | Sounds folders, filter/gating, audible handles | SV005–SV006 (5–6) |

List with `make voices-wizard ARGS="--list"`; run one case with
`make voices-wizard ARGS="--only SV003-swap-token-and-chain --run"`. `--resume`
aggregates passed ids across every result log in
`tests/fixtures/voices-wizard/results/`, with a later `fail` or `skip`
overriding an earlier pass and `note` leaving the verdict unchanged.

## Response protocol

`[p]ass`, `[f]ail`, `[s]kip`, `[n]ote`, `[r]elaunch`, `[q]uit`. Failures ask for
a short reason. `skip` is for environment limits such as unreachable map hosts
or missing Chromium, not regressions. Case details print before Neovim opens
and repeat after it closes. Each generated case buffer embeds its numbered
steps, check and focused rerun command as comments.

## Result contract

Each verdict appends one JSON line carrying `version`
(`strdl/voices-wizard/1`), an ISO `time`, `case_id`, `status`, and optional
`title`, `tier` and `note`. Logs are written to
`tests/fixtures/voices-wizard/results/<timestamp>.jsonl` unless `--results` is
given. Operator-held logs stay gitignored per `docs/TEST_PLAN.md`.

## Triage

- **Swap warns instead of editing:** the cursor must be inside a single-line
  quoted `s("...")` or `sound('...')` literal outside a comment; check with
  `require('strdl.voices').sound_at_cursor(0)`.
- **Audible handle silent, no `eval_error`:** check `:StrdlLogs` for
  `sound <name> not found` or a map fetch warning. The sidebar and picker
  never fetch maps; startup registration depends on
  `runtime.network.sample_maps`.
- **Lost quote style or trailing chain:** record the exact line and chosen
  voice as a `fail`; `nvim_buf_set_text` must replace only the handle range.
- **Folder fold lost on refresh:** check `state.expanded` ids of the form
  `sounds/<category>` and record whether `o`, `<CR>` or mouse toggle was used.
