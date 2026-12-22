# ADR-0066: Refresh the Strudel runtime package pins

- **Status:** Accepted (2026-12-22). Reopens
  [ADR-0063](0063-defer-strudel-1-4-0-pin-refresh.md) after explicit operator
  approval of the install, vendoring, PoC and validation below.
- **Date:** 2026-12-22
- **Relates to:** [ADR-0020](0020-local-strudel-assets.md),
  [ADR-0021](0021-hydra-local-assets.md),
  [ADR-0023](0023-opt-in-tooling-bootstrap.md),
  [ADR-0025](0025-license-and-provenance-audit.md),
  [ADR-0063](0063-defer-strudel-1-4-0-pin-refresh.md),
  [ADR-0065](0065-upgrade-lsp-pin-to-1.6.0.md),
  [`../STRUDEL_1_4_0_PIN_STUDY.md`](../archive/plans/STRUDEL_1_4_0_PIN_STUDY.md).

## Context

`strudel-lsp-server@1.6.0` (ADR-0065) derives its language facts from core,
mini, transpiler, pattern, tonal, xen and draw `1.3.0` plus audio/web packages
`1.4.0`, while the hidden runtime still pins `@strudel/web@1.3.0` and
`@strudel/draw@1.2.6` / `@strudel/hydra@1.2.6`. That skew has concrete editor
consequences:

- The vendored `@strudel/web@1.3.0` bundle carries two Pattern classes. The
  transpiler's `.p(label)` call fails on the globally exposed Pattern class, so
  `$:` / `$name:` buffers needed an import-order workaround in
  `runtime-helper/public/index.html` rather than a clean upstream runtime.
- LSP 1.6.0 knows `_print` (from `@strudel/codemirror@1.4.0`) while the pinned
  `@strudel/repl@1.3.0` does not register it.
- Offline reference prose (Strudel 1.2.5) and LSP 1.6.0 facts (1.3.0/1.4.0)
  already disagree; keeping the runtime on the older line widens the gap.

Registry metadata checked on 2026-12-22 confirms the exact published target
set, all `AGPL-3.0-or-later`, with integrity hashes:

| Package | Current pin | Proposed exact pin | `dist.integrity` |
| --- | --- | --- | --- |
| `@strudel/web` | `1.3.0` | `1.4.0` | `sha512-M4beBfJibOzBs8boXICAJ5JUH91M6GT08tweCRVCi528c48oyYnUVTEBz4f/3wsKnBKaUA30OHBWnk5KXSK/0A==` |
| `@strudel/repl` | `1.3.0` | `1.4.0` | `sha512-7JlJHEf9wnFE/fJg10gAlvhsSrMkqaXz349EKx25Nz6Np8LjSBrUlmrj1FWpiFohgZErdQ81YDHRW+wNrHk2Mg==` |
| `@strudel/draw` | `1.2.6` | `1.3.0` | `sha512-SVss0aQXRgNzn1T1cGaaNVmyoaO4gtjjrKHCz4RccFLw1tP4wtskGdqaVKZxqCoNmCIn/bPAqTxxa5r97tU7ng==` |
| `@strudel/hydra` | `1.2.6` | `1.3.0` | `sha512-STKU05mvAppH+esVHCSrPp7/AMD4cdvrPNbccV98ROb8nziNAkGeoG2PUjok7zCGdH7sYIcTfOyxTK9S1Q2kbA==` |

`@strudel/web@1.4.0` and `@strudel/repl@1.4.0` depend on `@strudel/edo@0.2.0`,
core/mini/tonal/transpiler `1.3.0`, draw/hydra `1.3.0` (via repl), and
audio/midi/codemirror/soundfonts `1.4.0`; all checked dependencies are
`AGPL-3.0-or-later`. `@strudel/reference@1.2.2` remains the latest published
version. `@strudel/csound@1.4.0` pulls `@csound/browser@6.18.7` (`LGPL-2.1`),
but `@strudel/csound` is **not** in the dependency graph of the four proposed
packages, so that license does not enter this refresh.

## Decision (requested)

Reopen ADR-0063 and advance the four optional helper pins in
`runtime-helper/package.json` and `runtime-helper/package-lock.json` to the
exact versions above. Keep `hydra-synth@1.4.0` as an independent exact pin:
it satisfies `@strudel/hydra@1.3.0` 's `^1.3.29` range and retains the
documented
provenance from ADR-0021. Keep `@strudel/reference@1.2.2` and the LSP `1.6.0`
pin unchanged. `config_version = 1` and protocol `strdl/1` are unchanged.
`setup()` and the required deterministic gate still never install or fetch
anything; provisioning remains opt-in via `:StrdlInstallRuntime` /
`make helper-refresh`.

## Alternatives

- **Keep the current pins** — rejected: leaves the duplicate-Pattern-class
  workaround and runtime/LSP version skew in place.
- **Refresh only draw/hydra or only web/repl** — rejected: the 1.4.0 dependency
  graph couples all four packages; partial refresh increases skew.
- **Refresh all four with an opt-in PoC and full revalidation** — recommended.

## Consequences and exit criteria

1. Operator explicitly approves the npm install and lockfile/vendor refresh.
2. `make helper-refresh` installs the exact locked versions and
   `make vendor-strudel` rewrites `runtime-helper/public/vendor/` while
   preserving every AGPL license file; `hello.strudel_packages` reports the new
   versions in the handshake.
3. An opt-in PoC outside the required gate evaluates `$:` / `$name:` labels,
   mini-notation shorthands, `_pianoroll` / `_punchcard` / `_scope` /
   `_spectrum` / `_spiral` / `_pitchwheel`, `_print`, and Hydra `initHydra`
   in real hidden Chromium with no visible window or telemetry.
4. Full validation passes: `NO_COLOR=1 make verify`, opt-in
   `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`,
   `make real-engine-smoke`, `make real-engine-controls`,
   `make real-engine-hydra`, `make real-engine-inline`,
   `make visual-engine-baseline`, `node scripts/label-eval-manual.mjs --list`,
   and `git diff --check`.
5. Pins, handshake version expectations, `docs/RELEASE.md`,
   `docs/USER_MANUAL.md`, `CHANGELOG.md`, `docs/TEST_PLAN.md` and this ADR's
   status are updated with recorded commands and results.

If any exit criterion fails, revert the pin change and retain the documented
workaround rather than shipping a partially verified runtime.

## Implementation notes and verification (2026-12-22)

`make helper-refresh` installed the exact locked 1.4.0/1.3.0 set and re-vendored
local assets. The 1.3.0 draw/hydra packages need additional direct browser
imports, so `vendor-strudel.mjs` now also vendors transitive
`@strudel/core@1.3.0`, `@strudel/pattern@1.3.0` and `fraction.js@5.3.4` (MIT),
with the import map pointing `@strudel/core`, `@strudel/pattern` and
`fraction.js` at those local bundles. A `.gitattributes` rule exempts vendored
third-party files from the trailing-whitespace gate without weakening checks on
first-party code.

Two runtime bridges were needed for the 1.4.0 bundle split:
- `globalThis.initHydra` is exposed through a non-writable getter so
  `evalScope` cannot overwrite the tagged local-bundle wrapper.
- `@strudel/repl@1.4.0` registers `_pianoroll` etc. on a different Pattern
  class than `web.initStrudel()` exposes. The hidden page captures the upstream
  `_` -prefixed methods from the REPL's Pattern prototype and bridges them onto
  the active Pattern prototype, so both inline widgets and `.p(label)` work.

Validation commands and results:

- `NO_COLOR=1 make verify`: 992 passed, 0 failed (63/63 specs), doc coverage,
  strict JS types, Markdown width, whitespace and structured health clean.
- `STRDL_REAL_LSP=1 sh tests/integration/real_lsp.sh`: PASS against `1.6.0`.
- `make real-engine-smoke`: PASS; handshake reports `@strudel/web@1.4.0`,
  `@strudel/repl@1.4.0`, `@strudel/draw@1.3.0`.
- `make real-engine-controls`: PASS (`eval_errors=0`, no telemetry).
- `make real-engine-inline`: PASS (24 inline images, non-blank frames).
- `make real-engine-hydra`: PASS (visible local Hydra WebGL pixels).
- `make visual-engine-baseline`: PASS (24 frames, median frame generation
  117.00 ms, PNG encoding 0.20 ms, transport 0.11 ms, Neovim update 0.03 ms).
- `node /tmp/opencode/real_labels_check.mjs`: shipped
  `snippets/09-layered-dub-tune.strdl` and `$: s("bd*4")` both evaluated with
  `$:` labels preserved and `protoP: "function"` (`ok: true`,
  `eval_error: null`).
- `git diff --check`: clean.
