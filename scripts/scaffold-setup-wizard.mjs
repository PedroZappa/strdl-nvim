#!/usr/bin/env node
/**
 * Opt-in human walk for the `:StrdlScaffoldWizard` float entry, repeatable
 * instrument-preset picks and named section counts, including edge cases and
 * stress. Never part of `tests/run.sh`, `make check`, `make verify` or CI.
 *
 * @module scripts.scaffold-setup-wizard
 */

import { spawnSync } from 'node:child_process';
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readdirSync,
  rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { passed_ids } from './wizard-resume.mjs';
import { bold, blue, cyan, dim, green, magenta, red, verdict_keys,
  verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR =
  join(REPO_ROOT, 'tests/fixtures/scaffold-setup-wizard/results');
export const CHECKLIST_VERSION = 'strdl/scaffold-setup-wizard/1';

/**
 * One human scaffold-setup case.
 *
 * @typedef {object} SetupCase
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
 * @typedef {object} SetupTier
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

/**
 * One JSONL verdict record.
 *
 * @typedef {object} ResultRecord
 * @property {string} case_id - Case identifier.
 * @property {string} status - Verdict.
 * @property {string} [title] - Case title.
 * @property {string} [tier] - Tier id.
 * @property {string} [note] - Operator note or failure reason.
 */

/**
 * Ordered escalation tiers.
 *
 * @type {Array<SetupTier>}
 */
export const TIERS = /** @type {Array<SetupTier>} */ ([
  { id: 'T1', title: 'baseline setup', focus: 'direct float entry, counts, presets' },
  { id: 'T2', title: 'edge cases', focus: 'Done, blank names, validation, cancel' },
  { id: 'STRESS', title: 'stress and churn', focus: 'eight sections, five presets, repeats' },
]);

const EMPTY = Object.freeze(['setcpm(120/4)', '']);

/**
 * Case catalog, escalating in complexity across tiers.
 *
 * @type {Array<SetupCase>}
 */
export const CASES = /** @type {Array<SetupCase>} */ ([
  {
    id: 'SS001-direct-float-entry', tier: 'T1', step: 1, complexity: 1,
    title: 'wizard opens the fuzzy float with no hit-enter prompt',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard or <leader>sW in this clean Strudel buffer',
      'Confirm "Starting style" appears directly with no "Press ENTER or type command to continue" and with the preview float beside it',
      'Press <Esc> and confirm the buffer text is unchanged and no float remains',
    ],
    check: 'no message prompt blocks the fuzzy float; cancellation leaves no residue',
  },
  {
    id: 'SS002-single-preset-default-sections', tier: 'T1', step: 2, complexity: 2,
    title: 'one preset with four blank-named default sections',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom at Starting style, 1 at How many instrument presets?, then classic',
      'Choose 4 at How many sections? and leave all four section names blank (accept the prefilled intro/verse/chorus/outro)',
      'Keep the remaining defaults and confirm Insert; confirm classic lead voices and four default sections in the preview and buffer',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'blank names keep the positional preset names and the generated scaffold evaluates',
  },
  {
    id: 'SS003-multiple-presets-across-sections', tier: 'T1', step: 3, complexity: 3,
    title: 'three presets assign lead voices to successive sections',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 3 at preset count, then brass, classic and warm',
      'Confirm Done is offered only after the first pick and the live preview shows brass on intro, classic on verse and warm on chorus with brass cycling to outro',
      'Choose 4 sections with blank names, keep the remaining defaults and confirm Insert',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'three selected presets map to successive sections and layer voices merge in order',
  },
  {
    id: 'SS004-early-done', tier: 'T2', step: 1, complexity: 4,
    title: 'Done stops preset collection before the chosen count',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 5 at preset count, then brass, warm and Done at the third pick',
      'Confirm the two unused preset slots are skipped without extra prompts',
      'Choose 4 sections with blank names, keep the remaining defaults and confirm Insert',
      'Confirm brass/warm voices in the buffer and run :StrdlEval buffer, then :StrdlHush',
    ],
    check: 'Done skips remaining preset slots and still produces a valid evaluated scaffold',
  },
  {
    id: 'SS005-repeat-default-ids', tier: 'T2', step: 2, complexity: 5,
    title: 'five sections keep preset names with a repeat id from 1',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 1 preset (classic), 5 at How many sections?',
      'Confirm the fifth name prompt is prefilled with intro1 (preset name plus repeat id starting at 1) and accept all five defaults',
      'Confirm intro1Notes takes the intro motif slot and arrange lists five sections, then confirm Insert',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'empty names keep positional defaults and repeat ids; five-section output evaluates',
  },
  {
    id: 'SS006-custom-names-and-validation', tier: 'T2', step: 3, complexity: 6,
    title: 'typed section names validate and map to positional slots',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 1 preset (warm), 3 at How many sections?',
      'Name the sections rise, verse (blank keeps default), and coda; first try typing rise again at section 2 and confirm a warning re-prompts instead of inserting',
      'Confirm the preview uses rise for the intro motif slot, verse for the verse slot and coda for the chorus slot, then confirm Insert',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'duplicate or reserved names are refused; custom names map positionally and evaluate',
  },
  {
    id: 'SS007-custom-per-section-voices', tier: 'T2', step: 4, complexity: 7,
    title: 'custom instrument choice asks per-section leads for named sections',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 1 preset, then custom at Instrument preset (1/1)',
      'Choose 2 sections named leadA and leadB and keep the defaults after cycles',
      'Confirm two per-section lead instrument prompts named leadA and leadB appear; choose square and triangle',
      'Confirm Insert, verify manual voices override preset voices, then :StrdlEval buffer and :StrdlHush',
    ],
    check: 'manual per-section voices follow the user section names without preset overrides',
  },
  {
    id: 'SS008-cancel-at-any-prompt', tier: 'T2', step: 5, complexity: 8,
    title: 'Esc cancellation at count, preset, name and confirm prompts',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard and press <Esc> at How many instrument presets?; confirm cancellation notice and unchanged buffer',
      'Repeat to a preset pick and press <Esc>; repeat to a section name prompt and press <Esc>',
      'Repeat to the Insert/Cancel confirm and choose Cancel',
      'Confirm no float, augroup or extmark leaks remain and :StrdlScaffoldWizard still opens cleanly',
    ],
    check: 'cancellation is explicit and clean at every new prompt stage',
  },
  {
    id: 'SS012-bundled-named-sections', tier: 'T2', step: 6, complexity: 9,
    title: 'bundled style accepts a section count and custom section names',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose house at Starting style, 2 at preset count, then brass and warm',
      'Choose d at Root note, minor at Scale / mode, and accept the prefilled 124 BPM',
      'Choose 3 at How many sections? and name them rise, verse (blank), drop',
      'Confirm House drums, brass/warm lead voices and progressive syncopated motifs map by position in the preview, then confirm Insert',
      'Run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'bundled styles apply section count and names with positional motifs, voices and no extra custom-mode prompts',
  },
  {
    id: 'SS009-eight-sections', tier: 'STRESS', step: 1, complexity: 10,
    title: 'maximum eight sections with positional cycling',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 1 preset (bright), 8 at How many sections?',
      'Accept all eight prefilled names (intro..outro, intro1..outro1) and keep the default cycles',
      'Confirm the preview shows all eight sections with positional motif and gain cycling and no hit-enter between prompts',
      'Confirm Insert, verify the arrange timeline has eight entries, then :StrdlEval buffer and :StrdlHush',
    ],
    check: 'eight named sections generate, validate and evaluate without prompt or preview failures',
  },
  {
    id: 'SS010-five-presets-eight-sections', tier: 'STRESS', step: 2, complexity: 11,
    title: 'five presets over eight sections with Done and layered voices',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard; choose custom, 5 at preset count, then classic, warm, bright, brass, keys',
      'Choose 8 sections named rise, verse, chorus, outro, bridge, break, drop, coda and choose band density',
      'Confirm layer voices reflect the last preset (keys) and preset leads cycle across all eight sections in the preview',
      'Confirm Insert, run :StrdlEval buffer, confirm playback, then :StrdlHush',
    ],
    check: 'maximum preset and section counts compose cleanly with layered voices',
  },
  {
    id: 'SS011-repeated-runs-and-undo', tier: 'STRESS', step: 3, complexity: 12,
    title: 'repeated wizard runs, relaunch churn and one-step undo',
    lines: [...EMPTY],
    steps: [
      'Run :StrdlScaffoldWizard to insert a 3-section, 2-preset scaffold, then press u once and confirm the exact pre-wizard buffer returns',
      'Run the wizard again with 8 sections, cancel at a section name prompt, then relaunch with 1 preset and 4 blank-named sections',
      'Repeat opening, cancelling and inserting several times without restarting Neovim',
      'Confirm no "Press ENTER" prompt, no stacked floats, no stale preview text and a clean final evaluation followed by :StrdlHush',
    ],
    check: 'repeated runs and cancellations leave no stale float state and undo stays one step',
  },
]);

/**
 * Render a self-contained `.strudel` fixture for one case.
 *
 * @param {SetupCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {SetupTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Scaffold setup ${testCase.id}`,
    '// @strdl tags: test, scaffold, wizard, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Procedure: docs/SCAFFOLD_SETUP_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlScaffoldWizard or <leader>sW  open the fuzzy float setup prompts',
    '//   :StrdlEval buffer                   evaluate the generated scaffold',
    '//   :StrdlHush                          stop the current set',
    '//   u                                   undo one wizard insert',
    '//   :q                                  return to the wizard and record a verdict',
    `//   shell: node scripts/scaffold-setup-wizard.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '',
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
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one timestamped verdict record to a JSONL log.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Verdict fields.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select cases the wizard should walk.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {Array<SetupCase>} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  /** @type {Array<SetupCase>} */
  let cases = CASES;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
  } else if (options.tier) {
    const tier = options.tier;
    cases = cases.filter((testCase) => testCase.tier === tier);
    if (cases.length === 0) throw new Error(`no case matches --tier ${tier}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  return cases;
}

/**
 * Parse CLI flags into wizard options.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown option or a missing value.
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
 * Print one case's tier, title, steps and check to stdout.
 *
 * @param {SetupCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {SetupTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${blue(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) process.stdout.write(`  ${step}\n`);
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Build the CLI help text.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/scaffold-setup-wizard.mjs [options]',
    '',
    'Human checks of :StrdlScaffoldWizard float entry, preset picks and named sections.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1, T2 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/SCAFFOLD_SETUP_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {SetupCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
  };
  const result = spawnSync('sh', [script], { env, stdio: 'inherit' });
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
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive scaffold-setup walk.
 *
 * Requires a TTY. Writes each case buffer into a fresh temp directory,
 * launches Neovim unless --no-launch, and prompts for verdicts.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-scaffold-setup-wizard-'));
  process.stdout.write(`${blue('Scaffold setup walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from direct float entry to edge cases and stress.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/SCAFFOLD_SETUP_MANUAL.md\n\n');
  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch or reprint the current case after a verdict.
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
