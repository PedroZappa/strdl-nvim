#!/usr/bin/env node
/**
 * Interactive response wizard for the R-73 sidebar manual UX checklist.
 *
 * Writes a generated `.strudel` buffer carrying the case's commands, opens it in
 * a dedicated sidebar Neovim session, and records the operator's
 * pass/fail/skip/note response in a local JSONL log. Opt-in only: never called
 * by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/sidebar-manual
 * @see docs/TEST_PLAN.md
 */
// Interactive response wizard for the R-73 sidebar manual UX checklist.
// Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
// See docs/TEST_PLAN.md (Native resource sidebar) for the checklist contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/**
 * Paths and protocol tag for this checklist.
 *
 * REPO_ROOT is the repository root, RESULTS_DIR is the JSONL log directory,
 * and CHECKLIST_VERSION is stamped into every appended result record.
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Directory holding this checklist's JSONL result logs under `tests/fixtures`.
 */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/sidebar-manual/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/sidebar-manual/1';

/**
 * Parsed CLI options for the sidebar checklist walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases and exit.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} results - Explicit JSONL results path.
 */
/**
 * A verdict record appended to the JSONL log.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} [title] - Human-readable case title.
 * @property {string} [status] - Recorded verdict.
 * @property {string} [note] - Optional note or failure reason.
 */
/**
 * Shape of one sidebar checklist case.
 *
 * @typedef {object} ChecklistCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} title - Short human-readable case title.
 * @property {Record<string, string|undefined>} env - Extra STRDL_SIDEBAR_*
 *   variables for the session script, such as OPEN, SECTION or PIN.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Read-only list of checklist cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ChecklistCase>} ChecklistCaseList
 */
/**
 * Frozen R-73 sidebar UX checklist.
 *
 * Each case sets up a specific sidebar state through `env` and lists the steps
 * the operator must confirm in the generated buffer.
 */
/** @type {ChecklistCaseList} */
export const CASES = Object.freeze([
  {
    id: 'S001-open',
    title: 'open on the right and focus the sidebar',
    env: {},
    steps: [
      'Run :StrdlSidebar',
      'Confirm a right-hand strdl://sidebar window opens with the cursor inside it (on the first Reference category, not the code buffer)',
      'Press ? and confirm a keybind float lists navigation (including <count>j/k, N for relative numbers and n/d for pattern entries), folds, floats, s/S for patterns and scratch resources, resize and help keys; q or <Esc> closes it and moving the cursor closes it too',
      'Confirm <leader>sb also opens and focuses the sidebar, while strdl.sidebar.open() keeps focus in the calling window and strdl.sidebar.focus() moves it into the sidebar',
      'Confirm the source buffer is unchanged and no default mapping was added',
    ],
    check: 'right-hand window, cursor in the sidebar, source buffer untouched',
  },
  {
    id: 'S002-word-popup',
    title: 'show a reference word popup',
    env: {},
    steps: [
      'Run :StrdlSidebar note',
      'Confirm the full sidebar does not open',
      'Confirm a compact popup appears in the bottom right with note detail',
      'Move the cursor or press q, <Esc> or <CR> and confirm the popup closes',
    ],
    check: 'word argument shows only a compact popup and never opens the full sidebar',
  },
  {
    id: 'S003-detail',
    title: 'hover previews the doc; <CR> opens it in the code window',
    env: { OPEN: '1' },
    steps: [
      'Press o on a closed category such as Controls and confirm its method rows appear; categories start closed',
      'Move the cursor onto a Reference row and confirm the immediate hover previews the full doc',
      'Confirm long example lines wrap at complete Strudel calls, # titles and ## sub headings are coloured, and key labels are coloured while values stay plain',
      'Press K and confirm the same full detail opens; press <CR> and confirm it opens in the code window, then q returns to the sidebar',
      'Fold a Reference category such as Controls with o (or <CR>) and confirm h/l only step between method columns in a wide layout, never folding the category',
      'Click a closed Reference category with the mouse and confirm it opens, then click again to collapse',
    ],
    check: 'hover/K previews the full doc, floats wrap and colour labels, <CR> opens the doc, and a category folds by key and click',
  },
  {
    id: 'S004-resources',
    title: 'use current resource links',
    env: { OPEN: '1' },
    steps: [
      'Inspect Resources: Tutorial, Dashboard, Snippets, Samples, Inline visuals, Info and health, Image backend setup and Help reference are present',
      'Confirm Snippets and Samples rows are present and run :StrdlSnippets / :StrdlSamples without a guide float, fetch, evaluation or config write',
      'Confirm no retired :StrdlVisual source/layout command is listed',
      'Press <CR> on Inline visuals and confirm image-only guidance opens in a float and q returns to the sidebar',
      'Press <CR> on Image backend setup and confirm it matches ADR-0041 and also opens as a float',
      'Press <CR> on Info and health and confirm a focusable strdl://sidebar/info float shows the same title and fields as :StrdlInfo; no strdl://info scratch buffer or notification is created',
      'Press <CR> on Dashboard and confirm a strdl://sidebar/dashboard float matches the report from :Strdl; no notification is emitted',
      'Press <CR> on Tutorial and confirm a strdl://sidebar/tutorial float shows the grouped command and shortcut cheatsheet, including :StrdlGo, :StrdlMetadata, :StrdlConfigureMidi, the <leader>s* mappings and a ? pointer to the sidebar keys (no duplicated sidebar key table)',
      'Confirm the tutorial float colours whole shortcuts such as <leader>sE, <leader>sg and <leader>sM, not just the <leader> prefix',
      'Confirm each guide float sits left of the sidebar, wraps long lines, and q or <Esc> closes it without taking over a code window',
      'Press S on Info and health, Dashboard and Tutorial rows and confirm each opens its named scratch buffer in a vertical split without resizing the sidebar',
      'Press <CR> on Help reference and confirm the full-window help buffer still opens; this resource is intentionally not a float',
      'Press s or S on Help reference and confirm the user manual opens in a vertical help split without resizing the sidebar',
      'Confirm no guide evaluated code, started the runtime, granted audio consent, or fetched anything',
    ],
    check: 'image-only guides use floats; info/dashboard/tutorial floats mirror their commands with whole-shortcut highlights, S still opens scratch splits, and Help reference stays a full window',
  },
  {
    id: 'S005-example',
    title: 'insert an example at the code cursor without evaluating',
    env: { OPEN: '1', PIN: 'note' },
    steps: [
      'Press o on a closed category and confirm its method rows appear',
      'Move the cursor onto a Reference row and press i',
      'Confirm the example is inserted at the code cursor as one undo block',
      'On a method without examples such as wtattack, confirm i appends a minimal chain call instead of doing nothing',
      'Confirm no evaluation, no audio, and no autoplay consent is granted',
    ],
    check: 'example inserts into the code buffer as one undo block and never auto-evaluates',
  },
  {
    id: 'S006-filter',
    title: 'filter the reference catalogue by name, synonym, call or tag',
    env: { OPEN: '1' },
    steps: [
      'Press / to open the one-line live filter prompt and type gn',
      'Confirm entries narrow on every keystroke and output stays bounded',
      'Confirm categories with matches open while the filter is active and close again when it is cleared; categories without matches stay closed',
      'Confirm a synonym such as nt for note, a method call such as gain(), and fuzzy subsequences such as sdo match',
      'Search a tag such as superdough and confirm every method carrying it matches',
      'Press Enter to keep the query, then clear it with / and Enter without typing; confirm Esc or <C-c> restores the previous query',
      'Move with j/k and confirm the active filter row is skipped while travelling up and down',
      'In a wide Reference layout press h/l and confirm they step between method columns, not fold categories (o still folds)',
    ],
    check: 'bounded live results matching names, synonyms, method calls and tags with apply, clear and cancel paths',
  },
  {
    id: 'S007-follow',
    title: 'follow the cursor only for known words',
    env: { FOLLOW: '1' },
    steps: [
      'Run :StrdlSidebar to open the sidebar',
      'Place the cursor on note in the code buffer and wait for the debounce',
      'Run :lua print(require("strdl.sidebar").status().pinned) and confirm it reports note',
      'Confirm the Current section shows the pinned word with a short description exactly once, pinned above the closing separator and not duplicated in the catalogue',
      'Move to a word with no reference entry and confirm the reported pin does not change',
      'Close and reopen with plain :StrdlSidebar (no FOLLOW override) and confirm Current still follows the code cursor by default',
      'Run :lua require("strdl.sidebar").pin("gain") and confirm Current updates through the API; detail() and example() use the same doc and insert paths as K and i',
    ],
    check: 'debounced update only for resolved Strudel words, with the Current section showing the pinned word',
  },
  {
    id: 'S008-close',
    title: 'clean up on q and WinClosed',
    env: { OPEN: '1' },
    steps: [
      'Press q and confirm the sidebar window and buffer are gone',
      'Reopen with :StrdlSidebar, then close with :close',
      'Confirm WinClosed cleanup leaves no sidebar window, buffer, or autocmds',
    ],
    check: 'q and WinClosed both tear down cleanly',
  },
  {
    id: 'S009-stop-leave',
    title: 'clean up on stop status and VimLeavePre',
    env: { OPEN: '1' },
    steps: [
      'Run :lua vim.api.nvim_exec_autocmds("User", { pattern="StrdlStatusChanged", data={ state="stopped" } })',
      'Confirm the sidebar closes on the stop-state event',
      'Run :qa! and confirm VimLeavePre cleanup exits without errors',
    ],
    check: 'stop-status and VimLeavePre cleanup are silent and complete',
  },
  {
    id: 'S010-disabled',
    title: 'honor an explicit disable',
    env: { ENABLE: '0', OPEN: '1' },
    steps: [
      'Confirm no sidebar window opens',
      'Confirm one warning says reference.sidebar.enable is required',
      'Confirm the composition buffer is unchanged',
    ],
    check: 'opt-in gate refuses the sidebar with a non-modal notice',
  },
  {
    id: 'S011-tabs',
    title: 'switch between the five section tabs',
    env: { OPEN: '1' },
    steps: [
      'Confirm the tab header shows patterns, sounds, reference, settings and export on one row at the default width of 54',
      'Move the cursor into the sidebar, press <Tab> (also < and >) to switch; confirm the active tab is bracketed',
      'Press 5j and 3k and confirm counted jumps move that many useful rows without switching tabs',
      'Press > and < to step forward and backward through sections, wrapping at the ends',
      'Press <Tab> then <S-Tab> and confirm forward then backward section movement',
      'On the tab row press <Left>/<Right> to select one tab at a time without switching sections, then <CR> to confirm',
      'Click a tab with the mouse and confirm the section changes',
      'Confirm the number gutter labels only rows j/k can stop on: the tab row and layout rows are blank, the next stop is 1 and the fifth stop is 5, and a counted 5j lands on the labelled row',
      'Confirm :StrdlSidebar <section> leaves the cursor in the sidebar while the API open() keeps focus in the calling window',
    ],
    check: 'all tabs reachable by Tab, <, >, row arrows, <CR> and click; digits jump rows with j/k instead of switching tabs',
  },
  {
    id: 'S012-patterns',
    title: 'open a pattern without evaluating',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm trusted .strudel/.strdl files appear under the Patterns section',
      'Press <CR> on a file row and confirm the file opens in a buffer',
      'Return to the sidebar, press s (and again S) on a file row and confirm both open a vertical split without resizing the sidebar',
      'Confirm nothing was evaluated and no audio started',
      'This is a negative check: this Editing-only session sets runtime.enable=false (noop provider), so audio and inline visuals are unavailable by design',
      'For playback or visuals use make visual-session with CHROMIUM_PATH, Neovim 0.13 vim.ui.img and a Kitty-capable terminal; see R-76 and R-91/ADR-0038 for the known deferrals',
    ],
    check: 'file list is bounded and selection never evaluates',
  },
  {
    id: 'S013-sounds',
    title: 'use the local sound bank and network map names',
    env: { OPEN: '1', SECTION: 'sounds' },
    steps: [
      'Confirm local sample files, offline synth names, and network sample map names (for example uzu-drumkit) are listed',
      'Confirm the network maps are display-only: no fetch, cache, or consent prompt occurs',
      'Confirm the sound names (local, synth, and map rows) are highlighted as keys',
      'Hover an offline synth row (or press K): a focusable float shows its waveform, alias, example and related docs; mouse-copy and y work',
      'Confirm Enter on a synth row opens a strdl://sidebar/sound snippet buffer in the code window with q returning to the sidebar; i is the key that inserts at the cursor',
      'Press i on a map and a synth row and confirm each snippet lands at the previous code cursor position and any open hover or sound float closes',
      'Hover a network map: a float opens beside the sidebar with samples("<url>"); no code buffer opens',
      'Click into the float and select/copy its text with the mouse; y also copies the call',
      'Press K or <CR> on the map and confirm the same float opens',
      'Press q in the float and confirm it closes and focus stays in the sidebar',
      'Press <CR> on "Add custom sample map", enter a URL and optional name, and confirm the session-only row appears below the built-ins',
      'Open the custom-map prompt again and cancel with <Esc> or <C-c>; confirm no row or config file is added',
      'Press <CR> on the custom row and confirm its float shows the custom URL',
      'Confirm no evaluation, registration, config write, or sidebar-side fetch occurred',
    ],
    check: 'local bank plus display-only network map names; selection never fetches or evaluates',
  },
  {
    id: 'S014-console',
    title: 'read the live console float and Settings status',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Confirm :StrdlConsole toggles a non-focusable bottom-right float anchored to the code buffer, showing the bounded runtime log output newest at the bottom',
      'Confirm the float follows sidebar toggles and window resizes without stealing focus, and that :StrdlConsole closes it',
      'Confirm Settings shows Runtime Status (state, consent, session, attached, evaluating, pending, auto-eval, muted, logs and bounded recent evaluations), Advisory Counters and Event Schemas without duplicating config rows',
      'Confirm keys in each subsection are highlighted and event schemas appear one per line',
      'Press R and confirm Settings refreshes in place',
      'Confirm no command evaluations or config changes were triggered',
    ],
    check: 'console float streams live output and Settings aggregates deduplicated read-only runtime data',
  },
  {
    id: 'S015-settings',
    title: 'use grouped settings, folds, hover and safe actions',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Confirm the Audio, Editor and Behaviour groups render, keys are highlighted, values stay plain, and browser-only rows are labelled (read-only)',
      'Hover a config overview row and press K on an editable row; confirm each float shows the config path, value type, current value and explanation',
      'Press <CR> on a boolean setting (for example inline visuals) and confirm it flips',
      'Press <CR> on a choice row and confirm a normal-mode picker selects the value',
      'Press <CR> on sidebar width, enter 52, and confirm the sidebar resizes; try an invalid number such as 0 polyphony and confirm it is rejected without mutating state',
      'Open a number/text prompt again and cancel with <Esc> or <C-c>; confirm the previous value and sidebar width are unchanged',
      'Press <CR> on "sidebar relative_numbers" and confirm the gutter toggles immediately; press N and confirm the same session-only toggle reverses it without a config write',
      'Press <CR> on Audio Output Device and confirm the local float picker opens (see S029-audio-device)',
      'Press <CR> on More Settings and confirm the fold glyph/count changes and advanced rows hide; toggle Hide action buttons and Zen Mode',
      'Confirm Reset Settings sits last, separated and red, and restores session-only edits without writing a config file; confirm no reset button is pinned in the footer',
      'Press <CR> on mute / unmute, auto-eval toggle and grant audio consent rows one at a time; confirm each action reports its session-only result (or a clear no-runtime notice) without writing config and that no consent is persisted',
      'Confirm j/k skip the runtime: and visual: group labels and no project config file or setup options were written',
    ],
    check: 'grouped settings, hover, validated toggles/prompts, fold and reset actions stay session-only',
  },
  {
    id: 'S016-hover',
    title: 'show LSP-style hover details',
    env: { OPEN: '1' },
    steps: [
      'Press o on a closed category and confirm its method rows appear',
      'Move the cursor onto a reference row; the hover appears immediately and sits to the left of the sidebar, not on top of it',
      'Confirm it shows the method description, tags, synonyms, argument types, return types and all documented examples',
      'Confirm long example lines wrap at complete calls and # / ## headings and key labels are coloured while values stay plain',
      'Move to a tab or another row and confirm the hover follows the cursor',
      'Press K on a resource row and confirm its detail float opens without activating the resource',
      'Confirm the hover never takes focus and closes when leaving the sidebar',
    ],
    check: 'wrapped, coloured, row-specific hover renders left of the sidebar without stealing focus',
  },
  {
    id: 'S017-resize',
    title: 'resize the sidebar like a normal window',
    env: { OPEN: '1' },
    steps: [
      'Confirm the sidebar is a right-hand vertical split, not a fixed float',
      'Run :vertical resize 60 and confirm the window widens',
      'Use <C-w>>, <C-w><, or + / - inside the sidebar and confirm it resizes',
      'Drag the split border or the sidebar left edge with the mouse and confirm the width follows',
      'Try shrinking below 36 columns and confirm the width is clamped, tab titles stay whole in at most two rows and reference entries do not wrap',
    ],
    check: 'normal resize commands and mouse drags change the sidebar width',
  },
  {
    id: 'S018-reference-picker',
    title: 'search reference entries with the picker',
    env: {},
    steps: [
      'Run :StrdlReference',
      'Confirm the reference picker opens (Telescope when installed, a built-in fuzzy float picker otherwise)',
      'Without Telescope, type nt (or gain() for a call-form query) in the picker and confirm results narrow as you type and the preview shows method detail',
      'Press Enter to finish filtering and confirm the picker stays open in normal mode',
      'Use <Down>/<Up> or j/k to scroll through the filtered results and confirm the selection follows',
      'Press <C-i> and confirm the selected example is inserted at the cursor',
    ],
    check: 'Enter finishes filtering, the picker scrolls, and <C-i> inserts a selected example',
  },
  {
    id: 'S019-visual-gate',
    title: 'toggle inline visuals from the command',
    env: {},
    steps: [
      'Run :StrdlInfo and confirm visual: enable=false (eval is audio-only by default)',
      'Run :StrdlVisual on, then :StrdlInfo and confirm enable=true',
      'Run :StrdlVisual off and confirm enable=false with no error',
      'Run bare :StrdlVisual twice and confirm it toggles the same state',
    ],
    check: ':StrdlVisual on|off|toggle flips visual state; eval is audio-only while off',
  },
  {
    id: 'S020-tree',
    title: 'expand and collapse the patterns tree',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm directories show a disclosure glyph and files show an icon',
      'Press <CR> or o on a directory and confirm its children appear',
      'Press o again to collapse and once more to expand the same directory; h/l do not fold folders',
      'Switch to a wide Reference layout, open a category with o, and confirm h and l step between method columns',
      'Click a directory with the mouse and confirm it toggles like <CR>',
      'Press <Tab> and confirm it still switches tabs, not the tree',
      'Select a file and confirm it opens in the code buffer without evaluation; press q there and confirm the original code buffer returns instead of the sidebar filling the screen',
    ],
    check: 'expand/collapse works by o and click, <Tab> still switches tabs, h/l move between columns, and files never evaluate',
  },
  {
    id: 'S021-extras',
    title: 'read local markers and preview a pattern',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm file rows show a text icon and any local git marker (M/A/?) with distinct highlight colours',
      'Confirm no network fetch or audio consent happens in this section',
      'Hover a file and confirm the first lines preview in the existing hover',
      'Press p or P and confirm a non-focusing float previews the file; see S030-file-preview for the full walk',
      'Confirm diagnostics markers appear only for buffers that actually have diagnostics',
      'Save a tracked .strudel/.strdl file and confirm the patterns tree refreshes its git marker without a manual R',
    ],
    check: 'local markers and previews are bounded; diagnostics cover open buffers only',
  },
  {
    id: 'S022-focus',
    title: 'restore focus and keep the sidebar width',
    env: { OPEN: '1' },
    steps: [
      'Move the cursor into the sidebar and press q',
      'Confirm focus returns to the code window that was current before opening',
      'Reopen, then open another split and confirm the sidebar width does not shrink',
      'Press <CR> on a pattern and confirm it opens in the code window, not the sidebar',
    ],
    check: 'focus is restored on close, width is stable, and files open in the code window',
  },
  {
    id: 'S023-devicons',
    title: 'show optional file icons in the patterns tree',
    env: { OPEN: '1', SECTION: 'patterns', ICONS: '1' },
    steps: [
      'Confirm .strudel/.strdl file rows show filetype icons with their highlight colours when nvim-web-devicons is installed',
      'Confirm directory rows keep their disclosure glyph and git/diagnostic markers remain visible',
      'Switch to Reference, open a category with o, and confirm method rows use the same devicons when installed; toggle "sidebar file icons" off in Settings and confirm both pattern and reference rows fall back to the built-in glyph',
      'Switch to settings, toggle "sidebar file icons", return to patterns, and confirm the built-in text glyph returns',
      'Select an icon row and confirm it opens in the code window without evaluation',
      'Press n to create a new .strudel file and d to create a new folder in the current patterns folder; confirm both appear in the tree and N still toggles relative numbers',
    ],
    check: 'file icons are optional and coloured and never evaluate; the fallback glyph still works',
  },
  {
    id: 'S024-pinned-overlays',
    title: 'keep the tab row and footer visible while scrolling',
    env: { OPEN: '1' },
    steps: [
      'In Reference, confirm the pinned header has four rows when Current is one row: tab row with selected-tab marker, ─ separator, the Current block and its closing ─ separator; a wrapped Current block grows only that block, and scrolling the catalogue leaves the overlay fixed',
      'Confirm Current appears exactly once above the closing separator, never duplicated in the scrollable rows, and relative numbers do not misalign the pinned rows',
      'Confirm the bottom two lines show a ─ separator and a right-aligned yellow "Press ? for help"; scroll the catalogue and confirm both stay visible, with no Reset Settings button in the footer',
      'Resize the sidebar to a very short window and confirm "Press ? for help" stays in view even when the separator no longer fits',
      'Click a tab in the pinned overlay and confirm the section switches without taking focus',
      'Confirm both overlays disappear with the sidebar and never hold the cursor',
    ],
    check: 'pinned header (including Current, once) and footer with the help hint stay put while content scrolls or the window shrinks, and close with the sidebar',
  },
  {
    id: 'S025-row-navigation',
    title: 'jump between useful rows with Down, Up and G',
    env: { OPEN: '1' },
    steps: [
      'In Reference, press j from the pinned header and confirm the first stop is the Controls folder, skipping the pinned Current rows, blank lines and ## headings',
      'Press k there and confirm it returns to the header',
      'Press G and confirm the cursor lands on the last useful row above the footer, not the buffer end',
      'Switch to Settings and confirm j/k skip the runtime: and visual: group labels',
      'Confirm <Left>/<Right> still move one character where there is no tab or method column',
    ],
    check: 'row navigation skips decoration in every section and stops above the footer',
  },
  {
    id: 'S026-float-dismissal',
    title: 'dismiss a float with q before closing the sidebar',
    env: { OPEN: '1' },
    steps: [
      'Press o on a closed category and confirm its method rows appear',
      'Hover a Reference row (or press K) to open the doc float, then press q and confirm the float closes but the sidebar stays open',
      'Move with <Down> and <Up> and confirm the dismissed float stays hidden during ordinary navigation',
      'Press K on the row and confirm the float reopens only on this explicit signal',
      'Switch to the Patterns tab with <Tab> or >, use p on a file row to open a preview, then press q and repeat the navigation check',
      'Switch to Sounds and repeat with a map or synth float: q dismisses only the float',
      'Press q again with no float open and confirm the sidebar closes; <Esc> also closes it',
    ],
    check: 'q dismisses floats first, K reopens them, navigation keeps them hidden, and a second q closes the sidebar',
  },
  {
    id: 'S027-method-columns',
    title: 'fit up to four reference method columns as the sidebar widens',
    env: { OPEN: '1', WIDTH: '98', COLUMNS: '120', SECTION: 'reference' },
    steps: [
      'Press o on a closed category and confirm its method rows appear',
      'Confirm the Reference catalogue renders four method columns at width 98 (resize in-session to 74 for three, 52 for two, and below 36 for the clamped narrow layout)',
      'Press <Left>/<Right> on a four-column row and confirm each press moves to the next method cell without changing rows',
      'Press <CR>, K and i with the cursor in the third or fourth column and confirm each acts on that method only',
      'Confirm long names are shortened to fit a column and hover still shows the full name',
      'Run :vertical resize 52 and confirm the row reflows to two columns; resize back to 98 and confirm four return',
    ],
    check: 'width-driven one-to-four column layout, column-aware actions and resize reflow',
  },
  {
    id: 'S028-settings-groups',
    title: 'use grouped settings, folds, hover and reset',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Confirm More Settings folds advanced rows with a disclosure glyph and a hidden-row count',
      'Toggle Hide action buttons and Zen Mode and confirm the visible rows change while Reset Settings stays last, separated and red',
      'Hover a config overview row, then press K on an editable row, and confirm the path, type, current value and explanation',
      'Toggle a boolean, pick a choice value and try an invalid number such as 0 polyphony; confirm only valid values apply',
      'Press <CR> on Reset Settings and confirm session-only edits are restored with no config file write',
    ],
    check: 'grouped settings fold, hover, validate, toggle and reset without persistence',
  },
  {
    id: 'S029-audio-device',
    title: 'pick a local audio output device',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Press <CR> on Audio Output Device and confirm a focusable float lists locally discovered sinks plus Default',
      'Move with j/k, arrows and PageUp/PageDown and confirm every row is reachable',
      'Press i, type a filter and confirm the list narrows incrementally',
      'Press <CR> on Default and confirm the override clears; select a listed device and confirm the session-only value changes',
      'Type an unmatched name and confirm it is accepted for sinks the local probe cannot see',
      'Press <Esc> or q and confirm cancellation leaves the setting unchanged',
      'Confirm no browser, network, consent or config write occurs while runtime is disabled',
    ],
    check: 'the local device picker navigates, filters, selects, clears and cancels without external effects',
  },
  {
    id: 'S030-file-preview',
    title: 'preview a pattern with p or P',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Select a file row and press p (or P) and confirm a non-focusing float previews the file',
      'Move with <Down>/<Up> and confirm the preview follows the cursor while focus stays in the sidebar',
      'Press p/P again and confirm the preview closes',
      'Move out of the sidebar and confirm the preview closes',
      'Confirm the Strudel source in the float is syntax highlighted',
      'Confirm the file is never opened or evaluated',
    ],
    check: 'p/P preview follows the cursor, toggles, highlights source and never evaluates',
  },
  {
    id: 'S031-export',
    title: 'inspect the export section without exporting',
    env: { OPEN: '1', SECTION: 'export' },
    steps: [
      'Confirm Export is the active bracketed tab and the section shows the configured directory plus wav, png and events gates from runtime.io.export; this Editing-only session keeps every gate disabled',
      'Confirm the view is bounded local data only: one directory string and three gate lines, with no file listing, network access, hidden path or buffer write',
      'Hover or press K on the directory and each gate row and confirm each float explains the gate without changing config, starting the runtime or writing a file',
      'Move the cursor over every export action row and confirm no export happens on open or selection, and no session or helper starts',
      'Press <CR> on export wav, export png and export events one at a time and confirm each reports a clear no-runtime notice (No strdl runtime session is active.) rather than creating a file or starting the runtime',
      'Press <Tab>/<S-Tab> and click the Export tab with the mouse and confirm the five-tab cycle still selects without exporting',
    ],
    check: 'bounded local export view, disabled kinds labelled, no export on open or selection, and <CR> reports a no-runtime notice',
  },
]);

/**
 * Render a checklist case into a `.strudel` buffer for manual validation.
 *
 * Emits @strdl metadata, the case title, numbered steps, the check summary, a
 * pointer to the full checklist, and a small fixed Strudel pattern so the sidebar
 * has a code buffer to act on. Pure: returns text without writing files.
 *
 * @param {ChecklistCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see ChecklistCase
 */
export function render_case_buffer(testCase) {
  const steps = (testCase.steps || []).map((step, index) => `//   ${index + 1}. ${step}`)
  return [
    `// @strdl title: Sidebar checklist ${testCase.id}`,
    '// @strdl tags: test, sidebar, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    '// Commands to validate in this case:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full checklist: tests/fixtures/sidebar/checklist.strudel',
    '// Return with :q (or :qa!) when done, then record the result in the wizard.',
    '',
    'const notes = note("<c4 e4 g4>*2").gain(0.02)',
    '',
    's("bd sd hh*2")',
    '',
  ].join('\n')
}

/**
 * Print a case's title, steps and check to stdout with a caller-supplied label.
 *
 * Called before launching Neovim and again after it closes, because Neovim's
 * alternate screen can erase the first print.
 *
 * @param {ChecklistCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @param {string} label - Heading such as NEXT CASE or TEST THIS CASE.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total, label) {
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(label)}: ${cyan(testCase.id)} — ${testCase.title}\n`)
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`)
  }
  process.stdout.write(`  ${yellow('check:')} ${testCase.check}\n`)
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * Recognises -h/--help, --list, --run, --no-launch, --resume, --only and
 * --results. This wizard has no tier or stress filters. Value-taking flags
 * consume the next argv element; an unknown flag or a missing value throws.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Options with boolean flags and nullable string values.
 * @throws {Error} On an unknown option or a missing --only/--results value.
 * @private
 */
function parseArgs(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index];
    switch (arg) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[++index]; break;
      case '--results': options.results = argv[++index]; break;
      default: throw new Error(`unknown option: ${arg}`);
    }
  }
  if (options.only === undefined || options.results === undefined) {
    throw new Error('--only and --results each require a value');
  }
  return options;
}

/**
 * Build the CLI help text.
 *
 * Lists every supported flag, the interactive response keys and the checklist
 * contract document. Pure: returns a string without writing to stdout.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/sidebar-manual.mjs [options]',
    '',
    'Walk the R-73 sidebar UX checklist and record pass/fail/skip responses.',
    'Opt-in only; never part of tests/run.sh, make check, or make verify.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list checklist case ids',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/TEST_PLAN.md for the checklist contract.',
  ].join('\n');
}

/**
 * Open a generated case buffer in a dedicated sidebar Neovim session.
 *
 * Spawns `sh scripts/sidebar-session.sh` synchronously with inherited stdio,
 * exporting STRDL_SIDEBAR_CASE and STRDL_SIDEBAR_FILE plus every `env` entry as
 * a STRDL_SIDEBAR_-prefixed variable so the child can configure the case.
 *
 * @param {ChecklistCase} testCase - Case whose id and env configure the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on spawn failure or non-zero exit,
 *   otherwise null.
 * @private
 */
function launchNeovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/sidebar-session.sh');
  /** @type {Record<string, string|undefined>} */
  const env = {
    ...process.env,
    STRDL_SIDEBAR_CASE: testCase.id,
    STRDL_SIDEBAR_FILE: file,
  };
  for (const [key, value] of Object.entries(testCase.env)) {
    env[`STRDL_SIDEBAR_${key}`] = value;
  }
  const result = spawnSync('sh', [script], { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * Reads RESULTS_DIR but does not create it; returns an empty array when it is
 * absent. Only files ending in `.jsonl` are returned, as absolute paths.
 *
 * @returns {string[]} Absolute paths of result logs, sorted ascending.
 */
export function resultFiles() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one timestamped result record to a JSONL log.
 *
 * Creates the parent directory when needed and writes a single line containing
 * the checklist version, an ISO timestamp, and the caller's fields spread last
 * so they take precedence over the defaults.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id`, `status` and `note`.
 * @returns {void}
 */
export function appendResult(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Print pass/fail/skip/note totals, failures and the results path to stdout.
 *
 * @param {Record<string, number>} totals - Response counts.
 * @param {string[]} failures - Case ids that failed, in walk order.
 * @param {string} resultsFile - Path where the results were saved.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive sidebar checklist walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the latest
 * log for passed ids, writes each case buffer into a fresh temp directory,
 * launches the sidebar session unless --no-launch, and prompts for
 * pass/fail/skip/note/relaunch/quit. Every response is appended to the JSONL
 * log; the readline interface and temp directory are closed in a finally block.
 * Quitting early returns the summary for responses recorded so far.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or --only matches no case.
 * @private
 */
async function wizard(options) {
  if (!process.stdin.isTTY) {
    throw new Error('--run needs an interactive terminal; use --list or --help instead');
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const resultsFile = options.results || join(RESULTS_DIR, `${stamp}.jsonl`);
  mkdirSync(dirname(resultsFile), { recursive: true });

  const passed = new Set();
  if (options.resume) {
    const files = options.results ? [options.results] : resultFiles().slice(-1);
    for (const file of files) {
      if (!existsSync(file)) continue;
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (!line.trim()) continue;
        const record = JSON.parse(line);
        if (record.status === 'pass') passed.add(record.case_id);
      }
    }
  }

  let cases = CASES;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }

  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];

  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-sidebar-manual-'));
  process.stdout.write(`${blue('Sidebar UX checklist:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Next-case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('The opened buffer carries the commands for the current case.\n');
  process.stdout.write('Then record the result. Checklist: docs/TEST_PLAN.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch the current case after a verdict.
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or records a skip.
       */
      const relaunchCase = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length, 'TEST THIS CASE');
          }
          return;
        }
        const problem = launchNeovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the sidebar\n`);
        // Neovim's alternate screen can erase the pre-launch print.
        print_case(testCase, index, cases.length, 'TEST THIS CASE');
      };
      print_case(testCase, index, cases.length, 'NEXT CASE');
      relaunchCase(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunchCase();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write(dim('Stopping early; results so far are saved.\n'));
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question(magenta('  note: '));
          appendResult(resultsFile, { case_id: testCase.id, status: 'note', note });
          totals.note += 1;
          continue;
        }
        if (Object.hasOwn(responses, answer)) {
          status = responses[answer];
          continue;
        }
        process.stdout.write(verdict_keys());
      }

      const note = status === 'pass' ? '' : (await prompt.question(dim('  reason (optional): '))).trim();
      appendResult(resultsFile, { case_id: testCase.id, title: testCase.title, status, ...(note ? { note } : {}) });
      totals[status] += 1;
      if (status === 'fail') failures.push(testCase.id);
    }
  } finally {
    prompt.close();
    rmSync(work_dir, { recursive: true, force: true });
  }
  return summarize(totals, failures, resultsFile);
}

/**
 * CLI entry point.
 *
 * Prints help for --help or when no action flag is given, prints the flat case
 * list for --list, and otherwise awaits the interactive wizard so callers can
 * catch rejected promises.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {Promise<void>}
 */
export async function main(argv) {
  const options = parseArgs(argv);
  if (options.help || (!options.list && !options.run)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const testCase of CASES) {
      process.stdout.write(`${cyan(testCase.id)}  ${testCase.title}\n`);
    }
    return;
  }
  await wizard(options);
}

/**
 * True when this module is executed as `node scripts/sidebar-manual.mjs`.
 *
 * Guards the side-effecting main() call so tests can import the exported
 * helpers without starting an interactive wizard.
 */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
