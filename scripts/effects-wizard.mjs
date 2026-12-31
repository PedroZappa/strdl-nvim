#!/usr/bin/env node
/**
 * Opt-in human walk of cursor-targeted effect chains and sliders (ADR-0099).
 *
 * @module scripts.effects-wizard
 */
// Progressive human checks of :StrdlEffect, the fuzzy effect picker, slider
// variants, toggle/swap/clear and instrument resolution. Opt-in only: never
// called by tests/run.sh, make check, make verify or CI. See
// docs/EFFECTS_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';
import { passed_ids } from './wizard-resume.mjs';

/**
 * Paths and protocol tag for this walk.
 *
 * @typedef {object} WizardPaths
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Directory holding this walk's JSONL result logs under `tests/fixtures`.
 */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/effects-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/effects-wizard/1';

/**
 * Parsed CLI options for the wizard.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in any result log.
 * @property {string|null} only - Case id substring filter.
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
/**
 * Shape of one tier descriptor.
 *
 * @typedef {object} ScaffoldTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

import { SCAFFOLD_LINES } from './scaffold-wizard.mjs';

/**
 * Read a committed scaffold fixture for a case buffer.
 *
 * @param {string} name - Fixture basename under tests/fixtures/scaffold.
 * @returns {string[]} Lines of the fixture file.
 */
function styleFixture(name) {
  return readFileSync(join(REPO_ROOT, 'tests/fixtures/scaffold', `${name}.strudel`), 'utf8')
    .replace(/\n$/, '').split('\n');
}

/**
 * Pattern used by cases that exercise a hand-written Strudel buffer.
 *
 * @type {ReadonlyArray<string>}
 */
const PATTERN_LINES = Object.freeze([
  '$: n("<0 2 4 6>").scale("c:major").s("triangle")',
  '',
]);

/**
 * Ordered escalation tiers. STRESS runs last.
 *
 * @type {ReadonlyArray<ScaffoldTier>}
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'apply and toggle', focus: 'static apply, toggle off and clear' },
  { id: 'T2', title: 'picker and sliders', focus: 'Tab preview, live slider bars and hand edits' },
  { id: 'T3', title: 'resolution', focus: 'layer consts and arbitrary pattern lines' },
  { id: 'STRESS', title: 'swap and play', focus: 'swapping one slot then evaluating the set' },
]);

/**
 * Shape of one scaffold case.
 *
 * @typedef {object} ScaffoldCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T4 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Read-only list of scaffold cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ScaffoldCase>} ScaffoldCaseList
 */
/**
 * Frozen case catalog. Complexity increases strictly so the walk escalates.
 */
export const CASES = Object.freeze([
  {
    id: 'FX001-command-static', tier: 'T1', step: 1, complexity: 1,
    title: 'command applies a static chain on its own line',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on the introVoice line and run :StrdlEffect warm static',
      'Confirm const intro becomes let intro and the warm chain is written on its own intro = intro... line below it',
      'Confirm a ◀ warm tag appears on the effect line and no set starts',
      'Comment out that effect line with // and confirm the scaffold still evaluates without the effect',
    ],
    check: 'one bounded separate-line edit, comment-off works, no set starts',
  },
  {
    id: 'FX002-toggle-off', tier: 'T1', step: 2, complexity: 2,
    title: 're-applying the same chain toggles it off in one undo',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm static',
      'Run :StrdlEffect warm static again; confirm the effect line and ◀ warm tag disappear',
      'Press u once after re-applying to confirm one undo reverts the whole edit',
    ],
    check: 'idempotent toggle and single-step undo with no residual extmark',
  },
  {
    id: 'FX003-clear', tier: 'T1', step: 3, complexity: 3,
    title: 'clear removes the active chain and tag',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on verseVoice and run :StrdlEffect dub sliders',
      'Confirm the dub slider chain on its own verse = verse... line and the ◀ dub* tag',
      'Run :StrdlEffect clear and confirm the effect line and tag are removed',
    ],
    check: 'clear restores the const binding with no active-effect tag',
  },
  {
    id: 'FX004-stack-lead', tier: 'T1', step: 4, complexity: 4,
    title: 'multi-line stack lead is extracted to its own let variable and effect line',
    lines: styleFixture('style-jazz'),
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm sliders',
      'Confirm let introLead = <lead> appears above const intro = stack(, with introLead = introLead... below it',
      'Confirm the lead line inside stack(...) reads introLead, // lead and the ◀ warm* tag is on the effect line',
      'Comment out the effect line; confirm playback is clean, then run :StrdlEffect clear',
    ],
    check: 'stack lead extraction preserves comments, validates and toggles cleanly',
  },
  {
    id: 'FX005-comment-tag', tier: 'T1', step: 5, complexity: 5,
    title: 'commenting an effect line dims its virtual-text tag',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm static',
      'Confirm the ◀ warm tag has the bright active background on the effect line',
      'Comment out the effect line with // and confirm the ◀ warm tag stays but switches to the dimmed StrdlEffectInactive background',
      'Uncomment the line and confirm the bright active background returns',
    ],
    check: 'commented tag keeps its text and changes background; uncommenting restores it',
  },
  {
    id: 'FX010-picker-tab', tier: 'T2', step: 1, complexity: 6,
    title: 'fuzzy picker previews formatted static and slider variants with Tab',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and press <leader>sp (or run :StrdlEffect)',
      'Type dub and confirm the preview labels target/variant and shows one indented call per line; press <Tab>',
      'Confirm the preview switches to slider(...) calls plus an aligned value/range/step table, then press <CR>',
    ],
    check: 'picker Tab toggles formatted variants with readable slider parameters',
  },
  {
    id: 'FX011-slider-live', tier: 'T2', step: 2, complexity: 7,
    title: 'slider bars adjust parameters live without re-evaluation',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm sliders',
      'Confirm inline slider bars render on the effect line',
      'Run :StrdlEval buffer, put the cursor on a slider, press <Right> and <C-Right>, listen, then :StrdlHush',
    ],
    check: 'slider bars appear and change the sounding filter while the set runs',
  },
  {
    id: 'FX012-hand-edit-toggle', tier: 'T2', step: 3, complexity: 8,
    title: 'toggling still works after hand-editing a slider value',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm sliders',
      'Hand-edit the first slider cutoff value on the effect line',
      'Run :StrdlEffect warm sliders again and confirm the whole effect line and its ◀ warm* tag disappear with no lingering virtual line',
    ],
    check: 'active-effect slot survives hand edits and toggles off cleanly',
  },
  {
    id: 'FX013-generic-toggle', tier: 'T2', step: 4, complexity: 9,
    title: 'generic $: pattern toggles back to its original line',
    lines: [...PATTERN_LINES],
    steps: [
      'Put the cursor on the $: n(...) line and run :StrdlEffect pluck sliders',
      'Confirm a let fx_... declaration, its effect line and a bare final reference',
      'Run :StrdlEffect pluck sliders again and confirm the original $: line returns with no fx_ leftovers',
    ],
    check: 'generic extraction and toggle restore leave no wrapper declarations',
  },
  {
    id: 'FX014-mouse-drag-dot', tier: 'T2', step: 5, complexity: 10,
    title: 'default-on mouse drag follows the rendered dot without editing text',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm sliders',
      'Click directly on the ● dot in the inline bar with the left mouse button (no config change needed)',
      'Confirm the value shown matches the dot you clicked and the buffer text is unchanged',
      'Drag left and right across the bar and confirm the bar and sounding filter follow the pointer',
    ],
    check: 'mouse drag is enabled by default and aligned with the dot cell',
  },
  {
    id: 'FX015-shared-line-names', tier: 'T2', step: 6, complexity: 11,
    title: 'multiple sliders on one line are named after their effect methods',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect dub sliders',
      'Confirm three inline bars on one line prefixed with delay, delayfeedback and room',
      'Drag the room bar and confirm only the room parameter changes; the other two bars stay steady',
    ],
    check: 'named bars map each drag to its own effect method',
  },
  {
    id: 'FX016-default-slider-variant', tier: 'T2', step: 7, complexity: 12,
    title: 'effect presets default to sliders; static opts out',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm with no variant argument',
      'Confirm slider(...) calls on its own intro = intro... line, the ◀ warm* tag and inline slider bars',
      'Run :StrdlEffect warm again to toggle it off, then :StrdlEffect warm static',
      'Confirm fixed numeric lpf(1200).gain(0.85) with the ◀ warm tag (no *) and no slider bars',
      'Run :StrdlEffect warm and confirm the chain swaps back to the slider variant',
    ],
    check: 'omitting the variant yields live sliders; static stays fixed and swapping works',
  },
  {
    id: 'FX020-layer-const', tier: 'T3', step: 1, complexity: 13,
    title: 'layer *Notes constants resolve to their layer binding',
    lines: styleFixture('layers'),
    steps: [
      'Put the cursor on bassNotes and run :StrdlEffect tape static',
      'Confirm the tape chain lands on its own bass = bass... line below let bass',
      'Run :StrdlEval buffer, listen for the saturated bass, then :StrdlHush',
    ],
    check: 'layer constants map to their binding and the scaffold still evaluates',
  },
  {
    id: 'FX021-arbitrary-pattern', tier: 'T3', step: 2, complexity: 14,
    title: 'arbitrary Strudel pattern lines accept effect chains',
    lines: [...PATTERN_LINES],
    steps: [
      'Put the cursor on the $: n(...) line and run :StrdlEffect pluck sliders',
      'Confirm a let fx_... declaration, its effect line and slider bars render outside a scaffold',
      'Run :StrdlEval buffer, listen for the plucky decay, then :StrdlHush',
    ],
    check: 'hand-written patterns resolve via Tree-sitter and evaluate cleanly',
  },
  {
    id: 'FX022-comment-reapply', tier: 'T3', step: 3, complexity: 15,
    title: 'commenting then reapplying with cursor on the commented line swaps cleanly',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm static',
      'Comment out the intro = intro.lpf(1200)... line with gcc (// prefix) and leave the cursor on that commented line',
      'Run :StrdlEffect acid static without moving the cursor and confirm the dimmed warm line is replaced by one active acid line',
    ],
    check: 'cursor on a commented effect line still resolves the underlying instrument',
  },
  {
    id: 'FX023-effect-line-toggle', tier: 'T3', step: 4, complexity: 16,
    title: 'toggling off with cursor on the active effect line adds no wrapper',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on introVoice and run :StrdlEffect warm static',
      'Move the cursor onto the intro = intro.lpf(1200).gain(0.85) effect line',
      'Run :StrdlEffect warm static again and confirm the effect line, ◀ warm tag and let declaration disappear with no fx_ variable',
    ],
    check: 'cursor on an active effect line toggles its instrument instead of stacking a chain',
  },
  {
    id: 'FX030-swap-and-play', tier: 'STRESS', step: 1, complexity: 17,
    title: 'swapping effect slots leaves one chain and plays cleanly',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Put the cursor on chorusVoice and run :StrdlEffect acid sliders',
      'Swap to :StrdlEffect space sliders and confirm only one effect line remains',
      'Run :StrdlEval buffer, listen for the swapped effect, then :StrdlHush',
    ],
    check: 'only the latest chain is active and whole-buffer evaluation has no errors',
  },
]);

/**
 * Render one case into a self-contained `.strudel` fixture buffer.
 *
 * Includes the Strudel lines, provenance metadata, tier and complexity, the
 * numbered manual steps, the expected check and a repeatable `--only` command.
 * Pure: returns text without writing files.
 *
 * @param {ScaffoldCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {ScaffoldTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Effect chain ${testCase.id}`,
    '// @strdl tags: test, effects, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/EFFECTS_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEffect          open the fuzzy effect picker',
    '//   <leader>sp           same picker through the mapping',
    '//   :StrdlEval buffer    evaluate the buffer after applying an effect',
    '//   :StrdlHush           stop the current set',
    '//   :StrdlEval node      evaluate the section under the cursor',
    '//   :StrdlEval buffer    evaluate the whole arrange timeline',
    '//   :StrdlHush           stop the current set',
    '//   :checkhealth strdl  inspect runtime, consent and helper state',
    '//   :q                   return to the wizard and record a verdict',
    `//   shell: node scripts/effects-wizard.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',
  ].join('\n');
}

/**
 * Print one case's tier, title, steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because an
 * alternate screen can erase the first print.
 *
 * @param {ScaffoldCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {ScaffoldTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into wizard options.
 *
 * Value-taking flags consume the next argv element; unknown flags and missing
 * values throw.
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
 * Build the CLI help text.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/effects-wizard.mjs [options]',
    '',
    'Human checks of cursor-targeted effect chains and sliders.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'The controlled session grants audio consent by default, so playback cases',
    'need no extra command. Insert and undo cases do not start a set.',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/EFFECTS_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * Spawns `sh scripts/visual-session.sh` with the case file and case id in the
 * environment. Audio consent is granted by the session for playback cases.
 *
 * @param {ScaffoldCase} testCase - Case whose id is exported to the child.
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
 * List saved JSONL result logs in ascending filename order.
 *
 * @returns {string[]} Absolute paths of result logs, sorted ascending.
 */
export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one timestamped result record to a JSONL log.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id` and `status`.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select the cases the wizard should walk.
 *
 * --only filters by substring, --tier filters by tier, and --resume removes
 * ids already passed in the latest log. Only one filter branch applies.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {ScaffoldCaseList} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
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
 * Print pass/fail/skip/note totals, failures and the results path.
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
 * Run the interactive scaffold walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the latest
 * log for passed ids, writes each case buffer into a fresh temp directory,
 * launches Neovim unless --no-launch, and prompts for verdicts. Every response
 * is appended to the JSONL log. Quitting early keeps the results already saved.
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
  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-effects-wizard-'));

  process.stdout.write(`${blue('Effect chain walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from static apply to picker, sliders, resolution and stress.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/EFFECTS_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch or reprint the current case after a verdict.
       *
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or repeats the details.
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the effect\n`);
        // An alternate screen can erase the pre-launch print.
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
 * Prints help for --help or with no action flag, a tiered case list for
 * --list, and otherwise awaits the interactive wizard so callers can catch
 * rejected promises.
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

/**
 * True when this module is executed directly as `node scripts/scaffold-wizard.mjs`.
 *
 * Guards the side-effecting main() call so tests can import exported helpers.
 */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
