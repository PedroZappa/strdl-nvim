# ADR-0055: Pin ShellCheck as an opt-in dev dependency

- **Status:** Accepted (2026-12-17)
- **Date:** 2026-12-17
- **Relates to:** [ADR-0023](0023-opt-in-tooling-bootstrap.md) (opt-in
  tooling), [ADR-0026](0026-privacy-and-security-boundaries.md) (no telemetry),
  [ADR-0054](0054-typed-js-tooling.md) (pinned npm dev-tool pattern),
  [`TEST_PLAN.md`](../TEST_PLAN.md), [`DEVELOPMENT.md`](../DEVELOPMENT.md)

## Context

`make shell-check` initially used whatever `shellcheck` was on `PATH`, which
made the CI step dependent on a preinstalled runner tool and left local users
with an implicit, unpinned prerequisite. The repo already pins its other dev
tools (`typescript`, `@types/node`) as `devDependencies` of `runtime-helper`,
installed from `package-lock.json` with
`npm ci --ignore-scripts --omit=optional`.
The engineering rules require explicit approval and auditable provenance for a
new dependency, and the required gate must stay local and deterministic.

### Evidence gathered (2026-12-17)

| Item | Version / source | Licence | Integrity |
| --- | --- | --- | --- |
| ShellCheck binary | `v0.12.0`, official `koalaman/shellcheck` GitHub release | GPL-3.0 | Pinned SHA-256 per release asset, verified before extraction |
| Installer | `runtime-helper/install-shellcheck.mjs`, Node built-ins plus `curl` and `tar` | Project AGPL-3.0-or-later | In-tree, no third-party code |
| Existing npm dev tools | `typescript@6.0.3`, `@types/node@22.20.1` | Apache-2.0 / MIT | npm lockfile integrity |

The npm `shellcheck@4.1.0` wrapper (MIT, last published 2025-08, provenance
attestation) was installed and exercised: its `download()` API can fetch a
pinned release URL. However `npm audit --omit=optional` then reported six
vulnerabilities in its dependency chain: one critical in `decompress` and five
moderate in `decompress-tar*`, `decompress-unzip` and `file-type`. A downloader
with a critical archive-handling vulnerability is not acceptable supply-chain
surface for a lint tool, so that dependency was removed again.

Other options were checked. `shellcheck-binaries@0.8.0` ships old binaries and
unpacks to roughly 152 MB. Platform-only packages such as
`@meru2802/shellcheck-linux-x64@0.10.0` have `os` /`cpu` constraints that
require
`optionalDependencies`, which the CI install deliberately omits.
`@kjanat/rshellcheck` is a Rust reimplementation whose findings are not
identical to upstream ShellCheck.

## Decision

- Add `runtime-helper/install-shellcheck.mjs`, which uses only Node built-ins
  plus `curl` and `tar`: it downloads one pinned `v0.12.0` release asset from a
  direct URL (not `latest`), verifies its published SHA-256, extracts only the
  `shellcheck` binary into the gitignored `runtime-helper/.tools/`, and checks
  that the binary reports version `0.12.0`. Windows has no pinned asset and
  fails loudly instead of fetching an unverified artefact.
- Add `make install-dev-deps` for the opt-in install: `npm ci --ignore-scripts
  --omit=optional` for the existing pinned npm dev tools, then the pinned
  ShellCheck download. `make shell-check` executes only the cached binary and
  fails with an actionable message when it is missing.
- Run `make install-dev-deps` and `make shell-check` in all four required CI
  jobs; remove the former Linux-only condition. Keep both targets outside
  `make check` and `make verify`, so the deterministic gate performs no install
  or download.
- Do not add an npm dependency for ShellCheck; the dev-dependency workflow
  installs it, but its provenance rests on the pinned official release and
  digest rather than on an npm wrapper.

## Rationale

Pinning the official asset URL and digest keeps the linter stable and makes the
provenance auditable without trusting `latest` or an npm wrapper's transitive
tree. Verifying the digest before extraction and the version afterwards makes a
wrong or tampered download fail immediately. Using the cached binary directly
means the lint step has no network access and no dependency on runner images.
The cost is that contributors need `curl`, `tar` and xz support, which are
already present on the supported Linux and macOS developer platforms.

## Consequences

- Contributors run `make install-dev-deps` once, then `make shell-check` works
  locally and in CI on Linux and macOS with the same pinned ShellCheck.
- The binary and download cache are gitignored; no third-party binary or code
  is vendored into the repository, and no vulnerable npm downloader is added.
- `make install-dev-deps` prunes optional runtime packages; contributors who
  need the vendored browser assets for interactive sessions follow it with
  `make install-runtime`.
- Upgrading ShellCheck requires changing `RELEASE`, `VERSION`, the pinned
  asset/digest map, the recorded evidence here and the CI versions step, then
  re-running the lint gate.
