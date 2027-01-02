# ADR-0103: Offline sample voice catalogue, provenance and handle edits

- **Status:** Accepted (2026-12-31, operator decision). Implemented 2027-01-01
  under [R-152](../ROADMAP.md); its picker surface was amended the same day to
  the built-in float in Decision 6. The opt-in operator wizard walk and its
  recorded verdicts remain outstanding.
- **Date:** 2026-12-31
- **Relates to:** [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0030](0030-offline-synth-only-audio.md),
  [ADR-0031](0031-network-sample-maps.md),
  [ADR-0043](0043-tabbed-native-sidebar.md),
  [ADR-0053](0053-unified-sample-picker.md),
  [ADR-0086](0086-atlas-canonical-offline-reference.md).

## Context

The sidebar Sounds tab lists trusted local audio files, four offline synths,
seven network sample-map URLs from `lua/strdl/sample_maps.lua`, and session-only
custom maps. None of these surfaces knows the `s("...")` voice handles those
maps register. The hidden page fetches the seven map JSONs at startup
(`runtime-helper/public/index.html:861-930`) but exposes only
`globalThis.__strdlSampleMaps = { urls, ready }`, not map keys.
`:StrdlSamples` / `:Telescope strdl samples` browses URLs, files, snippets and
reference examples (ADR-0053), never fetching maps or advertising individual
voices.

The pinned `strudel-lsp-server@1.9.4` installed under the user data prefix
ships `strudel-samples-2026-12-25`: an offline, name-only snapshot of 1,059
voice names with `origin` and `source` fields (850 `sample-map`, 67
`bank-alias`, 125 `soundfont`, 6 `synth-waveform`, 4 `synth-noise`, 7
`zzfx-synth`). Its seven map sources correspond to the seven registered URLs.
`strdl.nvim` now consumes its name-only derivative
`lua/strdl/data/sound-voices.json` in `:StrdlVoices` and the Sounds folders.

Constraints from prior decisions: no fetch or cache by the sidebar or picker
(ADR-0031, ADR-0053); known license provenance and attribution for reused data
(ADR-0025); no implicit install, download or build from `setup()` or the test
gate (ADR-0023); `config_version = 1` and `strdl/1` unchanged; no new
dependency and no native-sidebar plugin (ADR-0040, ADR-0047); audio starts
require an explicit per-session grant (ADR-0012).

## Options

1. **Generate an offline name-only dataset from the pinned LSP snapshot.**
   Chosen: exhaustive, deterministic, offline, testable without a live LSP,
   and aligned with the existing `scripts/build-reference.mjs` →
   `lua/strdl/data/reference.json` pattern (ADR-0086). Trade-off: the catalogue
   is a point-in-time snapshot that is refreshed only when the LSP pin changes.
2. **Hand-curate a small Lua table of common handles.** Rejected: smaller
   surface, but drifts from upstream maps and needs subjective upkeep.
3. **Query `textDocument/completion` from the pinned LSP at pick time.**
   Rejected for the first iteration: couples a UI picker to LSP availability
   and completion latency, loses voices when `lsp.enable = false`, and makes
   category derivation depend on server prose.
4. **Report map keys over `strdl/1` from the hidden page.** Rejected: requires
   reading playback internals, a large startup payload, timing coordination
   and a protocol/ADR change for data already present offline.
5. **Fetch the seven map JSONs in the sidebar or picker.** Rejected: violates
   ADR-0031 and ADR-0053 and introduces an unapproved network path.

## Decision

### Catalogue and provenance

1. An opt-in developer script `scripts/build-sound-voices.mjs` generates
   `lua/strdl/data/sound-voices.json` from the pinned
   `strudel-lsp-server@1.9.4` snapshot `strudel-samples-2026-12-25`. It is
   never called from `setup()`, the test gate, the sidebar or the picker.
2. The generated file carries `version`, `source` (package version, snapshot
   id, source list with repo, commit, path and digest), `license`
   (`AGPL-3.0-or-later` for the server snapshot) and `transformation`
   (name-only extraction and category mapping). It preserves each source's
   upstream `licenseNote` verbatim, including the note that most sample-map
   repositories declare no repository license and that the snapshot is
   name-only. No map JSON, sample audio, waveform data or upstream source code
   is vendored.
3. Entries contain only the handle name, `origin`, `source` and a stable
   category id. The provenance metadata is recorded in ADR-0025's inventory
   for the landed `lua/strdl/data/sound-voices.json`; no change to this
   project's AGPL-3.0 license is made. Regeneration happens on an explicit
   LSP pin bump and requires rechecking the upstream license notes.

### Category taxonomy and gating

4. Categories mirror the source-derived groups: the seven registered map
   sources plus offline groups (`synth-waveform`, `synth-noise`, `zzfx-synth`,
   `soundfont`). Map-derived categories are gated on
   `runtime.network.sample_maps` via `sample_maps.network_entries()`, so
   `sample_maps = false` advertises no network voice folders while offline
   groups remain. Hand-classified musical roles (drums, bass, keys) are not
   part of this decision.
5. Sounds folders reuse the Reference tab's `state.expanded` map with
   `'sounds/' .. category` ids, `node_at` directory rows with counts,
   glyphs, `o`, `<CR>`, mouse toggle and `/` filter semantics. Existing local,
   synth, map and custom `sound_at` rows keep their hover, float, `<CR>` and
   `i` actions unchanged.

### Insert and swap semantics

6. `:StrdlVoices [insert|swap|preview] [filter]` / `strdl.voices(opts)` opens
   the built-in rounded fuzzy float picker from `strdl.scaffold_picker`,
   matching the `:StrdlScaffoldWizard` layout: an editable prompt float beside
   a live preview float with `insert`, `swap` and `preview_only` actions,
   filtering by name, category and origin. The default action follows the
   cursor via `M.default_action` (`swap` inside a quoted `s`/`sound` literal,
   `insert` otherwise); a reserved leading command keyword or explicit
   `opts.action` overrides it, `<Tab>` cycles actions inside the float with
   live title and preview updates, and `prompt_action = true` forces an
   action float. Swapping a known handle seeds the fuzzy prompt with its
   source-derived category (`M.swap_seed`, e.g. `bd` → `uzu-drumkit`);
   backspace clears it and an explicit filter overrides it. `preview_only`
   shows the resulting line without editing.
   Amended 2027-01-01 by operator decision: voices do not use
   `telescope.pick` or `snippets.fallback_pick`; other pickers keep their
   existing contracts. No new picker engine or dependency is added.
7. A pure `sound_at_cursor(bufnr, row, col)` resolves a cursor inside a
   single-line quoted literal argument of `s("...")` or `sound('...')`,
   returning its byte range, quote style and the handle token under the
   cursor. `apply_voice(bufnr, range, voice, mode)` edits through
   `nvim_buf_set_text` in one undo step:
   - `insert` puts `s("<voice>")` at the code cursor of the window the picker
     or sidebar was invoked from;
   - `swap` replaces only the handle token under the cursor when the literal
     contains whitespace-separated mini-notation tokens, or the whole literal
     content when it is a single handle, preserving quote style and trailing
     chain calls such as `.gain(...)`;
   - `preview_only` shows the resulting line without editing.
8. `M.swap_refusal` is the pure check shared by `M.pick` and `M.apply_voice`:
   an explicit swap with a cursor outside a quoted `s`/`sound` literal or not
   on a voice token emits a WARN and refuses *before* opening a picker, since
   no pick could succeed. Swap also rejects unmodifiable buffers and comments
   with an explicit WARN notice and no edit, rather than inserting a duplicate
   call. No pick action evaluates the buffer, starts a set, fetches audio, or
   grants audio consent.

## Consequences

- R-152's implementation work is bounded by this decision: offline generated
  data, source-derived folders, the built-in fuzzy float picker and pure
  handle edits.
  All four landed on 2027-01-01 with deterministic specs; the 2027-01-01
  operator amendment moved `:StrdlVoices` to the built-in fuzzy float, and
  the opt-in operator wizard walk remains.
- License provenance stays auditable: name-only derivative with upstream
  `licenseNote` preserved, no unlicensed audio or map JSON vendored.
- No `config_version`, `strdl/1` protocol, pin, consent or default mapping
  change; no network access is added to the deterministic gate.
- If the pinned LSP changes its snapshot, the dataset is regenerated by the
  opt-in script and the deterministic specs assert provenance and integrity.
