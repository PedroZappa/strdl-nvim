#!/usr/bin/env node
// Interactive response wizard for the R-73 sidebar manual UX checklist.
// Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
// See docs/TEST_PLAN.md (Native resource sidebar) for the checklist contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/sidebar-manual/results');
export const CHECKLIST_VERSION = 'strdl/sidebar-manual/1';

export const CASES = Object.freeze([
  {
    id: 'S001-open',
    title: 'open on the right without taking focus',
    env: {},
    steps: [
      'Run :StrdlSidebar',
      'Confirm a right-hand strdl://sidebar window opens and focus stays in the code buffer',
      'Move into the sidebar, press ? and confirm a keybind float opens; q closes it',
      'Confirm the source buffer is unchanged and no default mapping was added',
    ],
    check: 'right-hand window, no focus change, source buffer untouched',
  },
  {
    id: 'S002-word-popup',
    title: 'show a reference word popup',
    env: {},
    steps: [
      'Run :StrdlSidebar note',
      'Confirm the full sidebar does not open',
      'Confirm a compact popup appears in the bottom right with note detail',
      'Move the cursor or press q and confirm the popup closes',
    ],
    check: 'word argument shows only a compact popup and never opens the full sidebar',
  },
  {
    id: 'S003-detail',
    title: 'hover previews the doc; <CR> opens it in the code window',
    env: { OPEN: '1' },
    steps: [
      'Move the cursor onto a Reference row and confirm the immediate hover previews the full doc',
      'Confirm long example lines wrap inside the float instead of being cropped',
      'Press <CR> and confirm the full doc opens in the code window and q returns to the sidebar',
    ],
    check: 'hover previews the full doc, floats wrap, and <CR> opens the doc in the code window',
  },
  {
    id: 'S004-resources',
    title: 'use current resource links',
    env: { OPEN: '1' },
    steps: [
      'Inspect Resources: Inline visuals and Image backend setup are present',
      'Confirm no retired :StrdlVisual command is listed',
      'Press <CR> on Inline visuals and confirm image-only guidance',
      'Press <CR> on Image backend setup and confirm it matches ADR-0041',
    ],
    check: 'no retired visual command; both guides use the image-only contract',
  },
  {
    id: 'S005-example',
    title: 'insert an example at the code cursor without evaluating',
    env: { OPEN: '1', PIN: 'note' },
    steps: [
      'Move the cursor onto a Reference row and press i',
      'Confirm the example is inserted at the code cursor as one undo block',
      'Confirm no evaluation, no audio, and no autoplay consent is granted',
    ],
    check: 'example inserts into the code buffer as one undo block and never auto-evaluates',
  },
  {
    id: 'S006-filter',
    title: 'filter the reference catalogue',
    env: { OPEN: '1' },
    steps: [
      'Press / and enter gain',
      'Confirm filter: gain is shown and non-matching entries are hidden',
      'Confirm output stays bounded, then clear the filter with / and Enter',
    ],
    check: 'bounded filtered results and a working clear path',
  },
  {
    id: 'S007-follow',
    title: 'follow the cursor only for known words',
    env: { FOLLOW: '1' },
    steps: [
      'Run :StrdlSidebar to open the sidebar',
      'Place the cursor on note in the code buffer and wait for the debounce',
      'Confirm Current updates to note',
      'Move to a word with no reference entry and confirm Current does not change',
    ],
    check: 'debounced update only for resolved Strudel words',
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
      'Confirm the top row shows patterns, sounds, reference, console, settings',
      'Press 1-5 and <Tab> to switch; confirm the active tab is bracketed',
      'Press > and < to step forward and backward through sections, wrapping at the ends',
      'Press <Tab> then <S-Tab> and confirm forward then backward section movement',
      'Click a tab with the mouse and confirm the section changes',
      'Confirm focus stays in the code buffer throughout',
    ],
    check: 'all tabs reachable by key, Tab, <, >, and click without stealing focus',
  },
  {
    id: 'S012-patterns',
    title: 'open a pattern without evaluating',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm trusted .strudel/.strdl files appear under the Patterns section',
      'Press <CR> on a file row and confirm the file opens in a buffer',
      'Return to the sidebar, press S on a file row and confirm it opens in a vertical split',
      'Confirm nothing was evaluated and no audio started',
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
      'Press <CR> on a sound row and confirm a scratch buffer opens with s("name")',
      'Confirm no evaluation occurred',
    ],
    check: 'local bank plus display-only network map names; selection never fetches or evaluates',
  },
  {
    id: 'S014-console',
    title: 'read the console section',
    env: { OPEN: '1', SECTION: 'console' },
    steps: [
      'Confirm status, recent logs, advisory counters, and event schemas render',
      'Press R and confirm the section refreshes in place',
      'Confirm no command evaluations or config changes were triggered',
    ],
    check: 'console aggregates read-only runtime data and refreshes',
  },
  {
    id: 'S015-settings',
    title: 'edit settings and use a safe action',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Confirm config values and editable settings render',
      'Press <CR> on a boolean setting (for example inline visuals) and confirm it flips',
      'Press <CR> on sidebar width, enter 52, and confirm the sidebar resizes',
      'Press <CR> on mute / unmute and confirm the action applies',
      'Confirm no project config file or setup options were written',
    ],
    check: 'settings toggle or prompt, validate, apply, and stay session-only',
  },
  {
    id: 'S016-hover',
    title: 'show LSP-style hover details',
    env: { OPEN: '1' },
    steps: [
      'Move the cursor onto a reference row; the hover appears immediately',
      'Confirm the hover sits to the left of the sidebar, not on top of it',
      'Confirm it shows the method description, params, aliases, and examples',
      'Move to a tab or another row and confirm the hover follows the cursor',
      'Confirm the hover never takes focus and closes when leaving the sidebar',
    ],
    check: 'hover renders row-specific details without stealing focus',
  },
  {
    id: 'S017-resize',
    title: 'resize the sidebar like a normal window',
    env: { OPEN: '1' },
    steps: [
      'Confirm the sidebar is a right-hand vertical split, not a fixed float',
      'Run :vertical resize 60 and confirm the window widens',
      'Use <C-w>>, <C-w><, or + / - inside the sidebar and confirm it resizes',
      'Drag the split border with the mouse and confirm the width follows',
    ],
    check: 'normal resize commands and mouse drags change the sidebar width',
  },
  {
    id: 'S018-reference-picker',
    title: 'search reference entries with the picker',
    env: {},
    steps: [
      'Run :StrdlReference',
      'Confirm the reference picker opens (Telescope when installed, vim.ui.select otherwise)',
      'Confirm the preview shows the method detail, not Strudel code',
      'Type note to filter, then press <C-i> and confirm the first example is inserted at the cursor',
    ],
    check: 'picker previews reference info and inserts an example via <C-i>',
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
      'Press h to collapse and l to expand the same directory',
      'Press <Tab> and confirm it still switches tabs, not the tree',
      'Select a file and confirm it opens in the code buffer without evaluation',
    ],
    check: 'expand/collapse works, <Tab> still switches tabs, and files never evaluate',
  },
  {
    id: 'S021-extras',
    title: 'read local markers and preview a pattern',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm file rows show a text icon and any local git marker (M/A/?)',
      'Confirm no network fetch or audio consent happens in this section',
      'Hover a file and confirm the first lines preview in the existing hover',
      'Confirm diagnostics markers appear only for buffers that actually have diagnostics',
    ],
    check: 'markers are local and bounded; diagnostics cover open buffers only',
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
      'Switch to settings, toggle "sidebar file icons", return to patterns, and confirm the built-in text glyph returns',
      'Select an icon row and confirm it opens in the code window without evaluation',
    ],
    check: 'file icons are optional and coloured and never evaluate; the fallback glyph still works',
  },
]);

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

function print_case(testCase, index, total, label) {
  process.stdout.write(`\n[${index + 1}/${total}] ${label}: ${testCase.id} — ${testCase.title}\n`)
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`)
  }
  process.stdout.write(`  check: ${testCase.check}\n`)
}

function parseArgs(argv) {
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

function launchNeovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/sidebar-session.sh');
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

export function resultFiles() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

export function appendResult(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\nResult: ${totals.pass} pass, ${totals.fail} fail, ${totals.skip} skip, ${totals.note} note\n`);
  if (failures.length > 0) process.stdout.write(`Failures: ${failures.join(', ')}\n`);
  process.stdout.write(`Saved: ${resultsFile}\n`);
}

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
    cases = cases.filter((testCase) => testCase.id.includes(options.only));
    if (cases.length === 0) throw new Error(`no case matches --only ${options.only}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }

  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];

  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-sidebar-manual-'));
  process.stdout.write(`Sidebar UX checklist: ${cases.length} case(s)\n`);
  process.stdout.write(`Results: ${resultsFile}\n`);
  process.stdout.write('Next-case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('The opened buffer carries the commands for the current case.\n');
  process.stdout.write('Then record the result. Checklist: docs/TEST_PLAN.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      const relaunchCase = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write('  --no-launch: case details repeated instead of opening Neovim.\n');
            print_case(testCase, index, cases.length, 'TEST THIS CASE');
          }
          return;
        }
        const problem = launchNeovim(testCase, file);
        if (problem) process.stdout.write(`  WARN:  ${problem}; record skip if unrelated to the sidebar\n`);
        // Neovim's alternate screen can erase the pre-launch print.
        print_case(testCase, index, cases.length, 'TEST THIS CASE');
      };
      print_case(testCase, index, cases.length, 'NEXT CASE');
      relaunchCase(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question('  [p]ass/[f]ail/[s]kip/[n]ote/[r]elaunch/[q]uit: ')).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunchCase();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write('Stopping early; results so far are saved.\n');
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question('  note: ');
          appendResult(resultsFile, { case_id: testCase.id, status: 'note', note });
          totals.note += 1;
          continue;
        }
        if (Object.hasOwn(responses, answer)) {
          status = responses[answer];
          continue;
        }
        process.stdout.write('  Enter p, f, s, n, r, or q.\n');
      }

      const note = status === 'pass' ? '' : (await prompt.question('  reason (optional): ')).trim();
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

export async function main(argv) {
  const options = parseArgs(argv);
  if (options.help || (!options.list && !options.run)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const testCase of CASES) {
      process.stdout.write(`${testCase.id}  ${testCase.title}\n`);
    }
    return;
  }
  await wizard(options);
}

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
