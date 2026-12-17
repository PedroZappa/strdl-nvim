#!/usr/bin/env node
/**
 * Progressive, human-executed inline `_spectrum` parity checks.
 *
 * Drives a tiered manual walk (T1 through T5, then STRESS) that writes a
 * generated `.strudel` buffer, opens it in Neovim, prints case steps, and
 * appends the operator's pass/fail/skip/note response to a local JSONL log.
 * Audio consent is granted by default; the no-audio baseline case opts out.
 * Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/spectrum-parity
 * @see docs/SPECTRUM_PARITY_MANUAL.md
 */
// Progressive, human-executed inline _spectrum parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/SPECTRUM_PARITY_MANUAL.md for the procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/spectrum-parity/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/spectrum-parity/1';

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
 * Frozen so the walk order stays stable. T2 varies one spectrum setting and
 * documents accepted no-ops, T4 checks ids and mixed analysers, and STRESS runs
 * last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one spectrum setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, tags, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many widgets, rapid eval, option overload' },
]);

// No gain here: the painter applies gain to globalAlpha, so a quiet gain
// makes bars 2% opaque and invisible. Parity cases are refresh-only, so no
// audio is started and no gain suppression is needed.
/**
 * Build a silent note pattern for a parity case.
 *
 * Wraps the pattern in `note("...")` without a `gain()` call: the painter maps
 * gain to globalAlpha, so a quiet gain would make bars nearly invisible. Cases
 * are refresh-only and start no audio, so no gain suppression is required.
 *
 * @param {string} pattern - Strudel note pattern text.
 * @returns {string} A `note("...")` expression.
 * @private
 */
const quiet = (pattern) => `note("${pattern}")`;
/**
 * Build a `_spectrum()` painter call with optional literal options.
 *
 * @param {string} [options] - Literal object body for the call, or a falsy value
 *   for a bare `_spectrum()`.
 * @returns {string} A Strudel painter call expression.
 * @private
 */
const spectrum = (options) => (options ? `._spectrum(${options})` : '._spectrum()');
/**
 * Build a `_scope()` painter call with optional literal options.
 *
 * Used by the mixed-analyser case so a scope and a spectrum can be compared in
 * one buffer.
 *
 * @param {string} [options] - Literal object body for the call, or a falsy value
 *   for a bare `_scope()`.
 * @returns {string} A Strudel painter call expression.
 * @private
 */
const scope = (options) => (options ? `._scope(${options})` : '._scope()');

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
 * Authored cases progress from a baseline frame through single settings and
 * documented no-ops, combinations, ids and mixed widgets, lifecycle, and stress.
 * Complexity increases strictly so the human walk escalates.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ParityCase>} ParityCaseList
 */
export const CASES = Object.freeze([
  {
    id: 'X001-empty', tier: 'T1', step: 1, complexity: 1,
    title: 'no graphics call renders nothing',
    lines: [quiet('c4 e4 g4')],
    steps: [
      'Run :StrdlEval and confirm zero inline images appear',
      'Confirm no unavailable-backend notice is shown',
      'Confirm the buffer text is unchanged',
    ],
    check: 'zero frames and no backend notice without a graphics call',
  },
  {
    id: 'X002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one flat spectrum baseline below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4') + spectrum()],
    steps: [
      'With audio not granted, run :StrdlEval and confirm one inline PNG below the _spectrum line',
      'Confirm the frame has a flat baseline and no frequency bars',
      'Confirm no error notice appeared and no audio started',
    ],
    check: 'one baseline frame, correct anchor, no audio consent needed',
  },

  {
    id: 'X010-color', tier: 'T2', step: 1, complexity: 3,
    title: 'colour changes the bar fill',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ color: "#ff0000" }')],
    steps: [
      'Audio is granted by default; run :StrdlEval to start a set',
      'Confirm the bars are red rather than white',
      'Confirm a second evaluation keeps the same fill colour',
    ],
    check: 'the colour setting reaches the canvas fill',
  },
  {
    id: 'X011-min-max', tier: 'T2', step: 2, complexity: 4,
    title: 'min and max change the dB window',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ min: -120, max: -60 }')],
    steps: [
      'Grant audio and compare with X002: more bins must show visible bars than the -80..0 default',
      'Confirm the tallest bars are clearly taller than the default window, not just repeated horizontally',
      'Confirm bars stay inside the frame and out-of-range dB values do not blank or corrupt it',
    ],
    check: 'a lower dB window raises bar heights and reveals more bins',
  },
  {
    id: 'X012-scale', tier: 'T2', step: 3, complexity: 5,
    title: 'scale changes bar height',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ scale: 0.9 }')],
    steps: [
      'Grant audio and confirm the bars are taller than the default',
      'Confirm they stay inside the 200x200 canvas without errors',
    ],
    check: 'scale multiplies bar height',
  },
  {
    id: 'X013-pos', tier: 'T2', step: 4, complexity: 6,
    title: 'pos moves the baseline',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ pos: 0.2 }')],
    steps: [
      'Without audio, confirm the baseline sits near the top of the frame',
      'Grant audio and confirm bars hang from that same reference line',
    ],
    check: 'pos moves the baseline and the bars together',
  },
  {
    id: 'X014-lean', tier: 'T2', step: 5, complexity: 7,
    title: 'lean moves bar tops relative to the baseline',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ lean: 0 }')],
    steps: [
      'Grant audio and confirm bar tops stay at the baseline instead of leaning upward',
      'Confirm a second evaluation is pixel-identical for the same signal',
    ],
    check: 'lean changes the bar top position',
  },
  {
    id: 'X015-thickness-noop', tier: 'T2', step: 6, complexity: 8,
    title: 'thickness is an accepted no-op',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ thickness: 8 }')],
    steps: [
      'Grant audio and compare with the default frame',
      'Confirm bar widths are unchanged; only sliceWidth controls them',
      'Confirm no error or warning is reported',
    ],
    check: 'thickness never changes the painted bars',
  },
  {
    id: 'X016-speed-noop', tier: 'T2', step: 7, complexity: 9,
    title: 'speed is an accepted no-op',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ speed: 5 }')],
    steps: [
      'Grant audio and watch several frames',
      'Confirm bars never scroll horizontally or leave a trail',
      'Confirm the frame matches the default for the same signal',
    ],
    check: 'a fresh canvas cannot implement speed scrolling',
  },
  {
    id: 'X017-smear-noop', tier: 'T2', step: 8, complexity: 10,
    title: 'smear is an accepted no-op',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ smear: 0.8 }')],
    steps: [
      'Grant audio and watch several frames',
      'Confirm there is no alpha fade or retained bar history',
      'Confirm overdrawing at fixed positions matches the default frame',
    ],
    check: 'smear does not fade or accumulate frames',
  },

  {
    id: 'X020-style-combo', tier: 'T3', step: 1, complexity: 11,
    title: 'colour, dB window and geometry combine',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ color: "#ffdd00", min: -70, max: -10, scale: 0.8, pos: 0.3, lean: 0.9 }')],
    steps: [
      'Grant audio and confirm yellow bars in a tall upper window',
      'Confirm all settings apply together on one frame',
    ],
    check: 'combined geometry and colour settings reach one frame',
  },
  {
    id: 'X021-noop-combo', tier: 'T3', step: 2, complexity: 12,
    title: 'all three no-ops together still change nothing',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ thickness: 12, speed: 9, smear: 0.75 }')],
    steps: [
      'Grant audio and compare with X002-style framing',
      'Confirm no extra width, scroll, fade or retained bars',
    ],
    check: 'thickness, speed and smear remain no-ops in combination',
  },
  {
    id: 'X022-invalid-values', tier: 'T3', step: 3, complexity: 13,
    title: 'invalid numeric values fall back safely',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ scale: -1, pos: 5, lean: 9 }')],
    steps: [
      'Grant audio and confirm visible bars: invalid values fall back to defaults, not zero-height bars',
      'Confirm the baseline and bars stay inside the canvas with no NaN coordinates',
    ],
    check: 'out-of-range settings fall back to visible default geometry',
  },

  {
    id: 'X030-two-spectra', tier: 'T4', step: 1, complexity: 14,
    title: 'two spectra keep separate analysers and anchors',
    lines: [
      quiet('c4 e4 g4') + spectrum(),
      quiet('d4 f4 a4') + spectrum(),
    ],
    steps: [
      'Grant audio and confirm one frame below each source line',
      'Confirm the two bar groups differ while both chords sound',
      'Confirm rests return each frame to the shared empty baseline',
    ],
    check: 'two occurrences use distinct analyser ids and anchors',
  },
  {
    id: 'X031-explicit-ids', tier: 'T4', step: 2, complexity: 15,
    title: 'explicit analyser ids are respected',
    lines: [
      quiet('c4 e4 g4') + spectrum('{ id: 1 }'),
      quiet('d4 f4 a4') + spectrum('{ id: 2 }'),
    ],
    steps: [
      'Grant audio and confirm two keyed frames, one per line',
      'Confirm neither call is rewritten by the automatic id assignment',
      'Confirm no frame is shared between the two lines',
    ],
    check: 'explicit ids survive the source rewrite',
  },
  {
    id: 'X032-mixed-widgets', tier: 'T4', step: 3, complexity: 16,
    title: 'scope and spectrum frames stay on their own lines',
    lines: [
      quiet('c4 e4 g4') + scope(),
      quiet('d4 f4 a4') + spectrum('{ color: "#ff0000" }'),
    ],
    steps: [
      'Grant audio and confirm a waveform under the first line and bars under the second',
      'Confirm the spectrum is red and the scope is not',
      'Confirm rests leave only their respective baselines',
    ],
    check: 'mixed analyser widgets keep independent frames',
  },

  {
    id: 'X040-re-eval', tier: 'T5', step: 1, complexity: 17,
    title: 're-evaluation replaces the frame in place',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ color: "#ff0000" }')],
    steps: [
      'Grant audio and evaluate, then edit the colour to #0000ff and evaluate again',
      'Confirm exactly one blue frame remains and the red frame is gone',
    ],
    check: 'a re-evaluated spectrum has no stale predecessor',
  },
  {
    id: 'X041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual toggle clears and restores frames',
    lines: [quiet('c4 e4 g4 b4') + spectrum()],
    steps: [
      'Evaluate, then run :StrdlVisual off and confirm the frame is cleared',
      'Run :StrdlVisual on and :StrdlEval, then confirm one frame is restored',
    ],
    check: 'disabling visuals clears images and enabling restores them',
  },
  {
    id: 'X042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'frames follow their source line after edits',
    lines: [quiet('c4 e4 g4 b4') + spectrum()],
    steps: [
      'Evaluate and note the frame row',
      'Insert three comment lines above the pattern, evaluate, and confirm the frame moved with its line',
      'Confirm no frame remains at the old row',
    ],
    check: 'reserved rows keep the frame anchored to its source',
  },

  {
    id: 'X050-dense-signal', tier: 'STRESS', step: 1, complexity: 20,
    title: 'two dense chords and rests produce distinct bar groups',
    lines: [`note("<[c3,e3,g3,b3,d4] ~ [d4,f4,a4,c5] ~>").s("sawtooth")${spectrum()}`],
    steps: [
      'Grant audio and confirm the first chord produces a visible group of frequency bars',
      'Confirm the rests return the frame to the shared empty baseline',
      'Confirm the second chord produces a different group of bars, not a note-event waterfall',
      'Confirm no clipping, error notice or dropped frame',
    ],
    check: 'dense chords yield distinct visible bar groups and a silent baseline',
  },
  {
    id: 'X051-seven-widgets', tier: 'STRESS', step: 2, complexity: 21,
    title: 'all seven graphics calls coexist',
    lines: [
      quiet('c4 e4') + '._pianoroll()',
      quiet('d4 f4') + '._punchcard()',
      quiet('e4 g4') + '._spiral()',
      quiet('f4 a4') + scope(),
      quiet('g4 b4') + spectrum(),
      quiet('a4 c5') + '._pitchwheel()',
      quiet('b4 d5') + '._animate()',
    ],
    steps: [
      'Grant audio and confirm one frame below each of the seven lines',
      'Confirm the spectrum row shows bars, not another widget frame',
      'Stop the set and confirm no frames remain',
    ],
    check: 'seven widgets render and clean up independently',
  },
  {
    id: 'X052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid re-evaluation leaves one current frame',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ color: "#00ff00" }')],
    steps: [
      'Grant audio and run :StrdlEval five times quickly',
      'Confirm one green frame remains with no duplicate or stale frames',
      'Confirm no error notice appeared',
    ],
    check: 'latest eval wins without ghost frames',
  },
  {
    id: 'X053-option-overload', tier: 'STRESS', step: 4, complexity: 23,
    title: 'every supported and no-op option at once',
    lines: [quiet('c4 e4 g4 b4') + spectrum('{ color: "#ffdd00", min: -90, max: -10, scale: 0.8, pos: 0.3, lean: 0.9, thickness: 12, speed: 9, smear: 0.75 }')],
    steps: [
      'Grant audio and confirm a valid yellow frame using the supplied dB window and geometry',
      'Confirm the no-op keys add no width, scroll or trail',
      'Confirm a second evaluation is stable',
    ],
    check: 'all documented settings are accepted with no-ops documented',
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

    `// @strdl title: Spectrum parity ${testCase.id}`,
    '// @strdl tags: test, spectrum, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SPECTRUM_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           restart the hidden runtime only if it stopped',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/spectrum-parity.mjs --only ${testCase.id} --run`,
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
    'Usage: node scripts/spectrum-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _spectrum parity checks. Tiers T1..T5 add',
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
    'See docs/SPECTRUM_PARITY_MANUAL.md for the full procedure.',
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
 * pass/fail/skip/note/relaunch/quit. Bar cases require the operator to grant
 * audio in the session. Every response is appended to the JSONL log; the
 * readline interface and temp directory are closed in a finally block. Quitting
 * early returns the summary for responses recorded so far.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-spectrum-parity-'));

  process.stdout.write(`${blue('Spectrum parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Audio is granted by default; the baseline case opts out of audio consent.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SPECTRUM_PARITY_MANUAL.md\n\n');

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
 * True when this module is executed as `node scripts/spectrum-parity.mjs`.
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
