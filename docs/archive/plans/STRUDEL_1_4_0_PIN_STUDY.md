# Strudel 1.4.0 pin study (R-113)


> **Historical record — do not use for current pins or active ownership.**
> Current state lives in `SPEC.md`, `RELEASE.md` and `ROADMAP.md`.

**Status:** research complete 2026-12-21. This document owns the evidence and
the decision; it does not authorize an install, vendor refresh, pin change or
proof of concept. A future refresh needs a separate approved ADR.

## 1. Method and sources

Read-only evidence was gathered from the local manifests and from the npm
registry metadata endpoints below on 2026-12-21. No package was installed, no
vendored file was rewritten, and `setup()` / required gates were not changed.
The registry endpoints are the authoritative source for published version,
license and dependency metadata. Where upstream behavioral detail could not be
confirmed from primary sources, it is marked **unverified**.

- Current local pins: `runtime-helper/package.json`,
  `runtime-helper/package-lock.json`, `docs/RELEASE.md`.
- Registry metadata (fetched 2026-12-21):
  <https://registry.npmjs.org/@strudel%2fweb/1.3.0>,
  <https://registry.npmjs.org/@strudel%2fweb/1.4.0>,
  <https://registry.npmjs.org/@strudel%2frepl/1.3.0>,
  <https://registry.npmjs.org/@strudel%2frepl/1.4.0>,
  <https://registry.npmjs.org/@strudel%2fdraw/1.3.0>,
  <https://registry.npmjs.org/@strudel%2fhydra/1.3.0>.
- New-package metadata: `@strudel/edo@0.2.0`, `@strudel/xen@1.3.0`,
  `@strudel/csound@1.4.0`, `@strudel/sampler@0.3.0`,
  `@strudel/gamepad@1.3.0`, `@strudel/motion@1.3.0` (same registry URL shape).
- Codeberg release tags were seen via web search with date 2026-12-04 for the
  1.4.0 package set. Direct raw changelog fetches failed, so release-note
  behavior is **unverified**.

## 2. Current pins and published versions

| Package | Plugin pin | Published version checked | License at that version |
| --- | --- | --- | --- |
| `@strudel/web` | 1.3.0 | 1.4.0 | AGPL-3.0-or-later |
| `@strudel/repl` | 1.3.0 | 1.4.0 | AGPL-3.0-or-later |
| `@strudel/draw` | 1.2.6 | 1.3.0 | AGPL-3.0-or-later |
| `@strudel/hydra` | 1.2.6 | 1.3.0 | AGPL-3.0-or-later |
| `hydra-synth` | 1.4.0 | (not refreshed) | manifest "AGPL"; bundled LICENSE AGPL-3.0, recorded in ADR-0021 |
| `@strudel/reference` | 1.2.2 | (not refreshed) | AGPL-3.0-or-later, recorded in ADR-0039 |
| `strudel-lsp-server` | 1.5.0 | (not refreshed) | see ADR-0049 |
| `tree-sitter-strudel` | 2.1.1 | (not refreshed) | ABI 15, see ADR-0029 |

The LSP and parser pins are independent of the Strudel runtime helper and are
not proposed for change.

## 3. Verified dependency delta

These are registry metadata facts, not behavioral claims:

- `@strudel/web@1.3.0` depends on core/mini/tonal/transpiler 1.2.6 and
  webaudio 1.3.0. `@strudel/web@1.4.0` moves those families to 1.3.0 /
  1.4.0 and adds `@strudel/edo@0.2.0`.
- `@strudel/repl@1.3.0` depends on core/draw/hydra/mini/tonal/transpiler 1.2.6,
  midi/webaudio/codemirror/soundfonts 1.3.0. `@strudel/repl@1.4.0` moves to
  core/mini/tonal/transpiler 1.3.0, draw/hydra 1.3.0,
  midi/webaudio/codemirror/soundfonts 1.4.0, and adds `@strudel/edo@0.2.0`
  and `@strudel/websocket@1.1.0`.
- `@strudel/draw@1.3.0` depends on core 1.3.0; the pinned 1.2.6 line tracked
  core 1.2.6.
- `@strudel/hydra@1.3.0` depends on `hydra-synth@^1.3.29`, core 1.3.0 and
  draw 1.3.0. The plugin pins `hydra-synth@1.4.0` separately, so a refresh
  would need an explicit decision on whether to keep that pin or align it.
- The new packages checked are AGPL-3.0-or-later, matching the project license;
  `@strudel/csound@1.4.0` additionally pulls `@csound/browser@6.18.7`, whose
  license was not checked here (**unverified**).

Behavioral differences in the 1.4.0 packages (new functions, changed REPL
globals, visual-painter changes, audio-DSP changes) are **unverified**: no
primary 1.4.0 release notes were retrievable, and no package was downloaded or
executed. The dependency graph change alone is not evidence of editor-visible
behavior.

## 4. Impact matrix

| Area | Impact of a future refresh | Evidence / constraint |
| --- | --- | --- |
| Helper pins | Four optional dependency lines plus the lockfile would change; `hydra-synth` needs a separate choice | `runtime-helper/package.json`, lockfile |
| Vendored assets | `vendor-strudel.mjs` rewrites web/repl/draw/hydra bundles and Hydra assets; license files must be preserved | ADR-0021, ADR-0025 |
| Handshake | `hello.strudel_packages` is read from vendored package.json files, so reported versions would change; no protocol version change is needed | `runtime-helper/index.mjs` `resolveStrudelPackages` |
| Consent gating | `AUDIO_KNOB_MIN_WEB_VERSION = '1.3.0'` remains satisfied; behavior must still be verified against the newer bundle | `runtime-helper/index.mjs` |
| Hidden page | Import map and widget/analyser hooks could change if bundles differ; real-engine checks could fail | `runtime-helper/public/index.html` |
| Tests | Deterministic specs assert current pins; real checks would need re-run and possible fixture updates | `tests/unit/*`, `tests/helper/*`, `docs/TEST_PLAN.md` |
| Docs | `RELEASE.md`, `README.md`, ADR-0029/0049 pin tables and this study would need updates | repository docs |
| Offline reference | Docs dataset is Strudel 1.2.5 while runtime is 1.3.0 already; a further skew needs explicit wording | ADR-0039, ADR-0049 |
| Editor/LSP | Tree-sitter parser and LSP server are independent pins; no change proposed | ADR-0029, ADR-0049 |
| New packages | `edo`, `websocket`, `xen`, `csound`, `sampler`, `gamepad`, `motion` exist; none is currently imported by the plugin | registry metadata |

## 5. Decision

Do **not** refresh the Strudel pins to the 1.4.0 set in this change. The
license posture is compatible for the packages checked, but the behavioral
delta is not verified from primary sources, the dependency graph changes are
broad, and a refresh would require re-vendoring plus a full real-engine and
required-gate revalidation. Reopen only with an operator-approved ADR that
names exact versions (including `hydra-synth`) and an opt-in proof of concept;
no network access or install may occur from `setup()` or the required gate.

This study itself changed no pin, no vendored asset, no lockfile and no
protocol version. It is the only artifact of R-113.
