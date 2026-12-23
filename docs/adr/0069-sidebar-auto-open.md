# ADR-0069: Opt-out sidebar auto-open on Strudel buffers

- **Status:** Accepted
- **Date:** 2026-12-23
- **Relates to:** [ADR-0024](0024-v1-api-stability.md),
  [ADR-0043](0043-tabbed-native-sidebar.md)

## Context

`reference.sidebar.enable` is `true` by default, but the sidebar only opens
through `:StrdlSidebar` / `<leader>sb`. Operators reported that every new
Strudel buffer should show the sidebar automatically. Auto-open changes a
documented stable default behavior (ADR-0024), so it needs an explicit decision
and a granular opt-out rather than overloading `enable` (whose only alternative
would be disabling the sidebar entirely).

## Decision

- Add `reference.sidebar.auto_open = true` to the `config_version = 1` schema
  (boolean, validated; startup-only, not in the session-only SETTABLE
  allowlist).
- When `reference.sidebar.enable` and `auto_open` are both true, a `FileType`
  autocmd for the configured Strudel filetype (default `strudel`, also `strdl`)
  opens the sidebar on normal file buffers without taking focus. A pending flag
  coalesces duplicate `FileType` callbacks. Scratch/`nofile` buffers, already
  open sidebars and buffers no longer current are ignored.
- `auto_open = false` keeps the sidebar available on demand through
  `:StrdlSidebar` without opening it automatically. `enable = false` still
  disables the sidebar completely.

## Consequences

- Opening any `.strudel` / `.strdl` file reserves 54 columns on the right for
  the sidebar by default; users who prefer a clean editor set
  `reference.sidebar.auto_open = false`.
- No new command, protocol field, dependency or capability is added. The stable
  `config_version = 1` schema gains one additive boolean key, so the change is
  minor under the semver policy.
- `tests/unit/sidebar_spec.lua` asserts the default, validation, focus
  preservation and the opt-out path.

## Alternatives considered

- **Make `enable = true` auto-open without a new key:** rejected; removes the
  ability to keep the sidebar available on demand without auto-opening, and
  changes the meaning of an existing stable key.
- **Keep auto-open opt-in only (`auto_open = false` default):** rejected by
  operator decision; the requested default is on.
