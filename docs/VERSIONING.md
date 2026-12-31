# Versioning and branch plan — `strdl.nvim`

**Owner:** this document owns the semver policy, the `dev` / `main` branch flow,
and the planned releases that group the open roadmap items. It is a living
plan: planned versions and item assignments change only by an explicit decision
recorded here.

**Status:** Accepted 2026-12-17 by operator decision on the two questions that
shape it: grouped coherent releases rather than one tag per item, and `dev` as
the integration branch with `main` release-only. This document is the owner of
those decisions; no separate ADR is opened for the branch flow. Current release
status is owned by [RELEASE.md](RELEASE.md).

## Sources of truth

Ownership is defined once in [AGENTS.md](../AGENTS.md#2-sources-of-truth);
API stability tiers are in [ADR-0024](adr/0024-v1-api-stability.md), and this
document owns the semver policy and `dev` / `main` branch flow.

## Semver policy

Versions are `vX.Y.Z` and follow the surface tiers in ADR-0024:

- **Patch** (`Z`): a bug fix, parity correction, or documentation/evidence
  change with no stable-surface change. Example: R-106.
- **Minor** (`Y`): an additive feature — a new command, sidebar section, or
  opt-in source — or a newly documented workflow. Additive config keys remain
  under `config_version = 1`. Experimental/internal surfaces may change in a
  minor with a changelog note (ADR-0024).
- **Major** (`X`): any change or removal on the stable surface, or a
  `config_version` / `strdl/1` protocol bump. Requires an ADR and a reload-safe
  migration (ADR-0024). No major release is currently planned.

For every planned `v1.x` release, `config_version = 1`, the `strdl/1` helper
envelope, the exact three `strudelLsp` settings keys, evaluation defaults, and
consent states stay unchanged. Deprecated keys or commands, if any, are kept
for at least one minor with a non-modal warning, then may be removed in the
next major (ADR-0024).

A version is never cut to meet a date. An item that lacks its recorded exit
evidence slips to a later release; it is never tagged partially or with a
weakened gate. No check, lint, type check, or known failure is suppressed to
ship a version.

## Branch flow

`dev` is the integration branch. All feature and fix work lands there through
short-lived branches based on `dev`. `dev` always passes `NO_COLOR=1 make
verify`; it is never tagged and is never pushed to `main` except at a release.
`main` is release-only: its HEAD always equals the latest published tag.

**Current-state note (2026-12-31):** `main` carries the unreleased candidate
17 commits past the local `v1.9.0` tag at `a9b8b96`; `dev` is 21 commits
behind `main` with no commits unique to `dev`, so it is already contained in
`main`. By operator decision on 2026-12-31, the `v1.9.0` tag stays
unpublished and all post-`v1.8.0` work is grouped into one `v1.10.0` minor
release cut from `main`. `main` returns to matching the latest published tag
when that release is cut.

To cut a release:

1. Every item assigned to that release is `Done` in
   [ROADMAP.md](ROADMAP.md) with validation commands and results recorded in
   [TEST_PLAN.md](TEST_PLAN.md), including any required operator verdict.
2. `NO_COLOR=1 make verify` is green on the candidate `dev` commit and the
   required CI matrix is green at that commit (RELEASE.md owns the matrix).
3. Move the relevant [CHANGELOG.md](../CHANGELOG.md) `Unreleased` entries under
   a new `## [X.Y.Z] - YYYY-MM-DD` heading. Update the status, release artifact
   checklist, and compatibility matrix in RELEASE.md when pins or support
   floors change.
4. Merge `dev` into `main`, then create an annotated tag
   `git tag -a vX.Y.Z -m 'vX.Y.Z'` at the merge commit on `main`. Push `main`
   and the tag, then publish the GitHub release.
5. Every Git-mutating step — the merge, tag, pushes, and release publication —
   needs explicit per-command operator approval. The agent prepares the
   artifacts and records evidence; the operator executes those commands. Tags
   point at `main` commits only, never at `dev` or a feature branch.

`v0.1.0` and `v1.0.0` are annotated tags; `v0.2.0` is lightweight. New tags
standardize on annotated tags so a tag records who cut it and when.

A hotfix branches from the released `main` commit, is merged back to `main`
with a patch tag, and is then merged or cherry-picked into `dev` so the
integration branch never falls behind the release. A hotfix uses the same
gate as any other release.

## Planned releases

Assignments below are a plan, not permission to implement. An item keeps its
roadmap status until its exit criteria are met; an operator-gated item slips to
a later version if its walk or decision is not recorded in time.

| Planned version | Class | Theme | Roadmap items | Gate / note |
| --- | --- | --- | --- | --- |
| `v1.0.1` | patch | helper diagnostics | post-1.0.0 fix | Published 2026-12-17; CI green in run 50051505024 |
| `v1.1.0` | minor | helper installer | R-107 | Published 2026-12-17; CI green in run 50118389859 |
| `v1.1.1` | patch | hidden-runtime browser discovery | post-v1.1.0 fix | Published 2026-12-18; see `RELEASE.md` |
| `v1.2.0` | minor | editor commands | R-102, R-103 | Published 2026-12-18; CI green in run 50284832683 at tag commit `993436f` |
| `v1.3.0` | minor | editor and visual stability | R-94, R-79, R-111, R-114 | Published 2026-12-19; CI green in run 50488243302 at tag commit `d5a97c2` |
| `v1.4.0` | minor | I/O and control surfaces | R-96 | Published 2026-12-21 at `870eb85`: documented send path and operator I008 pass recorded 2026-12-20; R-97, R-100 and R-101 closed 2026-12-19 as documented limitations; R-106 and R-99 already Done |
| `v1.5.0` | minor | visual sources, offline discovery and MCP lookup | R-108, R-95, R-109, R-110, R-112, R-113, R-115 | R-108 PoC/baseline recorded, R-95 inline/background operator verdicts, R-109/110/112 additive APIs and specs, R-113 pin study deferred by ADR-0063, R-115 opt-in read-only MCP client accepted by ADR-0064. ADR-0060/0061/0062 accepted. Tagged and pushed 2026-12-21 at `751ce54`; GitHub release publication not recorded here |
| `v1.5.1` | patch | LSP compatibility pin refresh | post-v1.5.0 pin change | Published 2026-12-21: `strudel-lsp-server@1.6.0` pin, ADR-0065; no stable-surface, config-version or protocol change |
| `v1.6.0` | minor | syntax fixes, colorscheme UI, catalog menus and pin refresh | post-v1.5.1 work | Published 2026-12-22 at `bdbfc2b`: ADR-0066 runtime 1.4.0/1.3.0 pins, ADR-0067 LSP 1.7.0/parser 2.2.1, theme-linked highlights, `make wizard` / `make real-check`; required CI 51065263788 green |
| `v1.7.0` | minor | completion-on-typing, curated diagnostics, offline sample maps, local preview, sidebar auto-open, one-step bootstrap, full-window draw backgrounds and security hardening | R-116–R-125, R-127–R-129, R-133, ADR-0068, ADR-0069 | Published 2026-12-23 at `5ea3d45`: 1063/1063 local gate, opt-in real checks PASS, operator `make full-window-wizard` 18/18; required CI 51343236625 green (macOS cancellations resolved by reruns, advisory skipped) |
| `v1.8.0` | minor | upstream REPL parity, widget fidelity, slider refinements and security policy | R-126, R-130–R-132, R-134–R-136 Done | All `v1.8.0` roadmap items closed 2026-12-24 via ADR-0071–0077 (plus ADR-0070, 0078–0080); ADR-0081 raises the LSP pin to `1.8.0`; published 2026-12-26 at `0844381`: 1164/1164 local gate, required CI 51935801830, chord-audio 11/11 and extmarks 30/30 operator walks, pre-release audit and silent-error remediation, and LSP `1.8.0` pin (ADR-0081) |
| `v1.9.0` | minor | muted runtime, live context and pinned-backend refresh | R-139 (operator gate), ADR-0082–0086; R-137/R-138/R-140/R-141/R-144/R-145 closed | Superseded 2026-12-31 by `v1.10.0`; local tag at `a9b8b96` is unpublished |
| `v1.10.0` | minor | `v1.9.0` grouping plus global mixer, live slider defaults, scaffold studio mixer and effect refinements | R-147, R-148, ADR-0088–0100; `:StrdlNew`, `:StrdlMixer`, `:StrdlMixerBus` | Prepared on `main` at 2026-12-31; 12/12 `make mixer-wizard` operator passes recorded and R-148 implemented; remaining gates: required CI on final candidate commit, tag and release authorization |
| deferred | — | animation parity | R-91 | Closed by operator decision 2026-12-22 (`_animate` is plugin-only; see `archive/ROADMAP-2026-12-22.md`) |

R-107's contract is owned by
[ADR-0056](adr/0056-in-editor-runtime-dependency-install.md) and its phased
design by
[`STRDL_INSTALL_RUNTIME_PLAN.md`](archive/plans/STRDL_INSTALL_RUNTIME_PLAN.md).
ADR-0056 was
Accepted on 2026-12-17; implementation is authorized under that plan. R-102
and R-103 are planned for `v1.2.0` by operator decision on 2026-12-18: R-102's
agent work is complete and only its buffer walk remains; R-103 implementation
is now authorized where the roadmap previously recorded design only. Later
themes stay at `v1.3.0` and beyond.

### Deviation recorded 2026-12-17, updated 2026-12-19

The post-`v1.1.0` hidden-runtime browser discovery fix was cut as `v1.1.1`,
not as the then-planned `v1.0.2`: it is a bug fix with no stable-surface
change, and a version below the published `v1.1.0` would be out of order. On
2026-12-18, after `v1.2.0` was published, the operator renumbered R-106's patch
slot from `v1.0.2` to `v1.2.1`. On 2026-12-19, after `v1.3.0` was published,
the operator folded that slot into `v1.4.0` instead of cutting a standalone
patch with one unverified item. R-106 remains `Proposed` and still lacks its
operator capture verdict; the planned version does not authorize release work.

The ordering follows the roadmap dependency edges: R-94 depends on R-79;
R-96 depends on R-79 and R-94; R-97 depends on R-96; R-99 depends on R-79 and
R-101; R-100 depends on R-99; R-101 depends on R-99 and R-100; R-95 depends on
R-79 and R-93 evidence. Independent items in the same theme may share a
release, but no item is tagged before the items it depends on.

R-97, R-100, and R-101 require a new ADR and an explicit operator decision
before implementation; until then they are blocked, not merely proposed, and
no release containing them is cut. R-95's decision was recorded in ADR-0057,
ADR-0058 and ADR-0059 on 2026-12-18, but R-108's proof of concept and
performance baseline still gate implementation.

### Deviation recorded 2026-12-31

The `v1.9.0` candidate was tagged locally at `a9b8b96` on 2026-12-29 but never
published as a GitHub release, and 17 further commits landed on `main` before
its gate was complete. Rather than publish a stale tag and immediately cut a
second release, the operator chose one `v1.10.0` minor containing both sets of
work. The local `v1.9.0` tag is left unpublished and is not rewritten; no
completed historical release record is changed.

### Reconciliation of R-102 (decided 2026-12-18)

R-102's code is already in the `v1.0.0` tag range (commit `52282ff`), but its
operator buffer walk was not recorded, so it stayed `In progress` and was not
included in the published `v1.1.0` or `v1.1.1` changelog sections. The operator
decision is to ship it in `v1.2.0` after the walk, together with R-103. It is
not closed into the `v1.0.0` records and no completed release is rewritten.

R-109, R-110, R-112 and R-113 are unassigned P2 proposals; R-111 and R-114 are
assigned to `v1.3.0` and R-106 to `v1.4.0`. Assign a planned version by
operator decision before implementation; none authorizes a dependency install,
pin change or protocol bump on its own.

## Adding or moving a release

1. Assign an unassigned `R-NN` to a planned version in the table above with a
   semver class and its gate. Keep problem, outcome, and exit criteria in
   ROADMAP.md rather than duplicating them here.
2. If the item changes the stable surface or `config_version`, stop: an ADR and
   explicit approval are required first (ADR-0024), and the target is likely a
   major release.
3. Update the roadmap status only when exit criteria and evidence exist;
   update CHANGELOG.md only when the version is tagged.
4. Record any deviation from this plan here with a date and rationale. Do not
   silently reorder releases or reassign items.

## Non-goals

- No automatic tag, push, or GitHub release; all are operator actions.
- No install, network, real browser, or real LSP in the required gate.
- No merge into `main` from any source other than `dev`, except a hotfix
  branching from and returning to `main`.
