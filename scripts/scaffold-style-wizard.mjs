#!/usr/bin/env node
/**
 * Opt-in human stylistic assessment of the generated scaffold styles.
 *
 * @module scripts.scaffold-style-wizard
 */
// Subjective, human-executed checks of the bundled starting styles, instrument
// comment readability and genre contrast. Technical implementation checks live
// in scripts/scaffold-wizard.mjs. Opt-in only: never called by tests/run.sh,
// make check, make verify or CI. See docs/SCAFFOLD_STYLE_MANUAL.md for the
// procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/scaffold-style-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/scaffold-style-wizard/1';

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

/**
 * Read a committed generated-style fixture as the case's playable buffer.
 *
 * @param {string} name - Fixture basename under tests/fixtures/scaffold.
 * @returns {string[]} Lines of the fixture file.
 * @throws {Error} When the fixture is missing.
 */
export function style_fixture(name) {
  const file = join(REPO_ROOT, 'tests/fixtures/scaffold', `${name}.strudel`);
  return readFileSync(file, 'utf8').replace(/\n$/, '').split('\n');
}

/**
 * Ordered escalation tiers. STRESS runs last.
 *
 * @type {ReadonlyArray<ScaffoldTier>}
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'bundled feel', focus: 'musical character of the seven starting styles' },
  { id: 'T2', title: 'readability', focus: 'instrument comments and arrange section tracking' },
  { id: 'STRESS', title: 'contrast', focus: 'back-to-back style switching and leftover artifacts' },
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
    id: 'ST001-minimal', tier: 'T1', step: 1, complexity: 1,
    title: 'minimal feels sparse and uncluttered',
    lines: style_fixture('style-minimal'),
    steps: [
      'Run :StrdlEval buffer and listen to the 96 BPM sparse pulse',
      'Confirm the sketch leaves space between hits and feels minimal, not empty or busy',
      'Run :StrdlHush',
    ],
    check: 'minimal reads as a restrained starting groove, not a generic beat',
  },
  {
    id: 'ST002-house', tier: 'T1', step: 2, complexity: 2,
    title: 'house has a convincing four-on-the-floor groove',
    lines: style_fixture('style-house'),
    steps: [
      'Run :StrdlEval buffer and listen to the 124 BPM kick, offbeat hat/clap and bass',
      'Confirm the groove feels like house and the syncopated motifs fit over it',
      'Run :StrdlHush',
    ],
    check: 'house rhythm, harmony and tempo feel genre-accurate',
  },
  {
    id: 'ST003-techno', tier: 'T1', step: 3, complexity: 3,
    title: 'techno drives with an insistent polyrhythmic pulse',
    lines: style_fixture('style-techno'),
    steps: [
      'Run :StrdlEval buffer at 132 BPM and listen to the kick, hat and euclidean clap',
      'Confirm the drop arc and repeated bass feel driving and hypnotic',
      'Run :StrdlHush',
    ],
    check: 'techno feels relentless and mechanical without becoming muddy',
  },
  {
    id: 'ST004-breakbeat', tier: 'T1', step: 4, complexity: 4,
    title: 'breakbeat swings with a broken, syncopated drum feel',
    lines: style_fixture('style-breakbeat'),
    steps: [
      'Run :StrdlEval buffer at 168 BPM and listen to the euclidean break beat',
      'Confirm the fast syncopated kick/snare break and sixteenth hats feel like breakbeat rather than a sparse folk groove',
      'Run :StrdlHush',
    ],
    check: 'breakbeat rhythm and pace sound distinctly broken and energetic',
  },
  {
    id: 'ST005-ambient', tier: 'T1', step: 5, complexity: 5,
    title: 'ambient breathes at 72 BPM without drums',
    lines: style_fixture('style-ambient'),
    steps: [
      'Run :StrdlEval buffer and listen to the sustained bass, synth and chords',
      'Confirm the absence of drums and the slow harmonic motion feel spacious',
      'Run :StrdlHush',
    ],
    check: 'ambient feels calm and open, not an empty drumless sketch',
  },
  {
    id: 'ST006-jazz', tier: 'T1', step: 6, complexity: 6,
    title: 'jazz swings with hat ride, walking bass and comping',
    lines: style_fixture('style-jazz'),
    steps: [
      'Run :StrdlEval buffer at 116 BPM and focus on the chorus window',
      'Confirm triplet swing, swung hat ride, walking bass and ii-V-I-vi comping sound like jazz',
      'Run :StrdlHush',
    ],
    check: 'jazz preset sounds like a swung jazz combo, not a synth arpeggio',
  },
  {
    id: 'ST007-cinematic', tier: 'T1', step: 7, complexity: 7,
    title: 'cinematic builds a broad, dramatic texture',
    lines: style_fixture('style-cinematic'),
    steps: [
      'Run :StrdlEval buffer at 88 BPM and listen for the build across sections',
      'Confirm the percussion, low bass and counter-melody feel wide and dramatic',
      'Run :StrdlHush',
    ],
    check: 'cinematic feels scored and expansive rather than club-oriented',
  },
  {
    id: 'ST010-comment-readability', tier: 'T2', step: 1, complexity: 8,
    title: 'instrument comments make layered stacks easy to read live',
    lines: style_fixture('harmony-full'),
    steps: [
      'Read the // --- optional layers --- block and confirm each instrument has its own labelled group',
      'Read the stack(...) section expressions and confirm // lead and // <layer> separate every voice',
      'Run :StrdlEval buffer, judge that the comments do not disturb playback, then :StrdlHush',
    ],
    check: 'five-layer scaffold is readable at a glance for live edits',
  },
  {
    id: 'ST011-section-arc', tier: 'T2', step: 2, complexity: 9,
    title: 'section-name highlight and build arc read clearly',
    lines: style_fixture('arc-build'),
    steps: [
      'Run :StrdlEval buffer and watch the StrdlVisualArrange mark move across [4, introMix] .. [4, outroMix]',
      'Confirm the active section name is unmistakable and the layer build sounds progressive',
      'Run :StrdlHush',
    ],
    check: 'the marked section matches the audible arrangement arc',
  },
  {
    id: 'ST020-style-contrast', tier: 'STRESS', step: 1, complexity: 10,
    title: 'switching styles back to back stays distinct and clean',
    lines: style_fixture('style-house'),
    steps: [
      'Run :StrdlEval buffer on the house fixture and listen, then :StrdlHush',
      'Open ' + join(REPO_ROOT, 'tests/fixtures/scaffold/style-jazz.strudel') + ' and run :StrdlEval buffer',
      'Confirm the house and jazz feels are clearly different and no prior set bleeds through, then :StrdlHush',
    ],
    check: 'style contrast is obvious and hush leaves no stale voices',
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
    `// @strdl title: Scaffold style ${testCase.id}`,
    '// @strdl tags: test, scaffold, style, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SCAFFOLD_STYLE_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval buffer    play this generated style fixture',
    '//   :StrdlScaffoldWizard audition another bundled style in a fresh buffer',
    '//   :StrdlHush           stop the current set',
    '//   :StrdlEval node      evaluate the section under the cursor',
    '//   :StrdlEval buffer    evaluate the whole arrange timeline',
    '//   :StrdlHush           stop the current set',
    '//   :checkhealth strdl  inspect runtime, consent and helper state',
    '//   :q                   return to the wizard and record a verdict',
    `//   shell: node scripts/scaffold-style-wizard.mjs --only ${testCase.id} --run`,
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
    'Usage: node scripts/scaffold-style-wizard.mjs [options]',
    '',
    'Subjective, human-executed stylistic checks of generated scaffold styles.',
    'T1 covers the seven bundled feels, T2 covers readability and section',
    'tracking, STRESS covers style contrast. Opt-in only: never part of',
    'tests/run.sh, make check, make verify or CI.',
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
    'See docs/SCAFFOLD_STYLE_MANUAL.md for the full procedure.',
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-scaffold-style-wizard-'));

  process.stdout.write(`${blue('Scaffold style walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from individual styles to readability and contrast. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SCAFFOLD_STYLE_MANUAL.md\n\n');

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
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the style\n`);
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
