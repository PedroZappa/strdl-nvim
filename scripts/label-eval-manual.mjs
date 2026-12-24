#!/usr/bin/env node
/**
 * Progressive, human-executed checks of labelled-pattern evaluation.
 *
 * Walks the real-editor boundary in escalating tiers: deterministic composition
 * specs, inert health, unlabelled and labelled single patterns, a `setcpm(30)`
 * plus `$:` buffer, named labels with declarations, then a re-eval lifecycle and
 * a bounded stress case. Neovim cases open an isolated dev session on a
 * generated self-contained buffer and load the committed probe with `:luafile`.
 * The probe starts the hidden runtime, grants audio consent, evaluates the
 * buffer and prints bounded `LABEL_WALK` lines; no install, download or build
 * happens here. Case details print before and after each launch, and each
 * verdict is appended to a local JSONL log. Opt-in only: never called by
 * tests/run.sh, make check, make verify or CI.
 *
 * @module scripts/label-eval-manual
 * @see docs/LABEL_EVAL_MANUAL.md
 */
import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

/** Repository root, derived from this script's location. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Directory holding this walk's JSONL result logs under `tests/fixtures`. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/label-eval-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/label-eval-manual/1';
/** Probe loaded by every Neovim case. */
export const PROBE = 'tests/integration/label_eval_probe.lua';

/**
 * Parsed CLI options for the manual walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without launching a case.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter; comma-separated ids.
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

/** Shape of a tier descriptor. */
/**
 * @typedef {object} LabelTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: deterministic baseline first, stress last. */
/** @type {ReadonlyArray<LabelTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic composition and inert health' },
  { id: 'T2', title: 'single pattern', focus: 'unlabelled and labelled one-line buffers' },
  { id: 'T3', title: 'multi-statement', focus: 'setcpm plus labels and named declarations' },
  { id: 'T4', title: 'lifecycle', focus: 're-evaluation and buffer integrity' },
  { id: 'STRESS', title: 'stress', focus: 'three queued evaluations with editing' },
]);

/**
 * One case in the labelled-evaluation catalog.
 *
 * @typedef {object} LabelCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id.
 * @property {number} step - Position inside the tier.
 * @property {number} complexity - Strictly increasing escalation annotation.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string[]} shell_commands - Copyable shell commands in order.
 * @property {string[]} nvim_commands - Copyable Neovim commands in order.
 * @property {string} check - Expected-result summary printed by the wizard.
 * @property {string|null} mode - Probe mode, or null for shell cases.
 * @property {'shell'|'nvim'} launch - How the case is launched.
 * @property {string|null} command - Repeatable shell command, if any.
 */

/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {ReadonlyArray<LabelCase>} */
export const CASES = Object.freeze([
  {
    id: 'L001-deterministic-composition', tier: 'T1', step: 1, complexity: 1,
    title: 'composition specs pass without a browser',
    lines: ['note("c3")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm the pattern-combiner cases pass and no Neovim window opens',
      'Confirm the command never installs or downloads anything',
    ],
    check: 'deterministic composition specs are green with no runtime',
    launch: 'shell',
    command: 'STRDL_HELPER_TESTS=pattern-combiner NO_COLOR=1 node tests/helper/run.mjs',
    shell_commands: ['STRDL_HELPER_TESTS=pattern-combiner NO_COLOR=1 node tests/helper/run.mjs'],
    nvim_commands: [], mode: null,
  },
  {
    id: 'L002-inert-health', tier: 'T1', step: 2, complexity: 2,
    title: 'setup reports state without starting a runtime',
    lines: ['note("c3")'],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Read LABEL_WALK mode=health with state=absent and no evaluation line',
      'Confirm :checkhealth strdl succeeds and no hidden Chromium process appears',
    ],
    check: 'setup and health are inert; no runtime process starts',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'health',
  },
  {
    id: 'L003-unlabelled-single', tier: 'T2', step: 1, complexity: 3,
    title: 'a single unlabelled pattern evaluates',
    lines: ['note("c3")'],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Read one LABEL_WALK mode=eval ok=true line',
      'Confirm no Unexpected token warning and no buffer mutation',
    ],
    check: 'a plain one-line buffer evaluates cleanly',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'eval',
  },
  {
    id: 'L004-labelled-single', tier: 'T2', step: 2, complexity: 4,
    title: 'a single labelled pattern evaluates',
    lines: ['$: note("c3")'],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Read one LABEL_WALK mode=eval ok=true line',
      'Confirm the $: label stays in the buffer and no syntax error appears',
    ],
    check: 'a single labelled buffer reaches Strudel unchanged',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'eval',
  },
  {
    id: 'L005-setcpm-and-label', tier: 'T3', step: 1, complexity: 5,
    title: 'setcpm plus a labelled drum pattern evaluates',
    lines: [
      'setcpm(30)',
      '',
      '// Drums',
      '$: s("bd sd bd rim, hh*8")',
      '',
      '// Synths "',
    ],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Confirm LABEL_WALK mode=eval ok=true appears instead of Unexpected token',
      'Confirm the buffer lines are unchanged after the run',
    ],
    check: 'the reported failing buffer now evaluates without a syntax error',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'eval',
  },
  {
    id: 'L006-named-labels', tier: 'T3', step: 2, complexity: 6,
    title: 'named labels and a declaration evaluate together',
    lines: [
      'const level = 0.4',
      '$drums: s("bd sd")',
      '$bass: note("c2").gain(level)',
    ],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Read LABEL_WALK mode=eval ok=true with both named patterns present',
      'Confirm the declaration resolves and no Unexpected token warning appears',
    ],
    check: 'named labels and declarations reach Strudel without a stack() rewrite',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'eval',
  },
  {
    id: 'L007-reeval-cleanup', tier: 'T4', step: 1, complexity: 7,
    title: 'repeated labelled evaluation and cleanup are stable',
    lines: ['$: note("c3 e4")'],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'Read two LABEL_WALK mode=reeval ok=true lines and a stopped=true line',
      'Confirm the editor stays responsive and the buffer is unchanged',
    ],
    check: 're-evaluation and stop leave no syntax error or buffer change',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'reeval',
  },
  {
    id: 'L008-stress-labelled', tier: 'STRESS', step: 1, complexity: 8,
    title: 'three labelled evals stay responsive under editing',
    lines: ['$: stack(note("c3"), note("e4"))'],
    steps: [
      'Run the probe command from the command block in the generated Neovim session',
      'While three evals run, move the cursor and edit only a comment line, then undo',
      'Read three LABEL_WALK mode=stress lines with ok=true and a stopped=true line',
      'Confirm the editor remains usable and no syntax warning appears',
    ],
    check: 'queued labelled evals complete without syntax errors or a frozen editor',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [`:luafile ${PROBE}`, ':q'], mode: 'stress',
  },
]);

/**
 * Make probe commands absolute so the generated buffer is launch-directory independent.
 *
 * @param {string} command - Command text printed by the wizard.
 * @returns {string} Command with the probe path made absolute.
 * @private
 */
function probe_command(command) {
  return command.replace(PROBE, join(REPO_ROOT, PROBE));
}

/**
 * Render one case into a self-contained `.strudel` buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, repeatable commands and a focused rerun command. Pure:
 * returns text without writing files.
 *
 * @param {LabelCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {LabelTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  const commands = [
    '// Commands (run in order):',
    ...testCase.shell_commands.map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...testCase.nvim_commands.map((command) => `//   nvim:  ${probe_command(command)}`),
  ];
  return [
    ...commands,
    '',
    '// LABELLED EVALUATION PROBE: no install or download happens here',
    ...testCase.lines,
    '',
    `// @strdl title: Labelled eval ${testCase.id}`,
    '// @strdl tags: test, eval, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    `// Probe mode: ${testCase.mode || 'shell-only'}`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/LABEL_EVAL_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/label-eval-manual.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {LabelCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {LabelTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands) {
    process.stdout.write(`  nvim:  ${probe_command(command)}\n`);
  }
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {WizardOptions} Parsed options.
 * @throws {Error} On an unknown flag or a missing value.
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
    'Usage: node scripts/label-eval-manual.mjs [options]',
    '',
    'Progressive human checks of labelled-pattern evaluation. T1 is the',
    'deterministic baseline, T2 single patterns, T3 multi-statement buffers,',
    'T4 lifecycle, and STRESS queued evals. Run make install-runtime and confirm',
    'a local Chromium before --run. Opt-in only: never part of tests/run.sh,',
    'make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/LABEL_EVAL_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * Neovim cases receive the generated buffer, probe mode and repository root.
 *
 * @param {LabelCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @param {string} workDir - Local temp directory for shell-case output.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, workDir) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', /** @type {string} */ (testCase.command)], {
      cwd: REPO_ROOT, stdio: 'inherit',
      env: { ...process.env, STRDL_LABEL_WIZARD_DIR: workDir },
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const probe_path = join(REPO_ROOT, PROBE);
  if (!existsSync(probe_path)) return `probe missing: ${probe_path}`;
  if (!existsSync(file)) return `generated case buffer missing: ${file}`;
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: {
      ...process.env,
      STRDL_SESSION_FILE: file,
      STRDL_ROOT: REPO_ROOT,
      STRDL_LABEL_MODE: testCase.mode || 'health',
      STRDL_SESSION_NO_AUTOSTART: '1',
    },
  });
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
    .map((name) => join(RESULTS_DIR, name))
    .sort();
}

/**
 * Append one verdict record to a JSONL result log.
 *
 * @param {string} file - Absolute path of the result log.
 * @param {ResultRecord} record - Verdict fields to append.
 * @returns {void}
 */
export function append_result(file, record) {
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select cases by --only, --tier and --resume.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already passed.
 * @returns {LabelCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.tier) {
    cases = cases.filter((testCase) => testCase.tier === options.tier);
  }
  if (options.only) {
    const needles = options.only.split(',')
      .map((value) => value.trim().toLowerCase())
      .filter((value) => value.length > 0);
    cases = cases.filter((testCase) => needles.some(
      (needle) => testCase.id.toLowerCase().includes(needle),
    ));
  }
  if (options.resume) {
    cases = cases.filter((testCase) => !passed.has(testCase.id));
  }
  if (cases.length === 0) {
    throw new Error(`no case matches the requested filters (tier=${options.tier}, only=${options.only})`);
  }
  return [...cases];
}

/**
 * Print the final verdict summary.
 *
 * @param {Record<string, number>} totals - Counts keyed by pass, fail, skip and note.
 * @param {string[]} failures - Failed case ids.
 * @param {string} resultsFile - Absolute path of the result log.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive labelled-evaluation walk.
 *
 * Requires a TTY. Writes each case buffer into a fresh temp directory, runs its
 * command or opens Neovim unless --no-launch, prints case details before and
 * after, and prompts for pass/fail/skip/note/relaunch/quit. All verdicts are
 * appended to the JSONL log; the readline interface and temp directory are
 * closed in a finally block.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-label-manual-'));

  process.stdout.write(`${blue('Labelled evaluation walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from the deterministic baseline to queued evals. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for missing runtime assets, Chromium or audio.\n');
  process.stdout.write('Use the exact absolute :luafile command printed for each case; a relative or mistyped probe path gives "No such file or directory".\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/LABEL_EVAL_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      /**
       * Re-run the current case, or repeat its details under --no-launch.
       *
       * @param {boolean} [initial=false] - True for the first automatic launch.
       * @returns {void}
       * @private
       */
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of launching.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_case(testCase, file, work_dir);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if it is an environment limitation\n`);
        // The alternate screen can erase the pre-launch print.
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

/** True only when this module is executed directly as a Node script. */
const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
