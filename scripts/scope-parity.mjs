#!/usr/bin/env node
/**
 * Progressive, human-executed inline `_scope` parity checks.
 *
 * Drives a tiered manual walk (T1 through T5, then STRESS) that writes a
 * generated `.strudel` buffer, opens it in Neovim, prints case steps, and
 * appends the operator's pass/fail/skip/note response to a local JSONL log.
 * Audio consent is granted by default; the no-audio baseline case opts out.
 * Opt-in only: never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/scope-parity
 * @see docs/SCOPE_PARITY_MANUAL.md
 */
// Progressive, human-executed inline _scope parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/SCOPE_PARITY_MANUAL.md for the procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/scope-parity/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/scope-parity/1';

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
 * Frozen so the walk order stays stable. T2 varies one scope setting, T4 checks
 * per-line tags and analyser ids, and STRESS runs last.
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one scope setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, tags, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many widgets, rapid eval, option overload' },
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
 * Build a `_scope()` painter call with optional literal options.
 *
 * @param {string} [options] - Literal object body for the call, or a falsy value
 *   for a bare `_scope()`.
 * @returns {string} A Strudel painter call expression.
 * @private
 */
const scope = (options) => (options ? `._scope(${options})` : '._scope()');
/**
 * Build a `_spectrum()` painter call with optional literal options.
 *
 * Used by the mixed-analyser case so a scope and a spectrum can be compared in
 * one buffer.
 *
 * @param {string} [options] - Literal object body for the call, or a falsy value
 *   for a bare `_spectrum()`.
 * @returns {string} A Strudel painter call expression.
 * @private
 */
const spectrum = (options) => (options ? `._spectrum(${options})` : '._spectrum()');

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
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ParityCase>} ParityCaseList
 */
/**
 * Frozen parity case catalog.
 *
 * Authored cases progress from a baseline frame through single settings,
 * combinations, multiple analyser widgets, lifecycle and stress. Complexity
 * increases strictly so the human walk escalates.
 */
export const CASES = Object.freeze([
  {
    id: 'S001-empty', tier: 'T1', step: 1, complexity: 1,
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
    id: 'S002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one flat scope below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4') + scope()],
    steps: [
      'With audio not granted, run :StrdlEval and confirm one inline PNG below the _scope line',
      'Confirm the frame is a flat line at three quarters height, not a stale waveform',
      'Confirm no error notice appeared and no audio started',
    ],
    check: 'one baseline frame, correct anchor, no audio consent needed',
  },

  {
    id: 'S010-color', tier: 'T2', step: 1, complexity: 3,
    title: 'colour changes the waveform stroke',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }')],
    steps: [
      'Audio is granted by default; run :StrdlEval to start a set',
      'Confirm the waveform is red rather than white',
      'Confirm a second evaluation keeps the same stroke colour',
    ],
    check: 'the colour setting reaches the canvas stroke',
  },
  {
    id: 'S011-thickness', tier: 'T2', step: 2, complexity: 4,
    title: 'thickness changes the stroke width',
    lines: [quiet('c4 e4 g4 b4') + scope('{ thickness: 8 }')],
    steps: [
      'Grant audio and compare with S010: the line must be visibly thicker',
      'Confirm the still-baseline frame without audio is thicker too',
    ],
    check: 'thickness affects both the waveform and the baseline',
  },
  {
    id: 'S012-scale', tier: 'T2', step: 3, complexity: 5,
    title: 'scale changes the vertical amplitude',
    lines: [quiet('c4 e4 g4 b4') + scope('{ scale: 0.9 }')],
    steps: [
      'Grant audio and confirm the trace fills more of the frame than the default',
      'Confirm the trace stays inside the canvas without clipping at the edges',
    ],
    check: 'a larger scale expands the waveform vertically',
  },
  {
    id: 'S013-pos', tier: 'T2', step: 4, complexity: 6,
    title: 'pos moves the centre line',
    lines: [quiet('c4 e4 g4 b4') + scope('{ pos: 0.2 }')],
    steps: [
      'Without audio, confirm the baseline sits near the top of the frame',
      'Grant audio and confirm the waveform is centred on that same line',
    ],
    check: 'pos moves the baseline and waveform together',
  },
  {
    id: 'S014-trigger', tier: 'T2', step: 5, complexity: 7,
    title: 'trigger aligns on a falling crossing',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.2 }')],
    steps: [
      'Grant audio and compare with the default trigger',
      'Confirm the waveform starts at a falling crossing rather than a fixed sample',
      'Confirm no error is reported when the pattern has no matching crossing',
    ],
    check: 'trigger changes alignment without breaking the frame',
  },
  {
    id: 'S015-align', tier: 'T2', step: 6, complexity: 8,
    title: 'align false disables trigger seeking',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.2, align: false }')],
    steps: [
      'Grant audio and compare with S014: the trace must start at sample zero',
      'Confirm both frames render at the same size',
    ],
    check: 'align false starts at sample zero even with a trigger set',
  },
  {
    id: 'S016-smear', tier: 'T2', step: 7, complexity: 9,
    title: 'smear is accepted without failing evaluation',
    lines: [quiet('c4 e4 g4 b4') + scope('{ smear: 0.5 }')],
    steps: [
      'Grant audio and confirm the frame keeps updating',
      'Confirm no parse or evaluation error appears',
    ],
    check: 'smear is parsed by the upstream pattern without breaking capture',
  },
  {
    id: 'S017-trigger-boundary', tier: 'T2', step: 8, complexity: 10,
    title: 'an unreachable trigger falls back to the first sample',
    lines: [quiet('c4 e4 g4 b4') + scope('{ trigger: 0.99 }')],
    steps: [
      'Grant audio and confirm the waveform still renders with no error',
      'Confirm the trace starts at sample zero rather than being blank',
    ],
    check: 'a trigger with no falling crossing falls back safely',
  },

  {
    id: 'S020-style-combo', tier: 'T3', step: 1, complexity: 11,
    title: 'colour and thickness together',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#00ff00", thickness: 6 }')],
    steps: [
      'Grant audio and confirm one thick green trace',
      'Confirm the baseline without audio is also thick and green',
    ],
    check: 'combined style options produce one coherent frame',
  },
  {
    id: 'S021-window-combo', tier: 'T3', step: 2, complexity: 12,
    title: 'pos, scale and trigger together',
    lines: [quiet('c4 e4 g4 b4') + scope('{ pos: 0.35, scale: 0.6, trigger: 0.1 }')],
    steps: [
      'Grant audio and confirm the trace is centred low with a larger amplitude',
      'Confirm the waveform still starts at the first falling crossing',
    ],
    check: 'position, amplitude and alignment compose correctly',
  },
  {
    id: 'S022-style-align-combo', tier: 'T3', step: 3, complexity: 13,
    title: 'colour with alignment disabled',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", align: false }')],
    steps: [
      'Grant audio and confirm a yellow trace starting at sample zero',
      'Confirm the frame keeps its size and anchor after re-evaluation',
    ],
    check: 'style and alignment compose without an explicit id',
  },

  {
    id: 'S030-two-scopes', tier: 'T4', step: 1, complexity: 14,
    title: 'two scopes read separate analysers',
    lines: [
      quiet('c4 e4') + scope(),
      quiet('g4 b4') + scope(),
    ],
    steps: [
      'Grant audio and confirm one frame under each source line',
      'Confirm the two waveforms are not identical copies of analyser 1',
      'Scroll and confirm each frame stays with its own line',
    ],
    check: 'automatic occurrence ids keep two scopes independent',
  },
  {
    id: 'S031-scope-spectrum', tier: 'T4', step: 2, complexity: 15,
    title: 'scope and spectrum coexist',
    lines: [
      quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }'),
      quiet('c4 e4 g4 b4') + spectrum('{ color: "#00ff00" }'),
    ],
    steps: [
      'Grant audio and confirm a red scope frame and a green spectrum frame',
      'Confirm each frame sits below its own graphics line',
      'Confirm disabling visuals clears both frames',
    ],
    check: 'mixed analyser widgets render independently',
  },
  {
    id: 'S032-same-line', tier: 'T4', step: 3, complexity: 16,
    title: 'two scope calls on one source line',
    lines: [
      quiet('c2 e2') + scope('{ color: "#ff0000" }') + scope('{ color: "#0000ff" }'),
      quiet('g5 b5') + scope(),
    ],
    steps: [
      'Grant audio and confirm two frames under the first line and one under the second',
      'Confirm the two frames on the first line keep distinct colours',
      'Confirm no frame drifts to the other source line after scrolling',
    ],
    check: 'repeated calls on one line keep per-occurrence tags and colours',
  },

  {
    id: 'S040-edit', tier: 'T5', step: 1, complexity: 17,
    title: 'editing options refreshes the same frame',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ff0000" }')],
    steps: [
      'Grant audio, evaluate, then change the colour to "#0000ff" and re-evaluate',
      'Confirm one frame remains under the line and its stroke is now blue',
      'Confirm no ghost frame or error notice survives the edit',
    ],
    check: 'latest-wins evaluation replaces the earlier scope frame in place',
  },
  {
    id: 'S041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual gate clears and restores the frame',
    lines: [quiet('c4 e4 g4 b4') + scope()],
    steps: [
      'Run :StrdlVisual off and confirm the frame is removed',
      'Run :StrdlVisual on and re-evaluate, then confirm exactly one frame returns',
      'Confirm audio is unaffected by the visual toggle',
    ],
    check: 'the visual gate clears and restores frames without duplication',
  },
  {
    id: 'S042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'placement survives scrolling',
    lines: [
      '// padding above',
      '// padding above',
      quiet('c4 e4 g4 b4') + scope('{ pos: 0.4 }'),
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
    id: 'S050-dense-signal', tier: 'STRESS', step: 1, complexity: 20,
    title: 'a dense pattern still produces a bounded frame',
    lines: [quiet('c4 d4 e4 f4 g4 a4 b4 c5 d5 e5 f5 g5 a5 b5 c6') + scope('{ scale: 0.5 }')],
    steps: [
      'Grant audio and confirm the trace keeps animating without errors',
      'Confirm the frame stays 500x60 and does not cover the next line',
      'Confirm no notice about oversize frames appears',
    ],
    check: 'dense audio stays inside the bounded scope frame',
  },
  {
    id: 'S051-many-widgets', tier: 'STRESS', step: 2, complexity: 21,
    title: 'seven graphics calls in one buffer',
    lines: [
      quiet('c4 e4') + scope('{ color: "#ff0000" }'),
      quiet('g4 b4') + scope('{ pos: 0.3 }'),
      quiet('c5 e5') + spectrum('{ color: "#00ff00" }'),
      quiet('g5 b5') + scope('{ thickness: 5 }'),
      quiet('c4 g4') + '._pianoroll()',
      quiet('e4 b4') + '._pitchwheel()',
      quiet('c3 g3') + '._spiral()',
    ],
    steps: [
      'Confirm one frame per graphics line and no duplicate frames',
      'Confirm each scope shows its own settings and analyser signal',
      'Confirm no frame drifts into the neighbouring line after scrolling',
    ],
    check: 'maximum widget stack keeps independent ids, keys and anchors',
  },
  {
    id: 'S052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid repeated evaluation',
    lines: [quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", pos: 0.25 }')],
    steps: [
      'Run :StrdlEval ten times in quick succession',
      'Confirm only one frame remains under the line when evaluation settles',
      'Confirm no stale trace, duplicate image, or error notice remains',
    ],
    check: 'latest-wins evaluation leaves exactly one correct scope frame',
  },
  {
    id: 'S053-option-stress', tier: 'STRESS', step: 4, complexity: 23,
    title: 'quoted values and many keys',
    lines: [
      quiet('c4 e4 g4 b4') + scope('{ color: "#ffdd00", thickness: 4, scale: 0.5, pos: 0.4, trigger: 0.2, align: true, smear: 0.25 }'),
      quiet('c5 e5') + scope('{ color: "#4444ff", pos: 0.6 }'),
    ],
    steps: [
      'Confirm both frames render and the quoted colour does not truncate the call',
      'Edit the first call’s colour and re-evaluate three times',
      'Confirm no stale frame, ghost, or evaluation error survives the edits',
    ],
    check: 'quoted commas, seven keys and repeated edits stay stable',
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

    `// @strdl title: Scope parity ${testCase.id}`,
    '// @strdl tags: test, scope, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SCOPE_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           restart the hidden runtime only if it stopped',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/scope-parity.mjs --only ${testCase.id} --run`,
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
    'Usage: node scripts/scope-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _scope parity checks. Tiers T1..T5 add',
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
    'See docs/SCOPE_PARITY_MANUAL.md for the full procedure.',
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
 * pass/fail/skip/note/relaunch/quit. Waveform cases require the operator to
 * grant audio in the session. Every response is appended to the JSONL log; the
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-scope-parity-'));

  process.stdout.write(`${blue('Scope parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Audio is granted by default; the baseline case opts out of audio consent.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SCOPE_PARITY_MANUAL.md\n\n');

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
 * True when this module is executed as `node scripts/scope-parity.mjs`.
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
