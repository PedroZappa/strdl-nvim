# ADR-0072: Opt-in upstream init hooks parity

- **Status:** Accepted
- **Date:** 2026-12-24
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0012](0012-explicit-autoplay-consent.md),
  [ADR-0026](0026-privacy-and-security-boundaries.md),
  [ADR-0031](0031-network-sample-maps.md),
  [ADR-0071](0071-chromium-launch-policy.md),
  [ROADMAP R-130](../ROADMAP.md)

## Context

`@strudel/web@1.4.0` / `@strudel/repl@1.4.0` expose several `initStrudel`
prebake hooks our hidden page did not use:

- `initHydra({ feedStrudel: true })` feeds Strudel's draw canvas into Hydra
  locally (no external network).
- `registerSoundfonts()` registers GM soundfont names, but upstream
  `loadFont()` fetches soundfont JS from
  `https://felixroos.github.io/webaudiofontdata/sound`. `gm.mjs` references
  892 distinct files (~861 KB each, ~700 MB total), and the upstream asset
  repository's MIT `LICENSE` coexists with separate third-party SF2 licenses
  for GeneralUserGS and FluidR3. Vendoring the full set is infeasible and
  creates unresolved provenance obligations.
- `web.getAudioDevices()` calls `navigator.mediaDevices.getUserMedia({ audio:
  true })` before `enumerateDevices()`, requesting microphone permission.
- `setLogger` / direct `evalScope` duplication adds little over the existing
  `strudel.log` bridge and `web.initStrudel()` prebake.

## Decision

- **`runtime.engine.feed_strudel = false` (opt-in):** when true, the local page
  URL carries `?feed_strudel=1` and `initHydra()` receives
  `feedStrudel: true` (2026-12-23).
- **`runtime.engine.soundfonts = { enable = false, dir = false }` (opt-in):**
  when enabled with a local directory, the helper serves that directory
  same-origin under `/soundfonts/` on the bundled loopback page with
  `realpath`-based path confinement, `.js`-only and 4 MiB pre-read size bounds,
  passing `?soundfont_url=` (validated against the page origin) to the hidden
  page. The page calls `replModule.setSoundfontUrl(url)` and
  `registerSoundfonts()`; no CDN fetch or cross-origin CORS exposure occurs.
  Upstream evaluates served `.js` files in the hidden page, so this directory
  is a **code-trust** boundary, not passive asset data. Users supply their own
  legally obtained soundfont JS files and remain responsible for their
  licenses; this repository vendors no soundfont assets.
- **Explicit capture consent:** `:StrdlEnableAudioCapture` /
  `strdl.grant_audio_capture()` grant per-session hidden-page
  `getUserMedia` permission; `audio.devices` / `strdl.audio_devices()`
  refuse with `audio_capture_consent_required` until then and return at most
  32 sanitized `{ label, id }` output devices. Playback consent
  (`audio_capture` vs `consent`) stays separate; neither is persisted.
  Upstream's `web.initAudio({ audioDeviceName })` path calls
  `navigator.mediaDevices.getUserMedia({ audio: true })` to enumerate output
  devices, so `audio_device_name` is withheld from `configureAudio` and the
  hidden page until capture consent is granted, and removed if it is revoked.
  Consequently the sidebar output-device picker cannot request microphone
  permission implicitly on playback consent alone.
- **No direct `setLogger` / `evalScope` bridge:** the hidden page already
  collects `strudel.log` events and `web.initStrudel()` owns the prebake.

## Consequences

- Full upstream GM soundfont parity is available without repo bloat or
  adopting mixed third-party licenses, at the cost of requiring the operator to
  supply the asset directory.
- Microphone capture is never implicit; the OS-based sidebar device picker
  remains available with no capture permission, and applying a named output
  device requires explicit capture consent.
- Loopback-only serving and realpath confinement preserve the ADR-0026 /
  ADR-0071 network and filesystem boundaries.

## Alternatives considered

- **Vendor the full `webaudiofontdata/sound` directory:** rejected (~700 MB,
  mixed third-party SF2 license provenance).
- **Vendor a curated MIT-only subset:** rejected for partial parity and custom
  name mapping; operators can supply a curated directory under this ADR.
- **Implicit `getUserMedia` on connect:** rejected; violates ADR-0012 consent.
