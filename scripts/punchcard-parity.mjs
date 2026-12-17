#!/usr/bin/env node
/**
 * Progressive, human-executed inline `_punchcard` parity checks.
 *
 * Drives a tiered manual walk (T1 through T5, then STRESS) that writes a
 * generated `.strudel` buffer, opens it in Neovim, prints case steps, and
 * appends the operator's pass/fail/skip/note response to a local JSONL log.
 * Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/punchcard-parity
 * @see docs/PUNCHCARD_PARITY_MANUAL.md
 */
// Progressive, human-executed inline _punchcard parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/PUNCHCARD_PARITY_MANUAL.md for the procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/punchcard-parity/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/punchcard-parity/1';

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
 * @typedef {object} ParityTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/**
 * Ordered escalation tiers for the parity walk.
 *
 * Frozen so the walk order stays stable. T2 includes documented painter
 * no-ops; T4 checks transformations and STRESS runs last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one painter option at a time, including documented no-ops' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line capture, anchors, and transformations' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many notes, many widgets, rapid eval, option overload' },
]);

// No gain here: the painter applies gain to globalAlpha, so a quiet gain
// makes notes 2% opaque and invisible. Parity cases are refresh-only, so no
// audio is started and no gain suppression is needed.
/**
 * Build a silent note pattern for a parity case.
 *
 * Wraps the pattern in `note("...")` without a `gain()` call: the painter maps
 * gain to globalAlpha, so a quiet gain would make notes nearly invisible. Cases
 * are refresh-only and start no audio, so no gain suppression is required.
 *
 * @param {string} pattern - Strudel note pattern text.
 * @returns {string} A `note("...")` expression.
 * @private
 */
const quiet = (pattern) => `note("${pattern}")`;
/**
 * Build an `_punchcard()` painter call with optional literal options.
 *
 * @param {string} [options] - Literal object body for the call, or a falsy value
 *   for a bare `_punchcard()`.
 * @returns {string} A Strudel painter call expression.
 * @private
 */
const card = (options) => (options ? `._punchcard(${options})` : '._punchcard()');

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
/**
 * Shape of one parity case.
 *
 * @typedef {object} ParityCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T5 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 * @property {boolean} [no_audio] - Launch the session without audio consent for
 *   baseline cases whose check requires no set to be playing.
 */
/**
 * Frozen parity case catalog.
 *
 * Authored cases progress from a baseline frame through documented no-ops,
 * combinations, multiple widgets, lifecycle and stress. The complexity field
 * increases strictly so the human walk escalates.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ParityCase>} ParityCaseList
 */
export const CASES = Object.freeze([
  {
    id: 'C001-empty', tier: 'T1', step: 1, complexity: 1,
    title: 'no graphics call renders nothing',
    lines: [quiet('c4 e4 g4')],
    steps: [
      'Run :StrdlEval and confirm zero inline images appear',
      'Confirm no unavailable-backend notice is shown',
      'Confirm the composition buffer text is unchanged',
    ],
    check: 'zero frames and no backend notice without a graphics call',
  },
  {
    id: 'C002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one punchcard below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4') + card()],
    steps: [
      'Confirm one inline PNG appears directly below the _punchcard line',
      'Confirm four distinct note rows and a centered playhead',
      'Confirm no audio started and no error notice appeared',
    ],
    check: 'one frame, four rows, centered playhead, no audio consent needed',
  },

  {
    id: 'C010-fold0', tier: 'T2', step: 1, complexity: 3,
    title: 'fold 0 uses the MIDI range',
    lines: [quiet('c2 e2 g2 b2 c4 e4 g4 b4') + card('{ fold: 0, minMidi: 36, maxMidi: 72 }')],
    steps: [
      'Compare with C002 and confirm rows spread over the wider MIDI 36..72 range',
      'Confirm the same notes remain visible',
    ],
    check: 'fold 0 maps rows to MIDI values instead of distinct-note ranks',
  },
  {
    id: 'C011-vertical', tier: 'T2', step: 2, complexity: 4,
    title: 'vertical swaps the axes',
    lines: [quiet('c4 e4 g4 b4') + card('{ vertical: 1 }')],
    steps: [
      'Confirm time now runs down the canvas and note rows run across it',
      'Confirm the playhead line is horizontal',
    ],
    check: 'vertical mode rotates the grid and the playhead',
  },
  {
    id: 'C012-labels', tier: 'T2', step: 3, complexity: 5,
    title: 'labels print note names',
    lines: [quiet('c4 e4 g4 b4') + card('{ labels: 1 }')],
    steps: [
      'Confirm note names are drawn inside the note cells',
      'Confirm the label colour contrasts with the note fill',
    ],
    check: 'labels are visible and legible inside the notes',
  },
  {
    id: 'C013-flip', tier: 'T2', step: 4, complexity: 6,
    title: 'flipTime and flipValues mirror the grid',
    lines: [quiet('c4 e4 g4 b4') + card('{ flipTime: 1, flipValues: 1 }')],
    steps: [
      'Compare with C002 and confirm notes mirror horizontally and vertically',
      'Confirm the playhead stays visible after both flips',
    ],
    check: 'both flips visibly mirror the pattern without losing the playhead',
  },
  {
    id: 'C014-colors', tier: 'T2', step: 5, complexity: 7,
    title: 'all colour roles are forwarded',
    lines: [quiet('c4 e4 g4 b4') + card('{ active: "#ffdd00", inactive: "#4444ff", background: "#001122", playheadColor: "white" }')],
    steps: [
      'Confirm active notes are yellow and inactive notes blue',
      'Confirm the canvas background is dark blue and the playhead is white',
    ],
    check: 'active, inactive, background, and playhead colours all change',
  },
  {
    id: 'C015-fill', tier: 'T2', step: 6, complexity: 8,
    title: 'fill 0 leaves notes outlined',
    lines: [quiet('c4 e4 g4 b4') + card('{ fill: 0, stroke: "white", inactive: "#4444ff", active: "#ffdd00", background: "#001122" }')],
    steps: [
      'Compare with C002 and confirm the note cells are outlines rather than filled',
      'Confirm the outlines use the bright inactive/active colours',
      'Note: the painter uses active/inactive for stroke colour; `stroke` only enables stroking',
    ],
    check: 'fill 0 and stroke produce bright outlines instead of fills',
  },
  {
    id: 'C016-fill-active', tier: 'T2', step: 7, complexity: 9,
    title: 'fillActive and strokeActive target the sounding note',
    lines: [quiet('c4 e4 g4 b4') + card('{ fill: 0, fillActive: 1, stroke: "white", inactive: "#4444ff", active: "#ffdd00", background: "#001122" }')],
    steps: [
      'Confirm the sounding note is filled while inactive notes stay outlined',
      'Confirm the frame keeps animating without errors',
    ],
    check: 'fill 0 with fillActive 1 fills only the sounding note',
  },
  {
    id: 'C017-hide-inactive', tier: 'T2', step: 8, complexity: 10,
    title: 'hideInactive and colorizeInactive',
    lines: [quiet('c4 e4 g4 b4') + card('{ hideInactive: 1, colorizeInactive: 0 }')],
    steps: [
      'Confirm inactive notes are hidden or neutral while the active note stays visible',
      'Confirm the playhead remains visible',
    ],
    check: 'inactive-note visibility and colour controls are forwarded',
  },
  {
    id: 'C018-hide-negative', tier: 'T2', step: 9, complexity: 11,
    title: 'hideNegative drops pre-cycle-zero notes',
    lines: [quiet('c4 e4 g4 b4') + card('{ hideNegative: 1 }')],
    steps: [
      'Evaluate in a fresh session so the clock is still in its first cycle',
      'Compare with C002: haps before cycle 0 must be absent on the left side',
      'Let several cycles pass and confirm the frame keeps updating',
    ],
    check: 'negative-onset notes are filtered; later cycles still animate',
  },
  {
    id: 'C019-smear', tier: 'T2', step: 10, complexity: 12,
    title: 'smear is accepted without failing evaluation',
    lines: [quiet('c4 e4 g4 b4') + card('{ smear: 0.5 }')],
    steps: [
      'This walk is refresh-only: the clock does not advance, so no smear trail can appear. Pass on a clean, bounded frame',
      'Confirm the frame renders with no parse or evaluation error',
      'Confirm no notice about oversize frames appears',
    ],
    check: 'smear parses and keeps the frame bounded; trails require a running set and are not expected here',
  },
  {
    id: 'C020-id-noop', tier: 'T2', step: 11, complexity: 13,
    title: 'id does not filter captured notes',
    lines: [quiet('c4 e4 g4 b4') + card('{ id: 2 }')],
    steps: [
      'Compare with C002 and confirm the same four note rows are visible',
      'Confirm the frame is not blank despite the tag-like option',
    ],
    check: 'id is dropped so captured haps are not filtered out',
  },
  {
    id: 'C021-window-noop', tier: 'T2', step: 12, complexity: 14,
    title: 'cycles and playhead are painter no-ops in this wrapper',
    lines: [quiet('c4 e4 g4 b4') + card('{ cycles: 8, playhead: 0 }')],
    steps: [
      'Confirm the frame still renders without error',
      'Confirm the window stays like C002: the painter derives it from the fixed timeframe',
    ],
    check: 'cycles/playhead are documented no-ops rather than silently rewritten',
  },

  {
    id: 'C030-style-combo', tier: 'T3', step: 1, complexity: 15,
    title: 'colours, labels, and vertical together',
    lines: [quiet('c4 e4 g4 b4') + card('{ active: "#ffdd00", inactive: "#4444ff", labels: 1, vertical: 1 }')],
    steps: [
      'Confirm one rotated grid with yellow active and blue inactive notes',
      'Confirm labels remain legible after rotation',
    ],
    check: 'style and layout options compose on one frame',
  },
  {
    id: 'C031-fold-combo', tier: 'T3', step: 2, complexity: 16,
    title: 'fold 0 with autorange and a MIDI window',
    lines: [quiet('c2 e2 g2 b2 c4 e4 g4 b4') + card('{ fold: 0, autorange: 1, minMidi: 36, maxMidi: 72 }')],
    steps: [
      'Confirm all eight notes remain visible inside the requested range',
      'Confirm no row clipping appears at the canvas edges',
    ],
    check: 'MIDI range and autorange produce one coherent frame',
  },
  {
    id: 'C032-window-combo', tier: 'T3', step: 3, complexity: 17,
    title: 'hideNegative with flips and a label',
    lines: [quiet('c4 e4 g4 b4') + card('{ hideNegative: 1, flipTime: 1, flipValues: 1, labels: 1 }')],
    steps: [
      'Confirm mirrored notes with labels and no pre-cycle-zero notes',
      'Confirm the playhead is still visible',
    ],
    check: 'filtering, mirroring, and labels compose correctly',
  },

  {
    id: 'C040-two-cards', tier: 'T4', step: 1, complexity: 18,
    title: 'two punchcards read their own patterns',
    lines: [
      quiet('c4 e4') + card('{ labels: 1 }'),
      quiet('g4 b4') + card('{ vertical: 1 }'),
    ],
    steps: [
      'Confirm one frame under each source line',
      'Confirm the first shows labels and the second rotated rows, not a mixed copy',
      'Scroll and confirm each frame follows its own line',
    ],
    check: 'per-line capture keeps independent patterns and anchors',
  },
  {
    id: 'C041-mixed-widgets', tier: 'T4', step: 2, complexity: 19,
    title: 'punchcard alongside other graphics calls',
    lines: [
      quiet('c4 e4 g4 b4') + card('{ labels: 1 }'),
      quiet('c4 e4 g4 b4') + '._pianoroll()',
      quiet('c4 e4 g4 b4') + '._scope()',
    ],
    steps: [
      'Confirm three frames, one per graphics line, with no duplicates',
      'Confirm the punchcard shows its own notes and options',
      'Confirm no frame drifts into the neighbouring line after scrolling',
    ],
    check: 'mixed widget buffers keep independent painters and keys',
  },
  {
    id: 'C042-transform', tier: 'T4', step: 3, complexity: 20,
    title: 'transformations after the call reach the painter',
    lines: [
      quiet('c4 e4 g4 b4').concat('.color("<red green blue yellow>")') + card('{ labels: 1 }'),
      quiet('c4 e4 g4 b4') + card('{ active: "#ffdd00" }'),
    ],
    steps: [
      'Confirm the first frame uses the transformed colours while the second uses yellow',
      'Confirm neither frame leaks the other line’s settings',
    ],
    check: 'onPaint transformations are captured per occurrence',
  },

  {
    id: 'C050-edit', tier: 'T5', step: 1, complexity: 21,
    title: 'editing options refreshes the same frame',
    lines: [quiet('c4 e4 g4 b4') + card('{ active: "#ff0000" }')],
    steps: [
      'Evaluate, then change the colour to "#0000ff" and re-evaluate',
      'Confirm one frame remains under the line and its active notes are now blue',
      'Confirm no ghost frame or error notice survives the edit',
    ],
    check: 'latest-wins evaluation replaces the earlier frame in place',
  },
  {
    id: 'C051-toggle', tier: 'T5', step: 2, complexity: 22,
    title: 'visual gate clears and restores the frame',
    lines: [quiet('c4 e4 g4 b4') + card()],
    steps: [
      'Run :StrdlVisual off and confirm the frame is removed',
      'Run :StrdlVisual on and re-evaluate, then confirm exactly one frame returns',
      'Confirm audio is unaffected by the visual toggle',
    ],
    check: 'the visual gate clears and restores frames without duplication',
  },
  {
    id: 'C052-scroll', tier: 'T5', step: 3, complexity: 23,
    title: 'placement survives scrolling',
    lines: [
      '// padding above',
      '// padding above',
      quiet('c4 e4 g4 b4') + card('{ labels: 1 }'),
      '// padding below',
      '// padding below',
    ],
    steps: [
      'Confirm the frame sits below the graphics line, not on top of it',
      'Scroll up and down several times and confirm the frame follows its source line',
      'Confirm no image is left behind at the old screen row',
    ],
    check: 'reserved virtual rows keep the frame anchored while scrolling',
  },

  {
    id: 'C060-many-notes', tier: 'STRESS', step: 1, complexity: 24,
    title: 'many notes in one frame',
    lines: [quiet('c2 d2 e2 f2 g2 a2 b2 c3 d3 e3 f3 g3 a3 b3 c4 e4 g4 b4') + card('{ labels: 1 }')],
    steps: [
      'Confirm all 18 note rows are visible and labelled without clipping',
      'Confirm the canvas grows tall enough and does not cover the next line',
      'Confirm the frame keeps animating without errors',
    ],
    check: 'tall canvas, every note visible, no clipping or overlap',
  },
  {
    id: 'C061-many-widgets', tier: 'STRESS', step: 2, complexity: 25,
    title: 'seven graphics calls in one buffer',
    lines: [
      quiet('c4 e4') + card('{ labels: 1 }'),
      quiet('g4 b4') + card('{ vertical: 1 }'),
      quiet('c5 e5') + card('{ fold: 0, minMidi: 36, maxMidi: 72 }'),
      quiet('g5 b5') + card('{ hideNegative: 1 }'),
      quiet('c4 g4') + '._pianoroll()',
      quiet('e4 b4') + '._pitchwheel()',
      quiet('c3 g3') + '._spiral()',
    ],
    steps: [
      'Confirm one frame per graphics line and no duplicate frames',
      'Confirm each punchcard shows its own notes and options',
      'Confirm no frame drifts into the neighbouring line after scrolling',
    ],
    check: 'maximum widget stack keeps independent painters, keys, and anchors',
  },
  {
    id: 'C062-rapid-eval', tier: 'STRESS', step: 3, complexity: 26,
    title: 'rapid repeated evaluation',
    lines: [quiet('c4 e4 g4 b4') + card('{ labels: 1, fold: 0 }')],
    steps: [
      'Run :StrdlEval ten times in quick succession',
      'Confirm only one frame remains under the line when evaluation settles',
      'Confirm no stale notes, duplicate images, or error notices remain',
    ],
    check: 'latest-wins evaluation leaves exactly one correct frame',
  },
  {
    id: 'C063-option-stress', tier: 'STRESS', step: 4, complexity: 27,
    title: 'quoted values, many keys, and repeated edits',
    lines: [
      quiet('c4 e4 g4 b4') + card('{ active: "#ffdd00", inactive: "#4444ff", background: "#001122", playheadColor: "white", cycles: 2, playhead: 0.25, flipTime: 1, flipValues: 1, hideNegative: true, fold: 2, vertical: true, labels: true, fill: 1, fillActive: true, strokeActive: false, stroke: "white", hideInactive: 0, colorizeInactive: 1, fontFamily: "monospace", minMidi: 30, maxMidi: 80, autorange: 1, smear: 0.25, id: 1 }'),
      quiet('c5 e5') + card('{ cycles: 1, playhead: 1, vertical: 1 }'),
    ],
    steps: [
      'Confirm both frames render and the quoted rgba-style value does not truncate the call',
      'Edit the first call’s colours and re-evaluate three times',
      'Confirm no stale frame, ghost, or evaluation error survives the edits',
    ],
    check: 'quoted commas, 25 keys, and repeated edits stay stable',
  },
]);

/**
 * Render a parity case into a `.strudel` buffer for manual evaluation.
 *
 * Combines the case's Strudel lines with @strdl metadata, tier and complexity
 * annotations, numbered manual steps, a check summary, and repeatable commands
 * (including a focused `--only` rerun). Pure: returns text without writing files.
 *
 * @param {ParityCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see ParityCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {ParityTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Punchcard parity ${testCase.id}`,
    '// @strdl tags: test, punchcard, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/PUNCHCARD_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           restart the hidden runtime only if it stopped',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/punchcard-parity.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',

  ].join('\n');
}
/**
 * Print a case's tier, title, manual steps and check to stdout.
 *
 * Called before launching Neovim and again after it closes, because Neovim's
 * alternate screen can erase the first print.
 *
 * @param {ParityCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {ParityTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) process.stdout.write(`  ${step}\n`);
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
    'Usage: node scripts/punchcard-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _punchcard parity checks. Tiers T1..T5',
    'add complexity one step at a time; STRESS runs last. Opt-in only: never',
    'part of tests/run.sh, make check, make verify, or CI.',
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
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/PUNCHCARD_PARITY_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in Neovim through the visual session script.
 *
 * Spawns `sh scripts/visual-session.sh` synchronously with inherited stdio and
 * STRDL_VISUAL_CASE / STRDL_VISUAL_FILE environment variables so the child can
 * read the case id and buffer path. Audio consent is granted by default; a case
 * with `no_audio` sets STRDL_VISUAL_AUDIO=0 so its baseline check stays valid.
 * This is a visible, opt-in terminal session.
 *
 * @param {ParityCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @returns {string|null} Problem description on spawn failure or non-zero exit,
 *   otherwise null.
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
    STRDL_VISUAL_AUDIO: testCase.no_audio ? '0' : '1',
  };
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
    .filter((name) => name.endsWith('.jsonl')).sort()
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
 * @returns {ParityCaseList} Cases to walk.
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
 * Run the interactive parity walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-punchcard-parity-'));

  process.stdout.write(`${blue('Punchcard parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a single frame to stress. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/PUNCHCARD_PARITY_MANUAL.md\n\n');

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
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the visual\n`);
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
 * True when this module is executed as `node scripts/punchcard-parity.mjs`.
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
