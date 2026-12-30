# Duplicate completion documentation (manual diagnostic)

**Status:** opt-in, human-executed diagnostic procedure. The catalog and probe
are committed; verdicts are recorded locally by the person running them. This
document owns the tier definition, prerequisites, response protocol, result
contract and triage. It is **not** a required gate: `tests/run.sh`,
`make check`, `make verify` and CI never run the wizard. Deterministic structure
checks live in `tests/helper/completion-doc-wizard.test.mjs`.

## 1. Purpose

Deterministic specs can prove that `lua/strdl/lsp.lua` closes completion
popups on `(`, but they cannot prove what a human sees in a real terminal with
the published `strudel-lsp-server@1.9.4`: Neovim's completion documentation
popup, signature help float and LSP `completionItem/resolve` can stack or
reappear asynchronously. Two documentation windows showing identical method
docs have been reported when typing `method(` after a `pianoroll` statement,
while opening `{}` correctly shows widget option keys in the lower popup.

**Resolution (2026-12-25):** the duplicate floats no longer appear after
disabling `noice` `lsp.signature.auto_open` in the reporter's personal config;
`blink.cmp` supplies the single signature reference while `{}` still shows
widget option keys. The deterministic gate and a real `make dev-nvim` probe
confirmed one `ft=blink-cmp-signature` float.

**Confirmed root cause (2026-12-25):** in the reporter's personal Neovim config,
`noice.nvim` (`lsp.signature.auto_open.enabled = true`) and `blink.cmp`
(`signature.enabled = true`) both auto-opened signature help on the LSP `(`
trigger, producing one `ft=noice` float and one `ft=blink-cmp-signature` float
with the same `pianoroll` reference. Disabling noice's `auto_open` left blink's
signature float as the single reference hover while `{}` still showed widget
option keys. Because `scripts/dev-session.sh` isolates `XDG_CONFIG_HOME`, the
wizard's isolated cases cannot reproduce personal-plugin conflicts; use
`make dev-nvim` plus `:StrdlDocProbe` for those.

Each wizard case opens an isolated dev session on a generated `.strudel`
buffer with numbered steps and repeatable commands embedded as comments. A
generated Lua probe installs:

- `:StrdlDocProbe` (also `<leader>D`): appends one JSON line to the printed
  probe log with `pumvisible()`, `complete_info()`, attached LSP clients and an
  inventory of every floating/popup window (`win`, `relative`, `zindex`,
  `width`, `height`, `anchor`, `buf_name`, `filetype`, first lines).
- `:StrdlDocClose <winid>`: closes one window for A/B isolation.

The probe changes no plugin source; source it once per session with the
`:lua dofile(...)` command printed by the wizard. No install, download or
build happens here. Case details print before and after each launch because
Neovim's alternate screen can erase the first print.

## 2. Tiers

| Tier | Name | Cases | What it adds |
| --- | --- | --- | --- |
| T1 | baseline | 2 | deterministic specs and window inventory |
| T2 | call parens | 2 | `gain(` and `pianoroll(` documentation |
| T3 | options blocks | 2 | `{}` option keys beside method docs |
| T4 | isolation | 2 | disable completion sources / close floats |
| STRESS | stress | 1 | rapid mixed `()` and `{}` typing |

Total: **9 cases**, complexity 1–9. Do not skip ahead; an early failure makes
later results hard to interpret. Record `skip` for environment limits such as
a missing LSP server, not `fail`.

## 3. Prerequisites (one-time, explicit)

1. Neovim 0.11+ with `vim.ui.img` and an interactive Kitty-protocol terminal.
2. Installed `strudel-lsp-server@1.9.4` and helper assets (`:StrdlBootstrap`
   / `make install-runtime` require explicit approval).
3. Run `make completion-doc-wizard` (or `make wizard` and choose
   `completion-doc-wizard`). `--only D004 --run` focuses the reported case.
   For duplicate floats visible only under your own plugins, also launch
   `make dev-nvim`, source the probe, type `pianoroll(` and run
   `:StrdlDocProbe` to inspect `filetype` and `zindex` of both windows.

## 4. Procedure

```sh
make completion-doc-wizard
node scripts/completion-doc-wizard.mjs --list
node scripts/completion-doc-wizard.mjs --only D004 --run
node scripts/completion-doc-wizard.mjs --tier T4 --run
node scripts/completion-doc-wizard.mjs --resume --run
node scripts/completion-doc-wizard.mjs --no-launch --run
```

In Neovim, source the probe file once with the printed `:lua dofile(...)`,
trigger completion with `<C-space>` or `<C-x><C-o>`, type the call paren, then
press `<C-s>` (or `<leader>si`) to request LSP signature help documentation
before running `:StrdlDocProbe`. `<C-space>` opens completion items, not the
method-documentation float. `strudel-lsp-server@1.9.4` returns no signature
help for bare `note(`, so D002's baseline is 0 floats with
`clients=["strudel_lsp"]`; `gain(` and `pianoroll(` do produce a signature
float. Some terminals swallow `<C-s>` as flow control; in that case leave
insert mode and press `<leader>si` (`:lua vim.lsp.buf.signature_help()`)
instead. Startup sidebar (`ft=strdl-sidebar`) and "Press ? for help" floats
are not documentation windows. When two docs appear, run
`:StrdlDocClose <winid>` on each window in
turn and note which documentation disappears. Include the probe log path and
window ids in the verdict reason.

Responses: `p` pass, `f` fail, `s` skip, `n` note, `r` relaunch, `q` quit.
Verdicts append as JSONL under
`tests/fixtures/completion-doc-wizard/results/` with `version`, ISO `at`,
`case_id`, `status`, and optional `note`/`title`/`tier`. Probe snapshots go to
a sibling `*-probes.jsonl` file. Both are gitignored like all wizard logs.

## 5. Triage

- **No float on bare `note(` in D002:** expected with
  `strudel-lsp-server@1.9.4`, which advertises no signature help for `note`.
  Confirm `:StrdlDocProbe` logged `clients=["strudel_lsp"]`, `pumvisible=0`
  and 0 documentation floats (ignore startup `strdl-sidebar` and "Press ? for
  help" floats), then record `[p]ass`; use `<C-s>` or `<leader>si` after
  `gain(` in D003 to observe the signature float. A missing LSP client is a
  `[s]kip`.
- **Two identical method docs on `(`:** compare float `win`, `filetype`,
  `zindex`, `anchor` and first lines. `ft=blink-cmp-signature` and `ft=noice`
  both auto-rendering `textDocument/signatureHelp` is the confirmed duplicate
  in a personal config; disable one provider's automatic signature help (for
  example `noice` `lsp.signature.auto_open.enabled = false`) rather than
  changing `strdl.nvim`.
- **Lower popup shows option keys on `{`:** expected widget option completion;
  confirm the upper documentation float is not duplicated.
- **Duplicate disappears with `widget_options = false`:** the option-key
  completion `info` payload is the second window.
- **Duplicate persists with all completion disabled:** the second window is
  not produced by `strdl.completion` or identifier omnifunc; inspect LSP
  signature help handlers or Neovim's built-in `vim.lsp.completion`.
- **Stale float after rapid typing:** record the window id and first lines;
  compare with the deferred cleanup in `lua/strdl/lsp.lua`.

## 6. Boundaries

- A human cannot prove which Lua callback opened a float solely from a verdict;
  the probe provides the observable window inventory to guide the fix.
- The wizard never installs dependencies, edits plugin source or launches a
  visible browser window.
- Any fix derived from a failure must add a deterministic regression before
  the wizard case is marked pass.
