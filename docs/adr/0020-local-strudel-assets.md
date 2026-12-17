# ADR-0020: Vendor pinned Strudel ESM assets for the hidden helper page

- **Status:** Accepted
- **Date:** 2026-11-29
- **Relates to:** [ADR-0008](0008-hidden-headless-engine.md),
  [ADR-0013](0013-versioned-helper-protocol.md)

## Context

The hidden headless engine must load Strudel from local assets with no public
website, network fetch, or telemetry. Loading an ESM module from a `file://`
page in Chromium fails CORS, so a "bundled" page cannot simply import relative
files when opened as a local file.

The optional packages were checked with `npm view` on 2026-11-29:

- `@strudel/web@1.3.0` — `AGPL-3.0-or-later`
- `@strudel/repl@1.3.0` — `AGPL-3.0-or-later`
- `@strudel/draw@1.2.6` — `AGPL-3.0-or-later`

Each installed package's `package.json` and `LICENSE` report the same license.
The project itself is AGPL-3.0, so including these builds with their original
license and package metadata preserves provenance.

## Decision

- Pin the three packages as exact `optionalDependencies` in
  `runtime-helper/package.json` and commit `runtime-helper/package-lock.json`.
- Copy each installed package's `dist/`, `package.json`, and `LICENSE` into
  `runtime-helper/public/vendor/@strudel/<package>/` via
  `runtime-helper/vendor-strudel.mjs`.
- Generate small ESM shims (`web.js`, `repl.js`, `draw.js`) that re-export the
  copied entry points, and map `@strudel/core` to the web bundle for the
  dependency paths used by the local page.
- Serve `runtime-helper/public/` from an ephemeral `127.0.0.1` HTTP server
  owned by the helper. Chromium loads only that local server; no network
  fallback is used.
- The helper handshake reads package versions from the vendored metadata and
  reports unresolved values explicitly rather than inventing them.

## Consequences

- The hidden page loads ESM locally without CORS failures or network requests.
- Vendored build output and three AGPL license files are stored in the repo.
  Version updates require `npm install`, `make vendor-strudel`, and a lockfile
  update.
- The helper owns one additional loopback listener; it binds only to
  `127.0.0.1` on an ephemeral port and closes with the browser.
- The local HTTP origin is not a public website and does not weaken the
  no-telemetry contract.

## Alternatives considered

- **Import from `file://` :** rejected because Chromium blocks cross-origin ESM
  imports from the null origin.
- **Fetch from a CDN at runtime:** rejected because it requires network access
  and defeats local, auditable behavior.
- **Bundle a custom Strudel build into the repo:** rejected as unnecessary; the
  published ESM builds already satisfy the local page and preserve upstream
  provenance.
- **Require users to install packages and serve their own page:** rejected as
  an avoidable setup burden for the default hidden runtime.
