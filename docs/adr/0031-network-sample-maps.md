# ADR-0031: Network sample maps for the Strudel REPL

- **Status:** Accepted
- **Date:** 2026-12-07
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md),
  [ADR-0030](0030-offline-synth-only-audio.md)

## Context

ADR-0030 made the offline REPL synth-only because the vendored hidden page had
no sample map. The regular Strudel web REPL registers seven published sample
maps from GitHub (`felixroos/dough-samples`, `ritchse/tidal-drum-machines`,
`tidalcycles/Dirt-Samples`, `tidalcycles/uzu-drumkit`, `todepond/samples`) and
fetches individual sample files on demand.

The plugin vendors two separate Strudel bundles. `@strudel/repl` 's prebake
registers sample maps only in its own module instance, while playback uses
`@strudel/web` 's instance, which has no sample map. Verified: passing the REPL
prebake to `initStrudel` still produced `sound bd not found`.

`@strudel/web` exports `samples(url)`, which fetches a map JSON and registers it
with the playback instance. Verified: registering the seven upstream maps this
way makes `s("bd sd")` load samples and render non-zero audio.

Bundling the samples is not viable without a licensing decision: the source
repos are roughly 355 MB combined and most declare no license (only
`uzu-drumkit` is Unlicense).

## Decision

- At hidden-engine startup, register the seven upstream sample-map URLs with
  `web.samples()`. Failures are logged as `sample_map_unavailable` and do not
  prevent startup; synth sounds remain available.
- Evaluate patterns through the `@strudel/web` instance so the registered maps
  are visible to playback. Keep the editor instance only as a fallback.
- Sample files are fetched on demand by the browser via public HTTP GETs. No
  composition text, frames, or telemetry are sent to any service.
- Do not vendor sample files or add a local sample library in this decision.
- Keep explicit per-session audio consent from `:StrdlEnableAudio`.

## Consequences

- Sample-based patterns such as `s("bd sd")` now work when the upstream hosts
  are reachable; synth sounds still work offline.
- The hidden runtime is no longer strictly offline. Required gating tests stay
  local and deterministic; only opt-in real-engine checks need network.
- ADR-0030's synth-only direction is superseded. No license redistribution
  occurs because the plugin does not bundle upstream sample files.

## Alternatives considered

- **Bundle all samples locally:** rejected due to ~355 MB size and missing
  license declarations in most upstream repos.
- **Use the `@strudel/repl` prebake:** rejected because it registers into a
  separate module instance and did not fix playback.
- **Keep synth-only offline:** rejected by the user, who authorized full sample
  support.
