#!/usr/bin/env node
/**
 * Progressive, human-executed checks for several inline graphics calls on one
 * source line.
 *
 * Drives a tiered walk (T1 through T5, then STRESS) over chained, nested and
 * stacked graphics calls that share a source row. Each case writes a generated
 * `.strudel` buffer, opens it through the controlled visual session, prints
 * numbered checks, and records the operator's verdict in a local JSONL log.
 * The default matrix deliberately keeps one call per line, so this wizard owns
 * the denser per-line cases. Opt-in only: never called by tests/run.sh,
 * make check, make verify, or CI.
 *
 * @module scripts/multi-call-wizard
 * @see docs/MULTI_CALL_MANUAL.md
 */
// Progressive multi-call-per-line visual checks. Tiers escalate from two same
// calls on one line to mixed, nested, stacked, lifecycle and stress cases.
// Opt-in only: never part of tests/run.sh, make check, make verify, or CI.
// See docs/MULTI_CALL_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/**
 * Paths and protocol tag for this walk.
 *
 * REPO_ROOT is the repository root, RESULTS_DIR is the JSONL log directory,
 * and CHECKLIST_VERSION is stamped into every appended result record.
 */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/**
 * Directory holding this walk's JSONL result logs under `tests/fixtures`.
 */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/multi-call-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/multi-call-wizard/1';

/**
 * Parsed CLI options for the parity walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without opening Neovim.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter.
 * @property {string|null} tier - Tier id filter.
 * @property {boolean} stress - Shorthand for the STRESS tier.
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
 * Shape of a tier descriptor in TIERS.
 *
 * @typedef {object} CallTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/**
 * Ordered escalation tiers for the multi-call walk.
 *
 * Frozen so the walk order stays stable. T4 moves calls into variables and
 * stacks, T5 covers edits and lifecycle, and STRESS runs last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'same widget twice', focus: 'two calls of one kind share a row' },
  { id: 'T2', title: 'mixed widgets', focus: 'two different kinds share a row' },
  { id: 'T3', title: 'three calls and options', focus: 'nesting, option literals and transformations' },
  { id: 'T4', title: 'stack and variables', focus: 'calls inside stack and chained from a variable' },
  { id: 'T5', title: 'edit and lifecycle', focus: 'edits, insertion, scrolling and visual toggle' },
  { id: 'STRESS', title: 'stress', focus: 'four or five calls, repeated keys, two dense rows' },
]);

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human walk really does escalate.
/**
 * Shape of one multi-call case.
 *
 * @typedef {object} CallCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T5 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} keys - Helper widget keys the frames must carry.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Frozen multi-call case catalog.
 *
 * Every case was probed against the real hidden engine: the listed keys are
 * the per-occurrence `widget_key` values its `pattern_events`/frames emit.
 * Complexity increases strictly across the whole walk.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<CallCase>} CallCaseList
 */
export const CASES = Object.freeze([
  {
    id: 'M001-two-pianoroll', tier: 'T1', step: 1, complexity: 1,
    title: 'two piano rolls on one line',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._pianoroll()'],
    keys: ['_pianoroll:0', '_pianoroll:1'],
    steps: [
      'Evaluate and wait for the hidden runtime ready notice',
      'Confirm the second call appears on its own virtual line and its frame renders below that line',
      'Confirm both frames persist through several refreshes and neither covers the next line',
    ],
    check: 'two same-kind calls get separate virtual call lines and frames',
  },
  {
    id: 'M002-two-punchcard', tier: 'T1', step: 2, complexity: 2,
    title: 'two punchcards on one line',
    lines: ['s("bd hh").gain(0.02)._punchcard()._punchcard()'],
    keys: ['_punchcard:0', '_punchcard:1'],
    steps: [
      'Evaluate and confirm two punchcard frames under the one source line',
      'Confirm both show the same sample pattern and stay separate after scrolling',
      'Confirm no notice about duplicated widget keys appears',
    ],
    check: 'sample-based widgets also get independent per-line frames',
  },

  {
    id: 'M010-pianoroll-punchcard', tier: 'T2', step: 1, complexity: 3,
    title: 'piano roll plus punchcard',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate and confirm two frames of different shapes below the source line',
      'Confirm neither frame replaces the other on later refreshes',
      'Confirm the next source line stays visible below both frames',
    ],
    check: 'different widget kinds coexist on one row',
  },
  {
    id: 'M011-pianoroll-scope', tier: 'T2', step: 2, complexity: 4,
    title: 'piano roll plus scope',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._scope()'],
    keys: ['_pianoroll:0', '_scope:0'],
    steps: [
      'Evaluate; audio consent is granted by default, so run :StrdlEval once to start a set',
      'Confirm a piano-roll frame and a scope frame under the same source line',
      'Confirm the scope baseline or waveform does not overwrite the piano roll',
    ],
    check: 'an analyser and a painter share a row without clobbering each other',
  },
  {
    id: 'M012-punchcard-spiral', tier: 'T2', step: 3, complexity: 5,
    title: 'punchcard plus spiral',
    lines: ['note("c4 e4").gain(0.02)._punchcard()._spiral()'],
    keys: ['_punchcard:0', '_spiral:0'],
    steps: [
      'Evaluate and confirm a wide punchcard frame and a square spiral frame',
      'Confirm both stay anchored to the same line while scrolling',
      'Confirm no frame arrives late from the previous case',
    ],
    check: 'differently sized frames stack on one source row',
  },
  {
    id: 'M013-pitchwheel-spectrum', tier: 'T2', step: 4, complexity: 6,
    title: 'pitchwheel plus spectrum',
    lines: ['note("c4 e4").gain(0.02)._pitchwheel()._spectrum()'],
    keys: ['_pitchwheel:0', '_spectrum:0'],
    steps: [
      'Evaluate, then run :StrdlEval once to start a set for the analyser',
      'Confirm both square frames under the one source line',
      'Confirm the spectrum baseline does not hide the pitchwheel frame',
    ],
    check: 'two square analyser/painter frames remain distinct',
  },

  {
    id: 'M020-three-chained', tier: 'T3', step: 1, complexity: 7,
    title: 'three chained widgets',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()._spiral()'],
    keys: ['_pianoroll:0', '_punchcard:0', '_spiral:0'],
    steps: [
      'Evaluate and confirm three frames under the one source line',
      'Confirm each frame has its own shape and none is a duplicate of another',
      'Confirm none of the three covers the following source line',
    ],
    check: 'three kinds chain on one row with three distinct frames',
  },
  {
    id: 'M021-options-each', tier: 'T3', step: 2, complexity: 8,
    title: 'option literals on each call',
    lines: ['note("c4 e4").gain(0.02)._pianoroll({ cycles: 2, labels: true })._spiral({ size: 160 })._punchcard({ fold: 1 })'],
    keys: ['_pianoroll:0', '_spiral:0', '_punchcard:0'],
    steps: [
      'Evaluate and confirm all three frames render',
      'Confirm the spiral is smaller than the piano roll and the punchcard keeps its fold',
      'Confirm option literals on one call do not change the buffer text',
    ],
    check: 'per-call options are scoped to their own frame on a shared row',
  },
  {
    id: 'M022-color-transform', tier: 'T3', step: 3, complexity: 9,
    title: 'transformation after repeated calls',
    lines: ['note("c4 e4").gain(0.02)._punchcard()._punchcard().color("red")'],
    keys: ['_punchcard:0', '_punchcard:1'],
    steps: [
      'Evaluate and confirm two frames under the source line',
      'Confirm both punchcards reflect the later red transformation',
      'Confirm the colour does not merge the two frames into one',
    ],
    check: 'a later .color() reaches every per-line call without merging keys',
  },
  {
    id: 'M023-nested-add', tier: 'T3', step: 4, complexity: 10,
    title: 'nested call inside add()',
    lines: ['note("c4 e4").gain(0.02)._pianoroll().add(note("g4 b4").gain(0.02)._pianoroll())'],
    keys: ['_pianoroll:0', '_pianoroll:1'],
    steps: [
      'Evaluate and confirm two frames from the one nested expression',
      'Confirm each frame shows its own note pattern rather than the stacked mix',
      'Confirm both survive a second :StrdlEval without duplication',
    ],
    check: 'nested calls keep independent captured patterns and keys',
  },

  {
    id: 'M030-stack-two', tier: 'T4', step: 1, complexity: 11,
    title: 'stack with two calls',
    lines: ['stack(note("c4 e4").gain(0.02)._pianoroll(), note("g4 b4").gain(0.02)._punchcard())'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate and confirm two frames below the single stack line',
      'Confirm each frame reflects its own note pattern',
      'Confirm no frame is drawn for the stack container itself',
    ],
    check: 'calls nested in stack keep their own patterns on one row',
  },
  {
    id: 'M031-stack-three', tier: 'T4', step: 2, complexity: 12,
    title: 'stack with three calls',
    lines: [
      'stack(note("c4 e4").gain(0.02)._pianoroll(),',
      '  note("g4 b4").gain(0.02)._punchcard(),',
      '  note("e4 g4").gain(0.02)._spiral())',
    ],
    keys: ['_pianoroll:0', '_punchcard:0', '_spiral:0'],
    steps: [
      'Evaluate and confirm three frames anchored to the opening stack line',
      'Confirm the formatted continuation lines do not each gain a frame',
      'Confirm scrolling keeps all three on the same source row',
    ],
    check: 'a multi-line logical statement still yields one row of three frames',
  },
  {
    id: 'M032-variable-calls', tier: 'T4', step: 3, complexity: 13,
    title: 'calls chained from a variable',
    lines: ['const p = note("c4 e4").gain(0.02);', 'p._pianoroll()._punchcard()'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate and confirm both frames under the p._pianoroll() line',
      'Confirm the definition line carries no frame of its own',
      'Confirm both frames follow the variable pattern after an edit and re-evaluation',
    ],
    check: 'a variable-backed pattern feeds both calls on one row',
  },

  {
    id: 'M040-edit-one', tier: 'T5', step: 1, complexity: 14,
    title: 'editing one call refreshes both frames',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate, then change c4 to g4 and run :StrdlEval again',
      'Confirm both frames update and no stale copy of the old pattern remains',
      'Confirm exactly two frames stay on the line after several edits',
    ],
    check: 'latest evaluation replaces both per-line frames without ghosts',
  },
  {
    id: 'M041-scroll', tier: 'T5', step: 2, complexity: 15,
    title: 'frames follow one row while scrolling',
    lines: [
      '// padding above',
      '// padding above',
      'note("c4 e4").gain(0.02)._pianoroll()._punchcard()',
      '// padding below',
      '// padding below',
    ],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate and confirm neither padding comment carries a frame',
      'Scroll up and down several times and confirm both frames stay with the pattern row',
      'Confirm no image is left behind at an old screen row',
    ],
    check: 'multiple frames on a row share its scroll anchoring',
  },
  {
    id: 'M042-insert-line', tier: 'T5', step: 3, complexity: 16,
    title: 'inserting a line above moves both frames',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()', '// insertion target'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate, then use O on the second line to insert a comment above the pattern',
      'Confirm both frames move to the new row without re-evaluation',
      'Confirm the inserted comment carries no frame',
    ],
    check: 'per-line reservations follow their source row through insertions',
  },
  {
    id: 'M043-visual-toggle', tier: 'T5', step: 4, complexity: 17,
    title: 'visual gate clears and restores both frames',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()'],
    keys: ['_pianoroll:0', '_punchcard:0'],
    steps: [
      'Evaluate, then run :StrdlVisual off and confirm both frames disappear',
      'Run :StrdlVisual on and :StrdlEval again',
      'Confirm exactly two frames return, not four',
    ],
    check: 'the visual gate clears every per-line key and restores it once',
  },

  {
    id: 'M050-four-calls', tier: 'STRESS', step: 1, complexity: 18,
    title: 'four different calls on one line',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()._spiral()._pitchwheel()'],
    keys: ['_pianoroll:0', '_punchcard:0', '_spiral:0', '_pitchwheel:0'],
    steps: [
      'Evaluate and confirm four distinct frames under the one line',
      'Confirm no frame covers the next source line',
      'Confirm the set stays stable through several refreshes',
    ],
    check: 'four kinds stack on one row without overlap',
  },
  {
    id: 'M051-five-calls', tier: 'STRESS', step: 2, complexity: 19,
    title: 'five calls including two analysers',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._punchcard()._spiral()._scope()._spectrum()'],
    keys: ['_pianoroll:0', '_punchcard:0', '_spiral:0', '_scope:0', '_spectrum:0'],
    steps: [
      'Evaluate, then run :StrdlEval once to start a set for the analysers',
      'Confirm five frames under the one source line, each with its own shape',
      'Confirm no stale frame from an earlier case remains after scrolling',
    ],
    check: 'the maximum default matrix layer fits on a single row',
  },
  {
    id: 'M052-many-same', tier: 'STRESS', step: 3, complexity: 20,
    title: 'four identical calls on one line',
    lines: ['note("c4 e4").gain(0.02)._pianoroll()._pianoroll()._pianoroll()._pianoroll()'],
    keys: ['_pianoroll:0', '_pianoroll:1', '_pianoroll:2', '_pianoroll:3'],
    steps: [
      'Evaluate and confirm four piano-roll frames stacked below the line',
      'Confirm none of the four is dropped or merged into another frame',
      'Confirm a second :StrdlEval leaves exactly four frames',
    ],
    check: 'four same-kind occurrence keys stay independent',
  },
  {
    id: 'M053-two-dense-rows', tier: 'STRESS', step: 4, complexity: 21,
    title: 'two source rows with two calls each',
    lines: [
      'note("c4 e4").gain(0.02)._pianoroll()._punchcard()',
      'note("g4 b4").gain(0.02)._spiral()._pitchwheel()',
    ],
    keys: ['_pianoroll:0', '_punchcard:0', '_spiral:0', '_pitchwheel:0'],
    steps: [
      'Evaluate and confirm two frames below each source line, four in total',
      'Confirm the second row starts below the first row frames, not on top of them',
      'Scroll and confirm each pair follows its own source row',
    ],
    check: 'per-line reservations keep two dense rows separate',
  },
]);

/**
 * Render a case into a `.strudel` buffer for manual multi-call checks.
 *
 * Combines the case's Strudel lines with @strdl metadata, tier and complexity
 * annotations, the expected helper keys and frame count, numbered steps and
 * repeatable commands including a focused `--only` rerun. Pure: returns text
 * without writing files.
 *
 * @param {CallCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see CallCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {CallTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Multi call ${testCase.id}`,
    '// @strdl tags: test, multi-call, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    `// Expected frames: ${testCase.keys.length} (one per widget key below)`,
    `// Expected widget keys: ${testCase.keys.join(', ')}`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/MULTI_CALL_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval          re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlVisual off    clear all inline frames',
    '//   :StrdlVisual on     restore inline frames, then re-evaluate',
    '//   :checkhealth strdl  inspect runtime and visual state',
    '//   :q                  return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/multi-call-wizard.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, expected keys, steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because Neovim's
 * alternate screen can erase the first print.
 *
 * @param {CallCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {CallTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  process.stdout.write(`  ${green('FRAMES:')} ${testCase.keys.length} (${testCase.keys.join(', ')})\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * Recognises -h/--help, --list, --run, --no-launch, --resume, --stress,
 * --only, --tier and --results. Value-taking flags consume the next argv
 * element; an unknown flag or a missing value throws.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Options with boolean flags and nullable string values.
 * @throws {Error} On an unknown option or a missing --only/--tier/--results value.
 * @private
 */
function parse_args(argv) {
  /** @type {WizardOptions} */
  const options = {
    help: false, list: false, run: false, noLaunch: false, resume: false,
    only: null, tier: null, stress: false, results: null,
  };
  for (let index = 0; index < argv.length; index += 1) {
    switch (argv[index]) {
      case '-h': case '--help': options.help = true; break;
      case '--list': options.list = true; break;
      case '--run': options.run = true; break;
      case '--no-launch': options.noLaunch = true; break;
      case '--resume': options.resume = true; break;
      case '--stress': options.stress = true; break;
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
 * Lists every supported flag, the interactive response keys and the manual
 * procedure document. Pure: returns a string without writing to stdout.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/multi-call-wizard.mjs [options]',
    '',
    'Progressive, human-executed checks for multiple inline graphics calls on',
    'one source line. Tiers T1..T5 add complexity one step at a time; STRESS',
    'runs last. Opt-in only: never part of tests/run.sh, make check, verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T5 or STRESS)',
    '  --stress            shorthand for --tier STRESS',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Audio consent is granted by default for analyser cases; a :StrdlEval after',
    'the opening refresh-only evaluation starts the set.',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/MULTI_CALL_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * Spawns `sh scripts/visual-session.sh` synchronously with inherited stdio and
 * STRDL_VISUAL_CASE / STRDL_VISUAL_FILE environment variables so the child can
 * read the case id and buffer path. This is a visible, opt-in terminal session.
 *
 * @param {CallCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on spawn failure or non-zero exit,
 *   otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = { ...process.env, STRDL_VISUAL_CASE: testCase.id, STRDL_VISUAL_FILE: file };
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
 * Creates the parent directory when needed and writes a single line containing
 * the checklist version, an ISO timestamp, and the caller's fields spread last
 * so they take precedence over the defaults.
 *
 * @param {string} file - Absolute path of the JSONL log.
 * @param {ResultRecord} record - Result fields such as `case_id`, `status` and `note`.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select the cases the wizard should walk.
 *
 * --only filters by case-id substring and throws when nothing matches;
 * otherwise --tier/--stress filters by tier; otherwise, when --resume is set,
 * ids already recorded as pass are removed. Only one filter branch applies.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {CallCaseList} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.only) {
    const only = options.only;
    cases = cases.filter((testCase) => testCase.id.includes(only));
    if (cases.length === 0) throw new Error(`no case matches --only ${only}`);
  } else if (options.tier || options.stress) {
    const tier = options.stress ? 'STRESS' : options.tier;
    cases = cases.filter((testCase) => testCase.tier === tier);
    if (cases.length === 0) throw new Error(`no case matches --tier ${tier}`);
  } else if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  return cases;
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
 * Run the interactive multi-call walk.
 *
 * Requires a TTY. Creates the results directory, optionally reads the most
 * recent log for passed ids, writes each case buffer into a fresh temp
 * directory, launches Neovim unless --no-launch, and prompts for
 * pass/fail/skip/note/relaunch/quit. Every response is appended to the JSONL
 * log; the readline interface and temp directory are closed in a finally block.
 * Quitting early returns the summary for responses recorded so far.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-multi-call-'));

  process.stdout.write(`${blue('Multi-call walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from two same calls to five mixed calls. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/MULTI_CALL_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Relaunch the current case after a verdict.
       * @param {boolean} [initial=false] - Whether this is the first launch.
       * @returns {void} Nothing; restarts the session or records a skip.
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
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the visuals\n`);
        // Neovim's alternate screen can erase the pre-launch print.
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
 * Prints help for --help or when no action flag is given, prints the tiered
 * case list for --list, and otherwise awaits the interactive wizard so callers
 * can catch rejected promises.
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
 * True when this module is executed as `node scripts/multi-call-wizard.mjs`.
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
