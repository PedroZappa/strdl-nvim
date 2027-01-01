# ADR-0104: Wave 1 genre preset instruments and GM voice allow-list

- **Status:** Accepted (2027-01-01, operator decision). Wave 1 implementation
  landed on `dev` under R-154; human listening verdicts and any Wave 2
  promotion remain separate operator gates.
- **Date:** 2026-12-31 (accepted 2027-01-01)
- **Relates to:** [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0031](0031-network-sample-maps.md),
  [ADR-0072](0072-upstream-init-hooks-parity.md),
  [ADR-0086](0086-atlas-canonical-offline-reference.md),
  [ADR-0103](0103-offline-sample-voice-catalogue.md),
  [R-150](../ROADMAP.md), [R-154](../ROADMAP.md).

## Context

`:StrdlScaffoldWizard` offered five instrument presets built from four offline
superdough synths and four of the 21 GM soundfont names already registered in
`runtime-helper/public/soundfonts.mjs` `GM_FONTS`. No genre-idiomatic voice
sets existed, the voice allow-list was duplicated between Lua (`STYLE_VOICES`,
`VOICE_NAMES`) and JS (`GM_FONTS`), `M.validate` accepted only three generated
bass voices, and nothing advertised that every `gm_*` name requires an
on-demand WebAudioFont fetch from `FONT_BASE`.

Composer and audio-engineer research confirmed that 17 of the 21 registered GM
voices were unused by any preset and that 18 genre-idiomatic voice sets can be
expressed without new registrations, but that register hazards
(`gm_flute`, `gm_violin`, `gm_oboe`, `gm_trumpet`), low-mid and upper-mid
masking, and an approximately +9.4 dBFS arithmetic dense-mix risk bound
require opt-in human and real-engine checks. `runtime.engine.soundfonts` does
not provide an offline override for the 21 `GM_FONTS` keys because
`registerGmSoundfonts` runs afterwards with hardcoded `FONT_BASE`.

## Options

1. **Generate one Lua voice catalogue from `GM_FONTS`, add 18 voice-only genre
   presets, derive `network_required` mechanically, and gate audio checks in
   opt-in wizards.** Chosen: no new soundfont host, asset, license review or
   `config_version` / `strdl/1` change; deterministic specs stay offline.
2. **Register all 125 upstream `gm_*` names immediately.** Rejected: most lack
   verified bank availability and zone coverage, and each new host/asset needs
   provenance and listening verification.
3. **Hard-code genre presets with a separate Lua voice list.** Rejected:
   recreates the allow-list drift this decision removes.

## Decision

1. `scripts/build-gm-voices.mjs` (opt-in `make gm-voices-refresh`) generates
   `lua/strdl/data/gm-voices.json` from `GM_FONTS`, including `font_base`,
   candidate banks and upstream license notes. `lua/strdl/gm_voices.lua` loads
   it once and exposes `load`, `names`, `is_known`, `network_required`,
   `presets` and `source`.
2. `lua/strdl/scaffold.lua` extends `VOICE_NAMES` from `gm_voices.names()` and
   `BASS_VOICES` with `gm_synth_bass_1`. `M.instrument_presets()` returns the
   five bundled anchors plus eighteen Wave 1 genre presets with `title`,
   `tags` and mechanically derived `network_required`. `classic`, `warm` and
   `bright` remain offline; every GM preset is `network_required = true`.
3. `docs/GENRE_PRESETS_MANUAL.md` owns the 24-case `make genre-presets-wizard`
   human walk; `tests/integration/real_gm_fonts.mjs` (`make real-gm-fonts`)
   probes HTTP status and MIDI zone coverage with a regex parser instead of
   executing remote JavaScript. Both are strictly opt-in.
4. Wave 2 registrations (ranked ten-name first batch) stay out of `GM_FONTS`
   until the HTTP/zone probe, provenance/license check and listening verdicts
   pass for each name. `WAVE2_CANDIDATES` in `soundfonts.mjs` holds their
   probed bank names; `STRDL_WAVE2_AUDITION=1` registers them for one audition
   session only, never in shipped defaults, `setup()`, `make verify` or CI.

## Consequences

- Deterministic gate verifies dataset agreement, voice validation, generated
  scaffold source, `network_required` tagging and catalog structure with zero
  network access.
- Audibility, genre fit, masking, headroom, on-demand fetch and local soundfont
  precedence remain outside `make verify` and are reported through
  `docs/GENRE_PRESETS_MANUAL.md` verdict logs.
- `config_version = 1`, `strdl/1`, all pins and the consent contract are
  unchanged; no new dependency is introduced.

## Verification

- `NO_COLOR=1 make verify`: 1384/1384 checks across 82/82 specs, 403
  documented files, strict JS types, 80-column Markdown, whitespace and
  structured health clean.
- `make genre-presets-wizard ARGS="--list"`: 24 escalating cases in five tiers.
- `make real-gm-fonts`: 21/21 registered `GM_FONTS` keys and 10/10 ranked Wave 2
  candidates had at least one HTTP-reachable bank covering C2-E4 (36..64) and
  F3-A4 (53..69); zero broken registered keys. No audio was played or measured.
- `make real-genre-presets`: 23/23 generated presets evaluated with 64 pattern
  events each, 0 `eval_error` and 0 missing-sound log lines.
- `make real-genre-audio`: dense GM stacks measured against a dry baseline;
  both funk_soul and cinematic_epic exceeded the -1 dBFS peak / zero-clipped
  advisory threshold through the `studio` chain (peak +2.19 / +1.14 dBFS,
  28 / 23 clipped samples), confirming the arithmetic headroom risk.
