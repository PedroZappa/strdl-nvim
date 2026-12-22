# Inline visual animation parity plan


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Status:** Historical implementation record, not a proposed next phase. The
R-39–R-44 and R-51–R-53 steps below were completed; their evidence is archived
in [`ROADMAP-2026-12-09.md`](../../archive/ROADMAP-2026-12-09.md), and none of
those
items is reopened. The native virtual-line renderer and virtual-text
presentation
were retired by [ADR-0041](../../adr/0041-image-only-inline-visuals.md); the
event,
clock, and detection work survives as the renderer-free core under
[ADR-0042](../../adr/0042-layered-visualization-engine.md). Current visuals and
priorities live in [`PLUGIN_SKELETON.md`](../../PLUGIN_SKELETON.md),
[`USER_MANUAL.md`](../../USER_MANUAL.md) §8, and
[`ROADMAP.md`](../../ROADMAP.md). The
original boundaries remain in
[ADR-0033](../../adr/0033-inline-visual-parity-contract.md) and
[ADR-0028](../../adr/0028-visual-performance-and-export-decisions.md).

## 1. Goal and definition of parity

Make Neovim inline widgets **animate with playback** for the six Strudel REPL
graphics methods, using native extmarks/virtual lines and no browser window,
pixel stream, or new dependency.

“Animated” means the widget state is derived from playback time and changes as
the scheduler advances: active/inactive events, a playhead or marker, scrolling
windows, and per-frame colours/labels where the data exists. It does **not**
mean canvas/WebGL pixel fidelity (ADR-0033 non-goal).

## 2. Evidence: what Strudel actually animates

The vendored REPL is `@strudel/repl@1.3.0` / `@strudel/draw@1.2.6`
(`runtime-helper/public/vendor/@strudel/repl/package.json`,
`.../draw/package.json`). Official docs track newer upstream, so code evidence
wins where defaults differ.

Two animation paths:

- `Pattern#draw` — `requestAnimationFrame`, keeps haps with `hasOnset()`, drops
  those outside `isInNearPast`, queries only the last ~0.1 cycles per frame,
  and fully redraws unless `smear` is set (`draw/dist/index.mjs:23-39`).
  Used by **pianoroll**, **scope**, **spectrum**.
- `Pattern#onPaint` — painters collected via `queryArc(0,0,{painters})`, so
  they see transformations applied *after* the widget call; the Drawer invokes
  them each frame with `drawTime = [-2, 2]`
  (`draw/dist/index.mjs:44-49, 73-115`; repl bundle `46794-46803`).
  Used by **punchcard**, **spiral**, **pitchwheel**.

Hap data consumed: `whole.begin`, `endClipped`, `duration`, `isActive(t)`,
`hasTag(id)`, and `value.color`, `note` /`n`/`freq`/`s`, `velocity`, `gain`,
`label` /`activeLabel` (`repl/dist/index-1NNF4L0p.js:923-950, 38296-38317`;
`draw/dist/index.mjs:320-333`).

### Animation inventory

| Method | What animates | Driver data | Native parity class |
| --- | --- | --- | --- |
| `_pianoroll` | Four-cycle horizontal scroll; note rows; active/inactive styling; playhead line (default `.5`); `vertical`, `flipTime`, `flipValues`, `labels`, `fold`, `smear`, colour | absolute `begin`/`endClipped`, `duration`, `note`, `color`, `velocity`/`gain`, `label`, current time, options | **A** — extmark grid, active highlight, playhead column, labels; quantized cells |
| `_punchcard` | Same scroll/playhead as pianoroll, but `onPaint` sees later transformations such as `.color()` after the call | same, plus transformation-aware colour | **A** — same grid, colour from post-transform event |
| `_spiral` | Radial arcs positioned by `begin − time`, rotated by `steady * time`, faded by distance, playhead marker at `inset` | `begin`/`endClipped`, `steady`, `inset`, `activeColor`/`inactiveColor`, `fade`, current time | **B** — quantized spiral on a character grid; rotation/fade approximated; freeze under `reduce_motion` |
| `_pitchwheel` | Active haps only; pitch class from `getFrequency` around `root`/`edo`; colour, alpha, `flake`/`polygon` modes | `freq` or `note`, `active`, `color`, `velocity`/`gain`, `edo`, `root` | **A** — highlighted pitch-class cells/ring; no rotation needed |
| `_scope` | Time-domain waveform from `getFloatTimeDomainData` each frame; optional zero-crossing `trigger`; colour from first visible hap | analyser samples, `align`, `scale`, `pos`, `trigger`, `smear` | **C** — needs downsampled numeric samples; otherwise documented boundary |
| `_spectrum` | Frequency waterfall: bars shift left by `speed` per frame, dB range `min…max`, sticky colour | analyser bins, `speed`, `min`/`max`, `color` | **C** — needs analyser bins + history; otherwise documented boundary |

Classes: **A** = faithful structure, quantised; **B** = coarse native
approximation; **C** = requires analyser data or pixels, not achievable from
the current event contract.

## 3. Current gaps (verified)

1. **Payload (partly addressed in R-40/R-51):** the six legacy event fields
   remain, and bounded optional `time`, `begin` /`end`, `color`, `active`,
   `gain`, `freq`, `s`, `activeLabel`, `source_range`, and `tags` are now
   emitted and preserved. Widget id/type and option descriptors are still
   derived from source code in R-41 rather than from the helper.
2. **Time base (fixed in R-51):** the helper still sends cycle-relative
   `onset ∈ [0,1)`, but payloads now add absolute `begin` /`end` and optional
   scheduler `time`; runtime active-event selection uses absolute time when
   present rather than comparing relative `onset` as absolute.
3. **Clock:** `inlineCycle` increments per poll, not scheduler time
   (`index.html:232-234`); helper default 12 fps versus Strudel's rAF (~60 Hz).
   Fast events alias or disappear.
4. **Validation:** `lua/strdl/visual/stream.lua:180-200` rebuilds events with
   only the six legacy keys, discarding additive fields.
5. **Views:** `spectrum` is absent from `DRAW_VIEWS` and `punchcard` from native
   views (`visuals.mjs:9-14`, `lua/strdl/visual/views.lua:3-5`).
6. **Analyser:** no time/frequency sample export; `captureFrame` only
   serialises a canvas to PNG. Scope/spectrum cannot animate today.
7. **Current inline renderer:** posts one static text widget per graphic call,
   anchored below its source line; no clock, no active state, no playhead
   (`lua/strdl/visual/inline.lua`).

## 4. Step-by-step implementation

Steps are ordered by dependency. IDs map to roadmap items; new IDs are
additions, not replacements.

### Step 0 — Establish the animation clock (R-51, implemented 2026-12-08)

- Fix the relative/absolute `onset` mismatch and expose scheduler time and
  absolute hap boundaries in one additive field set.
- Add a bounded animation tick driven by runtime events, scheduled through
  Neovim's event loop with `vim.in_fast_event()` guards, coalescing rapid
  batches and pausing when the visual is hidden.
- Respect `visual.accessible.reduce_motion`: freeze sweeps/rotation, keep only
  discrete state changes.
- **Exit:** fake clock advances a playhead deterministically; 100 rapid batches
  leave one latest frame; no blocking callbacks; `reduce_motion` freezes motion.

### Step 1 — Complete the additive event contract (R-40, implemented 2026-12-08)

- Helper/browser emit optional bounded fields: `begin`, `end`, `active`,
  `color`, `gain`, `freq` /`s`, `activeLabel`, `widget_id`, `widget_type`,
  `options`, `time` /`cycle_time`, `source_range`.
- Keep `strdl/1` version unchanged; older clients ignore unknown fields.
- Lua validation/state preserve additive fields and add `punchcard` /`spectrum`
  to the appropriate view allowlists.
- **Exit:** helper tests cover bounds and unknown-field tolerance; newer fake
  event drives the client while an older event remains valid.

### Step 2 — Parser-based widget descriptors (R-41, implemented 2026-12-08)

- Replace text-level detection with pinned ABI 15 node/range helpers: chained
  call names, option literals, multiple widgets per block, source ranges.
- Keep the current text detector as an LSP/parser-independent fallback.
- **Exit:** tests for chained calls, option objects, malformed input, multiple
  widgets; no new query files; buffer lines untouched.

### Step 3 — Pianoroll + punchcard animation (R-42, implemented 2026-12-08)

- Four-cycle scrolling window, active/inactive highlights, playhead column,
  labels, `vertical` /`flip*`/`fold`/`smear` approximations, colour mapping.
- Punchcard uses post-transformation colour; pianoroll uses call-site colour.
- **Exit:** deterministic playhead/colour/label tests; opt-in real hidden-engine
  check; latency baseline measured before any budget.

### Step 4 — Pitchwheel + spiral animation (R-52, implemented 2026-12-08)

- Pitchwheel: active-hap pitch-class cells with `edo` /`root`, colour, velocity.
- Spiral: quantised radial arcs, marker, `steady` rotation and fade; frozen
  under `reduce_motion`.
- **Exit:** active-set tests, marker tests, reduced-motion tests, bounded
  extmark counts.

### Step 5 — Source-range highlighting (R-42 / R-49, implemented 2026-12-08)

- Map `source_range` /`context.locations` through the shared `source_map` so
  the evaluated code line highlights the currently sounding expression.
- **Exit:** mapping available → decoration on correct range; unavailable → no
  guessed decoration; cleanup on stop/disconnect.

### Step 6 — Scope and spectrum decision

Implemented 2026-12-08 under R-43 / ADR-0034 / R-53.

- Record the feasibility ADR: native downsampled analyser arrays + text
  graphics versus image-backed inline widgets (explicitly deferred).
- If native arrays are accepted, add a bounded time/frequency sample feed and
  implement coarse ASCII/braille waveform and spectrum bars; otherwise record
  the parity boundary.
- **Exit:** ADR accepted; default path works with no analyser and no image
  backend; tests cover missing-analyser behavior.

### Step 7 — Release gate and documentation (R-44, completed 2026-12-08)

- State exactly which methods/animations are implemented, approximated, or
  out of scope; add the opt-in real inline check; keep CI deterministic.
- **Exit:** docs accurate, opt-in check passes, `NO_COLOR=1 make verify` green.

## 5. Ordering and dependencies

```
Step 0 (R-51 clock) ──> Step 1 (R-40 fields) ──> Step 2 (R-41 detection)
                              │
                              ├──> Step 3 (R-42 pianoroll/punchcard)
                              ├──> Step 4 (R-52 pitchwheel/spiral)
                              └──> Step 5 (R-42/R-49 source ranges)
Step 6 (R-43 decision → R-53) depends on Steps 0–1 and an ADR
Step 7 (R-44) depends on Steps 0–6
```

No existing R-39–R-44 item is reopened or reordered; the new items R-51–R-53
only fill the animation-clock and non-pianoroll gaps.

## 6. Testing and performance rules

- Unit tests with fakes mirror `docs/PLUGIN_SKELETON.md` contracts; every layer
  keeps a helper-absent path (`runtime.enable = false`, `provider = 'noop'`).
- Cover: buffer deletion/unload, window close, provider failure, runtime
  disconnection, playback stop, rapid successive updates, large buffers,
  nested mini-notation, missing analyser.
- Measure before optimising. Advisory budgets stay advisory under ADR-0028;
  no fps or budget change without evidence.
- Real hidden-engine checks are opt-in, local, network-free, and never a
  required gate.

## 7. Explicit non-goals

Canvas/WebGL pixel fidelity for inline widgets, image-backed inline mode
before R-43's ADR, visible browser windows, network access, new dependencies,
unbounded virtual-line height, and animation that ignores `reduce_motion`.
