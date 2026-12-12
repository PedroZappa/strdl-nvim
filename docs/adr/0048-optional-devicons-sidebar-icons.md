# ADR-0048: Optional nvim-web-devicons icons in the native sidebar

- **Status:** Accepted (2026-12-12).
- **Date:** 2026-12-12.
- **Decision needed:** whether the native sidebar's Patterns file rows may use
  nvim-web-devicons icons despite ADR-0047's no-icon-plugin decision, without
  adding a dependency or breaking the helper-absent test gate.

## Context

[ADR-0043](0043-tabbed-native-sidebar.md) and [ADR-0047](0047-neotree-like-native-sidebar.md)
rejected third-party UI/icon plugins and chose built-in text icons with an ASCII
fallback. The user explicitly asked for nvim-web-devicons icons in the sidebar
on 2026-12-12. The official README documents
`get_icon(filename, extension, { default = true })`, which returns the icon and
its highlight group and calls `setup()` if it has not run; the plugin is MIT
licensed (`Copyright (c) 2023 nvim-tree`). The test gate runs Neovim with
`--noplugin -u NONE`, so no plugin may be required by `setup()` or by tests.
Telescope is already treated as an optional, `pcall`-detected plugin, which is
the established pattern for this repository.

## Decision

1. Amend only ADR-0047 decision 3's icon clause: file rows may use
   nvim-web-devicons when it is already installed. The rejection of a neo-tree
   source and of a hard dependency in ADR-0040/0043/0047 stands.
2. The integration is optional and additive: `pcall(require, 'nvim-web-devicons')`
   followed by a `pcall`-wrapped `get_icon(name, extension, { default = true })`.
   Any absence, incompatible module, or lookup failure falls back to the
   existing built-in glyph (`◆`/`*`). Directory arrows, section tabs, and all
   non-file rows are unchanged.
3. A new validated config key `reference.sidebar.icons` (boolean, default
   `true`) controls the integration. It is also a session-only editable setting
   in the sidebar and takes effect on the next refresh.
4. The returned highlight group is applied with an extmark in the
   `strdl_sidebar_icons` namespace. strdl.nvim does not define or overwrite any
   devicons highlight group.
5. Nothing is installed, downloaded, vendored, or loaded from `setup()` or the
   test gate. No network path, protocol field, consent change, or telemetry is
   introduced.

## Alternatives considered

- **Hard dependency:** rejected; it breaks the `--noplugin` gate and reverses
  ADR-0040/0043/0047.
- **Vendoring icons or highlight colours:** rejected; no benefit, and it would
  add MIT attribution and a Nerd Font assumption to the repository.
- **Icons on every row:** rejected; filetype icons are meaningful for pattern
  files only, and it would broaden the visual change without user value.
- **neo-tree custom source:** rejected again under ADR-0043 and ADR-0047.

## Consequences

- Users with nvim-web-devicons and a Nerd Font get file icons and their
  configured colours in the Patterns tree; everyone else keeps today's text
  icons.
- One config key, one extmark namespace, and one optional `require`. No new
  runtime dependency.
- `tests/unit/sidebar_spec.lua` covers a fake devicons module (icon and
  highlight), an absent module, a failing module, a false config value, and
  config validation.
- `doc/strdl.txt`, `docs/PLUGIN_SKELETON.md`, `docs/USER_MANUAL.md`, and
  `CHANGELOG.md` record the new surface.
- Opt-in dev/wizard sessions expose an already-installed devicons plugin
  through `scripts/devicons-path.sh`; they still install nothing and the
  deterministic test gate is unchanged.

## Acceptance criteria

- No install or download occurs. `NO_COLOR=1 tests/run.sh tests/unit/sidebar_spec.lua`
  and the broader unit gate are green, and `git diff --check` is clean.
- Built-in fallback is verified when devicons is absent, broken, or disabled.
- Directory glyphs, bounded output, focus handling, and no-evaluation behavior
  remain unchanged.

## Related decisions

- [ADR-0043](0043-tabbed-native-sidebar.md) — tabbed native sidebar; neo-tree
  source rejected.
- [ADR-0047](0047-neotree-like-native-sidebar.md) — native tree and no-dependency
  decision amended only for optional file icons.
