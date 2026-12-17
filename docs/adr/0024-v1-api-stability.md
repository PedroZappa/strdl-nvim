# ADR-0024: v1.0.0 API stability tiers and deprecation policy

- **Status:** Accepted
- **Date:** 2026-12-03
- **Relates to:** [ADR-0002](0002-neovim-011-and-builtin-lsp.md),
  [ADR-0007](0007-published-lsp-v1-contract.md),
  [ADR-0022](0022-upgrade-package-pins.md)

## Context

`v0.1.0` is published with WP0–WP13 implemented. A `v1.0.0` release needs an
explicit promise about what users and downstream configs can rely on. Without
tiers, every internal detail looks contractual and harmless improvements become
breaking changes; with too broad a promise, experimental runtime and visual
surfaces cannot evolve.

## Decision

- **Stable surface:** root `config_version = 1` and its documented keys;
  filetype detection for `.strudel` / `.strdl`; the documented `:Strdl*`
  commands; the canonical `strdl.*` functions listed in `doc/strdl.txt`; the
  exact three `strudelLsp` settings keys; evaluation defaults (`buffer`,
  `refresh_only`, `latest`, bounded history); consent states; the `strdl/1`
  helper envelope; visual source names and window URIs; and the versioned
  `strdl/health_report/1`, status, and event schemas.
- **Stable when opted into:** runtime providers, bootstrap, export commands,
  OSC/WebMIDI, audio knobs, `autostart` auto-eval, Hydra capture, and optional
  text objects. Their defaults and opt-in gates are stable; their internal
  implementation details are not.
- **Experimental / internal:** advisory perf counters and their thresholds,
  dashboard/tutorial content, helper methods not listed in `PLUGIN_SKELETON.md`,
  and diagnostic `data` payload details. These may change in a minor release
  with a changelog note.
- A change to the stable surface requires either a semver major bump or an ADR
  plus a documented migration path that remains reload-safe. Unknown config
  keys continue to be warned about and dropped, never forwarded.
- Deprecated keys or commands remain accepted for at least one minor release
  with a non-modal warning, then may be removed in the next major.
- `docs/RELEASE.md` owns the tested-vs-advisory compatibility matrix. It must be
  updated whenever a supported floor or pinned artifact changes.
- Installation recipes for lazy.nvim and packer are documentation, not API:
  both must set `config_version = 1` and load `ftdetect` before `FileType`.
  Config migration is reload-safe: legacy keys are accepted with a warning for
  at least one minor release, and unknown keys are dropped rather than
  forwarded to the server or helper. `tests/unit/config_spec.lua` covers both.

## Consequences

- Users can upgrade within v1 without expecting documented commands, config
  keys, or protocol shapes to disappear.
- Contributors must classify new public behavior when adding it and record any
  stable-surface change in an ADR before implementation.
- Experimental surfaces can still improve without a major version, provided
  changes are documented and do not alter stable defaults.

## Alternatives considered

- **No stability promise:** rejected; a v1.0.0 label would be meaningless.
- **Freeze every internal detail:** rejected; it would prevent improvement of
  advisory metrics, helper internals, and onboarding content.
- **Promise stability for all opt-in features' internals:** rejected; runtime
  and visual internals depend on upstream browser and image APIs.
