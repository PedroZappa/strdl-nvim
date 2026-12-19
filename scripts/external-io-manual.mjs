#!/usr/bin/env node
/**
 * Progressive, human-executed external I/O checks.
 *
 * Walks opt-in WAV export, fake-peer gates, audible consent, OSC loopback and
 * real WebMIDI cases in escalating tiers. Shell cases run their repeatable
 * command; interactive cases open an isolated Neovim dev session with a
 * generated `.strudel` buffer. Case details print before and after each launch,
 * and the operator's verdict is appended to a local JSONL log. Opt-in only:
 * never called by tests/run.sh, make check, make verify, or CI.
 *
 * @module scripts/external-io-manual
 * @see docs/EXTERNAL_IO_MANUAL.md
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/external-io-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/external-io-manual/1';

/**
 * Parsed CLI options for the manual walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without launching a case.
 * @property {boolean} resume - Skip cases already passed in the latest log.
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
 * Shape of a tier descriptor.
 *
 * @typedef {object} IOTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */
/** Ordered escalation tiers: local checks first, real devices last. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'local checks', focus: 'WAV export and fake-peer gates' },
  { id: 'T2', title: 'audible consent', focus: 'explicit grant and a short set' },
  { id: 'T3', title: 'OSC loopback', focus: 'opt-in peer, packet, then off' },
  { id: 'T4', title: 'DAW send', focus: 'virtual output, session picker and audible send' },
  { id: 'STRESS', title: 'real MIDI device', focus: 'WebMIDI output or an environment skip' },
]);

/**
 * Fields shared by every external I/O case.
 *
 * @typedef {object} IOCaseBase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id.
 * @property {number} step - Position inside the tier.
 * @property {number} complexity - Strictly increasing escalation annotation.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string[]} [shell_commands] - Copyable shell commands in order.
 * @property {string[]} [nvim_commands] - Copyable Neovim commands in order.
 * @property {string} check - Expected-result summary printed by the wizard.
 */
/**
 * A case launched by a repeatable shell command.
 *
 * @typedef {IOCaseBase & {launch: 'shell', command: string}} IOShellCase
 */
/**
 * A case launched by opening the generated buffer in Neovim.
 *
 * @typedef {IOCaseBase & {launch: 'nvim', command: null}} IONvimCase
 */
/**
 * One external I/O case, discriminated by `launch`.
 *
 * @typedef {IOShellCase|IONvimCase} IOCase
 */
/**
 * Read-only list of external I/O cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<IOCase>} IOCaseList
 */
/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {IOCaseList} */
export const CASES = Object.freeze([
  {
    id: 'I001-wav-export', tier: 'T1', step: 1, complexity: 1,
    title: 'real local WAV export produces a valid file',
    lines: ['note("c4 e4 g4 e4").gain(0.2)'],
    steps: [
      'Run make real-export-wav in a separate terminal',
      'Confirm the script prints PASS with a RIFF/WAVE payload and a positive byte count',
      'Confirm the temporary export directory was removed and no file was added to the checkout',
    ],
    check: 'a real local WAV export is produced and validated without network access',
    launch: 'shell', command: 'make real-export-wav',
    shell_commands: ['make real-export-wav'], nvim_commands: [],
  },
  {
    id: 'I002-fake-peers', tier: 'T1', step: 2, complexity: 2,
    title: 'fake OSC/MIDI/export gates are opt-in',
    lines: ['note("c4 e4")'],
    steps: [
      'Run make io-fake-peers in a separate terminal',
      'Confirm empty OSC/MIDI configuration and disabled WAV export send nothing to the helper',
      'Confirm explicit OSC/MIDI enable and enabled WAV export each reach the fake peer once',
    ],
    check: 'default-off behavior is unchanged and attempts are recorded only when explicitly enabled',
    launch: 'shell', command: 'make io-fake-peers',
    shell_commands: ['make io-fake-peers'], nvim_commands: [],
  },
  {
    id: 'I003-audio-consent', tier: 'T2', step: 1, complexity: 3,
    title: 'explicit session consent starts an audible set',
    lines: ['note("c5 e5 g5 c6").gain(0.15).slow(2)'],
    steps: [
      'Run make real-audio-consent in a separate terminal',
      'Listen during the three-second window and confirm sound is produced',
      'Confirm the script reports consent granted for the session and no eval error',
      'Confirm consent was not persisted after the helper quit',
    ],
    check: 'audible output after :StrdlEnableAudio, with no persisted consent',
    launch: 'shell', command: 'make real-audio-consent',
    shell_commands: ['make real-audio-consent'], nvim_commands: [],
  },
  {
    id: 'I004-osc-loopback', tier: 'T3', step: 1, complexity: 4,
    title: 'OSC sends only while explicitly enabled',
    lines: [
      "note('c4').oschost('127.0.0.1').oscport(57120)",
      "// :StrdlConfigureOsc on 127.0.0.1 57120   -- enable the peer",
      '// :StrdlConfigureOsc off                  -- close the peer',
    ],
    steps: [
      'Run :StrdlStart and :StrdlEnableAudio, then :StrdlConfigureOsc on 127.0.0.1 57120',
      'Evaluate this buffer with :StrdlEval and confirm no eval_error is reported',
      'Confirm :StrdlReference osc documents that .osc() is unavailable at the pinned @strudel/web@1.3.0',
      'Record skip: no Strudel UDP OSC send exists at this pin, and the helper transport is WebSocket, not UDP',
    ],
    check: 'OSC address controls evaluate; no UDP packet is expected; record an environment/capability skip',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':StrdlStart', ':StrdlEnableAudio',
      ':StrdlConfigureOsc on 127.0.0.1 57120', ':StrdlEval',
      ':StrdlConfigureOsc off', ':q',
    ],
  },
  {
    id: 'I006-device-discovery', tier: 'T4', step: 1, complexity: 5,
    title: 'local discovery lists the DAW-visible output',
    lines: ['note("c4 e4 g4 e4").gain(0.2)'],
    steps: [
      'Run the device-list command from the command block in the dev session',
      'Find the exact name of the virtual output the DAW also sees (null sink, BlackHole or Loopback)',
      'Record skip if no such device appears: there is no DAW route to test on this machine',
    ],
    check: 'read-only local discovery lists the output name needed for the send path',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ":lua require('strdl.audio_devices').available({}, function(items) print(vim.inspect(items)) end)",
      ':q',
    ],
  },
  {
    id: 'I007-pick-device', tier: 'T4', step: 2, complexity: 6,
    title: 'the sidebar picker sets a session-only output device',
    lines: ['note("c4 e4 g4 e4").gain(0.2)'],
    steps: [
      'Open :StrdlSidebar settings and move to the Audio Output Device row',
      'Pick the device name from I006 and confirm the float shows Config path: runtime.audio.audio_device_name',
      'Run the config-print command and confirm it reports the picked name',
      'Confirm your config file was not edited; the override is session-only and restarts the engine',
    ],
    check: 'the device name is set for the session without editing any config file',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':StrdlSidebar settings',
      ":lua print(vim.inspect(require('strdl.config').get().runtime.audio.audio_device_name))",
      ':q',
    ],
  },
  {
    id: 'I008-daw-audible', tier: 'T4', step: 3, complexity: 7,
    title: 'Strudel output reaches a DAW or virtual sink',
    lines: ['note("c4 e4 g4 e4").gain(0.2).slow(2)'],
    steps: [
      'With the device from I007 selected, arm the DAW input or monitor the virtual sink',
      'Run :StrdlStart and :StrdlEnableAudio, then evaluate this buffer with :StrdlEval',
      'Watch the DAW input meter or recording during the pattern and confirm it shows signal',
      'Record skip if no virtual sink or DAW is available; fail if audio is granted but the meter stays silent',
      'Run :StrdlStop and confirm the device override is unchanged',
    ],
    check: 'the hidden engine sends audible output to the DAW or virtual sink',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':StrdlStart', ':StrdlEnableAudio', ':StrdlEval', ':StrdlStop', ':q',
    ],
  },
  {
    id: 'I005-midi-device', tier: 'STRESS', step: 1, complexity: 8,
    title: 'WebMIDI output with a real device',
    lines: ['note("c4").midiport("strdl-test").midi()'],
    steps: [
      'Run the configure_midi inspection command from the command block and read result.applied',
      'If applied.enable is false (unsupported or denied), record skip: the browser has no WebMIDI access',
      'If access is granted, run receivemidi virt "strdl-test" note on in another terminal, then evaluate this buffer (change the port name for a real device)',
      'Watch the external monitor/device for Note On C4, then run :StrdlConfigureMidi off and record pass or fail',
    ],
    check: 'an external MIDI monitor sees Note On C4, or WebMIDI access is explicitly unavailable',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':StrdlHealth',
      ":lua require('strdl.api').configure_midi({ enable = true }, function(e, r) print(vim.inspect({ err = e, result = r })) end)",
      ':StrdlEval', ':StrdlConfigureMidi off', ':q',
    ],
  },
]);

/**
 * Render one case into a self-contained `.strudel` buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, the repeatable shell command and a focused rerun
 * command. Neovim cases lead with their in-editor commands so the operator can
 * see them without scrolling. Pure: returns text without writing files.
 *
 * @param {IOCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see IOCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {IOTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  const commands = [
    '// Commands (run in order):',
    ...(testCase.shell_commands || []).map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...(testCase.nvim_commands || []).map((command) => `//   nvim:  ${command}`),
  ];
  return [
    ...commands,
    '',
    ...testCase.lines,
    '',
    `// @strdl title: External I/O ${testCase.id}`,
    '// @strdl tags: test, io, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/EXTERNAL_IO_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/external-io-manual.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {IOCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {IOTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands || []) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands || []) {
    process.stdout.write(`  nvim:  ${command}\n`);
  }
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags into a wizard options object.
 *
 * Recognises -h/--help, --list, --run, --no-launch, --resume, --only, --tier
 * and --results. Value-taking flags consume the next argv element.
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
    'Usage: node scripts/external-io-manual.mjs [options]',
    '',
    'Progressive, human-executed external I/O checks. T1 runs local scripts,',
    'T2 checks audible consent, T3 checks OSC loopback, T4 walks the DAW send',
    'path, and STRESS checks a real MIDI device or records an environment skip.',
    'Opt-in only: never part of tests/run.sh, make check, make verify, or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without running a command or Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1, T2, T3, T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/EXTERNAL_IO_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * @param {IOCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', testCase.command], {
      cwd: REPO_ROOT, stdio: 'inherit', env: { ...process.env },
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: {
      ...process.env,
      STRDL_EXTERNAL_IO_CASE: testCase.id,
      STRDL_SESSION_FILE: file,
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
 * @returns {IOCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.tier) {
    cases = cases.filter((testCase) => testCase.tier === options.tier);
  }
  if (options.only) {
    const needle = options.only.toLowerCase();
    cases = cases.filter((testCase) => testCase.id.toLowerCase().includes(needle));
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
 * Run the interactive external I/O walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-external-io-'));

  process.stdout.write(`${blue('External I/O walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from local scripts through DAW routing to a real MIDI device. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing backend or device.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/EXTERNAL_IO_MANUAL.md\n\n');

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
        const problem = launch_case(testCase, file);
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
