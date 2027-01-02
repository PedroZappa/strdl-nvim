#!/usr/bin/env node
/**
 * Opt-in human walk for `:StrdlVoices` and Sounds folder editing (R-152).
 *
 * Covers category fuzzy queries, insert vs swap in real code, one-undo
 * behaviour, refusal paths, sidebar fold/filter mechanics and audible voice
 * handles with explicit consent. Never part of `tests/run.sh`, `make check`,
 * `make verify` or CI.
 *
 * @module scripts.voices-wizard
 */

import { spawnSync } from 'node:child_process';
import { appendFileSync, mkdirSync, mkdtempSync, readdirSync, rmSync,
  writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { passed_ids } from './wizard-resume.mjs';
import { bold, blue, cyan, dim, green, magenta, red, verdict_keys,
  verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR =
  join(REPO_ROOT, 'tests/fixtures/voices-wizard/results');
export const CHECKLIST_VERSION = 'strdl/voices-wizard/1';

/**
 * One human voices case.
 *
 * @typedef {object} VoiceCase
 * @property {string} id - Stable case identifier.
 * @property {string} tier - Complexity tier id.
 * @property {number} step - One-based position inside the tier.
 * @property {number} complexity - Monotonic complexity annotation.
 * @property {string} title - Human-readable case title.
 * @property {string[]} lines - Fixture lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification steps.
 * @property {string} check - Expected result criterion.
 */

/**
 * One tier descriptor.
 *
 * @typedef {object} VoiceTier
 * @property {string} id - Tier identifier.
 * @property {string} title - Tier title.
 * @property {string} focus - What the tier exercises.
 */

/**
 * Parsed CLI flags.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Whether to print help.
 * @property {boolean} list - Whether to print the case catalog.
 * @property {boolean} run - Whether to run the interactive wizard.
 * @property {boolean} noLaunch - Whether to skip launching Neovim.
 * @property {boolean} resume - Whether to skip passed cases.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} tier - Tier id filter.
 * @property {string|null} results - Optional result JSONL path.
 */

/** Ordered escalation tiers. */
export const TIERS = /** @type {Array<VoiceTier>} */ ([
  { id: 'T1', title: 'browse and insert', focus: 'category queries and insert action' },
  { id: 'T2', title: 'swap and refusal', focus: 'token edits, undo and negative cases' },
  { id: 'STRESS', title: 'sidebar and audio', focus: 'folds, filters, gating and audible handles' },
]);

/**
 * Case catalog, escalating from browse to audible edits.
 *
 * @type {Array<VoiceCase>}
 */
export const CASES = /** @type {Array<VoiceCase>} */ ([
  {
    id: 'SV001-category-fuzzy-query', tier: 'T1', step: 1, complexity: 1,
    title: 'fuzzy query narrows by handle, category and source',
    lines: ['setcpm(120/4)', ''],
    steps: [
      'Run :StrdlVoices AJKPercusyn and confirm the rounded fuzzy float opens with handle and alias variants and a live preview float',
      'Filter by dough-piano and by zzfx-synth; confirm category and origin matches',
      'Press <Tab>; confirm the float title and preview cycle through insert, swap and preview_only',
      'Cancel with <Esc>; confirm the buffer is unchanged and no fetch occurs',
    ],
    check: 'queries filter by name, category and source; browsing never fetches or evaluates',
  },
  {
    id: 'SV002-insert-action', tier: 'T1', step: 2, complexity: 2,
    title: 'insert action places s("<voice>") at the code cursor',
    lines: ['setcpm(120/4)', 'note("<c4 e4>")', ''],
    steps: [
      'Place the cursor on the blank line and run :StrdlVoices; confirm the float title shows insert',
      'Select a catalogue handle; confirm s("<voice>") appears at the cursor',
      'Confirm no evaluation or audio consent grant occurred, then undo in one step',
    ],
    check: 'insert is one undo step, adds only s("<voice>") and never evaluates',
  },
  {
    id: 'SV003-swap-token-and-chain', tier: 'T2', step: 1, complexity: 3,
    title: 'swap replaces the handle under the cursor in real code',
    lines: ['setcpm(124/4)', 's("bd sd").gain(0.8)', ''],
    steps: [
      'Put the cursor on bd and run :StrdlVoices; confirm the float title shows swap and the prompt is seeded with uzu-drumkit, then pick cp',
      'Confirm the line reads s("cp sd").gain(0.8) with quote style and chain intact',
      'Undo in one step; confirm s("bd sd").gain(0.8) returns',
    ],
    check: 'only the token under the cursor changes; quote style and chain survive; one undo step',
  },
  {
    id: 'SV004-swap-refusal-and-single-handle', tier: 'T2', step: 2, complexity: 4,
    title: 'swap refuses non-literal cursors and replaces single handles wholly',
    lines: ['setcpm(96/4)', "sound('gm_piano').room(0.4)", 'note("c4")', ''],
    steps: [
      'Place the cursor on note("c4"), run :StrdlVoices swap; confirm a WARN notice before any picker opens and no edit',
      'Place the cursor inside gm_piano, run :StrdlVoices; confirm the float title shows swap, then pick gm_epiano1',
      'Confirm sound(\'gm_epiano1\').room(0.4) preserves single quotes and chain',
    ],
    check: 'invalid cursor is refused explicitly; single-handle swap keeps quote style and chain',
  },
  {
    id: 'SV005-sidebar-fold-filter-gating', tier: 'STRESS', step: 1, complexity: 5,
    title: 'Sounds voice folders fold, filter and respect sample_maps gating',
    lines: ['setcpm(120/4)', 's("bd sd")', ''],
    steps: [
      'Open :StrdlSidebar sounds; confirm icon-prefixed Voice Categories with counts, waveform-icon-prefixed indented handle rows in a distinct highlight, differently coloured derived machine-family subfolders (plus GM families and maker-prefix alias folders), one-to-four-column packing with handles aligned beneath their own folder column and h/l stepping one folder per press, matching compact instrument-family context with a Strudel-highlighted example in hover/K, and Network Sample Maps at the bottom',
      'Toggle dough-piano with o and <CR> and mouse click, then press R; confirm fold state survives refresh',
      'Hover or press K on a voice row; confirm its category, origin and source appear in a float',
      'Press / and type AJKPercusyn; confirm matching categories open, then clear the filter',
      'Set runtime.network.sample_maps = false before runtime start; confirm map-derived folders disappear while offline groups remain',
    ],
    check: 'fold state survives refresh, filter opens matching folders and map-disabled gating holds',
  },
  {
    id: 'SV006-audible-handles-consent', tier: 'STRESS', step: 2, complexity: 6,
    title: 'inserted or swapped handles sound only after explicit consent',
    lines: ['setcpm(112/4)', 's("bd*4, [- cp]*2, [- hh]*4")', ''],
    steps: [
      'Insert or swap a handle from a map-derived category without consent; confirm no audio starts',
      'Run :StrdlEnableAudio, then :StrdlEval buffer; confirm audible playback with zero eval errors',
      'Check :StrdlLogs for sound-not-found lines if a map is unreachable, then :StrdlHush',
    ],
    check: 'browsing and editing never grant audio; audible evaluation requires explicit consent',
  },
]);

/**
 * Parse CLI flags; unknown options fail loudly.
 *
 * @param {string[]} argv - Arguments excluding the Node executable and script.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown flag or missing value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, results: null,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    switch (arg) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--only': options.only = argv[i + 1] ?? null; i += 1; break;
      case '--tier': options.tier = argv[i + 1] ?? null; i += 1; break;
      case '--results': options.results = argv[i + 1] ?? null; i += 1; break;
      default: throw new Error(`unknown option: ${arg}`);
    }
  }
  if (['--only', '--tier', '--results']
    .some((flag) => { const at = argv.indexOf(flag); return at !== -1 && !argv[at + 1]; })) {
    throw new Error('flag requires a value');
  }
  return options;
}

/**
 * Return existing timestamped result JSONL files.
 *
 * @returns {string[]} Absolute paths sorted by name.
 * @private
 */
function result_files() {
  try {
    return readdirSync(RESULTS_DIR)
      .filter((name) => name.endsWith('.jsonl'))
      .sort()
      .map((name) => join(RESULTS_DIR, name));
  } catch {
    return [];
  }
}

/**
 * Select cases matching filters and resume state.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} passed - Case ids already passed.
 * @returns {Array<VoiceCase>} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 * @private
 */
function select_cases(options, passed) {
  const cases = CASES.filter((testCase) => {
    if (options.tier && testCase.tier !== options.tier) return false;
    if (options.only && !testCase.id.includes(options.only)) return false;
    if (options.resume && passed.has(testCase.id)) return false;
    return true;
  });
  if (cases.length === 0) throw new Error('no cases match the given filters');
  return cases;
}

/**
 * Append one JSONL verdict line.
 *
 * @param {string} file - Result log path.
 * @param {object} record - Verdict record to append.
 * @returns {void} Nothing; appends to disk.
 * @private
 */
function append_result(file, record) {
  appendFileSync(file, `${JSON.stringify({
    version: CHECKLIST_VERSION,
    time: new Date().toISOString(),
    ...record,
  })}\n`, 'utf8');
}

/**
 * Print case details before and after launching Neovim.
 *
 * @param {VoiceCase} testCase - Case to print.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Total selected cases.
 * @returns {void} Nothing; writes to stdout.
 * @private
 */
function print_case(testCase, index, total) {
  process.stdout.write(`\n${bold(`[${index + 1}/${total}] ${testCase.id}`)} ${cyan(testCase.title)}\n`);
  process.stdout.write(`${dim('Tier:')} ${testCase.tier}  ${dim('Complexity:')} ${testCase.complexity}\n`);
  testCase.steps.forEach((step, stepIndex) => {
    process.stdout.write(`  ${stepIndex + 1}. ${step}\n`);
  });
  process.stdout.write(`${green('Check:')} ${testCase.check}\n`);
  process.stdout.write(`${dim('Rerun:')} make voices-wizard ARGS="--only ${testCase.id} --run"\n`);
}

/**
 * Print help text.
 *
 * @returns {string} Usage text.
 * @private
 */
function usage() {
  return [
    'Sample voice handle and Sounds folder human walk.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1, T2, STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/VOICES_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {VoiceCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const result = spawnSync('sh', [join(REPO_ROOT, 'scripts/visual-session.sh')], {
    env: { ...process.env, STRDL_VISUAL_CASE: testCase.id, STRDL_VISUAL_FILE: file },
    stdio: 'inherit',
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print pass/fail/skip/note totals and the results path.
 *
 * @param {Record<string, number>} totals - Response counts.
 * @param {string[]} failures - Case ids that failed, in walk order.
 * @param {string} resultsFile - Path where results were saved.
 * @returns {void} Nothing; writes to stdout.
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive voices walk.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves after printing the summary.
 * @throws {Error} When stdin is not a TTY or filters match nothing.
 * @private
 */
async function wizard(options) {
  if (!process.stdin.isTTY) {
    throw new Error('--run needs an interactive terminal; use --list or --help instead');
  }
  const stamp = new Date().toISOString().replace(/[:.]/g, '-');
  const resultsFile = options.results || join(RESULTS_DIR, `${stamp}.jsonl`);
  mkdirSync(dirname(resultsFile), { recursive: true });
  const passed = options.resume
    ? passed_ids(options.results ? [options.results] : result_files())
    : new Set();
  const cases = select_cases(options, passed);
  const prompt = (await import('node:readline/promises')).createInterface({
    input: process.stdin, output: process.stdout,
  });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-voices-wizard-'));
  process.stdout.write(`${blue('Voices walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from browse to audible edits.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/VOICES_MANUAL.md\n\n');
  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, [
        `// ${CHECKLIST_VERSION} :: ${testCase.id}`,
        `// Title: ${testCase.title}`,
        '// Steps:',
        ...testCase.steps.map((step, stepIndex) => `//   ${stepIndex + 1}. ${step}`),
        `// Check: ${testCase.check}`,
        `// Rerun: make voices-wizard ARGS="--only ${testCase.id} --run"`,
        '', ...testCase.lines, '',
      ].join('\n'));
      /** Relaunch or reprint the current case after a verdict.
       *
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or repeats details.
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) print_case(testCase, index, cases.length);
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the wizard\n`);
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);
      /** @type {string|null} */
      let status = null;
      while (status === null) {
        const answer = (await prompt.question(verdict_prompt())).trim().toLowerCase();
        if (answer === 'r' || answer === 'relaunch') { relaunch_case(); continue; }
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
        if (Object.hasOwn(responses, answer)) { status = responses[answer]; continue; }
        process.stdout.write(verdict_keys());
      }
      const note = status === 'pass' ? ''
        : (await prompt.question(dim('  reason (optional): '))).trim();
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
 * @returns {Promise<void>} Resolves after handling the requested mode.
 */
export async function main(argv = process.argv.slice(2)) {
  const options = parse_args(argv);
  if (options.help || (!options.run && !options.list)) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    for (const tier of TIERS) {
      process.stdout.write(`\n${bold(tier.id)} — ${tier.title} (${tier.focus})\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id}  ${testCase.title}\n`);
      }
    }
    return;
  }
  await wizard(options);
}

if (process.argv[1]
  && fileURLToPath(import.meta.url) === resolve(process.argv[1])) {
  await main();
}
