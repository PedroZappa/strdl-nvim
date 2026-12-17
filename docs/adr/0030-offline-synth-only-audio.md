# ADR-0030: Offline synth-only audio

- **Status:** Accepted
- **Date:** 2026-12-07
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0020](0020-local-strudel-assets.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md)
- **Superseded by:** [ADR-0031](0031-network-sample-maps.md) (full sample
  support via network sample maps)

## Context

The hidden helper must stay local and offline. Its vendored Strudel assets
(`@strudel/web@1.3.0`, `@strudel/repl@1.3.0`) have no bundled sample map and no
sample files. Sample-based patterns such as `s("bd")` therefore evaluate without
an error but produce silence (`sound bd not found` inside the hidden page).

Synth oscillator sounds need no sample assets. Verified locally: `s("sine")`,
`note("c4 e4 g4").s("sine")`, and `note("c4 e4 g4").s("saw")` all render WAV
with
non-zero samples. The browser `AudioContext` is running and audio consent is
granted by `:StrdlEnableAudio`; those parts of the runtime are healthy.

## Decision

- Treat Neovim as an offline **synth-only** Strudel REPL. Supported audio
  vocabulary is `s("sine")`, `s("saw")`, and `note(...).s(...)`, with standard
  controls and effects that do not require samples.
- Do not bundle a sample library and do not fetch samples from the network.
  Sample-based sounds are deferred until a separately approved, licensed local
  sample set exists.
- Keep per-session explicit audio consent. Remove Playwright's `--mute-audio`
  default so a granted session can reach the audio device.
- Report Strudel evaluation failures to the client instead of silently
  returning success.

## Consequences

- Users must write synth patterns for audible output; sample patterns may
  evaluate but stay silent. This is documented in `docs/USER_MANUAL.md`.
- No new dependency, sample download, network request, or telemetry is added.
  No sample licensing review is required for this decision.
- A licensed local sample bundle would need a new ADR before implementation.

## Alternatives considered

- **Bundle a sample library:** rejected for now due to size and licensing
  review; deferred rather than silently reused.
- **Fetch samples from a remote source:** rejected because it violates the
  offline, no-telemetry contract.
- **Silently accept sample patterns:** rejected; error reporting was fixed so
  users can distinguish an evaluation failure from silence.
