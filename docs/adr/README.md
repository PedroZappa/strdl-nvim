# Architecture Decision Records

| ADR | Title | Status |
| --- | --- | --- |
| [0001](0001-plugin-identity.md) | Name the plugin `strdl.nvim` | Accepted |
| [0002](0002-neovim-011-and-builtin-lsp.md) | Target Neovim 0.11+ with built-in LSP | Accepted |
| [0003](0003-abi15-parser-and-query-ownership.md) | Own parser registration and ship official queries | Accepted; pin superseded by 0022, 0029 |
| [0004](0004-browser-cdp-runtime-bridge.md) | Attach to a browser Strudel session via CDP | Superseded by 0008 |
| [0005](0005-whole-buffer-eval-and-fragment-composition.md) | Whole-buffer evaluation by default, explicit fragment composition | Accepted |
| [0006](0006-optional-node-helper.md) | Make the Node helper optional | Accepted |
| [0007](0007-published-lsp-v1-contract.md) | Target the published LSP v1 contract | Accepted; pin superseded by 0022, 0029, 0049, 0065, 0067, 0081, 0085 (now 1.9.4) |
| [0008](0008-hidden-headless-engine.md) | Run Strudel in a hidden headless engine | Accepted |
| [0009](0009-in-neovim-visual-pipeline.md) | Stream Strudel visuals into Neovim and keep a native fallback | Superseded by 0041 (image-only; no native fallback) |
| [0010](0010-auto-detected-image-backend.md) | Auto-detect the in-Neovim image backend | Superseded by 0041/0044 (no detection chain) |
| [0011](0011-telescope-snippets-extension.md) | Optional Telescope snippets extension | Accepted |
| [0012](0012-explicit-autoplay-consent.md) | Explicit per-session autoplay consent | Accepted |
| [0013](0013-versioned-helper-protocol.md) | Versioned helper protocol and config migration | Accepted |
| [0014](0014-session-lifecycle-and-cleanup.md) | Session lifecycle and cleanup | Accepted |
| [0015](0015-evaluation-policy-and-api-parity.md) | Evaluation policy and API/command parity | Accepted |
| [0016](0016-visual-source-window-and-accessibility-contract.md) | Visual source and accessibility contract | Accepted; window/layout parts superseded by 0041 |
| [0017](0017-linux-macos-first-release-platforms.md) | Linux/macOS first-release platforms | Accepted |
| [0018](0018-project-config-and-snippet-trust.md) | Project config and snippet trust | Accepted |
| [0019](0019-capture-export-and-external-io.md) | Capture, export, and external I/O | Accepted |
| [0020](0020-local-strudel-assets.md) | Vendor pinned Strudel ESM assets for the hidden helper page | Accepted |
| [0021](0021-hydra-local-assets.md) | Vendor pinned Hydra assets for the hidden helper page | Accepted |
| [0022](0022-upgrade-package-pins.md) | Upgrade compatibility pins to the latest published Strudel tooling | Accepted; pins superseded by 0029, 0049, 0065 |
| [0023](0023-opt-in-tooling-bootstrap.md) | Opt-in tooling bootstrap instead of bundled or automatic installs | Accepted |
| [0024](0024-v1-api-stability.md) | v1.0.0 API stability tiers and deprecation policy | Accepted |
| [0025](0025-license-and-provenance-audit.md) | License and provenance audit for v1.0.0 | Accepted |
| [0026](0026-privacy-and-security-boundaries.md) | Privacy and security boundaries for v1.0.0 | Accepted |
| [0027](0027-language-tooling-evolution-decisions.md) | Language tooling evolution decisions for v1.0.0 | Accepted |
| [0028](0028-visual-performance-and-export-decisions.md) | Visual performance and export decisions for v1.0.0 | Accepted |
| [0029](0029-upgrade-language-tooling-pins.md) | Upgrade compatibility pins to `1.4.0` / `2.1.1` | LSP pin superseded by 0049, 0065, 0067, 0081, 0085 (now 1.9.4); parser superseded by 0067, 0084 (now 3.0.2) |
| [0030](0030-offline-synth-only-audio.md) | Offline synth-only audio for the Neovim REPL | Accepted; superseded by 0031 |
| [0031](0031-network-sample-maps.md) | Network sample maps for the Strudel REPL | Accepted |
| [0032](0032-strdl-editor-engine.md) | Strdl Editor Engine as internal Neovim-native infrastructure | Accepted |
| [0033](0033-inline-visual-parity-contract.md) | Inline visual parity contract (native-text first) | Superseded by 0041 (native-text-first renderer removed) |
| [0034](0034-scope-and-spectrum-inline-feasibility.md) | Feasibility of animated `_scope` and `_spectrum` inline widgets | Accepted; native-first renderer choice superseded by 0041 |
| [0035](0035-upstream-geometry-feed.md) | Bounded upstream geometry feed for inline visuals | Accepted; native-first renderer choice superseded by 0041 |
| [0036](0036-image-backed-inline-widgets.md) | Image-backed inline widgets (image.nvim backend) | Renderer superseded by 0044 |
| [0037](0037-shared-clock-and-sync-groups.md) | Opt-in shared clock and sync groups | Design record; confirmed non-goal by R-122 (2026-12-22) |
| [0038](0038-real-canvas-inline-frames.md) | Real offscreen canvas frames rendered inline via `visual_image` | Accepted (2026-12-09); renderer superseded by 0044 |
| [0039](0039-offline-strudel-reference-data.md) | Offline Strudel reference data for editor hover context | Accepted (2026-12-09) |
| [0040](0040-strudel-resource-sidebar.md) | Native Strudel resource sidebar | Accepted (2026-12-09) |
| [0041](0041-image-only-inline-visuals.md) | Image-only inline visuals; supersedes earlier visual/renderer decisions | Image-only boundary current; renderer superseded by 0044 |
| [0042](0042-layered-visualization-engine.md) | Layered visualization core and backend interface | Accepted (2026-12-09) |
| [0043](0043-tabbed-native-sidebar.md) | Tabbed native sidebar with patterns/sounds/reference/console/settings | Accepted (2026-12-10); amends 0040 |
| [0044](0044-native-image-backend.md) | Native `vim.ui.img` inline image backend | Accepted (2026-12-10); supersedes 0041 renderer choice |
| [0045](0045-current-note-source-highlight.md) | Current-note source highlight as an editor decoration | Accepted (2026-12-11); presentation amended by 0046 |
| [0046](0046-filled-source-highlight.md) | Filled background for the current-note source highlight | Accepted (2026-12-11); amends 0045 presentation |
| [0047](0047-neotree-like-native-sidebar.md) | Neo-tree-like native sidebar: tree, explorer extras, window QoL | Accepted (2026-12-12) |
| [0048](0048-optional-devicons-sidebar-icons.md) | Optional nvim-web-devicons file icons in the native sidebar | Accepted (2026-12-12); amends 0047 icons |
| [0049](0049-upgrade-lsp-pin-to-1.5.0.md) | Upgrade LSP compatibility pin to `1.5.0` | Accepted (2026-12-13); pin superseded by 0067 |
| [0050](0050-typed-lua-tooling.md) | Use LuaLS CLI for type checking; keep formatter and linter out | Accepted (2026-12-16); advisory job only |
| [0051](0051-builtin-official-docs-snippets.md) | Built-in snippet library sourced from official Strudel docs | Accepted (2026-12-17) |
| [0052](0052-reference-examples-in-snippet-picker.md) | Offline reference examples as virtual snippet picker rows | Accepted (2026-12-17) |
| [0053](0053-unified-sample-picker.md) | Unified sample picker over local files, network maps and snippets | Accepted (2026-12-17) |
| [0054](0054-typed-js-tooling.md) | Use TypeScript JSDoc checking | Accepted (2026-12-17); amended: strict `tsc` in required gate |
| [0055](0055-pinned-shellcheck-dev-dependency.md) | Pin ShellCheck as an opt-in dev dependency | Accepted (2026-12-17) |
| [0056](0056-in-editor-runtime-dependency-install.md) | In-editor installation for helper npm dependencies | Accepted (2026-12-17); implementation plan linked |
| [0057](0057-hydra-inline-visual-source.md) | Hydra inline visual source | Accepted (2026-12-18); supersedes ADR-0041 no-Hydra-stream only |
| [0058](0058-visual-frame-transport-and-image-lifecycle.md) | Visual frame transport and image lifecycle | Accepted (2026-12-18) |
| [0059](0059-visual-config-and-command-surface.md) | Visual configuration and command surface | Accepted (2026-12-18) |
| [0060](0060-hydra-background-presentation.md) | Opt-in Hydra full-window background presentation | Accepted (2026-12-21); amends 0041 background clause only |
| [0061](0061-mini-node-evaluation.md) | Mini-notation node evaluation scope | Accepted (2026-12-21) |
| [0062](0062-transport-introspection.md) | Read-only transport and clock introspection | Accepted (2026-12-21) |
| [0063](0063-defer-strudel-1-4-0-pin-refresh.md) | Defer the Strudel 1.4.0 pin refresh | Accepted (2026-12-21) |
| [0064](0064-opt-in-mcp-intelligence-client.md) | Opt-in MCP intelligence client | Accepted (2026-12-21) |
| [0065](0065-upgrade-lsp-pin-to-1.6.0.md) | Upgrade LSP compatibility pin to `1.6.0` | Accepted (2026-12-21); pin superseded by 0067 |
| [0066](0066-refresh-strudel-runtime-pins.md) | Refresh Strudel runtime package pins to 1.4.0/1.3.0 (reopens 0063) | Accepted (2026-12-22) |
| [0067](0067-upgrade-lsp-and-parser-pins.md) | Upgrade LSP pin to `1.7.0` and parser pin to `2.2.1` | Accepted (2026-12-22); LSP pin superseded by 0081, parser pin superseded by 0084 |
| [0068](0068-full-window-draw-background.md) | Full-window background presentation for underscoreless draw methods | Accepted (2026-12-22); amends 0041 background clause with 0060 |
| [0069](0069-sidebar-auto-open.md) | Opt-out sidebar auto-open on Strudel buffers | Accepted (2026-12-23) |
| [0070](0070-editor-slider-controls.md) | Editor-side live slider controls via extmarks and `slider.set` | Accepted (2026-12-23) |
| [0071](0071-chromium-launch-policy.md) | Hidden Chromium launch-flag, loopback URL and inert CDP port policy | Accepted (2026-12-23) |
| [0072](0072-upstream-init-hooks-parity.md) | Opt-in feedStrudel, user-supplied loopback soundfonts and audio-capture consent | Accepted (2026-12-24) |
| [0073](0073-widget-option-fidelity.md) | Upstream spectrum waterfall, fscope smear and exact option boundaries | Accepted (2026-12-24) |
| [0074](0074-print-log-bridge.md) | `print`/`_print` bounded `:StrdlLogs` bridge and `markcss` exclusion | Accepted (2026-12-24) |
| [0075](0075-slider-refinements.md) | Slider text refresh, nearest column and opt-in mouse drag | Accepted (2026-12-24); 32-slider cap superseded by 0100 |
| [0076](0076-bounded-websocket-parity.md) | Opt-in bounded `websocket(url)` parity (amends ADR-0026) | Accepted (2026-12-24) |
| [0077](0077-composite-layer-reuse.md) | Full-window composite layer reuse (amends ADR-0068) | Accepted (2026-12-24) |
| [0078](0078-save-live-slider-values.md) | Persist live slider values on save | Superseded by 0079 |
| [0079](0079-slider-visual-audio-sync.md) | Keep slider source args fixed and sync visual feedback with audio | Accepted (2026-12-24) |
| [0080](0080-background-readability.md) | Readability scrim and high-contrast code profile over full-window visuals | Accepted (2026-12-24) |
| [0081](0081-upgrade-lsp-pin-to-1.8.0.md) | Upgrade LSP pin to `strudel-lsp-server@1.8.0` | Accepted (2026-12-25); LSP pin superseded by 0085 |
| [0082](0082-live-editor-context-writer.md) | Opt-in live editor context writer for `strudel-mcp` | Accepted (2026-12-26) |
| [0083](0083-opt-in-muted-runtime-evaluation-endpoint.md) | Opt-in muted runtime evaluation endpoint for `strdl-mcp` | Accepted (2026-12-26) |
| [0084](0084-upgrade-parser-pin-to-3.0.0.md) | Upgrade Tree-sitter parser pin to `tree-sitter-strudel@3.0.2` | Accepted (2026-12-28); supersedes 0067 parser pin |
| [0085](0085-upgrade-lsp-pin-to-1.9.0.md) | Upgrade LSP pin to `strudel-lsp-server@1.9.4` | Accepted (2026-12-28); supersedes 0081 LSP pin |
| [0086](0086-atlas-canonical-offline-reference.md) | Canonical offline reference from `strudel-atlas` | Accepted (2026-12-29); supersedes 0039 vendored prose clause |
| [0087](0087-minimal-muted-entrypoint.md) | Minimal muted evaluation entrypoint | Accepted (2026-12-29); R-143 release gates pending |
| [0088](0088-section-hud-and-slider-mouse.md) | Anchored arrange section HUD and default-on slider mouse drag | Accepted (2026-12-30); amends 0075 mouse default |
| [0089](0089-formatted-effect-preview.md) | Formatted effect-chain picker preview | Accepted (2026-12-30) |
| [0090](0090-named-shared-line-sliders.md) | Name shared-line slider bars after their effect | Accepted (2026-12-30) |
| [0091](0091-dot-aligned-slider-drag.md) | Dot-aligned slider drag coordinates | Accepted (2026-12-30) |
| [0092](0092-commented-effect-tag-highlight.md) | Dim effect tag background when its line is commented out | Accepted (2026-12-30) |
| [0093](0093-effect-line-cursor-resolution.md) | Resolve the instrument when the cursor is on an effect line | Accepted (2026-12-30) |
| [0094](0094-mixer-presets-and-buses.md) | Global mixer presets over upstream Strudel buses | Accepted (2026-12-30) |
| [0095](0095-mixer-slider-layout-and-toggle.md) | Aligned virtual slider rows, mixer send labels, arrange rewrite and toggle memory | Accepted (2026-12-30) |
| [0096](0096-mixer-bus-slider-colors.md) | Dedicated slider colours per vetted mixer effect bus | Accepted (2026-12-30); colour categories amended by 0097 |
| [0097](0097-gain-warm-and-purple-distortion-colors.md) | Warm gain bars and purple distortion/modulation buses | Accepted (2026-12-30); amends 0096 |
| [0098](0098-mixer-bus-cap-16.md) | Raise the global mixer bus cap to sixteen (amends 0095 cap) | Accepted (2026-12-30) |
| [0099](0099-default-slider-presets.md) | Default mixer and effect presets to sliders | Accepted (2026-12-30) |
| [0100](0100-slider-cap-128.md) | Raise the live slider cap from 32 to 128 | Accepted (2026-12-31) |
| [0101](0101-console-float-and-settings-status.md) | Anchored live console float and deduplicated Settings status | Accepted (2026-12-31) |
| [0102](0102-mixer-variant-toggle-and-eval.md) | Mixer preset variant toggle and command evaluation | Accepted (2026-12-31) |
| [0103](0103-offline-sample-voice-catalogue.md) | Offline sample voice catalogue, provenance and handle edits | Accepted (2026-12-31) |
| [0104](0104-genre-preset-instruments.md) | Wave 1 genre preset instruments and GM voice allow-list | Accepted (2027-01-01) |
