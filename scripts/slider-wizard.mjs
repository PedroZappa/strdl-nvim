#!/usr/bin/env node
/**
 * Opt-in interactive human wizard for editor-side live slider controls.
 *
 * Escalates from deterministic baseline and toggle checks through single,
 * bounded, custom-range, multi-slider, visual coexistence, lifecycle and rapid
 * adjustment cases. Each case opens a self-contained fixture in the controlled
 * dev session and records operator verdicts in a local JSONL log. Strictly
 * opt-in: never called by tests/run.sh, make check, make verify or CI.
 *
 * Usage: node scripts/slider-wizard.mjs --run
 *
 * @module scripts.slider-wizard
 */

import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync, appendFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createInterface } from 'node:readline/promises';
import { bold, cyan, dim, magenta, verdict_keys, verdict_prompt } from './wizard-colors.mjs';

/** Absolute repository root used as the working directory for launches. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Directory holding local operator verdict logs. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/slider-wizard/results');
/** Version stamped on every JSONL verdict record. */
export const CHECKLIST_VERSION = 'strdl/slider-wizard/1';

/** @typedef {object} SliderTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: baseline first, stress last. */
/** @type {ReadonlyArray<SliderTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic gate, toggle and health' },
  { id: 'T2', title: 'single slider', focus: 'defaults, step bounds and custom ranges' },
  { id: 'T3', title: 'composition', focus: 'multiple sliders, visuals and non-code masking' },
  { id: 'T4', title: 'lifecycle', focus: 'disable toggle, stop, re-eval and panic' },
  { id: 'STRESS', title: 'stress', focus: 'rapid adjustments and repeated evaluation' },
]);

/** @typedef {object} SliderCase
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
 * @property {Record<string, string>} [env] - Extra dev-session environment flags.
 */

/** @typedef {object} WizardOptions
 * @property {boolean} help - Print usage and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Repeat details without launching a case.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Comma-separated case id substrings.
 * @property {string|null} tier - Single tier id to run.
 * @property {string|null} results - Explicit result JSONL path.
 */

/** @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} [title] - Human-readable case title.
 * @property {string} [tier] - Owning tier id.
 * @property {'pass'|'fail'|'skip'|'note'} status - Operator verdict.
 * @property {string} [note] - Optional reason or note.
 */

const START_STEPS = [
  'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
  'Place the cursor on a line with slider(...) and read the inline extmark bar',
];

/** Frozen wizard case catalog with strictly increasing complexity. */
/** @type {ReadonlyArray<SliderCase>} */
export const CASES = Object.freeze([
  {
    id: 'SL001-baseline-gate', tier: 'T1', step: 1, complexity: 1,
    title: 'deterministic gate and real hidden-engine slider probe',
    lines: ['note("c4").gain(slider(0.5, 0, 1))'],
    steps: [
      'Confirm the shell commands pass before human cases begin',
      'Confirm no browser window, install or network fetch is triggered by the wizard',
    ],
    check: 'deterministic gate and real checks pass',
    launch: 'shell',
    command: 'NO_COLOR=1 make verify && make real-full-window && STRDL_REAL_AUDIO=1 make real-audio-consent',
    shell_commands: ['NO_COLOR=1 make verify && make real-full-window && STRDL_REAL_AUDIO=1 make real-audio-consent'],
    nvim_commands: [],
  },
  {
    id: 'SL002-toggle-and-health', tier: 'T1', step: 2, complexity: 2,
    title: ':StrdlSlider toggles controls and health stays clean',
    lines: ['note("c4").gain(slider(0.5, 0, 1))'],
    steps: [
      'Run :StrdlSlider and confirm the extmark bar disappears',
      'Run :StrdlSlider again and confirm the bar returns',
      'Run :checkhealth strdl and confirm no slider-related WARN or ERROR',
    ],
    check: ':StrdlSlider toggles extmarks without buffer edits and health is clean',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlSlider', ':StrdlSlider', ':checkhealth strdl', ':q'],
  },
  {
    id: 'SL003-single-defaults', tier: 'T2', step: 1, complexity: 3,
    title: 'single slider adjusts live with <Right>/<Left>',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1))'],
    steps: [
      ...START_STEPS,
      'Confirm the bar shows 0.5 and buffer text is unchanged',
      'Press <Right> and confirm the bar and audible gain rise to 0.6 without restarting the set',
      'Press <Left> and confirm the bar returns to 0.5',
    ],
    check: 'live value changes without re-evaluation and no buffer text changes',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL004-step-and-bounds', tier: 'T2', step: 2, complexity: 4,
    title: 'explicit step and [min, max] clamping',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1, 0.1))'],
    steps: [
      ...START_STEPS,
      'Press <Right> twice and confirm 0.5 -> 0.6 -> 0.7',
      'Press <C-Right> repeatedly and confirm clamping at 1',
      'Press <C-Left> repeatedly and confirm clamping at 0',
    ],
    check: 'step size, 10x modifier and clamping behave as documented',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL005-custom-range', tier: 'T2', step: 3, complexity: 5,
    title: 'custom negative range and step',
    lines: ['note("c4 e4").lpf(slider(500, 100, 4000, 100))'],
    steps: [
      ...START_STEPS,
      'Confirm the initial bar shows 500 within [100, 4000]',
      'Press <Right> and <C-Right>, confirm the filter cutoff and bar change live',
      'Confirm no syntax error or buffer mutation',
    ],
    check: 'non-default range, unit and step are honored live',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL006-two-sliders', tier: 'T3', step: 1, complexity: 6,
    title: 'two sliders on separate lines stay independent',
    lines: [
      's("bd sd").gain(slider(0.4, 0, 1))',
      'note("c4 e4").lpf(slider(800, 100, 4000, 100))',
    ],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Confirm two distinct extmark bars, one on each slider line',
      'Adjust the first line and confirm only its bar and its parameter change',
      'Move to the second line and adjust it independently',
    ],
    check: 'stable buffer-derived ids keep multiple sliders independent',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL007-slider-with-visuals', tier: 'T3', step: 2, complexity: 7,
    title: 'slider control coexists with a full-window visual',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1)).pianoroll()'],
    steps: [
      'In the generated dev session, run :StrdlVisual on and :StrdlGo',
      'Confirm the pianoroll background and slider extmark are both visible',
      'Adjust the slider and confirm the audio responds without visual flicker',
    ],
    check: 'slider extmark and background presentation coexist cleanly',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlVisual on', ':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL008-comments-and-strings', tier: 'T3', step: 3, complexity: 8,
    title: 'slider calls in comments and strings are ignored',
    lines: [
      '// slider(0.9, 0, 1)',
      "const masked = 'a.slider(0.3)'",
      'note("c4 e4").gain(slider(0.5, 0, 1))',
    ],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Confirm exactly one extmark bar appears, on the third line',
      'Adjust it and confirm only the real slider responds',
    ],
    check: 'non-code masking prevents phantom slider controls',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL009-text-change-refresh', tier: 'T4', step: 3, complexity: 9,
    title: 'extmarks follow live text edits without re-evaluation',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1, 0.1))'],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Edit the slider value or delete the slider call directly in the buffer',
      'Confirm the inline extmark bar updates or disappears immediately on TextChanged, with no :StrdlEval',
    ],
    check: 'TextChanged / TextChangedI keep extmarks synchronized with buffer text',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL010-nearest-column', tier: 'T4', step: 4, complexity: 10,
    title: 'two sliders on one row choose the nearest cursor column',
    lines: [
      'note("c4 e4").gain(slider(0.2, 0, 1, 0.1)).lpf(slider(0.8, 100, 4000, 100))',
    ],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Place the cursor inside the first slider(...) and press <Right>; confirm only the first bar advances',
      'Place the cursor inside the second slider(...) and press <Right>; confirm only the second bar advances',
    ],
    check: 'shared-line sliders resolve by nearest column with a deterministic leftmost tie',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
  },
  {
    id: 'SL011-opt-in-mouse-drag', tier: 'T4', step: 5, complexity: 11,
    title: 'opt-in mouse dragging moves a slider without editing text',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1, 0.1))'],
    steps: [
      'Confirm the generated dev session started with STRDL_SESSION_SLIDER_MOUSE=1 (visual.slider.mouse = true)',
      'Run :StrdlGo, then drag across the virtual-text slider bar at the end of the line with the left mouse button',
      'Confirm the bar and audio follow the drag while buffer text stays unchanged; click away to verify normal cursor placement',
    ],
    check: 'visual.slider.mouse = true enables bounded drag; default remains off',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':q'],
    env: { STRDL_SESSION_SLIDER_MOUSE: '1' },
  },
  {
    id: 'SL012-disable-and-reenable', tier: 'T4', step: 6, complexity: 12,
    title: 'disabling slider controls leaves audio intact',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1))'],
    steps: [
      ...START_STEPS,
      'Run :lua require("strdl.slider").set_enabled(false) and confirm extmarks clear',
      'Press <Right> on the slider line and confirm normal cursor movement and intact audio',
      'Run :StrdlSlider and confirm the bar returns with the last value',
    ],
    check: 'opt-out clears controls without affecting playback or buffer text',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':lua require("strdl.slider").set_enabled(false)', ':StrdlSlider', ':q'],
  },
  {
    id: 'SL013-stop-and-reeval', tier: 'T4', step: 7, complexity: 13,
    title: 'stop, panic and re-evaluation preserve slider state',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1))'],
    steps: [
      ...START_STEPS,
      'Press <Right> to 0.6, then run :StrdlStop and confirm audio stops cleanly',
      'Run :StrdlGo again and confirm the bar still shows 0.6 and no duplicate bar appears',
      'Run :StrdlPanic and confirm cleanup without errors in :StrdlLogs',
    ],
    check: 'lifecycle transitions keep one current bar and no stale placements',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':StrdlGo', ':StrdlPanic', ':q'],
  },
  {
    id: 'SL014-rapid-adjust-stress', tier: 'STRESS', step: 1, complexity: 14,
    title: 'rapid adjustments and repeated evaluations stay responsive',
    lines: ['note("c4 e4").gain(slider(0.5, 0, 1, 0.05))'],
    steps: [
      ...START_STEPS,
      'Press <Right> / <Left> / <C-Right> at least 20 times in quick succession',
      'Run :StrdlEval repeatedly between adjustments',
      'Confirm no errors in :StrdlLogs, no duplicate bars and unchanged buffer text',
    ],
    check: 'coalesced slider updates and extmarks survive rapid input',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlEval', ':StrdlEval', ':StrdlPanic', ':q'],
  },
]);

/**
 * Render one case's self-contained fixture buffer.
 *
 * Pure: returns text without writing files.
 *
 * @param {SliderCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {SliderTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    '// Commands (run in order):',
    ...testCase.shell_commands.map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...testCase.nvim_commands.map((command) => `//   nvim:  ${command}`),
    ...Object.entries(testCase.env || {}).map(([key, value]) =>
      `//   env:   ${key}=${value}`),
    '',
    '// SLIDER WIZARD: no install or download happens here',
    ...testCase.lines,
    '',
    `// @strdl title: Slider walk ${testCase.id}`,
    '// @strdl tags: test, slider, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SLIDER_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/slider-wizard.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print one case's details before and after its launch.
 *
 * @param {SliderCase} testCase - Active case.
 * @param {number} index - Zero-based case index.
 * @param {number} total - Total selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {SliderTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${cyan(`Tier ${testCase.tier} — ${tier.title}`)}: ${bold(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands) {
    process.stdout.write(`  nvim:  ${command}\n`);
  }
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${magenta('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into wizard options.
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
    'Usage: node scripts/slider-wizard.mjs [options]',
    '',
    'Progressive human checks of editor-side live slider controls (ADR-0070).',
    'T1 baseline, T2 single slider, T3 composition, T4 lifecycle, STRESS rapid',
    'adjustments. Confirm :checkhealth strdl and runtime readiness before --run.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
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
    'See docs/SLIDER_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * List saved JSONL result logs in ascending filename order.
 *
 * @returns {string[]} Absolute paths of result logs.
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
 * @returns {SliderCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = [...CASES];
  if (options.tier) {
    cases = cases.filter((item) => item.tier === options.tier);
  }
  if (options.only) {
    const needles = options.only.split(',')
      .map((value) => value.trim().toLowerCase())
      .filter((value) => value.length > 0);
    cases = cases.filter((item) => needles.some(
      (needle) => item.id.toLowerCase().includes(needle),
    ));
  }
  if (options.resume) {
    cases = cases.filter((item) => !passed.has(item.id));
  }
  if (cases.length === 0) {
    throw new Error(`no case matches the requested filters (tier=${options.tier}, only=${options.only})`);
  }
  return cases;
}

/**
 * Launch a case's shell command or generated dev session.
 *
 * @param {SliderCase} testCase - Case to launch.
 * @param {string} file - Generated fixture path.
 * @returns {string|null} Problem description, or null on success.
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
    env: {
      ...process.env, STRDL_SESSION_FILE: file, STRDL_ROOT: REPO_ROOT,
      ...(testCase.env || {}),
    },
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print the final verdict summary.
 *
 * @param {Record<string, number>} totals - Counts keyed by pass, fail, skip, note.
 * @param {string[]} failures - Failed case ids.
 * @param {string} resultsFile - Absolute path of the result log.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${totals.pass} pass, ${totals.fail} fail, ${totals.skip} skip, ${totals.note} note\n`);
  if (failures.length > 0) process.stdout.write(`${magenta('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive slider walk.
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
  const prompt = createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-slider-wizard-'));

  process.stdout.write(`${cyan('Slider walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from deterministic specs to rapid adjustment. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing LSP server or dev-session environment.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/SLIDER_MANUAL.md\n\n');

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
        if (problem) process.stdout.write(`  ${magenta('WARN:')}  ${problem}; record skip if it is an environment limitation\n`);
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);

      /** @type {'pass'|'fail'|'skip'|null} */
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
          status = /** @type {'pass'|'fail'|'skip'} */ (responses[answer]);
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
      process.stdout.write(`\n${cyan(tier.id)} — ${bold(tier.title)} ${dim(`(${tier.focus})`)}\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id}  ${testCase.title}\n`);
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
    process.stderr.write(`${magenta('slider-wizard:')} ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  });
}
