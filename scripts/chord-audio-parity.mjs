#!/usr/bin/env node
/**
 * Progressive, human-executed parity walk for chord-symbol sound and source
 * marks. It covers the two extmarks-wizard findings (chord symbols fed to
 * `note()` and a silent chord variable) plus their adjacent T3/T4 cases.
 *
 * Each case writes a temporary `.strudel` buffer, opens it through the hidden
 * visual session, and asks the operator to start a set with `:StrdlEval`,
 * confirm the expected sound, then run `:StrdlExtmarkProbe` and confirm the
 * expected tokens. Verdicts are appended to a local JSONL log. Tiers escalate
 * from a plain-note baseline to variables and a dense stress case. Opt-in only:
 * never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts.chord-audio-parity
 * @see docs/CHORD_AUDIO_PARITY_MANUAL.md
 */
import { spawnSync } from 'node:child_process';
import {
  appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';

import {
  blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow,
} from './wizard-colors.mjs';
import { render_probe_script } from './extmarks-wizard.mjs';

const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const RESULTS_DIR = join(REPO_ROOT, 'tests', 'fixtures', 'chord-audio-parity', 'results');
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
 * @typedef {object} ChordTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
const CHECKLIST_VERSION = 'strdl/chord-audio-parity/1';

/** Tier definitions in ascending complexity order. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'audible baseline', focus: 'plain notes and samples' },
  { id: 'T2', title: 'chord symbols', focus: 'voiced symbols and colour chain' },
  { id: 'T3', title: 'chains', focus: 'gain, sample override and comma stack' },
  { id: 'T4', title: 'variables', focus: 'note, definition offset and chord variable' },
  { id: 'STRESS', title: 'stress', focus: 'dense line inside the event cap' },
]);

/**
 * Shape of one parity case.
 *
 * @typedef {object} ChordCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id, one of T1..T5 or STRESS.
 * @property {number} step - Position of the case within its tier.
 * @property {number} complexity - Escalation annotation; increases across CASES.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string} sound - Expected sound description.
 * @property {string[]} expected - Tokens that must carry source marks.
 * @property {string[]} forbidden - Tokens that must never be marked.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * Read-only list of parity cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<ChordCase>} ChordCaseList
 */
/** Frozen case catalog: the two reported cases and their adjacent extmarks cases. */
export const CASES = Object.freeze([
  {
    id: 'A001-plain-notes', tier: 'T1', step: 1, complexity: 1,
    title: 'plain notes are audible and marked',
    lines: ['note("c4 e4 g4")'],
    sound: 'three distinct notes',
    expected: ['c4', 'e4', 'g4'], forbidden: [],
    steps: [
      'Run :StrdlEval and confirm three distinct notes are audible',
      'Run :StrdlExtmarkProbe and confirm c4, e4 and g4 are marked',
    ],
    check: 'baseline sound and source marks agree',
  },
  {
    id: 'A002-samples', tier: 'T1', step: 2, complexity: 2,
    title: 'sample names are audible and marked',
    lines: ['s("bd hh sd hh")'],
    sound: 'four drum hits',
    expected: ['bd', 'hh', 'sd'], forbidden: ['s'],
    steps: [
      'Run :StrdlEval and confirm four drum hits are audible',
      'Run :StrdlExtmarkProbe and confirm sample names are marked, not the function name',
    ],
    check: 'sample haps resolve to their exact tokens',
  },
  {
    id: 'A003-chord-symbols', tier: 'T2', step: 1, complexity: 3,
    title: 'four chord symbols voice as audible chords',
    lines: ['"<C7 Am7 Dm7 G7>".voicing().s("sawtooth")'],
    sound: 'four distinct voiced chords, no stray high single note',
    expected: ['C7', 'Am7', 'Dm7', 'G7'], forbidden: ['<'],
    steps: [
      'Run :StrdlEval and confirm four distinct chords are audible',
      'Confirm no single very high note replaces a chord',
      'Run :StrdlExtmarkProbe and confirm each chord symbol is one mark',
      'Confirm angle brackets and spaces carry no mark',
    ],
    check: 'chord symbols voice correctly and light up whole',
  },
  {
    id: 'A004-chord-colour', tier: 'T2', step: 2, complexity: 4,
    title: 'colour chain does not mask a voiced chord',
    lines: ['"<C7 Am7>".voicing().s("sawtooth").color("#ff0000")'],
    sound: 'two distinct voiced chords',
    expected: ['C7', 'Am7'], forbidden: ['ff0000'],
    steps: [
      'Run :StrdlEval and confirm two chords are audible',
      'Run :StrdlExtmarkProbe and confirm only the chord symbols are marked',
    ],
    check: 'a colour argument never replaces a chord token',
  },
  {
    id: 'A005-gain-repeat', tier: 'T3', step: 1, complexity: 5,
    title: 'repeat and gain chain stay audible',
    lines: ['note("<0 2 1 3>*4").gain(0.4)'],
    sound: 'four repeating notes',
    expected: ['0', '2', '1', '3'], forbidden: ['4', '0.4'],
    steps: [
      'Run :StrdlEval and confirm four repeating notes are audible',
      'Run :StrdlExtmarkProbe and confirm only the note digits are marked',
    ],
    check: 'neither repeat count nor gain argument wins over the note',
  },
  {
    id: 'A006-sample-override', tier: 'T3', step: 2, complexity: 6,
    title: 'sample override keeps the note token',
    lines: ['note("c4 e4").s("saw")'],
    sound: 'two sawtooth notes',
    expected: ['c4', 'e4'], forbidden: ['saw'],
    steps: [
      'Run :StrdlEval and confirm two notes are audible',
      'Run :StrdlExtmarkProbe and confirm saw is never marked',
    ],
    check: 'the note token wins over a trailing sample argument',
  },
  {
    id: 'A007-comma-stack', tier: 'T3', step: 3, complexity: 7,
    title: 'comma-separated layers are audible and marked',
    lines: ['note("c4 e4, g4 b4")'],
    sound: 'two simultaneous melodic layers',
    expected: ['c4', 'e4', 'g4', 'b4'], forbidden: [','],
    steps: [
      'Run :StrdlEval and confirm both layers are audible together',
      'Run :StrdlExtmarkProbe and confirm notes from both layers are marked',
    ],
    check: 'both comma-separated layers contribute marks',
  },
  {
    id: 'A008-note-variable', tier: 'T4', step: 1, complexity: 8,
    title: 'note string variable is audible and marked',
    lines: ['const p = "c4 e4 g4";', 'note(p)'],
    sound: 'three distinct notes',
    expected: ['c4', 'e4', 'g4'], forbidden: [],
    steps: [
      'Run :StrdlEval and confirm three notes are audible',
      'Run :StrdlExtmarkProbe and confirm marks sit on the definition line',
    ],
    check: 'variable notes map back to their original row',
  },
  {
    id: 'A009-definition-offset', tier: 'T4', step: 2, complexity: 9,
    title: 'fragment definition keeps its row',
    lines: ['const notes = "<0 2 1 3>*4";', 'stack(note(notes))'],
    sound: 'four repeating notes',
    expected: ['0', '2', '1', '3'], forbidden: ['4'],
    steps: [
      'Run :StrdlEval and confirm four repeating notes are audible',
      'Run :StrdlExtmarkProbe and confirm digits are marked on the first line',
    ],
    check: 'prepended definitions keep their original row',
  },
  {
    id: 'A010-chord-variable', tier: 'T4', step: 3, complexity: 10,
    title: 'chord variable with voicing and gain is audible',
    lines: ['const chords = "<C7 Am7>";', 'chords.voicing().s("sawtooth").gain(0.4)'],
    sound: 'two distinct voiced chords',
    expected: ['C7', 'Am7'], forbidden: ['0.4'],
    steps: [
      'Run :StrdlEval and confirm two distinct chords are audible',
      'Confirm no chord is silent because it was passed to note()',
      'Run :StrdlExtmarkProbe and confirm both symbols are marked in the definition',
      'Confirm the gain argument is never highlighted',
    ],
    check: 'voiced chord variables sound and keep their source marks',
  },
  {
    id: 'A011-dense-line', tier: 'STRESS', step: 1, complexity: 11,
    title: 'dense line stays audible inside the event cap',
    lines: ['note("c4 d4 e4 f4 g4 a4 b4 c5 d5 e5 f5 g5")'],
    sound: 'twelve ascending notes',
    expected: ['c4', 'g5'], forbidden: [],
    steps: [
      'Run :StrdlEval and confirm the full ascending run is audible',
      'Run :StrdlExtmarkProbe and confirm notes are marked, not dropped',
    ],
    check: 'a dense line fits the helper four-cycle window',
  },
]);

/**
 * Render a case buffer with its sound, tokens, steps and commands.
 *
 * Keeps the pattern lines first so the probe reports the original source rows.
 * Pure: returns text without writing files.
 *
 * @param {ChordCase} testCase - Case from `CASES`.
 * @returns {string} Strudel buffer source ending in a newline.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {ChordTier} */ (TIERS.find((item) => item.id === testCase.tier));
  return [
    ...testCase.lines,
    '',
    `// @strdl title: Chord audio ${testCase.id}`,
    '// @strdl tags: test, audio, extmarks, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    `// Expected sound: ${testCase.sound}`,
    `// Expected mark tokens: ${testCase.expected.join(', ')}`,
    `// Must never mark: ${testCase.forbidden.length > 0 ? testCase.forbidden.join(', ') : 'none'}`,
    '// Manual test sequence:',
    ...testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`),
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/CHORD_AUDIO_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval          start a set; audio is already granted',
    '//   :StrdlExtmarkProbe  print current extmarks as row, columns, token, group',
    '//   :checkhealth strdl  inspect runtime, LSP and image backend',
    '//   :q                  return to the wizard; record a verdict',
    `//   shell: node scripts/chord-audio-parity.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, sound, tokens, steps and check to stdout.
 *
 * Called before and after launching Neovim because its alternate screen can
 * erase the first print.
 *
 * @param {ChordCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {ChordTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  process.stdout.write(`  ${yellow('Sound:')} ${testCase.sound}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into wizard options.
 *
 * Value-taking flags consume the next argv element; an unknown flag or missing
 * value throws.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Options with boolean flags and nullable string values.
 * @throws {Error} On an unknown option or a missing value.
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
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/chord-audio-parity.mjs [options]',
    '',
    'Progressive chord-sound and extmark parity checks. Tiers T1..T4 escalate;',
    'STRESS runs last. Opt-in only: never part of tests/run.sh, make check,',
    'make verify, or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --stress            shorthand for --tier STRESS',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/CHORD_AUDIO_PARITY_MANUAL.md for the full procedure.',
  ].join('\n');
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
 * @param {ResultRecord} record - Result fields such as `case_id`, `status` and `note`.
 * @returns {void}
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select cases for the walk by id, tier or previously passed ids.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already marked pass.
 * @returns {ChordCaseList} Cases to walk.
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
 * Open a generated case buffer in the hidden visual session.
 *
 * Exports the case id, buffer and probe path to `scripts/visual-session.sh`,
 * which grants audio by default. The `-c` argument loads the probe script
 * defined by the extmarks wizard. Visible and opt-in only.
 *
 * @param {ChordCase} testCase - Case whose id is exported to the child.
 * @param {string} file - Absolute path of the generated `.strudel` buffer.
 * @param {string} probe - Absolute path of the generated Lua probe file.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_neovim(testCase, file, probe) {
  const script = join(REPO_ROOT, 'scripts', 'visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
    STRDL_EXTMARKS_PROBE: probe,
  };
  const args = [script, '-c', 'lua dofile(os.getenv("STRDL_EXTMARKS_PROBE"))'];
  const result = spawnSync('sh', args, { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print verdict totals, failures and the results path to stdout.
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
 * Run the interactive chord-audio walk.
 *
 * Requires a TTY. Writes each case buffer and one shared probe into a fresh
 * temp directory, launches Neovim unless --no-launch, and collects
 * pass/fail/skip/note/relaunch/quit verdicts into the JSONL log. Quitting early
 * returns totals recorded so far.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-chord-audio-'));
  const probe = join(work_dir, 'probe.lua');
  writeFileSync(probe, render_probe_script());

  process.stdout.write(`${blue('Chord audio parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a plain-note baseline to voiced chords and variables.\n');
  process.stdout.write('Audio is granted by default; run :StrdlEval to start a set.\n');
  process.stdout.write('Then run :StrdlExtmarkProbe and record the result. Procedure: docs/CHORD_AUDIO_PARITY_MANUAL.md\n\n');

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
        const problem = launch_neovim(testCase, file, probe);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the sound\n`);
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

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
