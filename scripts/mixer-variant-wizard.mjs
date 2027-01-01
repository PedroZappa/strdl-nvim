#!/usr/bin/env node
/**
 * Opt-in human walk for the `:StrdlMixer <preset> toggle` slider variant,
 * tuned-value carry, edge cases and stress behavior (ADR-0102).
 *
 * Exercises baseline variant toggles, live and hand-edited value preservation,
 * evaluation after each command, invalid arguments, added buses, undo,
 * sixteen-bus and rapid-churn stress. Never part of `tests/run.sh`,
 * `make check`, `make verify` or CI.
 *
 * @module scripts.mixer-variant-wizard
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
  join(REPO_ROOT, 'tests/fixtures/mixer-variant-wizard/results');
export const CHECKLIST_VERSION = 'strdl/mixer-variant-wizard/1';

/**
 * One human mixer-variant case.
 *
 * @typedef {object} VariantCase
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
 * @typedef {object} VariantTier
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
 * @type {Array<VariantTier>}
 */
export const TIERS = /** @type {Array<VariantTier>} */ ([
  { id: 'T1', title: 'baseline toggle', focus: 'variant flip, value carry, evaluation' },
  { id: 'T2', title: 'edge cases', focus: 'bare toggle, memory, added buses, undo' },
  { id: 'STRESS', title: 'stress and churn', focus: 'sixteen buses, rapid toggles, offset shifts' },
]);

const SCAFFOLD = Object.freeze([
  '// @strdl title: C major sketch',
  'setcpm(120/4)',
  '',
  'const introNotes = "<0 2 4 6>"',
  'const verseNotes = "<0 2 4 2>*2"',
  'const chorusNotes = "<4 6 7 9>"',
  'const outroNotes = "<4 2 1 0>"',
  '',
  'const introVoice = "sine"',
  'const verseVoice = "triangle"',
  'const chorusVoice = "sawtooth"',
  'const outroVoice = "sine"',
  '',
  'const intro = n(introNotes).scale("c:major").sound(introVoice)',
  'const verse = n(verseNotes).scale("c:major").sound(verseVoice)',
  'const chorus = n(chorusNotes).scale("c:major").sound(chorusVoice)',
  'const outro = n(outroNotes).scale("c:major").sound(outroVoice)',
  '',
  'arrange(',
  '  [4, intro],',
  '  [8, verse],',
  '  [8, chorus],',
  '  [4, outro]',
  ')',
]);

const UNICODE_SCAFFOLD = Object.freeze([
  '// @strdl title: C major — café rehearsal',
  '// compass: norte → sul; ⓪ marks the first step',
  'setcpm(120/4)',
  '',
  'const introNotes = "<0 2 4 6>"',
  'const verseNotes = "<0 2 4 2>*2"',
  'const chorusNotes = "<4 6 7 9>"',
  'const outroNotes = "<4 2 1 0>"',
  '',
  'const introVoice = "sine"',
  'const verseVoice = "triangle"',
  'const chorusVoice = "sawtooth"',
  'const outroVoice = "sine"',
  '',
  'const intro = n(introNotes).scale("c:major").sound(introVoice)',
  'const verse = n(verseNotes).scale("c:major").sound(verseVoice)',
  'const chorus = n(chorusNotes).scale("c:major").sound(chorusVoice)',
  'const outro = n(outroNotes).scale("c:major").sound(outroVoice)',
  '',
  'arrange(',
  '  [4, intro],',
  '  [8, verse],',
  '  [8, chorus],',
  '  [4, outro]',
  ')',
]);

/**
 * Case catalog, escalating in complexity across tiers.
 *
 * @type {Array<VariantCase>}
 */
export const CASES = /** @type {Array<VariantCase>} */ ([
  {
    id: 'MV001-studio-toggle-baseline', tier: 'T1', step: 1, complexity: 1,
    title: 'toggle studio between sliders and static and back',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio',
      'Confirm the marker-delimited studio block uses slider(...) calls and evaluate the buffer',
      'Run :StrdlMixer studio toggle',
      'Confirm the same block now has fixed numeric literals inside the parent methods with no slider(...) calls, and a fresh evaluation plays',
      'Run :StrdlMixer studio toggle again and confirm slider(...) calls return with the same values and a fresh evaluation',
    ],
    check: 'one bounded block alternates variants with no value drift and evaluates on each toggle',
  },
  {
    id: 'MV002-tuned-slider-into-parent', tier: 'T1', step: 2, complexity: 2,
    title: 'live tuned slider value becomes the static parent-method literal',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio',
      'Tune the intro dry stem and one bus chain slider with <Left>/<Right> or mouse drag to off-step values',
      'Run :StrdlMixer studio toggle',
      'Confirm those tuned numbers appear as the fixed arguments of the parent methods (for example .gain(0.42) and .room(0.77)), not the original defaults',
      'Confirm the evaluation that follows uses the tuned values audibly',
    ],
    check: 'live tuned values carry into parent methods and into the evaluated set',
  },
  {
    id: 'MV003-parent-edit-back-to-slider', tier: 'T1', step: 3, complexity: 3,
    title: 'hand-edited static parent literal becomes the slider value',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio then :StrdlMixer studio toggle to get static literals',
      'Edit one parent-method literal by hand (for example intro.gain(0.65) to intro.gain(0.33))',
      'Run :StrdlMixer studio toggle',
      'Confirm the rebuilt slider on that line starts at 0.33 and the evaluation reflects the edit',
      'Toggle back to static and confirm 0.33 still appears in the parent method',
    ],
    check: 'the last value in the parent method survives a static-to-sliders toggle',
  },
  {
    id: 'MV004-eval-after-every-edit', tier: 'T1', step: 4, complexity: 4,
    title: 'every successful mixer command rewrites and evaluates the buffer',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer off then :StrdlMixer studio; confirm each command triggers a fresh evaluation',
      'Run :StrdlMixer studio static then :StrdlMixer studio sliders; confirm each variant switch re-evaluates without an eval error',
      'Run :StrdlMixer studio toggle twice and confirm no stale set from an earlier variant remains',
      'Run :StrdlHush to stop the set',
    ],
    check: 'apply, static, sliders, off and preset toggle each change and evaluate the buffer',
  },
  {
    id: 'MV005-bare-toggle-remains-block', tier: 'T2', step: 1, complexity: 5,
    title: 'bare toggle still removes and restores the remembered block',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio then :StrdlMixer studio toggle to leave it static',
      'Tune one static parent-method literal or keep the current values',
      'Run bare :StrdlMixer toggle and confirm the block disappears, arrange returns to bare section names and the buffer evaluates',
      'Run bare :StrdlMixer toggle again and confirm studio static with the same values returns and evaluates',
    ],
    check: 'bare toggle keeps remove/restore memory while <preset> toggle switches variants',
  },
  {
    id: 'MV006-preset-memory-isolation', tier: 'T2', step: 2, complexity: 6,
    title: 'variant toggle remembers settings per preset',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio, tune a dry slider, then :StrdlMixer studio toggle to static',
      'Swap to :StrdlMixer warm and confirm warm renders its own remembered variant',
      'Return with :StrdlMixer studio toggle and confirm studio restores static with its tuned value, not warm settings',
      'Run :StrdlMixer studio toggle again and confirm sliders return with the same tuned value',
    ],
    check: 'studio and warm variants and tuned values stay isolated in buffer memory',
  },
  {
    id: 'MV007-no-mixer-preset-toggle', tier: 'T2', step: 3, complexity: 7,
    title: 'preset toggle on a buffer with no mixer block applies cleanly',
    lines: [...SCAFFOLD],
    steps: [
      'Start from the unmodified buffer with no // @strdl mixer: begin marker',
      'Run :StrdlMixer studio toggle',
      'Confirm one studio block appears in the default sliders variant with arrange routed through mix strips and no error notice',
      'Confirm the buffer evaluates and :StrdlMixer studio toggle then switches to static',
    ],
    check: 'preset toggle creates a valid block when none is active and evaluates it',
  },
  {
    id: 'MV008-invalid-arguments', tier: 'T2', step: 4, complexity: 8,
    title: 'invalid variant arguments refuse without touching the buffer',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and start an audible set',
      'Run :StrdlMixer studio nope and :StrdlMixer toggle toggle',
      'Confirm clear error notices appear, the buffer text is unchanged and no new evaluation interrupts the set',
      'Run :StrdlMixer studio toggle and confirm the valid toggle still works',
    ],
    check: 'refused commands never rewrite or re-evaluate the buffer',
  },
  {
    id: 'MV009-added-bus-and-toggle', tier: 'T2', step: 5, complexity: 9,
    title: 'added effect buses survive variant toggles with dry compensation',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio then :StrdlMixerBus warm',
      'Tune one dry stem, one added-bus send and the added bus chain slider',
      'Run :StrdlMixer studio toggle and confirm the added bus chain and every 0.25 send remain with compensated dry gain and no duplicated slider calls',
      'Toggle back to sliders and confirm the tuned values return on their dedicated-colour bars',
    ],
    check: 'extra buses and tuned sends carry across toggles without dry-level drift',
  },
  {
    id: 'MV010-undo-single-step', tier: 'T2', step: 6, complexity: 10,
    title: 'one undo restores the exact pre-toggle buffer',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and tune one slider to an off-step value',
      'Run :StrdlMixer studio toggle and confirm static parent methods carry the tuned number',
      'Press u once and confirm the exact previous slider block, tuned default and arrange lines return with no leftover marker',
      'Run :StrdlMixer studio toggle again to confirm the toggle still works after undo',
    ],
    check: 'block rewrite and arrange edit stay joined in one undo step',
  },
  {
    id: 'MV011-sixteen-bus-toggle', tier: 'STRESS', step: 1, complexity: 11,
    title: 'sixteen-bus mixer toggles every slider without missing controls',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and add buses with :StrdlMixerBus until sixteen buses are active',
      'Tune dry, send and bus-chain sliders near the start and the end of the block; confirm bars render past slider index 32',
      'Run :StrdlMixer studio toggle and confirm every send and bus chain becomes static with the tuned values and dry compensation intact',
      'Toggle back to sliders and confirm all tuned bars return and the evaluated set plays without an eval error',
    ],
    check: 'maximum bus count keeps slider coverage, value memory and audible evaluation',
  },
  {
    id: 'MV012-rapid-toggle-churn', tier: 'STRESS', step: 2, complexity: 12,
    title: 'rapid variant toggles, swaps and off/on leave no stale state',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and tune two sliders',
      'Run :StrdlMixer studio toggle eight times in a row, adjusting a value or editing a static parent literal between passes',
      'Interleave :StrdlMixer warm, :StrdlMixer studio, :StrdlMixer off and bare :StrdlMixer toggle',
      'Confirm exactly one marker block, no duplicate bus chains, no stale bus-colour extmarks and no eval error after the final evaluation',
    ],
    check: 'repeated toggles and swaps keep stable slider ids, single-block geometry and clean evaluation',
  },
  {
    id: 'MV013-unicode-and-line-shifts', tier: 'STRESS', step: 3, complexity: 13,
    title: 'tuned values survive insertions and UTF-16 shifts above the block',
    lines: [...UNICODE_SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and tune a dry stem and a bus chain slider to off-step values',
      'Insert several new lines and non-ASCII text above the // @strdl mixer: begin marker',
      'Run :StrdlMixer studio toggle and confirm the tuned values land in the parent methods with no UTF-16 shifted-parameter errors',
      'Insert another line above the block, run :StrdlMixer studio toggle and confirm the same tuned values return on their slider bars',
    ],
    check: 'stable slider ids follow edits and UTF-16 offsets across variant toggles',
  },
]);

/**
 * Render a self-contained `.strudel` fixture for one case.
 *
 * @param {VariantCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {VariantTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Mixer variant ${testCase.id}`,
    '// @strdl tags: test, mixer, sliders, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Procedure: docs/MIXER_VARIANT_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlMixer <preset> toggle        switch sliders/static and evaluate',
    '//   :StrdlMixer toggle                 remove or restore the mixer block',
    '//   :StrdlMixerBus [effect]            add a vetted effect bus',
    '//   :StrdlHush                         stop the current set',
    '//   :q                                 return to the wizard and record a verdict',
    `//   shell: node scripts/mixer-variant-wizard.mjs --only ${testCase.id} --run`,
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
 * @returns {Array<VariantCase>} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  /** @type {Array<VariantCase>} */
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
 * @param {VariantCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {VariantTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/mixer-variant-wizard.mjs [options]',
    '',
    'Human checks of :StrdlMixer <preset> toggle, value carry and stress behavior.',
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
    'See docs/MIXER_VARIANT_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {VariantCase} testCase - Case whose id is exported to the child.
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
 * Run the interactive mixer-variant walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-mixer-variant-wizard-'));
  process.stdout.write(`${blue('Mixer variant walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from a baseline toggle to edge cases and stress.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/MIXER_VARIANT_MANUAL.md\n\n');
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
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the mixer\n`);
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
