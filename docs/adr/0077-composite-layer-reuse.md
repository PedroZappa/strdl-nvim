# ADR-0077: Full-window composite layer reuse

- **Status:** Accepted (amends ADR-0068)
- **Date:** 2026-12-24
- **Relates to:** [ADR-0068](0068-full-window-background-presentation.md),
  [ROADMAP R-136](../ROADMAP.md)

## Context

ADR-0068 composites multiple underscoreless full-window painters onto one
`960×540` `composite:background` frame. Each painter needs its own transparent
layer because some pinned painters clear their canvas. The original
implementation allocated a fresh `960×540` canvas per painter per frame,
costing ~1.7–1.9 ms median per extra painter (3-painter p99 15.3 ms on the
R-81 audit host). On this host, a controlled 3-painter baseline
(`note("c4 e4").pianoroll().spiral().punchcard()`, 60 frames) measured median
3.10–3.20 ms and p95 3.40–3.60 ms.

## Decision

- Cache one offscreen `960×540` layer canvas per full-window painter in a
  bounded `compositeLayers` map keyed by method name (at most the pinned
  full-window method set). Before each frame's paint, clear that layer with
  `clearRect` so no stale pixels bleed across frames, then composite it onto
  the target canvas. Clear the map on each evaluation alongside
  `smearCanvases` and `waterfallBaselines`.
- Expose bounded advisory paint samples through
  `strudelMirror.compositeMetrics()` (`count`, `median_ms`, `p95_ms`, `max_ms`,
  capped at 256 samples) for a controlled opt-in benchmark
  (`make real-composite-perf`). No protocol method or config key is added.

## Consequences

- Measured after-change 3-painter benchmark (3 runs, 60 frames each): median
  1.70–1.80 ms, p95 2.00–2.20 ms — roughly 40–45% lower than baseline, with
  no frame-budget regression (`make perf-advisory`, `make real-engine-perf`).
- Compositing semantics are unchanged: each painter still draws into an
  isolated transparent layer; only canvas allocation is amortized.
- Bounded cache size prevents unbounded memory growth across long sessions.

## Alternatives considered

- **Composite painters directly onto one canvas:** rejected; several pinned
  painters call `clearRect`, which would erase earlier painters.
- **Reuse one shared layer serially and copy into an accumulator:** rejected;
  requires an extra `drawImage` per painter and adds complexity without
  reducing allocations further.
