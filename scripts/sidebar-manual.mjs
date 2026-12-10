#!/usr/bin/env node
// Interactive response wizard for the R-73 sidebar manual UX checklist.
// Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
// See docs/TEST_PLAN.md (Native resource sidebar) for the checklist contract.

import { appendFileSync, existsSync, mkdirSync, readFileSync, readdirSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/sidebar-manual/results');
export const CHECKLIST_FILE = join(REPO_ROOT, 'tests/fixtures/sidebar/checklist.strudel');
export const CHECKLIST_VERSION = 'strdl/sidebar-manual/1';

export const CASES = Object.freeze([
  {
    id: 'S001-open',
    title: 'open on the right without taking focus',
    env: {},
    steps: [
      'Run :StrdlReference',
      'Confirm a right-hand strdl://sidebar window opens and focus stays in the code buffer',
      'Confirm the source buffer is unchanged and no default mapping was added',
    ],
    check: 'right-hand window, no focus change, source buffer untouched',
  },
  {
    id: 'S002-pin',
    title: 'pin a reference word',
    env: { OPEN: '1' },
    steps: [
      'Run :StrdlReference note',
      'Confirm the Current section shows the pinned word with signature and an example',
      'Run :StrdlReference with no word and confirm Current clears',
    ],
    check: 'pin and clear update Current without editing the source buffer',
  },
  {
    id: 'S003-detail',
    title: 'open bounded reference detail',
    env: { OPEN: '1' },
    steps: [
      'Move the cursor onto a Reference row and press <CR>',
      'Confirm a bounded detail window opens for that function',
      'Press q or <Esc> and confirm it closes without evaluating anything',
    ],
    check: 'detail opens and closes; no evaluation and no buffer mutation',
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
    title: 'copy an example without evaluating',
    env: { OPEN: '1', PIN: 'note' },
    steps: [
      'Move the cursor onto a Reference row and press i',
      'Confirm the example opens in a scratch buffer with filetype strudel',
      'Confirm no evaluation, no audio, and no change to the composition buffer',
    ],
    check: 'example opens as scratch content and never auto-evaluates',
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
      'Run :StrdlReference to open the sidebar',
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
      'Reopen with :StrdlReference, then close with :close',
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
      'Click a tab with the mouse and confirm the section changes',
      'Confirm focus stays in the code buffer throughout',
    ],
    check: 'all tabs reachable by key, Tab, and click without stealing focus',
  },
  {
    id: 'S012-patterns',
    title: 'open a pattern without evaluating',
    env: { OPEN: '1', SECTION: 'patterns' },
    steps: [
      'Confirm trusted .strudel/.strdl files appear under the Patterns section',
      'Press <CR> on a file row and confirm the file opens in a buffer',
      'Confirm nothing was evaluated and no audio started',
    ],
    check: 'file list is bounded and selection never evaluates',
  },
  {
    id: 'S013-sounds',
    title: 'use the offline sound bank',
    env: { OPEN: '1', SECTION: 'sounds' },
    steps: [
      'Confirm local sample files and offline synth names are listed',
      'Confirm network sample maps are explicitly not listed',
      'Press <CR> on a sound row and confirm a scratch buffer opens with s("name")',
      'Confirm no evaluation, network call, or consent prompt occurred',
    ],
    check: 'sounds stays local and selects into scratch content only',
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
    title: 'read settings and use a safe toggle',
    env: { OPEN: '1', SECTION: 'settings' },
    steps: [
      'Confirm config values render as read-only text',
      'Press <CR> on mute / unmute and confirm the toggle applies',
      'Confirm no project config file or setup options were written',
    ],
    check: 'settings exposes only existing toggles and performs no config mutation',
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
]);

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
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [q]uit.',
    'See docs/TEST_PLAN.md for the checklist contract.',
  ].join('\n');
}

function launchNeovim(testCase) {
  const script = join(REPO_ROOT, 'scripts/sidebar-session.sh');
  const env = {
    ...process.env,
    STRDL_SIDEBAR_CASE: testCase.id,
    STRDL_SIDEBAR_FILE: CHECKLIST_FILE,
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

  process.stdout.write(`Sidebar UX checklist: ${cases.length} case(s)\n`);
  process.stdout.write(`Results: ${resultsFile}\n`);
  process.stdout.write('Run each case in Neovim; its exact commands are in the buffer comments.\n');
  process.stdout.write('Then record the result. Checklist: docs/TEST_PLAN.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      process.stdout.write(`[${index + 1}/${cases.length}] ${testCase.id} — ${testCase.title}\n`);
      for (const step of testCase.steps) {
        process.stdout.write(`  ${step}\n`);
      }
      process.stdout.write(`  check: ${testCase.check}\n`);
      if (!options.noLaunch) {
        const problem = launchNeovim(testCase);
        if (problem) process.stdout.write(`  WARN:  ${problem}; record skip if unrelated to the sidebar\n`);
      }

      let status = null;
      while (status === null) {
        const answer = (await prompt.question('  [p]ass/[f]ail/[s]kip/[n]ote/[q]uit: ')).trim().toLowerCase();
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
        process.stdout.write('  Enter p, f, s, n, or q.\n');
      }

      const note = status === 'pass' ? '' : (await prompt.question('  reason (optional): ')).trim();
      appendResult(resultsFile, { case_id: testCase.id, title: testCase.title, status, ...(note ? { note } : {}) });
      totals[status] += 1;
      if (status === 'fail') failures.push(testCase.id);
    }
  } finally {
    prompt.close();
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
