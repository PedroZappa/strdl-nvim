#!/usr/bin/env node
/**
 * Opt-in human walk for source-highlight stability.
 *
 * @module scripts.source-highlight-wizard
 */
// Progressive, human-executed checks for source extmarks. Tiers
// escalate from buffer edits to real arrange playback and edit-and-re-eval.
// Opt-in only: never called by tests/run.sh, make check, make verify or CI.
// See docs/SOURCE_HIGHLIGHT_MANUAL.md for the procedure and result contract.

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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/source-highlight-wizard/results');
/**
 * Protocol version stamped into every appended result record.
 */
export const CHECKLIST_VERSION = 'strdl/source-highlight-wizard/1';

/**
 * Fixed scaffold lines used by the arrange and stress cases.
 *
 * Kept in sync with `lua/strdl/scaffold.lua` by a deterministic spec that
 * compares this list with the committed fixture.
 *
 * @type {ReadonlyArray<string>}
 */
export const SCAFFOLD_LINES = Object.freeze([
  '// @strdl title: C major sketch',
  '// @strdl tags: scaffold, c-major, 120bpm',
  '// @strdl description: Four-section live-coding starting point.',
  'const SCALE = "c:major"',
  'const BPM = 120',
  'const BEATS = 4',
  'setcpm(BPM/BEATS)',
  '',
  '// --- motifs (mini-notation only) ---',
  'const introNotes = "<0 2 4 6>"',
  'const verseNotes = "<0 2 4 2>*2"',
  'const chorusNotes = "<4 6 7 9>"',
  'const outroNotes = "<4 2 1 0>"',
  '',
  '// --- voices (instrument + mix) ---',
  'const introVoice = "sine"',
  'const verseVoice = "triangle"',
  'const chorusVoice = "sawtooth"',
  'const outroVoice = "sine"',
  '',
  '// --- sections ---',
  'const intro = n(introNotes).scale(SCALE).sound(introVoice)',
  'const verse = n(verseNotes).scale(SCALE).sound(verseVoice)',
  'const chorus = n(chorusNotes).scale(SCALE).sound(chorusVoice).gain(0.6)',
  'const outro = n(outroNotes).scale(SCALE).sound(outroVoice).gain(0.7)',
  '',
  '// @strdl mixer: begin studio',
  'const introMix = stack(',
  '  intro.gain(slider(0.65, 0, 1, 0.05)),',
  '  intro.bus(1).busgain(slider(0.2, 0, 1, 0.05)).dry(0),',
  '  intro.bus(2).busgain(slider(0.15, 0, 1, 0.05)).dry(0)',
  ')',
  'const verseMix = stack(',
  '  verse.gain(slider(0.6, 0, 1, 0.05)),',
  '  verse.bus(1).busgain(slider(0.15, 0, 1, 0.05)).dry(0),',
  '  verse.bus(2).busgain(slider(0.25, 0, 1, 0.05)).dry(0)',
  ')',
  'const chorusMix = stack(',
  '  chorus.gain(slider(0.45, 0, 1, 0.05)),',
  '  chorus.bus(1).busgain(slider(0.25, 0, 1, 0.05)).dry(0),',
  '  chorus.bus(2).busgain(slider(0.3, 0, 1, 0.05)).dry(0)',
  ')',
  'const outroMix = stack(',
  '  outro.gain(slider(0.65, 0, 1, 0.05)),',
  '  outro.bus(1).busgain(slider(0.15, 0, 1, 0.05)).dry(0),',
  '  outro.bus(2).busgain(slider(0.2, 0, 1, 0.05)).dry(0)',
  ')',
  's("bus").n(1).delay(slider(0.5, 0.1, 1, 0.05)).delayfeedback(slider(0.4, 0, 0.8, 0.05)).room(slider(0.4, 0, 1, 0.05))',
  's("bus").n(2).room(slider(0.8, 0, 1, 0.05)).roomsize(slider(4, 1, 10, 0.5)).delay(slider(0.25, 0, 0.75, 0.05))',
  '// @strdl mixer: end',
  '',
  'arrange(',
  '  [4, introMix],',
  '  [8, verseMix],',
  '  [8, chorusMix],',
  '  [4, outroMix]',
  ')',
]);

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
 * @typedef {object} SourceHighlightTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/**
 * Ordered escalation tiers. STRESS runs last.
 *
 * @type {ReadonlyArray<SourceHighlightTier>}
 */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline marks', focus: 'one note, sequential notes and probe output' },
  { id: 'T2', title: 'long arrange', focus: 'section duration, overlap and empty-batch stability' },
  { id: 'STRESS', title: 'stress', focus: 'rapid re-evaluation, hush and repeated edits' },
]);

/**
 * Shape of one source-highlight case.
 *
 * @typedef {object} SourceHighlightCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1, T2 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Read-only list of source-highlight cases, as produced by Object.freeze.
 *
 * @typedef {ReadonlyArray<SourceHighlightCase>} SourceHighlightCaseList
 */
/**
 * Frozen case catalog. Complexity increases strictly so the walk escalates.
 */
export const CASES = Object.freeze([
  {
    id: 'H001-one-note', tier: 'T1', step: 1, complexity: 1,
    title: 'one note stays marked for its duration',
    lines: ['note("c4 e4 g4 b4").slow(4).color("red")'],
    steps: [
      'Run :StrdlEval, then :StrdlExtmarkProbe at the note onset and again halfway through',
      'Confirm the mark covers one note token and does not leave early or flicker',
      'Run :StrdlHush and confirm :StrdlExtmarkProbe reports no marks',
    ],
    check: 'one stable token mark for the full sounding note',
  },
  {
    id: 'H002-sequential', tier: 'T1', step: 2, complexity: 2,
    title: 'sequential notes advance one token at a time',
    lines: ['note("c4 e4 g4 b4").color("blue")'],
    steps: [
      'Run :StrdlEval and probe four times across one cycle',
      'Confirm the mark moves to the next note at each onset with no unmarked gap',
      'Confirm no two notes are marked at once and no token flickers',
    ],
    check: 'sequential marks advance without gaps or overlap',
  },
  {
    id: 'H010-section', tier: 'T2', step: 1, complexity: 3,
    title: 'a long arrange section keeps its mark',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Run :StrdlEval buffer and probe during the intro section',
      'Confirm the intro token stays marked until the next section onset',
      'Confirm the mark moves to verse, chorus and outro in order without flickering',
    ],
    check: 'section marks persist and move only at section boundaries',
  },
  {
    id: 'H011-overlap', tier: 'T2', step: 2, complexity: 4,
    title: 'overlapping haps follow the onset-only rule',
    lines: ['stack(note("c4 e4").slow(2).color("red"), note("g4 b4").slow(2).color("blue"))'],
    steps: [
      'Run :StrdlEval and probe through two cycles',
      'Confirm the mark follows the most recent onset, not every sounding note',
      'Record the behavior as expected; this case documents the intentional rule',
    ],
    check: 'overlap behavior matches the documented onset-only selection',
  },
  {
    id: 'H012-empty-batch', tier: 'T2', step: 3, complexity: 5,
    title: 'rests and sparse events do not cause clear/reapply flicker',
    lines: ['note("c4 ~ e4 ~").color("green")'],
    steps: [
      'Run :StrdlEval and watch one full loop through two cycles',
      'Confirm the marks do not clear and reappear between notes',
      'Probe twice during a rest and confirm no stale token is re-marked',
    ],
    check: 'no clear/reapply oscillation when the event feed is sparse',
  },
  {
    id: 'H020-rapid', tier: 'STRESS', step: 1, complexity: 6,
    title: 'rapid re-evaluation and hush leave no stale marks',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Run :StrdlEval buffer twice in quick succession, then :StrdlHush',
      'Run :StrdlExtmarkProbe immediately after hush and confirm no marks remain',
      'Re-evaluate once more and confirm the mark appears only for the current section',
    ],
    check: 'no stale mark survives hush or a second evaluation',
  },
  {
    id: 'H021-edits', tier: 'STRESS', step: 2, complexity: 7,
    title: 'hand edits and repeated evaluation keep marks coherent',
    lines: [...SCAFFOLD_LINES],
    steps: [
      'Change [4, introMix] to [2, introMix] and the intro body to note("c5 e5")',
      'Run :StrdlEval buffer three times with short gaps and probe after each',
      'Confirm marks follow the edited source and no old token remains highlighted',
    ],
    check: 'edited source takes effect without stale or flickering marks',
  },
]);

/**
 * Render one case into a self-contained `.strudel` fixture buffer.
 *
 * Includes the Strudel lines, provenance metadata, tier and complexity, the
 * numbered manual steps, the expected check and a repeatable `--only` command.
 * Pure: returns text without writing files.
 *
 * @param {SourceHighlightCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {SourceHighlightTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Highlight ${testCase.id}`,
    '// @strdl tags: test, source-highlight, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/SOURCE_HIGHLIGHT_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval          evaluate this buffer and start a set',
    '//   :StrdlEval node     evaluate the section under the cursor',
    '//   :StrdlHush          stop the current set',
    '//   :StrdlExtmarkProbe  print current source-highlight marks',
    '//   :checkhealth strdl  inspect runtime, consent and helper state',
    '//   :q                  return to the wizard and record a verdict',
    `//   shell: node scripts/source-highlight-wizard.mjs --only ${testCase.id} --run`,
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
 * @param {SourceHighlightCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected case list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {SourceHighlightTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/source-highlight-wizard.mjs [options]',
    '',
    'Progressive, human-executed source-highlight checks. T1 covers baseline',
    'marks, T2 covers long arrange playback, and STRESS covers rapid re-evaluation.',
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
    'The controlled session grants audio consent by default, so playback cases',
    'need no extra command. Baseline cases do not need a playing set.',
    '',
    `Responses: ${verdict_keys().trim()}`,
    'See docs/SOURCE_HIGHLIGHT_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open a generated case buffer in the controlled Neovim session.
 *
 * Spawns `sh scripts/visual-session.sh` with the case file and case id in the
 * environment. Audio consent is granted by the session for playback cases.
 *
 * @param {SourceHighlightCase} testCase - Case whose id is exported to the child.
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
 * @returns {SourceHighlightCaseList} Cases to walk.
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
 * Run the interactive source-highlight walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-source-highlight-wizard-'));

  process.stdout.write(`${blue('Source-highlight walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from buffer edits to playback and stress. Do not skip ahead.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/SOURCE_HIGHLIGHT_MANUAL.md\n\n');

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
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to source highlighting\n`);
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
 * True when this module is executed directly as `node scripts/source-highlight-wizard.mjs`.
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
