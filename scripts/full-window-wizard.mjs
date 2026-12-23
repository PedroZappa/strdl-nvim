#!/usr/bin/env node
/**
 * Progressive, human-executed checks of full-window visual presentation (ADR-0068).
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
 * @module scripts.full-window-wizard
 * @see docs/FULL_WINDOW_MANUAL.md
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/full-window-wizard/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/full-window-wizard/1';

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
 * @typedef {object} FullWindowTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: deterministic baseline first, stress last. */
/** @type {ReadonlyArray<FullWindowTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic gate, real engine and inert health' },
  { id: 'T2', title: 'piano and grid', focus: 'pianoroll, punchcard, wordfall, spiral, pitchwheel' },
  { id: 'T3', title: 'analyser and animate', focus: 'scope, fscope, spectrum, animate' },
  { id: 'T4', title: 'composition and Hydra', focus: 'global call, inline separation and Hydra background' },
  { id: 'T5', title: 'lifecycle', focus: 'stop, re-evaluation and visual toggle' },
  { id: 'STRESS', title: 'stress', focus: 'rapid edits and re-evaluations across methods' },
]);

/**
 * One case in the full-window wizard catalog.
 *
 * @typedef {object} FullWindowCase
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

const BASE_STEPS = [
  'In the generated dev session, run :StrdlVisual on and :StrdlGo',
  'Watch the whole Neovim window behind the code text for the full-window frame',
  'Confirm text stays readable and no separate visual window or text fallback appears',
];

/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {ReadonlyArray<FullWindowCase>} */
export const CASES = Object.freeze([
  {
    id: 'FW001-deterministic-gate', tier: 'T1', step: 1, complexity: 1,
    title: 'deterministic and real-engine checks pass',
    lines: ['note("c4 e4").pianoroll()'],
    steps: [
      'Run both shell commands from the command block in a separate terminal',
      'Confirm the deterministic specs and real full-window check pass',
      'confirm no browser window, install or network fetch is triggered by the wizard',
    ],
    check: 'deterministic gate and all real full-window methods pass',
    launch: 'shell',
    command: 'NO_COLOR=1 make verify && make real-full-window && make real-engine-hydra',
    shell_commands: ['NO_COLOR=1 make verify && make real-full-window && make real-engine-hydra'],
    nvim_commands: [],
  },
  {
    id: 'FW002-inert-health', tier: 'T1', step: 2, complexity: 2,
    title: 'health reports image-only inline and background presentation',
    lines: ['note("c4 e4")'],
    steps: [
      'In the generated dev session, run :checkhealth strdl',
      'Read the Visual mode line: image-only inline and full-window background (ADR-0060/0068); no text fallback',
      'Confirm vim.ui.img is available and no WARN line blocks visuals',
    ],
    check: 'health matches ADR-0044/0060/0068 with no text fallback claim',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':checkhealth strdl', ':q'],
  },
  ...[
    ['pianoroll', 'note("c4 e4 g4 b4").pianoroll({ cycles: 4 })'],
    ['punchcard', 'note("bd sd hh*2").punchcard()'],
    ['wordfall', 'note("c4 e4 g4").wordfall()'],
    ['spiral', 'note("c4 e4 g4").spiral()'],
    ['pitchwheel', 'note("c4 eb4 g4").pitchwheel()'],
  ].map(([method, code], index) => ({
    id: `FW${String(index + 3).padStart(3, '0')}-${method}`, tier: 'T2', step: index + 1, complexity: index + 3,
    title: `${method}() fills the window behind the text`,
    lines: [code],
    steps: [
      ...BASE_STEPS.slice(0, 2),
      `Confirm the ${method} visual fills the window and changes over time while playing`,
      'Record a skip only for an unsupported terminal or missing LSP/runtime',
    ],
    check: `${method}() renders a full-window background PNG with readable buffer text`,
    launch: /** @type {'nvim'} */ ('nvim'), command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':q'],
  })),
  ...[
    ['scope', 'note("c4 e4 g4").scope()'],
    ['fscope', 'note("c4 e4 g4").fscope()'],
    ['spectrum', 'note("c4 e4 g4").spectrum()'],
    ['animate', 'note("c4 e4").animate({ smear: 0.5 })'],
  ].map(([method, code], index) => ({
    id: `FW${String(index + 8).padStart(3, '0')}-${method}`, tier: 'T3', step: index + 1, complexity: index + 8,
    title: `${method}() full-window analyser or animation frame`,
    lines: [code],
    steps: [
      ...BASE_STEPS.slice(0, 2),
      `With audio granted, confirm ${method}() reacts to sound or advances over time`,
      'Note any fidelity difference from the web REPL (spectrum waterfall, analyser resolution)',
    ],
    check: `${method}() renders a full-window background frame without errors`,
    launch: /** @type {'nvim'} */ ('nvim'), command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':q'],
  })),
  {
    id: 'FW012-global-composition', tier: 'T4', step: 1, complexity: 12,
    title: 'global pianoroll(expr) and chained transforms still compose',
    lines: ['pianoroll(note("c4 e4 g4").gain(0.5))'],
    steps: [
      ...BASE_STEPS.slice(0, 2),
      'Confirm audible notes still play with the gain applied',
      'Confirm no extra underscores or syntax errors appear in the buffer',
    ],
    check: 'global call preserves pattern composition and full-window frame',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':q'],
  },
  {
    id: 'FW013-inline-stays-inline', tier: 'T4', step: 2, complexity: 13,
    title: 'underscore-prefixed _pianoroll() remains inline',
    lines: ['note("c4 e4 g4")._pianoroll()'],
    steps: [
      'Run :StrdlVisual on and :StrdlGo in the generated dev session',
      'Confirm a small 500x60-style frame appears under the code line, not full-window',
      'Confirm the background from any earlier full-window eval is cleared',
    ],
    check: 'inline underscore widget and full-window background are distinct',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':q'],
  },
  {
    id: 'FW014-hydra-background', tier: 'T4', step: 3, complexity: 14,
    title: 'Hydra full-window background keeps working',
    lines: ['await initHydra({ detectAudio: false });', 'osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'In the generated dev session, run :StrdlVisual on and :StrdlGo',
      'Confirm the initHydra line installs upstream osc/o0 globals locally',
      'Select the background presentation with :StrdlVisual hydra background',
      'Confirm a window-sized Hydra frame renders behind the code text and changes over time',
      'Confirm q or :StrdlVisual off clears it without touching buffer text',
    ],
    check: 'Hydra background (ADR-0060) renders and cleans up alongside draw backgrounds',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlVisual hydra background', ':q'],
  },
  {
    id: 'FW015-stop-cleanup', tier: 'T5', step: 1, complexity: 15,
    title: 'stop and panic clear the full-window background',
    lines: ['note("c4 e4 g4").pianoroll()'],
    steps: [
      'Run :StrdlVisual on and :StrdlGo, then :StrdlStop (or <leader>sS)',
      'Confirm the full-window frame disappears and no new frames arrive while stopped',
      'Re-run :StrdlGo and confirm the frame returns cleanly',
    ],
    check: 'stop clears background frames and re-eval restores them',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'FW016-switch-method', tier: 'T5', step: 2, complexity: 16,
    title: 'switching methods replaces the previous background',
    lines: ['note("c4 e4 g4").pianoroll()', '// edit to .spiral() between evaluations'],
    steps: [
      'Run :StrdlVisual on and :StrdlGo with pianoroll()',
      'Edit the line to .spiral() and re-evaluate with :StrdlEval',
      'Confirm the spiral frame replaces the piano-roll frame with no ghost image',
    ],
    check: 'one active full-window frame per evaluation with clean replacement',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlEval', ':q'],
  },
  {
    id: 'FW017-visual-off', tier: 'T5', step: 3, complexity: 17,
    title: 'disabling visuals leaves audio intact and no background',
    lines: ['note("c4 e4 g4").pianoroll()'],
    steps: [
      'Run :StrdlGo with visuals on, then :StrdlVisual off',
      'Confirm the full-window frame clears and one non-modal notice may appear',
      'Confirm audio continues without error and :StrdlVisual on restores frames',
    ],
    check: 'visual gate is authoritative; audio is unaffected by disabling visuals',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlVisual off', ':q'],
  },
  {
    id: 'FW018-mixed-stress', tier: 'STRESS', step: 1, complexity: 18,
    title: 'rapid edits and re-evaluations across methods stay responsive',
    lines: [
      'note("c4 e4 g4").pianoroll()',
      '// quickly switch to .punchcard(), .scope(), .spiral(), .animate()',
    ],
    steps: [
      'In insert mode, edit through several full-window method names and evaluate repeatedly',
      'Confirm no stale background, frozen editor, stuck rAF loop or Neovim error',
      'Run :StrdlPanic and confirm all visual frames clear',
    ],
    check: 'throttled bounded frames and teardown keep rapid editing responsive',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlPanic', ':q'],
  },
]);

/**
 * Render one case's self-contained fixture buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, repeatable commands and a focused rerun command. Pure:
 * returns text without writing files.
 *
 * @param {FullWindowCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {FullWindowTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    `// @strdl title: Full-window walk ${testCase.id}`,
    '// @strdl tags: test, completion, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/FULL_WINDOW_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/full-window-wizard.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {FullWindowCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {FullWindowTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/full-window-wizard.mjs [options]',
    '',
    'Progressive human checks of full-window visual presentation (ADR-0068). T1 is',
    'the deterministic baseline, T2 piano and grid, T3 analyser and animate, T4',
    'composition and Hydra, T5 lifecycle, and STRESS rapid mixed typing. Confirm',
    ':checkhealth strdl and a published LSP before --run. Opt-in only: never part',
    'of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '  --tier <id>         restrict to one tier (T1..T5 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/FULL_WINDOW_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * @param {FullWindowCase} testCase - Case to launch.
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
 * @returns {FullWindowCase[]} Selected cases in catalog order.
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
 * Run the interactive full-window walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-full-window-wizard-'));

  process.stdout.write(`${blue('Full-window walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from deterministic specs to rapid mixed typing. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing LSP server or dev-session environment.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/FULL_WINDOW_MANUAL.md\n\n');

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
          append_result(resultsFile, {
            case_id: testCase.id, status: 'note', note,
            title: testCase.title, tier: testCase.tier,
          });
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
    process.stderr.write(`${red('full-window-wizard:')} ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  });
}
