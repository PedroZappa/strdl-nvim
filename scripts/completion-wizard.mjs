#!/usr/bin/env node
/**
 * Progressive, human-executed checks of built-in completion-on-typing (R-116).
 *
 * Walks the real-editor boundary in escalating tiers: deterministic specs,
 * inert health, bare identifier prefixes, opt-out behavior, string/comment and
 * member-chain exclusions, LSP restart/live toggle lifecycle, and a bounded
 * typing stress case. Neovim cases open an isolated dev session on a generated
 * self-contained buffer with numbered steps and repeatable commands embedded
 * as comments. No install, download or build happens here. Case details print
 * before and after each launch, and each verdict is appended to a local JSONL
 * log. Opt-in only: never called by tests/run.sh, make check, make verify or CI.
 *
 * @module scripts.completion-wizard
 * @see docs/COMPLETION_MANUAL.md
 */
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/** Repository root, derived from this script's location. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Directory holding this walk's JSONL result logs under `tests/fixtures`. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/completion-wizard/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/completion-wizard/1';

/**
 * Parsed CLI options for the manual walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without launching a case.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter; comma-separated ids.
 * @property {string|null} tier - Tier id filter.
 * @property {string|null} results - Explicit JSONL results path.
 */

/**
 * A verdict record appended to the JSONL log.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} [title] - Human-readable case title.
 * @property {string} [tier] - Owning tier id.
 * @property {string} [status] - Recorded verdict.
 * @property {string} [note] - Optional note or failure reason.
 */

/** Shape of a tier descriptor. */
/**
 * @typedef {object} CompletionTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: deterministic baseline first, stress last. */
/** @type {ReadonlyArray<CompletionTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic spec and inert health' },
  { id: 'T2', title: 'identifier prefixes', focus: 'bare prefix trigger and opt-out' },
  { id: 'T3', title: 'exclusions', focus: 'strings, comments and member chains' },
  { id: 'T4', title: 'lifecycle', focus: 'LSP restart and live setting toggle' },
  { id: 'STRESS', title: 'stress', focus: 'rapid mixed typing with no flicker' },
]);

/**
 * One case in the completion-wizard catalog.
 *
 * @typedef {object} CompletionCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id.
 * @property {number} step - Position inside the tier.
 * @property {number} complexity - Strictly increasing escalation annotation.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string[]} shell_commands - Copyable shell commands in order.
 * @property {string[]} nvim_commands - Copyable Neovim commands in order.
 * @property {string} check - Expected-result summary printed by the wizard.
 * @property {'shell'|'nvim'} launch - How the case is launched.
 * @property {string|null} command - Repeatable shell command, if any.
 */

/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {ReadonlyArray<CompletionCase>} */
export const CASES = Object.freeze([
  {
    id: 'C001-deterministic-trigger', tier: 'T1', step: 1, complexity: 1,
    title: 'identifier trigger specs pass without a browser',
    lines: ['note("c4 e4")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm the lsp_spec trigger, throttle and exclusion cases pass',
      'Confirm no Neovim window, browser or LSP install happens',
    ],
    check: 'built-in trigger specs are green with no runtime or plugin',
    launch: 'shell',
    command: 'NO_COLOR=1 ./tests/run.sh tests/unit/lsp_spec.lua',
    shell_commands: ['NO_COLOR=1 ./tests/run.sh tests/unit/lsp_spec.lua'],
    nvim_commands: [],
  },
  {
    id: 'C002-inert-health', tier: 'T1', step: 2, complexity: 2,
    title: 'health reports completion state without starting a runtime',
    lines: ['note("c4 e4")'],
    steps: [
      'In the generated dev session, run :checkhealth strdl',
      'Read the Completion line: autotrigger=true; identifier_trigger=true',
      'Confirm no possible completion engines or overridden omnifunc are reported',
    ],
    check: 'health shows built-in completion state and no engine conflict',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':checkhealth strdl', ':q'],
  },
  {
    id: 'C003-bare-prefix', tier: 'T2', step: 1, complexity: 3,
    title: 'typing "not" opens the built-in completion menu',
    lines: ['note("c4 e4")._pianoroll()'],
    steps: [
      'Open the generated buffer in insert mode on a fresh line',
      'Type "not" slowly (one key at a time) and wait ~100 ms',
      'Confirm a popup appears containing "note" without pressing <C-x><C-o>',
      'Accept with <C-y> or dismiss with <Esc>; confirm no error or freeze',
    ],
    check: 'bare 2+ character identifier prefix triggers omnifunc completion',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':set filetype=strudel', 'i', ':q'],
  },
  {
    id: 'C004-opt-out', tier: 'T2', step: 2, complexity: 4,
    title: 'identifier_trigger=false leaves only dot and manual completion',
    lines: ['note("c4 e4")'],
    steps: [
      'In the generated dev session, run :lua require("strdl.config").set("lsp.completion.identifier_trigger", false)',
      'Enter insert mode and type "not" on a new line; no popup should auto-open',
      'Press <C-x><C-o>; confirm "note" is offered manually',
      'Re-enable with :lua require("strdl.config").set("lsp.completion.identifier_trigger", true) and confirm "not" triggers again',
    ],
    check: 'the opt-out suppresses automatic identifiers while preserving omnifunc',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':lua require("strdl.config").set("lsp.completion.identifier_trigger", false)',
      'i', ':q',
    ],
  },
  {
    id: 'C005-string-and-comment', tier: 'T3', step: 1, complexity: 5,
    title: 'strings and comments do not flash an empty menu',
    lines: ['note("c4 e4")', '// not a pattern'],
    steps: [
      'Enter insert mode inside the string argument, e.g. after "c4"',
      'Type identifier-like characters such as "not" and confirm no completion popup flashes',
      'Move to the // comment line and type "not"; confirm no popup appears',
      'Confirm the buffer text is unchanged apart from your typing',
    ],
    check: 'string and comment positions are excluded from identifier triggering',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: ['i', ':q'],
  },
  {
    id: 'C006-member-chain', tier: 'T3', step: 2, complexity: 6,
    title: 'dot trigger offers methods without a duplicate menu',
    lines: ['note("c4 e4")._pianoroll()'],
    steps: [
      'Enter insert mode at the end of line 1 and type "note("bd").g"',
      'Confirm the popup lists Pattern methods such as gain without flicker or double opening',
      'Dismiss with <Esc>; confirm no extra characters were inserted',
    ],
    check: 'member prefixes stay with the built-in dot autotrigger',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: ['i', ':q'],
  },
  {
    id: 'C007-lsp-restart', tier: 'T4', step: 1, complexity: 7,
    title: 'restarting the LSP cleans up and re-arms the trigger',
    lines: ['note("c4 e4")'],
    steps: [
      'Run :StrdlRestartLsp in the generated dev session and wait for re-attach',
      'Enter insert mode on a new line and type "not"',
      'Confirm one popup with "note" appears and no duplicate autocmd fires',
    ],
    check: 'LspDetach cleanup and re-attach leave exactly one active trigger',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlRestartLsp', 'i', ':q'],
  },
  {
    id: 'C008-session-toggle', tier: 'T4', step: 2, complexity: 8,
    title: 'session-settable toggle survives repeated edits',
    lines: ['note("c4 e4")', '$: s("bd sd")'],
    steps: [
      'Disable with :lua require("strdl.config").set("lsp.completion.identifier_trigger", false)',
      'Edit both lines in insert mode and confirm no identifier popup appears',
      'Re-enable with :lua require("strdl.config").set("lsp.completion.identifier_trigger", true)',
      'Type "not" on a fresh line and confirm the popup returns',
    ],
    check: 'the config toggle takes effect immediately without restarting Neovim',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':lua require("strdl.config").set("lsp.completion.identifier_trigger", false)',
      'i', ':q',
    ],
  },
  {
    id: 'C009-mixed-stress', tier: 'STRESS', step: 1, complexity: 9,
    title: 'rapid mixed typing stays responsive without menu flicker',
    lines: ['note("c4 e4")._pianoroll()', '// comment with not', '$: s("bd sd")'],
    steps: [
      'In insert mode, type "note(\\"bd\\").gain(0.5)" rapidly, then a comment, then a $: line',
      'Confirm no repeated popup flashing, no stuck insert mode, and no Neovim error',
      'Press <Esc> and confirm the buffer still parses and :checkhealth strdl is clean',
    ],
    check: 'throttling and deferral keep rapid editing responsive',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: ['i', ':q'],
  },
]);

/**
 * Render one case's self-contained fixture buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, repeatable commands and a focused rerun command. Pure:
 * returns text without writing files.
 *
 * @param {CompletionCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {CompletionTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  const commands = [
    '// Commands (run in order):',
    ...testCase.shell_commands.map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...testCase.nvim_commands.map((command) => `//   nvim:  ${command}`),
  ];
  return [
    ...commands,
    '',
    '// COMPLETION WIZARD: no install or download happens here',
    ...testCase.lines,
    '',
    `// @strdl title: Completion walk ${testCase.id}`,
    '// @strdl tags: test, completion, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/COMPLETION_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/completion-wizard.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {CompletionCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {CompletionTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands) {
    process.stdout.write(`  nvim:  ${command}\n`);
  }
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown flag or a missing value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    switch (argv[index]) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[++index]; break;
      case '--tier': options.tier = argv[++index]; break;
      case '--results': options.results = argv[++index]; break;
      default: throw new Error(`unknown option: ${argv[index]}`);
    }
  }
  if (options.only === undefined || options.tier === undefined || options.results === undefined) {
    throw new Error('--only, --tier and --results each require a value');
  }
  return options;
}

/**
 * Build the CLI help text.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/completion-wizard.mjs [options]',
    '',
    'Progressive human checks of built-in completion-on-typing (R-116). T1 is',
    'the deterministic baseline, T2 identifier prefixes, T3 exclusions, T4',
    'lifecycle, and STRESS rapid mixed typing. Confirm :checkhealth strdl and a',
    'published LSP before --run. Opt-in only: never part of tests/run.sh,',
    'make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/COMPLETION_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * @param {CompletionCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', /** @type {string} */ (testCase.command)], {
      cwd: REPO_ROOT, stdio: 'inherit',
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: { ...process.env, STRDL_SESSION_FILE: file, STRDL_ROOT: REPO_ROOT },
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * @returns {string[]} Absolute paths of result logs, sorted ascending.
 */
export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .map((name) => join(RESULTS_DIR, name))
    .sort();
}

/**
 * Append one verdict record to a JSONL result log.
 *
 * @param {string} file - Absolute path of the result log.
 * @param {ResultRecord} record - Verdict fields to append.
 * @returns {void}
 */
export function append_result(file, record) {
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select cases by --only, --tier and --resume.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already passed.
 * @returns {CompletionCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.tier) {
    cases = cases.filter((testCase) => testCase.tier === options.tier);
  }
  if (options.only) {
    const needles = options.only.split(',')
      .map((value) => value.trim().toLowerCase())
      .filter((value) => value.length > 0);
    cases = cases.filter((testCase) => needles.some(
      (needle) => testCase.id.toLowerCase().includes(needle),
    ));
  }
  if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  if (cases.length === 0) {
    throw new Error(`no case matches the requested filters (tier=${options.tier}, only=${options.only})`);
  }
  return [...cases];
}

/**
 * Print the final verdict summary.
 *
 * @param {Record<string, number>} totals - Counts keyed by pass, fail, skip and note.
 * @param {string[]} failures - Failed case ids.
 * @param {string} resultsFile - Absolute path of the result log.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive completion walk.
 *
 * Requires a TTY. Writes each case buffer into a fresh temp directory, runs its
 * command or opens Neovim unless --no-launch, prints case details before and
 * after, and prompts for pass/fail/skip/note/relaunch/quit. All verdicts are
 * appended to the JSONL log; the readline interface and temp directory are
 * closed in a finally block.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or no case matches a filter.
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
    const files = options.results ? [options.results] : result_files().slice(-1);
    for (const file of files) {
      if (!existsSync(file)) continue;
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (!line.trim()) continue;
        const record = JSON.parse(line);
        if (record.status === 'pass') passed.add(record.case_id);
      }
    }
  }

  const cases = select_cases(options, passed);
  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-completion-wizard-'));

  process.stdout.write(`${blue('Completion walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from deterministic specs to rapid mixed typing. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing LSP server or dev-session environment.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/COMPLETION_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Re-run the current case, or repeat its details under --no-launch.
       *
       * @param {boolean} [initial=false] - True for the first automatic launch.
       * @returns {void}
       * @private
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of launching.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_case(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if it is an environment limitation\n`);
        // The alternate screen can erase the pre-launch print.
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);

      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') {
          relaunch_case();
          continue;
        }
        if (answer === 'q' || answer === 'quit') {
          process.stdout.write(dim('Stopping early; results so far are saved.\n'));
          return summarize(totals, failures, resultsFile);
        }
        if (answer === 'n' || answer === 'note') {
          const note = await prompt.question(magenta('  note: '));
          append_result(resultsFile, { case_id: testCase.id, status: 'note', note });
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
      append_result(resultsFile, {
        case_id: testCase.id, title: testCase.title, tier: testCase.tier, status,
        ...(note ? { note } : {}),
      });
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
 * @param {string[]} argv - Arguments after the script name.
 * @returns {Promise<void>}
 */
export async function main(argv) {
  const options = parse_args(argv);
  if (options.help || (!options.list && !options.run)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const tier of TIERS) {
      process.stdout.write(`\n${blue(tier.id)} — ${bold(tier.title)} ${dim(`(${tier.focus})`)}\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${cyan(testCase.id)}  ${testCase.title}\n`);
      }
    }
    return;
  }
  await wizard(options);
}

/** True only when this module is executed directly as a Node script. */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`${red('completion-wizard:')} ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  });
}
