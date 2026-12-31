#!/usr/bin/env node
/**
 * Opt-in human walk for global mixer presets over Strudel buses (ADR-0094,
 * ADR-0099).
 *
 * Exercises `:StrdlMixer` apply, send levels, preset swap, off/undo, bounded
 * project JSON presets, per-effect bus slider colours and audible shared-bus
 * playback. Never part of
 * `tests/run.sh`, `make check`, `make verify` or CI.
 *
 * @module scripts.mixer-wizard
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/mixer-wizard/results');
export const CHECKLIST_VERSION = 'strdl/mixer-wizard/1';

/**
 * One human mixer case.
 *
 * @typedef {object} MixerCase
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
 * @typedef {object} MixerTier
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
 * @type {Array<MixerTier>}
 */
export const TIERS = /** @type {Array<MixerTier>} */ ([
  { id: 'T1', title: 'apply and inspect', focus: 'bus block, dry stems, send levels' },
  { id: 'T2', title: 'swap and extend', focus: 'preset swap, off/undo, JSON presets' },
  { id: 'STRESS', title: 'play shared buses', focus: 'audible shared sends across sections' },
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

/**
 * Case catalog, escalating in complexity across tiers.
 *
 * @type {Array<MixerCase>}
 */
export const CASES = /** @type {Array<MixerCase>} */ ([
  {
    id: 'MX001-studio-apply', tier: 'T1', step: 1, complexity: 1,
    title: 'apply the built-in studio mixer block',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio (or <leader>sP with default config)',
      'Confirm the // @strdl mixer: begin studio ... end block appears above arrange(',
      'Confirm default slider sends with .busgain(slider(...)) and .dry(0), plus s("bus").n(1) and s("bus").n(2) slider chains',
      'Confirm no set starts',
    ],
    check: 'one bounded mixer block with numeric bus ids and vetted chains',
  },
  {
    id: 'MX002-send-levels', tier: 'T1', step: 2, complexity: 2,
    title: 'dry stems compensate independent send levels',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio',
      'Confirm intro sends 0.2 to bus 1 and 0.15 to bus 2 with intro.gain(slider(0.65, ...)) on the dry stem',
      'Confirm outro sends 0.15 to bus 1 and 0.2 to bus 2 with outro.gain(slider(0.65, ...))',
    ],
    check: 'dry gain equals 1 minus the sum of sends; each send uses dry(0)',
  },
  {
    id: 'MX003-preset-swap', tier: 'T2', step: 1, complexity: 3,
    title: 'swapping presets replaces the single marker block',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio, then :StrdlMixer warm',
      'Confirm only one // @strdl mixer: begin block remains and it names warm',
      'Confirm one bus chain s("bus").n(1).lpf(slider(1200, ...)).gain(slider(0.85, ...)) and slider sends for verse and chorus',
    ],
    check: 'preset swap leaves exactly one valid block with no stale bus chains',
  },
  {
    id: 'MX004-off-and-undo', tier: 'T2', step: 2, complexity: 4,
    title: 'mixer off and one undo both restore the original buffer',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and confirm the block appears',
      'Run :StrdlMixer off and confirm the exact original buffer returns',
      'Run :StrdlMixer studio again, then press u once and confirm the whole block disappears',
    ],
    check: 'off and single-step undo leave no mixer markers or send lines',
  },
  {
    id: 'MX005-project-preset', tier: 'T2', step: 3, complexity: 5,
    title: 'project JSON file adds a bounded custom preset',
    lines: [...SCAFFOLD],
    steps: [
      'In Neovim run: :lua local d=vim.fn.getcwd().."/.strdl"; vim.fn.mkdir(d,"p"); local f=assert(io.open(d.."/mixer.json","w")); f:write([[{"presets":{"custom":{"buses":[{"name":"air","chain":"space"}],"sends":{"intro":{"air":0.4}}}}}]]); f:close()',
      'Run :StrdlMixer custom and confirm const introMix = stack( with intro.gain(slider(0.6, ...)), intro.bus(1).busgain(slider(0.4, ...)).dry(0) and s("bus").n(1).room(slider(...)).roomsize(slider(...))',
      'Confirm arrange references [4, introMix] and no bare intro stems play at top level',
      'Remove the temporary file with :lua os.remove(vim.fn.getcwd().."/.strdl/mixer.json")',
    ],
    check: 'custom presets load only vetted chains and bounded send levels',
  },
  {
    id: 'MX006-toggle-memory', tier: 'T2', step: 4, complexity: 6,
    title: 'toggle remembers the preset, variant and tuned slider values',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer warm sliders and confirm const verseMix = stack( with slider(...) on busgain and dry stem gain',
      'Use <Left>/<Right> over one send or bus slider bar to tune its value',
      'Run :StrdlMixer toggle and confirm the block disappears and arrange returns to bare [4, intro], [8, verse], ...',
      'Run :StrdlMixer toggle again and confirm warm, sliders and the tuned value return',
    ],
    check: 'toggle restores preset, variant and tuned values in one undoable edit',
  },
  {
    id: 'MX007-live-send-sliders', tier: 'T2', step: 5, complexity: 7,
    title: 'live send and dry sliders show aligned bars and effect labels',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio (sliders is now the default) and confirm intro.gain(slider(...)) and intro.bus(1).busgain(slider(...)).dry(0)',
      'Confirm each send stem carries EOL virtual text naming its bus effect (dub or space)',
      'Confirm long bus chains show one virtual row below with bars aligned under each parent method name',
      'Click a send bar on its virtual row with the mouse and confirm only that slider changes',
    ],
    check: 'aligned virtual rows and send labels map each control to its effect',
  },
  {
    id: 'MX008-add-bus', tier: 'T2', step: 6, complexity: 9,
    title: 'add a vetted effect bus to studio wired to every track',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio (default sliders) and confirm the four built-in mix stacks',
      'Run :StrdlMixerBus warm (or bare :StrdlMixerBus for the fuzzy effect picker)',
      'Confirm s("bus").n(3).lpf(slider(...)).gain(slider(...)) and every track gains a bus(3).busgain(slider(0.25, 0, 1, 0.05)).dry(0) send with reduced dry stem gain',
      'Confirm EOL virtual text on bus 3 send stems names warm',
    ],
    check: 'added bus uses a vetted chain and sends to every track with dry compensation',
  },
  {
    id: 'MX009-bus-slider-colors', tier: 'T2', step: 7, complexity: 10,
    title: 'each mixer effect bus tints its sliders with a dedicated colour',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio sliders, then :StrdlMixerBus warm and :StrdlMixerBus tape',
      'Confirm bus 1 (dub) chain bars and bus(1).busgain(slider(...)) send bars share one colour, and bus 2 (space) chain and send bars share a second colour',
      'Confirm bus 3 (warm) chain bars and bus(3).busgain(slider(...)) send bars share the warm colour, matching the dry stem .gain(slider(...)) bars',
      'Confirm bus 4 (tape) chain bars and bus(4).busgain(slider(...)) send bars share a purple colour distinct from warm, dub and space',
      'Use <Left>/<Right> on a bus 4 bar and confirm it keeps the purple colour after the value changes',
      'If two hues are hard to tell apart under your colorscheme, note which effect to override with :highlight StrdlSlider<Effect>',
    ],
    check: 'gain bars share the warm colour, distortion and modulation buses share a purple theme-linked colour for their chains and sends, and other categories stay distinct',
  },
  {
    id: 'MX010-default-sliders', tier: 'T2', step: 8, complexity: 11,
    title: 'no-argument mixer defaults to sliders; static opts out',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio with no variant argument',
      'Confirm slider(...) bars appear on dry stems, send .busgain(...) stems and both s("bus").n(...) chains',
      'Use <Left>/<Right> over one send bar and confirm the live value changes without re-evaluation',
      'Run :StrdlMixer studio static and confirm the same block has fixed numeric gains and no slider(...) calls',
    ],
    check: 'default sliders render on stems and bus chains; explicit static replaces them with fixed values',
  },
  {
    id: 'MX011-default-json-sliders', tier: 'T2', step: 9, complexity: 12,
    title: 'JSON presets default to sliders with per-bus static override',
    lines: [...SCAFFOLD],
    steps: [
      'In Neovim run: :lua local d=vim.fn.getcwd().."/.strdl"; vim.fn.mkdir(d,"p"); local f=assert(io.open(d.."/mixer.json","w")); f:write([[{"presets":{"mixed":{"buses":[{"name":"air","chain":"space","variant":"static"},{"name":"warm","chain":"warm"}],"sends":{"intro":{"air":0.3,"warm":0.2}}}}}]]); f:close()',
      'Run :StrdlMixer mixed and confirm intro dry and send stems use slider(...), bus 1 chain is fixed .room(0.8).roomsize(4).delay(0.25) while bus 2 chain uses sliders',
      'Confirm arrange references [4, introMix] and no bare intro stem plays at top level',
      'Remove the temporary file with :lua os.remove(vim.fn.getcwd().."/.strdl/mixer.json")',
    ],
    check: 'default sliders apply to JSON presets; an explicit per-bus static variant stays fixed',
  },
  {
    id: 'MX012-variant-value-memory', tier: 'T2', step: 10, complexity: 13,
    title: 'tuned mixer and bus slider values survive static/sliders switches',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer warm sliders and use <Left>/<Right> over one dry stem, one send and one bus chain slider to tune them',
      'Run :StrdlMixer warm static and confirm the same tuned numbers appear as fixed gains in dry stems, send stems and the bus chain',
      'Run :StrdlMixer warm sliders and confirm the tuned values return on the live slider bars',
      'Run :StrdlMixer off then :StrdlMixer toggle, switch to static and back, and confirm tuned values remain in the current buffer',
    ],
    check: 'tuned stem and bus slider levels carry between static and sliders variants and survive off/toggle',
  },
  {
    id: 'MX030-play-shared-buses', tier: 'STRESS', step: 1, complexity: 14,
    title: 'shared buses sound across sections and hush cleanly',
    lines: [...SCAFFOLD],
    steps: [
      'Run :StrdlMixer studio and confirm arrange references introMix, verseMix, chorusMix and outroMix',
      'Run :StrdlEval buffer and listen through intro, verse, chorus and outro',
      'Confirm only the arranged section plays at a time while shared delay and hall tails follow several instruments',
      'Run :StrdlHush and confirm audio stops with no eval errors',
    ],
    check: 'one shared bus chain per bus serves sequential sections and stops cleanly',
  },
]);

/**
 * Render one case into a self-contained `.strudel` fixture buffer.
 *
 * @param {MixerCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {MixerTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Mixer ${testCase.id}`,
    '// @strdl tags: test, mixer, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/MIXER_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlMixer [preset|off|toggle] [static|sliders]   apply, refresh or toggle',
    '//   <leader>sP                apply, refresh or restore the active preset',
    '//   :StrdlEval buffer         evaluate the buffer after applying',
    '//   :StrdlHush                stop the current set',
    '//   :q                        return to the wizard and record a verdict',
    `//   shell: node scripts/mixer-wizard.mjs --only ${testCase.id} --run`,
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
 * @returns {Array<MixerCase>} Cases to walk.
 * @throws {Error} If --only or --tier matches no case.
 */
export function select_cases(options, passed = new Set()) {
  /** @type {Array<MixerCase>} */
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
 * @param {MixerCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {MixerTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/mixer-wizard.mjs [options]',
    '',
    'Human checks of global mixer presets over Strudel buses.',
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
    'See docs/MIXER_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * @param {MixerCase} testCase - Case whose id is exported to the child.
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
 * Run the interactive mixer walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-mixer-wizard-'));
  process.stdout.write(`${blue('Mixer walk:')} ${cases.length} case(s)\n`);
  process.stdout.write('Tiers escalate from bus inspection to swap, JSON presets and playback.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Procedure: docs/MIXER_MANUAL.md\n\n');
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
