# ADR-0021: Vendor pinned Hydra assets for the hidden helper page

- **Status:** Accepted
- **Date:** 2026-11-30
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0020](0020-local-strudel-assets.md)

## Context

WP9 requires Hydra visuals to work inside the hidden engine with no network
access. `@strudel/hydra@1.2.6` and its `hydra-synth@1.4.0` dependency are
already present as transitive optional dependencies in
`runtime-helper/package-lock.json`; their package metadata and `LICENSE` files
report AGPL-3.0-or-later and AGPL respectively. The project is AGPL-3.0, so
including the published builds with original metadata preserves provenance.
Upstream `initHydra()` defaults its `src` to `https://unpkg.com/hydra-synth`,
which would violate the local, no-network, no-telemetry contract. Licensing and
version approval were an explicit gate before adopting any assets.

## Decision

- Pin `@strudel/hydra@1.2.6` and `hydra-synth@1.4.0` as exact
  `optionalDependencies` in `runtime-helper/package.json` and in the lockfile.
- Copy each installed package's `dist/`, `package.json`, and `LICENSE` into
  `runtime-helper/public/vendor/` via `runtime-helper/vendor-strudel.mjs`, and
  add a local ESM shim for `@strudel/hydra`.
- Map `@strudel/hydra` to that shim in the hidden page's import map. Expose
  upstream `initHydra`, `clearHydra`, and `H` globals to evaluated patterns with
  `src` forced to a same-origin URL derived from `document.baseURI`. Tag the
  Hydra canvas with `data-strdl-source` / `data-strdl-view` so source-aware
  capture selects it.
- Verify the result with deterministic vendor/import-map specs and the opt-in
  `make real-engine-hydra` PNG capture check. Neither adds a CI gate or a
  protocol change.

## Consequences

- Hydra patterns work in the hidden page through the documented
  `await initHydra()` entrypoint without fetching from a CDN.
- Vendored AGPL assets and licenses are stored in the repo. Version updates
  require `npm install`, `make vendor-strudel`, and a lockfile update.
- Real capture still requires a local Chromium with working WebGL. Failure is
  explicit; the native textual fallback remains available with all image
  backends disabled.
- Approval is recorded here; accepted ADR-0020 is left unchanged as a
  historical record.

## Alternatives considered

- **Fetch `hydra-synth` from unpkg at runtime:** rejected because it requires
  network access and defeats local, auditable behavior.
- **Leave Hydra gated indefinitely:** rejected once licensing and versions were
  approved and real capture was shown to work locally.
- **Build a custom Hydra bundle:** rejected as unnecessary; the published builds
  already satisfy the page and preserve upstream provenance.
