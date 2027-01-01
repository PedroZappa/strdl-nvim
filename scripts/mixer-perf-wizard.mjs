#!/usr/bin/env node
/**
 * Opt-in human walk for mixer playback smoothness and lag (ADR-0094 amendment).
 *
 * Exercises the single-bus studio default, dry/wet comparison, live slider
 * tuning without impulse-response regeneration, multi-bus orbit separation,
 * variant swaps and full-arrangement stress. Never part of `tests/run.sh`,
 * `make check`, `make verify` or CI.
 *
 * @module scripts.mixer-perf-wizard
 */

import { spawnSync } from 'node:child_process';
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readdirSync,
  rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { passed_ids } from './wizard-resume.mjs';
import { bold, blue, cyan, dim, green, magenta, red, verdict_keys,
  verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR =
  join(REPO_ROOT, 'tests/fixtures/mixer-perf-wizard/results');
export const CHECKLIST_VERSION = 'strdl/mixer-perf-wizard/1';

/**
 * One human mixer-performance case.
 *
 * @typedef {object} PerfCase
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
 * @typedef {object} PerfTier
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
 * @type {Array<PerfTier>}
 */
export const TIERS = /** @type {Array<PerfTier>} */ ([
  { id: 'T1', title: 'baseline smoothness',
    focus: 'single-bus shape, dry comparison, clean whole-buffer playback' },
  { id: 'T2', title: 'interactive controls',
    focus: 'live slider sweeps, fixed hall size, orbit separation, variant swap' },
  { id: 'STRESS', title: 'full arrangement and churn',
    focus: 'all-layer house sketch, preset swaps and rapid edits under playback' },
]);

const BASIC_SKETCH = Object.freeze([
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
  'const intro = n(introNotes).scale(SCALE).sound(introVoice)',
  'const verse = n(verseNotes).scale(SCALE).sound(verseVoice)',
  'const chorus = n(chorusNotes).scale(SCALE).sound(chorusVoice)',
  'const outro = n(outroNotes).scale(SCALE).sound(outroVoice)',
  '',
  'arrange(',
  '  [4, intro],',
  '  [8, verse],',
  '  [8, chorus],',
  '  [4, outro]',
  ')',
]);

const SINGLE_BUS_BLOCK = Object.freeze([
  '// @strdl mixer: begin studio',
  'const introMix = stack(',
  '  intro.gain(slider(0.65, 0, 1, 0.05)),',
  '  intro.bus(1).busgain(slider(0.35, 0, 1, 0.05)).dry(0)',
  ')',
  'const verseMix = stack(',
  '  verse.gain(slider(0.6, 0, 1, 0.05)),',
  '  verse.bus(1).busgain(slider(0.4, 0, 1, 0.05)).dry(0)',
  ')',
  'const chorusMix = stack(',
  '  chorus.gain(slider(0.45, 0, 1, 0.05)),',
  '  chorus.bus(1).busgain(slider(0.55, 0, 1, 0.05)).dry(0)',
  ')',
  'const outroMix = stack(',
  '  outro.gain(slider(0.65, 0, 1, 0.05)),',
  '  outro.bus(1).busgain(slider(0.35, 0, 1, 0.05)).dry(0)',
  ')',
  's("bus").n(1).delay(slider(0.5, 0.1, 1, 0.05)).delayfeedback(slider(0.4, 0, 0.8, 0.05)).room(slider(0.5, 0, 1, 0.05)).roomsize(4)',
  '// @strdl mixer: end',
]);

const HOUSE_SKETCH = Object.freeze([
  '// @strdl title: C major sketch',
  '// @strdl tags: scaffold, c-major, 124bpm, house',
  '// @strdl description: Four-section live-coding starting point.',
  'const SCALE = "c:major"',
  'const BPM = 124',
  'const BEATS = 4',
  'setcpm(BPM/BEATS)',
  '',
  'const introNotes = "<0 ~ 2 [4 6] ~>"',
  'const verseNotes = "<0 2 ~ 4 [2 4]>*2"',
  'const chorusNotes = "<4@2 6 ~ 7 [9 7]>"',
  'const outroNotes = "<4 ~ 2 [1 0] ~>"',
  '',
  'const introVoice = "gm_tenor_sax"',
  'const verseVoice = "gm_trumpet"',
  'const chorusVoice = "gm_tenor_sax"',
  'const outroVoice = "gm_tenor_sax"',
  '',
  'const drumsNotes = "bd*4, [- cp]*2, [- hh]*4"',
  'const drums = s(drumsNotes)',
  'const bassNotes = "[- 0 - 4]*2"',
  'const bass = n(bassNotes).scale(SCALE).transpose(-12).sound("gm_acoustic_bass").gain(0.8)',
  'const synthNotes = "<0 4 7>"',
  'const synth = n(synthNotes).scale(SCALE).sound("sawtooth").gain(0.25).slow(2)',
  'const counterNotes = "<7 6 4 2>"',
  'const counterVoice = "gm_trumpet"',
  'const counter = n(counterNotes).scale(SCALE).sound(counterVoice).gain(0.35).slow(2)',
  'const chordsNotes = "<C^7 Am7 F^7 G7>"',
  'const chordsVoice = "gm_electric_piano_1"',
  'const chords = chord(chordsNotes).voicing().sound(chordsVoice).gain(0.2).slow(2)',
  '',
  'const intro = n(introNotes).scale(SCALE).sound(introVoice)',
  'const verse = stack(',
  '  n(verseNotes).scale(SCALE).sound(verseVoice), // lead',
  '  bass // bass',
  ')',
  'const chorus = stack(',
  '  n(chorusNotes).scale(SCALE).sound(chorusVoice).gain(0.6), // lead',
  '  drums, // drums',
  '  bass, // bass',
  '  synth, // synth',
  '  counter, // counter',
  '  chords // chords',
  ')',
  'const outro = stack(',
  '  n(outroNotes).scale(SCALE).sound(outroVoice).gain(0.7), // lead',
  '  synth // synth',
  ')',
  '',
  'arrange(',
  '  [4, intro],',
  '  [4, verse],',
  '  [8, chorus],',
  '  [4, outro]',
  ')',
]);

/**
 * Case catalog, escalating in complexity across tiers.
 *
 * @type {Array<PerfCase>}
 */
export const CASES = /** @type {Array<PerfCase>} */ ([
  {
    id: 'MP001-single-bus-baseline', tier: 'T1', step: 1, complexity: 1,
    title: 'default studio renders one shared bus and plays cleanly',
    lines: [...BASIC_SKETCH, '', ...SINGLE_BUS_BLOCK, ''],
    steps: [
      'Run :StrdlMixer studio (default sliders)',
      'Confirm one .bus(1).busgain(slider(...)).dry(0) send per section and one s("bus").n(1) chain with fixed roomsize(4)',
      'Grant audio with :StrdlEnableAudio and run :StrdlEval buffer',
      'Listen through all four arrange sections and confirm steady timing with no chop or progressive lag',
    ],
    check: 'one shared bus with dry compensation, fixed reverb size and smooth whole-buffer playback',
  },
  {
    id: 'MP002-dry-comparison', tier: 'T1', step: 2, complexity: 2,
    title: 'mixer off compares clean dry playback against the single-bus mix',
    lines: [...BASIC_SKETCH],
    steps: [
      'Grant audio and run :StrdlEval buffer with no mixer active',
      'Listen for the one-pass dry level and note the timing',
      'Run :StrdlMixer studio and :StrdlEval buffer again',
      'Confirm delay and hall are audible without extra chop, doubled dry or onset latency',
    ],
    check: 'dry and single-bus wet passes share the same timing and dry level',
  },
  {
    id: 'MP003-stem-slider-sweep', tier: 'T2', step: 1, complexity: 3,
    title: 'sweep dry and send sliders during playback without stalls',
    lines: [...BASIC_SKETCH, '', ...SINGLE_BUS_BLOCK, ''],
    steps: [
      'Run :StrdlMixer studio sliders, grant audio and start :StrdlEval buffer',
      'Place the cursor on an intro.gain(slider(...)) bar and press <Left>/<Right> several times',
      'Repeat on the intro.bus(1).busgain(slider(...)) bar',
      'Confirm levels follow immediately with no audio drop, buffer rewrite or editor freeze',
    ],
    check: 'live stem sliders update smoothly without re-evaluation or dropouts',
  },
  {
    id: 'MP004-bus-chain-slider-sweep', tier: 'T2', step: 2, complexity: 4,
    title: 'sweep bus delay and room sliders without reverb regeneration stalls',
    lines: [...BASIC_SKETCH, '', ...SINGLE_BUS_BLOCK, ''],
    steps: [
      'Run :StrdlMixer studio sliders, grant audio and start :StrdlEval buffer',
      'Confirm the bus chain ends in .roomsize(4) with no roomsize slider',
      'Sweep the delay, delayfeedback and room bars with <Left>/<Right> during playback',
      'Confirm no audible gap or CPU spike while sweeping (fixed reverb size is never regenerated)',
    ],
    check: 'bus-chain sliders change wet character in real time without impulse-response stalls',
  },
  {
    id: 'MP005-added-bus-orbit', tier: 'T2', step: 3, complexity: 5,
    title: 'added effect bus uses its own orbit and independent controls',
    lines: [...BASIC_SKETCH, '', ...SINGLE_BUS_BLOCK, ''],
    steps: [
      'Run :StrdlMixer studio and :StrdlMixerBus warm',
      'Confirm s("bus").n(2).orbit(2) and bus(2).busgain(slider(0.25, 0, 1, 0.05)).dry(0) stems with reduced dry gains',
      'Grant audio and run :StrdlEval buffer',
      'Confirm warm filtering is audible alongside the studio delay and hall without parameter clashes or extra chop',
    ],
    check: 'two bus chains stay independent on separate orbits with dry compensation intact',
  },
  {
    id: 'MP006-variant-swap-under-playback', tier: 'T2', step: 4, complexity: 6,
    title: 'static/sliders variant toggle keeps tuned levels and smooth playback',
    lines: [...BASIC_SKETCH, '', ...SINGLE_BUS_BLOCK, ''],
    steps: [
      'Run :StrdlMixer studio sliders, grant audio and start :StrdlEval buffer',
      'Tune one dry stem and one bus chain slider with <Left>/<Right>',
      'Run :StrdlMixer studio toggle (or <preset> toggle) and confirm fixed literals carry the tuned values',
      'Confirm playback continues cleanly with no doubled dry or stall, then toggle back',
    ],
    check: 'variant swap preserves tuned values and does not disturb playback',
  },
  {
    id: 'MP007-house-all-layers', tier: 'STRESS', step: 1, complexity: 7,
    title: 'all-layer 124 BPM house sketch plays two arrange loops lag-free',
    lines: [...HOUSE_SKETCH],
    steps: [
      'Run :StrdlMixer studio and confirm one shared bus with fixed roomsize(4)',
      'Grant audio with :StrdlEnableAudio and run :StrdlEval buffer',
      'Listen through intro, verse, eight-cycle chorus and outro, then a second full arrange loop',
      'Confirm no progressive slowdown, no clipped voices and no "[superdough]: cannot schedule sounds in the past" log',
      'If chorus chop remains, raise runtime.audio.max_polyphony to 64 in the sidebar, reconnect and repeat',
    ],
    check: 'the original lagging sketch sustains two loops without progressive lag or dropouts',
  },
  {
    id: 'MP008-preset-churn-stress', tier: 'STRESS', step: 2, complexity: 8,
    title: 'preset swaps, added buses and slider edits recover cleanly',
    lines: [...BASIC_SKETCH],
    steps: [
      'Grant audio and run :StrdlEval buffer with :StrdlMixer studio active',
      'Rapidly cycle :StrdlMixer warm, :StrdlMixer studio, :StrdlMixerBus tape and :StrdlEval buffer',
      'Sweep several sliders while the set plays, then run :StrdlHush',
      'Run :StrdlMixer off and confirm the exact original arrange lines return',
      'Run :StrdlEval buffer once more and confirm clean playback and no leftover bus chains',
    ],
    check: 'rapid mixer churn leaves no stale buses, doubled dry or stuck audio after hush and off',
  },
]);

/**
 * Render one case into a self-contained `.strudel` fixture buffer.
 *
 * @param {PerfCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {PerfTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Mixer Perf ${testCase.id}`,
    '// @strdl tags: test, mixer, perf, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/MIXER_PERF_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlMixer [preset|off|toggle] [static|sliders]   apply, refresh or toggle',
    '//   :StrdlMixerBus [effect]      add a vetted effect bus on its own orbit',
    '//   :StrdlEnableAudio            grant per-session audio consent',
    '//   :StrdlEval buffer            evaluate the buffer and start a set',
    '//   :StrdlHush                   stop the current set',
    '//   :StrdlPerf                   inspect eval and frame counters',
    '//   :q                           return to the wizard and record a verdict',
    `//   shell: node scripts/mixer-perf-wizard.mjs --only ${testCase.id} --run`,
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
 * @returns {Array<PerfCase>} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  /** @type {Array<PerfCase>} */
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
 * @param {PerfCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {PerfTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/mixer-perf-wizard.mjs [options]',
    '',
    'Human checks of mixer playback smoothness and lag.',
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
    'See docs/MIXER_PERF_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {PerfCase} testCase - Case whose id is exported to the child.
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
 * Run the interactive mixer-performance walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-mixer-perf-wizard-'));
  process.stdout.write(`${blue('Mixer performance walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from baseline smoothness to full-arrangement stress.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/MIXER_PERF_MANUAL.md\n\n');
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

await main();
