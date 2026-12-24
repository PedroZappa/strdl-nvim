# Manual visual widget matrix

**Status:** opt-in manual testing procedure. This document owns the matrix
definition, response protocol, and coverage contract. It is **not** a required
gate: `tests/run.sh`, `make check`, `make verify`, and CI never run it. The
The v1.0.0 run covers the six upstream inline graphics calls; the plugin-only
`_animate` marker is driven from upstream `Pattern.animate` (ADR-0038 amendment)
and verified in `make real-animate-lifecycle` rather than this combination
matrix (R-91 closed 2026-12-22). The renderer contracts the matrix
does exercise are owned by
[`PLUGIN_SKELETON.md`](PLUGIN_SKELETON.md) §4/§6 and
[`USER_MANUAL.md`](USER_MANUAL.md) §8; real-browser coverage remains the opt-in
`make real-engine-inline` check in [`TEST_PLAN.md`](TEST_PLAN.md).

## 1. Problem and scope

Deterministic specs use fake `visual_image` events. They prove routing and
placement, but they cannot prove that a real hidden-canvas frame appears for a
given combination of graphics calls in a real buffer. This procedure covers
that human-visible boundary: every combination of 1–5 inline visuals in a
`.strudel` buffer, evaluated through the real headless runtime and checked by a
person with a working terminal image backend.

The "instruments" in this matrix are the **graphics calls**, not drum voices.
The six upstream v1.0.0 calls are listed below; the hidden page's
`GRAPHIC_METHODS` also contains the plugin-only `_animate` marker, verified in
`make real-animate-lifecycle` (R-91 closed). `draw`,
`hydra`, `.color()`, and `note()` are not visual triggers and are deliberately
absent.

| Widget call | Case pattern | Frame data |
| --- | --- | --- |
| `_pianoroll` | `note("<c4 e4 g4 b4>*2").gain(0.02)._pianoroll()` | pattern haps, call-site painter |
| `_punchcard` | `s("bd sd hh*2 cp").gain(0.02)._punchcard()` | pattern haps, transformation-aware painter |
| `_spiral` | `note("<c4 e4 g4>*2").gain(0.02)._spiral()` | spiral painters |
| `_pitchwheel` | `note("<c4 e4 g4>*2").gain(0.02)._pitchwheel()` | frequency/note haps |
| `_scope` | `note("<c4 e4 g4>*2").s("sawtooth").gain(0.02)._scope()` | analyser time samples |
| `_spectrum` | `note("<c4 e4 g4>*2").s("sawtooth").gain(0.02)._spectrum()` | analyser frequency samples |

Every call is on its own source line, so each widget gets an independent image
anchored below that line. Gains are intentionally quiet: audio never starts
without an explicit grant.

## 2. Coverage contract

`node scripts/visual-matrix.mjs --generate` writes deterministic `.strudel`
files and a `manifest.json` into `tests/fixtures/visual-matrix/cases/`. These
fixtures are committed. Regenerate with `make visual-matrix-generate` only when
the catalog or rendering contract changes.

| Layer | Cases | What it proves |
| --- | --- | --- |
| 1 widget | 6 | every v1.0.0 visual renders on its own |
| 2 widgets | 15 | every pair coexists with distinct anchors |
| 3 widgets | 20 | multi-image placement at three source rows |
| 4 widgets | 15 | no cross-widget interference at four rows |
| 5 widgets | 6 | maximum supported stack in one buffer |
| Extra cases | 4 | repeated widget, no-widget negative, options, painter ordering |

Default total: **66 cases** (62 combinations + 4 extras).

Extra cases:

- `E001-repeat-widget` — two `_pianoroll` calls; proves per-occurrence widget
  keys and two images below different rows.
- `E002-no-widget` — no graphics call; proves zero images and **no**
  unavailable-backend notice.
- `E003-options` — `_pianoroll({ cycles, playhead, vertical, labels })` and
  `_spiral({ size: 220 })`; proves source options are detected without
  mutating the pattern. `_pianoroll` forwards its painter options and applies
  the wrapper-level query window and `hideNegative` filter; the opt-in
  `make real-pianoroll-matrix` covers the full option set.
- `E004-transform` — `.color("red")` chained after `_punchcard` and after
  `_pianoroll`; proves the punchcard/pianoroll transformation distinction.

`--ordered` expands the six widgets into **all ordered permutations** of sizes
1–5 (6 + 30 + 120 + 360 + 720 = 1236, plus the 4 extras = 1240) and writes
them to the gitignored `tests/fixtures/visual-matrix/ordered/` directory. Use it
only for exhaustive ordering checks: line order changes image rows, not which
widgets render, so the default deduplicated combinations are the normal
coverage set.

`tests/helper/visual-matrix.test.mjs` gates the generator's catalog, counts,
uniqueness, file rendering, and byte-for-byte determinism. It runs in the
ordinary helper suite and needs no browser.

## 3. Prerequisites (one-time, explicit)

1. `nvim` 0.11+ and `node` on `PATH`.
2. Helper assets: `make install-runtime` (installs npm dependencies and vendors
   local Strudel assets). This modifies the checkout and may use the network;
   run it only with explicit approval.
3. A Chromium executable discoverable by `scripts/chromium-env.sh`, or
   `CHROMIUM_PATH` set explicitly.
4. Neovim 0.13+ with `vim.ui.img` and a Kitty-protocol terminal (inside tmux,
   `allow-passthrough on`). strdl.nvim installs nothing. Confirm with
   `:checkhealth strdl`.

Without 2–4 the launcher prints an error or the plugin shows one non-modal
notice and renders zero visuals. Record that as `skip`, not `fail`: it is an
environment limitation, not a visual regression.

## 4. Procedure

Start the wizard from the repository root:

```sh
make visual-matrix          # equivalent: node scripts/visual-matrix.mjs --run
```

The wizard prints each case id, its graphics calls, the temporary `.strudel`
path, the numbered steps, and the one-line check criterion before Neovim opens.
After Neovim exits it repeats that block, because the alternate screen can erase
the first print. Each case is written to a fresh temporary buffer, like
`make sidebar-manual`, so the opened buffer always carries the current case id
and command checklist without modifying tracked fixtures. The wizard then
launches `scripts/visual-session.sh` with `STRDL_VISUAL_FILE` set. That session
auto-starts the hidden runtime and evaluates the buffer once. In Neovim:

1. Wait for the "hidden runtime ready" notice and confirm the inline frames
   under each graphics line. Re-run `:StrdlEval` if a frame is missing.
2. For `_scope` / `_spectrum`, audio consent is already granted;
   run `:StrdlEval` to start a set and see real analyser data. The opening
   refresh-only evaluation shows a baseline, which is **not** a failure.
3. Use `:checkhealth strdl` if the backend or runtime looks wrong.
4. Use `:q` to leave Neovim. The wizard then asks for a response.

Response keys:

| Key | Meaning |
| --- | --- |
| `p` | pass — every expected image appeared at the expected source row |
| `f` | fail — a visual was missing, misplaced, stale, or errored; a reason is recorded |
| `s` | skip — environment blocked the check; a reason is recorded |
| `n` | note — attach free text to this case without setting a status, then answer again |
| `r` | relaunch — reopen the current case without recording a verdict or moving on |
| `q` | quit — stop early; already-recorded responses are kept |

Responses are appended as JSON lines to a timestamped file under
`tests/fixtures/visual-matrix/results/` (gitignored). Each record has
`version = 'strdl/visual-matrix/1'`, `at`, `case_id`, `status`, optional
`widgets`, and optional `note`. The wizard prints a pass/fail/skip/note summary
and the log path when it ends.

Useful flags:

```sh
node scripts/visual-matrix.mjs --list                  # list case ids, no Neovim
node scripts/visual-matrix.mjs --only C001-pianoroll --run
node scripts/visual-matrix.mjs --no-launch --run       # record responses only
node scripts/visual-matrix.mjs --resume --run          # skip cases already passed
node scripts/visual-matrix.mjs --results /tmp/my.jsonl --run
node scripts/visual-matrix.mjs --ordered --generate    # 1240 exhaustive cases
```

`--only` matches a case id substring (for example `C001` or `E004`). To resume,
prefer `--resume` without a custom `--results` path so the latest local log is
used.

## 5. What to check, and known boundaries

A case passes only when **all** of these hold:

- one inline PNG per graphics call, placed below that call's source line;
- no image from a different case remains after `:q` and re-opening a case;
- `:StrdlEval` does not modify the composition buffer;
- audio evaluation is unchanged when the image backend is unavailable.

Known boundaries that are **not** failures:

- `visual.inline.image_backend = false`, Neovim older than 0.13, or an
  unsupported terminal gives one notice and zero visuals. No text fallback
  exists.
- Scope/spectrum show baselines on the opening refresh-only evaluation, before a
  set plays. Matrix patterns use
  `gain(0.02)` to keep playback quiet, so even live analyser traces are small;
  `make real-scope-waveform` owns the live-fidelity check.
- `_pianoroll` reads its source options, but `id` is a no-op (each widget uses
  its own captured pattern). `smear > 0` keeps a persistent canvas per widget
  key and accumulates traces across frames of one evaluation. `_punchcard`
  `cycles`/`playhead`, `_spectrum` `thickness`/`smear` and `_spiral` `steady`
  in a static snapshot are exact upstream/pinned-painter limitations (R-131,
  ADR-0073). The other painter options are forwarded where their upstream
  painters accept them.
- `_print` / `print()` send bounded `strdl_print` lines to `:StrdlLogs` rather
  than image frames (ADR-0074); `markcss` is excluded as CodeMirror-only CSS.
- Hydra is opt-in and outside this six-widget matrix.
  `:StrdlVisual hydra` renders its captured frames inline;
  `:StrdlVisual hydra background` places a window-sized frame behind text via
  ADR-0060. Neither opens a window or uses a text fallback.
- `:StrdlVisual on|off|toggle` gates whether inline frames render (off by
  default); the `:StrdlVisualStop` /`Summary`/`Snapshot` variants are retired
  no-ops and cannot display a visual. `strdl.export_png({ source = 'hydra' })`
  is the separate gated local PNG export.

Failure triage:

| Symptom | likely boundary |
| --- | --- |
| one widget missing, others fine | widget detection (`widgets.lua`) or hidden-page `GRAPHIC_METHODS` mismatch |
| two images on the same row | source-row anchoring from `StrdlEvalPre` / `source_map.lua` |
| image survives case change | inline cleanup on stop/disconnect/quit |
| `_punchcard` color equals `_pianoroll` color | post-painter transformation path (`E004-transform`) |
| all cases show a notice | image backend setup, not the matrix |
| frames arrive but are stale | latest-only eval coalescing / `visual_image` fast-event scheduling |
| analyser trace stays flat while audio plays | opening eval was refresh-only; run `:StrdlEval` to start a set; quiet matrix gains make live motion subtle; if the canonical `make real-scope-waveform` also reports flat frames, treat it as an environment/audio limitation |

## 6. Relationship to other checks

- Deterministic layer: `tests/visual/` (fake `visual_image` placement) and
  `tests/visualization/` (renderer-free geometry). Always run with `make test`.
- Real helper smoke: `make real-engine-inline` verifies real canvas PNG paths,
  including `_animate` and `_pitchwheel`, without a human. `_animate` is a
  plugin-only marker verified in `make real-animate-lifecycle`; R-91 was closed
  by operator decision on 2026-12-22.
- This procedure: human-visible correctness across the full widget-combination
  space, with one call per source line. Cases with several calls on one line are
  owned by [`MULTI_CALL_MANUAL.md`](MULTI_CALL_MANUAL.md) so this matrix stays
  small. A failure here should be reduced to a deterministic regression test in
  `tests/visual/` or `tests/helper/` before being fixed.

No script in this procedure installs dependencies, contacts a network service,
or sends telemetry. Only the explicitly invoked `make install-runtime` has
network side effects.
