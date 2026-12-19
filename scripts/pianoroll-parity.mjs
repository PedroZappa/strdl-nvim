#!/usr/bin/env node
/**
 * Progressive, human-executed piano-roll parity checks.
 *
 * Drives a tiered manual walk (T1 through T5, then STRESS) that writes a
 * generated `.strudel` buffer, opens it in Neovim, prints case steps, and
 * appends the operator's pass/fail/skip/note response to a local JSONL log.
 * Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/pianoroll-parity
 * @see docs/PIANOROLL_PARITY_MANUAL.md
 */
// Progressive, human-executed piano-roll parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/PIANOROLL_PARITY_MANUAL.md for the procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/pianoroll-parity/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/pianoroll-parity/1';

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
 * Frozen so the walk order stays stable. T1 covers baseline rendering, T2..T5
 * add options, combinations, widgets and lifecycle, and STRESS runs last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one wrapper or painter option at a time' },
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

// Shared test config: fill notes in high-contrast colours and stroke every
// note. The active note stays unfilled (fillActive: false), so its bright
// outline is visible against the filled inactive notes even after the frame
// is scaled down to terminal cells. Cases that explicitly test these keys
// keep their own values.
/**
 * High-contrast painter options injected into every `_pianoroll` call.
 *
 * OUTLINE_OPTIONS is a literal object body; OUTLINE_KEYS lists the keys it
 * supplies so addOutline() can leave case-specific values untouched.
 */
const OUTLINE_OPTIONS = 'fill: 1, fillActive: false, strokeActive: 1, stroke: "#ffffff", '
  + 'active: "#ffdd00", inactive: "#4444ff", background: "#001122"';
const OUTLINE_KEYS = ['fill', 'fillActive', 'strokeActive', 'stroke', 'active', 'inactive', 'background'];

/**
 * Inject the shared outline options into each `_pianoroll(` call in a line.
 *
 * Scans with quote awareness and parenthesis-depth tracking so a quoted comma
 * or nested call cannot end the argument list early. Keys already set by a
 * case are preserved. A line without a complete call is returned unchanged;
 * no source buffer is mutated here.
 *
 * @param {string} line - Single Strudel source line.
 * @returns {string} Line with high-contrast outline options added per call.
 * @private
 */
function addOutline(line) {
  let result = '';
  let search = 0;
  while (search < line.length) {
    const at = line.indexOf('_pianoroll(', search);
    if (at < 0) {
      result += line.slice(search);
      break;
    }
    result += line.slice(search, at + '_pianoroll('.length);
    const open = at + '_pianoroll('.length;
    let depth = 1;
    let quote = null;
    let end = -1;
    for (let i = open; i < line.length; i++) {
      const ch = line[i];
      if (quote) {
        if (ch === '\\') i++;
        else if (ch === quote) quote = null;
      } else if (ch === '"' || ch === "'") {
        quote = ch;
      } else if (ch === '(') depth++;
      else if (ch === ')') {
        depth--;
        if (depth === 0) {
          end = i;
          break;
        }
      }
    }
    if (end < 0) {
      result += line.slice(open);
      break;
    }
    const inner = line.slice(open, end).trim();
    const body = inner.startsWith('{') && inner.endsWith('}')
      ? inner.slice(1, -1).trim() : inner;
    const additions = OUTLINE_OPTIONS.split(', ').filter((option) => {
      const key = option.split(':')[0];
      return !OUTLINE_KEYS.includes(key)
        || !new RegExp(`\\b${key}\\s*:`).test(body);
    });
    result += `{ ${[body, ...additions].filter(Boolean).join(', ')} })`;
    search = end + 1;
  }
  return result;
}

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
/**
 * Authored parity cases before outline options are injected.
 *
 * Each entry carries an id, tier, step, strictly increasing `complexity`, a
 * title, Strudel `lines`, manual `steps`, and a `check` summary. The deterministic
 * catalog test asserts that complexity increases so the human walk escalates.
 */
const RAW_CASES = [
  {
    id: 'P001-empty', tier: 'T1', step: 1, complexity: 1,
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
    id: 'P002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one piano-roll below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll()')],
    steps: [
      'Confirm one inline PNG appears directly below the _pianoroll line',
      'Confirm four distinct note rows and a centered playhead',
      'Confirm no audio started and no error notice appeared',
    ],
    check: 'one frame, four rows, centered playhead, no audio consent needed',
  },

  {
    id: 'P010-cycles', tier: 'T2', step: 1, complexity: 3,
    title: 'cycles derives the query window',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ cycles: 8 })')],
    steps: [
      'Compare with P002 and confirm the same notes are compressed across a wider time span',
      'Confirm notes near both window edges are still present',
    ],
    check: 'an eight-cycle window changes the horizontal scale without dropping edge notes',
  },
  {
    id: 'P011-playhead', tier: 'T2', step: 2, complexity: 4,
    title: 'playhead moves the window center',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ playhead: 0 })')],
    steps: [
      'Confirm the playhead line sits at the left edge, not the center',
      'Confirm the active note is highlighted at the start of the window',
    ],
    check: 'playhead 0 places the playhead at the left and keeps the active note visible',
  },
  {
    id: 'P012-overscan', tier: 'T2', step: 3, complexity: 5,
    title: 'overscan widens the query',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ overscan: 2 })')],
    steps: [
      'Confirm the frame renders with the playhead still centered',
      'Confirm no note is clipped at the left or right edge',
      'Confirm no evaluation error is reported',
    ],
    check: 'overscan keeps edge haps available and never breaks the frame',
  },
  {
    id: 'P013-hidenegative', tier: 'T2', step: 4, complexity: 6,
    title: 'hideNegative drops pre-cycle-zero haps',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ hideNegative: 1 })')],
    steps: [
      'Evaluate in a fresh session so the clock is still in its first cycle',
      'Compare with P002: haps before cycle 0 must be absent from the left side',
      'Let several cycles pass and confirm the frame keeps updating',
    ],
    check: 'negative-onset haps are filtered in the first cycle; later cycles still animate',
  },
  {
    id: 'P014-fold', tier: 'T2', step: 5, complexity: 7,
    title: 'fold 0 uses the MIDI range',
    lines: [quiet('c2 e2 g2 b2 c4 e4 g4 b4').concat('._pianoroll({ fold: 0, minMidi: 36, maxMidi: 72 })')],
    steps: [
      'Confirm note rows spread over the wider MIDI 36..72 range',
      'Confirm the same notes remain visible and labelled-free',
    ],
    check: 'fold 0 maps rows to MIDI values instead of distinct-note ranks',
  },
  {
    id: 'P015-vertical', tier: 'T2', step: 6, complexity: 8,
    title: 'vertical swaps the axes',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ vertical: 1 })')],
    steps: [
      'Confirm time now runs down the canvas and note rows run across it',
      'Confirm the playhead line is horizontal',
    ],
    check: 'vertical mode rotates the grid and the playhead',
  },
  {
    id: 'P016-labels', tier: 'T2', step: 7, complexity: 9,
    title: 'labels print note names',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ labels: 1 })')],
    steps: [
      'Confirm note names are drawn inside the note cells',
      'Confirm the label colour contrasts with the note fill',
    ],
    check: 'labels are visible and legible inside the notes',
  },
  {
    id: 'P017-flip', tier: 'T2', step: 8, complexity: 10,
    title: 'flipTime and flipValues mirror the grid',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ flipTime: 1, flipValues: 1 })')],
    steps: [
      'Compare with P002 and confirm notes mirror horizontally and vertically',
      'Confirm the playhead stays visible after both flips',
    ],
    check: 'both flips visibly mirror the pattern without losing the playhead',
  },
  {
    id: 'P018-colors', tier: 'T2', step: 9, complexity: 11,
    title: 'all colour roles are forwarded',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ active: "#ffdd00", inactive: "#4444ff", background: "#001122", playheadColor: "white" })')],
    steps: [
      'Confirm active notes are yellow and inactive notes blue',
      'Confirm the canvas background is dark blue and the playhead is white',
    ],
    check: 'active, inactive, background, and playhead colours all change',
  },

  {
    id: 'P020-window-combo', tier: 'T3', step: 1, complexity: 12,
    title: 'cycles, playhead and overscan together',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ cycles: 8, playhead: 0.25, overscan: 1 })')],
    steps: [
      'Confirm the eight-cycle compression and a playhead one quarter from the left',
      'Confirm notes remain visible on both sides of the playhead',
    ],
    check: 'combined window options produce one coherent, fully populated frame',
  },
  {
    id: 'P021-style-combo', tier: 'T3', step: 2, complexity: 13,
    title: 'outline-only vertical labelled pattern',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ vertical: 1, labels: 1, flipTime: 1, fill: 0, strokeActive: 1 })')],
    steps: [
      'Confirm the vertical axis, mirrored notes, outlines instead of fills, and labels',
      'Confirm no note is drawn as a solid block',
    ],
    check: 'vertical + labels + flip + outline-only compose correctly',
  },
  {
    id: 'P022-hidenegative-sparse', tier: 'T3', step: 3, complexity: 14,
    title: 'hideNegative on a sparse long-window pattern',
    lines: [quiet('c4 ~ ~ ~ ~ ~ ~ ~').concat('._pianoroll({ hideNegative: 1, cycles: 8, playhead: 0.5, overscan: 2, labels: 1 })')],
    steps: [
      'Evaluate in a fresh session and confirm only the sparse onset is drawn',
      'Confirm no trailing haps appear before cycle 0',
      'Wait for a second cycle and confirm the single note moves with the playhead',
    ],
    check: 'sparse pattern, wide window, overscan and hideNegative coexist',
  },
  {
    id: 'P023-all-options', tier: 'T3', step: 4, complexity: 15,
    title: 'every documented option on one call',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ cycles: 2, playhead: 0.25, overscan: 1, hideNegative: true, flipTime: 1, flipValues: 1, inactive: "#4444ff", active: "#ffdd00", background: "#001122", playheadColor: "white", smear: 0.25, minMidi: 30, maxMidi: 80, autorange: 1, timeframe: 2, fold: 2, vertical: true, labels: true, fill: 1, fillActive: false, strokeActive: 1, stroke: "#ffffff", hideInactive: 0, colorizeInactive: 1, fontFamily: "monospace" })')],
    steps: [
      'Confirm a frame renders with visible notes and no evaluation error',
      'Confirm the many-option call does not change the buffer text',
      'Confirm the opt-in matrix equivalent passes with make real-pianoroll-matrix',
    ],
    check: 'all documented painter keys, including deprecated timeframe, parse and render together',
  },

  {
    id: 'P030-two-rolls', tier: 'T4', step: 1, complexity: 16,
    title: 'two piano-rolls on separate lines',
    lines: [
      quiet('c4 e4').concat('._pianoroll({ labels: 1 })'),
      quiet('g4 b4').concat('._pianoroll({ vertical: 1 })'),
    ],
    steps: [
      'Confirm two frames, each below its own source line',
      'Confirm the upper frame is labelled and the lower frame is vertical',
      'Confirm neither frame shows the other line’s notes',
    ],
    check: 'per-line patterns and anchors keep two piano-rolls independent',
  },
  {
    id: 'P031-mixed-widgets', tier: 'T4', step: 2, complexity: 17,
    title: 'piano-roll beside other widgets',
    lines: [
      quiet('c4 e4 g4').concat('._pianoroll()'),
      's("bd sd hh*2 cp")._punchcard()',
      quiet('c4 e4 g4').concat('._spiral()'),
    ],
    steps: [
      'Confirm three frames on three separate rows',
      'Confirm the piano-roll shows notes, the punchcard shows drum haps, and the spiral is round',
      'Confirm no frame is repeated under a different widget',
    ],
    check: 'mixed widget types keep their own painters and anchors',
  },
  {
    id: 'P032-repeated', tier: 'T4', step: 3, complexity: 18,
    title: 'three repeated calls with different options',
    lines: [
      quiet('c4 e4').concat('._pianoroll()'),
      quiet('c4 e4').concat('._pianoroll({ cycles: 8 })'),
      quiet('c4 e4').concat('._pianoroll({ hideNegative: 1, labels: 1 })'),
    ],
    steps: [
      'Confirm three frames with visibly different scales and labels',
      'Confirm each occurrence has its own anchor and none repaints the others',
    ],
    check: 'repeated widget types route frames per occurrence',
  },
  {
    id: 'P033-declarations', tier: 'T4', step: 4, complexity: 19,
    title: 'declarations plus several widget expressions',
    lines: [
      'const a = note("c4 e4")',
      'const b = note("g4 b4")',
      quiet('c4 e4').concat('._pianoroll({ labels: 1 })'),
      quiet('g4 b4').concat('._pianoroll({ vertical: 1 })'),
      quiet('c4 e4 g4 b4').concat('._pianoroll({ cycles: 8 })'),
    ],
    steps: [
      'Confirm three frames on the three expression lines and none under the declarations',
      'Confirm each frame reflects its own source line, not the stacked buffer',
    ],
    check: 'multi-line buffers combine declarations while capturing each widget line',
  },
  {
    id: 'P034-transform', tier: 'T4', step: 5, complexity: 20,
    title: 'transformation after the painter',
    lines: [
      quiet('c4 e4').concat('._pianoroll().color("red")'),
      quiet('g4 b4').concat('._punchcard().color("red")'),
    ],
    steps: [
      'Confirm the piano-roll keeps its call-site colour and ignores the later .color()',
      'Confirm the punchcard does reflect the later .color()',
    ],
    check: 'call-site piano-roll vs painter-based punchcard transformation distinction',
  },

  {
    id: 'P040-reeval', tier: 'T5', step: 1, complexity: 21,
    title: 'editing and re-evaluating refreshes in place',
    lines: [quiet('c4 e4 g4').concat('._pianoroll({ labels: 1 })')],
    steps: [
      'Confirm the initial frame has three labelled notes',
      'Edit the pattern to note("c4 e4") and run :StrdlEval',
      'Confirm the same image updates to two notes with no ghost of the old frame',
    ],
    check: 'edited patterns replace the existing inline image in place',
  },
  {
    id: 'P041-toggle', tier: 'T5', step: 2, complexity: 22,
    title: 'visual off and on across evaluations',
    lines: [quiet('c4 e4 g4').concat('._pianoroll()')],
    steps: [
      'Run :StrdlVisual off, then :StrdlEval, and confirm no frame appears',
      'Run :StrdlVisual on, then :StrdlEval, and confirm exactly one frame appears',
      'Confirm disabling cleared the old image instead of stacking a duplicate',
    ],
    check: 'the visual gate clears and restores frames without duplication',
  },
  {
    id: 'P042-scroll', tier: 'T5', step: 3, complexity: 23,
    title: 'placement survives scrolling',
    lines: [
      '// padding above',
      '// padding above',
      quiet('c4 e4 g4 b4').concat('._pianoroll({ labels: 1 })'),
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
    id: 'P050-many-notes', tier: 'STRESS', step: 1, complexity: 24,
    title: 'many distinct notes in one frame',
    lines: [quiet('c2 d2 e2 f2 g2 a2 b2 c3 d3 e3 f3 g3 a3 b3 c4 e4 g4 b4').concat('._pianoroll({ labels: 1 })')],
    steps: [
      'Confirm all 18 notes are visible and labelled without clipping',
      'Confirm the canvas grows tall enough and does not cover the next line',
      'Confirm the frame keeps animating without errors',
      'Confirm all 18 notes carry source-highlight marks; the event window supports up to 64 notes per cycle',
    ],
    check: 'tall canvas, 18 notes marked and visible, no clipping or overlap',
  },
  {
    id: 'P051-many-widgets', tier: 'STRESS', step: 2, complexity: 25,
    title: 'seven graphics calls in one buffer',
    lines: [
      quiet('c4 e4').concat('._pianoroll({ labels: 1 })'),
      quiet('g4 b4').concat('._pianoroll({ cycles: 8 })'),
      quiet('c5 e5').concat('._pianoroll({ vertical: 1 })'),
      quiet('g5 b5').concat('._pianoroll({ hideNegative: 1 })'),
      's("bd sd hh*2 cp")._punchcard()',
      quiet('c4 g4').concat('._spiral()'),
      quiet('e4 b4').concat('._pitchwheel()'),
    ],
    steps: [
      'Confirm one frame per graphics line and no duplicate frames',
      'Confirm each frame shows its own notes and options',
      'Confirm no frame drifts into the neighbouring line after scrolling',
    ],
    check: 'maximum widget stack keeps independent painters, keys, and anchors',
  },
  {
    id: 'P052-rapid-eval', tier: 'STRESS', step: 3, complexity: 26,
    title: 'rapid repeated evaluation',
    lines: [quiet('c4 e4 g4 b4').concat('._pianoroll({ cycles: 2, labels: 1 })')],
    steps: [
      'Run :StrdlEval ten times in quick succession',
      'Confirm only one frame remains under the line when evaluation settles',
      'Confirm no stale notes, duplicate images, or error notices remain',
    ],
    check: 'latest-wins evaluation leaves exactly one correct frame',
  },
  {
    id: 'P053-option-stress', tier: 'STRESS', step: 4, complexity: 27,
    title: 'quoted values, many keys, and repeated edits',
    lines: [
      quiet('c4 e4 g4 b4').concat('._pianoroll({ background: "#001122", inactive: "#4444ff", active: "#ffdd00", cycles: 2, playhead: 0.25, overscan: 1, hideNegative: true, flipTime: 1, flipValues: 1, timeframe: 2, fold: 2, vertical: true, labels: true, fill: 1, fillActive: false, strokeActive: 1, stroke: "#ffffff", hideInactive: 0, colorizeInactive: 1, fontFamily: "monospace", minMidi: 30, maxMidi: 80, autorange: 1, smear: 0.25, id: 1 })'),
      quiet('c5 e5 g5').concat('._pianoroll({ cycles: 1, playhead: 1 })'),
    ],
    steps: [
      'Confirm both frames render and the quoted colour value does not truncate the call',
      'Edit the first call’s colours and re-evaluate three times',
      'Confirm no stale frame, ghost, or evaluation error survives the edits',
    ],
    check: 'quoted colour, the full key set including deprecated timeframe, and repeated edits stay stable',
  },
  {
    id: 'P054-stacked-colors', tier: 'STRESS', step: 5, complexity: 28,
    title: 'stacked voices keep their own colours',
    lines: [
      'const notes = note("<0 2 1 3 2>*2").sound("saw").color("cyan magenta")',
      'const drums = s("bd sd hh*2 cp")',
      'stack(notes, drums)._pianoroll({ labels: 1, cycles: 4, playhead: 0.5 })',
    ],
    steps: [
      'Confirm the notes bars alternate cyan and magenta',
      'Confirm the drums bars are not all the last note colour; they follow onset order',
      'Hover the source digits and confirm each carries its cyan or magenta extmark group',
    ],
    check: 'both voices keep per-hap colours and the mini digits keep their own highlight groups',
  },
];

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
 * Derived from RAW_CASES with the shared outline options injected into every
 * call, so generated buffers use consistent high-contrast colours unless a case
 * overrides them.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ParityCase>} ParityCaseList
 */
export const CASES = Object.freeze(RAW_CASES.map((testCase) => ({
  ...testCase,
  lines: testCase.lines.map(addOutline),
})));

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

    `// @strdl title: Piano-roll parity ${testCase.id}`,
    '// @strdl tags: test, pianoroll, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/PIANOROLL_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           restart after :StrdlQuit (wait for it to exit first)',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEnableAudio     optional per-session audio grant',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/pianoroll-parity.mjs --only ${testCase.id} --run`,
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
    'Usage: node scripts/pianoroll-parity.mjs [options]',
    '',
    'Progressive, human-executed piano-roll parity checks. Tiers T1..T5 add',
    'complexity one step at a time; STRESS runs last. Opt-in only: never part of',
    'tests/run.sh, make check, make verify, or CI.',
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
    'See docs/PIANOROLL_PARITY_MANUAL.md for the full procedure.',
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-pianoroll-parity-'));

  process.stdout.write(`${blue('Piano-roll parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a single frame to stress. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/PIANOROLL_PARITY_MANUAL.md\n\n');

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
 * True when this module is executed as `node scripts/pianoroll-parity.mjs`.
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
