#!/usr/bin/env node
/**
 * Progressive, human-executed Hydra inline visual checks.
 *
 * Walks the real-frame boundary in escalating tiers: scripted capture, terminal
 * backend capability, one real Hydra PNG inline, frame refresh, stacked frames
 * and cleanup, then a bounded replay under edits and cursor movement. Cases that
 * open Neovim use an isolated dev session with a generated self-contained
 * buffer; real PNGs come from the opt-in helper check, never from a network
 * fetch. Case details print before and after each launch, and each verdict is
 * appended to a local JSONL log. Opt-in only: never called by tests/run.sh,
 * make check, make verify or CI.
 *
 * @module scripts/hydra-visual-manual
 * @see docs/HYDRA_VISUAL_MANUAL.md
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/hydra-visual-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/hydra-visual-manual/1';

/**
 * Parsed CLI options for the manual walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without launching a case.
 * @property {boolean} resume - Skip cases already passed in the latest log.
 * @property {string|null} only - Case id substring filter; comma-separated ids
 *   select several cases in catalog order.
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
 * @typedef {object} HydraTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: scripted capture first, terminal stress last. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'scripted capture', focus: 'real Hydra frame and bounded local image' },
  { id: 'T2', title: 'terminal backend', focus: 'vim.ui.img capability in the real TTY' },
  { id: 'T3', title: 'one inline frame', focus: 'place and refresh a real Hydra PNG' },
  { id: 'T4', title: 'stack and cleanup', focus: 'two frames on one line, edits and removal' },
  { id: 'STRESS', title: 'live redraw', focus: 'bounded replay and the opt-in background mode' },
]);

/**
 * Fields shared by every Hydra visual case.
 *
 * @typedef {object} HydraCaseBase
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
 * @property {string|null} mode - Render mode passed to the generated probe.
 */

/**
 * A case launched by a repeatable shell command.
 *
 * @typedef {HydraCaseBase & {launch: 'shell', command: string}} HydraShellCase
 */

/**
 * A case launched by opening the generated buffer in Neovim.
 *
 * @typedef {HydraCaseBase & {launch: 'nvim', command: null}} HydraNvimCase
 */

/**
 * One Hydra visual case, discriminated by `launch`.
 *
 * @typedef {HydraShellCase|HydraNvimCase} HydraCase
 */

/**
 * Read-only list of Hydra visual cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<HydraCase>} HydraCaseList
 */

/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {HydraCaseList} */
export const CASES = Object.freeze([
  {
    id: 'H001-real-capture', tier: 'T1', step: 1, complexity: 1,
    title: 'a real Hydra frame is captured and bridged locally',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm it prints PASS with a real 160x90 PNG and a bounded visual_image path',
      'Confirm the generated manifest.json lists the captured local PNG',
    ],
    check: 'a real Hydra frame exists as a bounded local PNG without network access',
    launch: 'shell', command: 'make real-engine-hydra',
    shell_commands: ['make real-engine-hydra'], nvim_commands: [], mode: null,
  },
  {
    id: 'H002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'the local performance baseline stays advisory',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm it prints PASS and a local table with no budget gate failure',
      'Confirm neither make check nor make verify ran the baseline',
    ],
    check: 'real-frame timing is recorded without gating CI',
    launch: 'shell', command: 'make visual-engine-baseline',
    shell_commands: ['make visual-engine-baseline'], nvim_commands: [], mode: null,
  },
  {
    id: 'H003-terminal-backend', tier: 'T2', step: 1, complexity: 3,
    title: 'the real vim.ui.img backend is available in the terminal',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :checkhealth strdl and read the inline image backend line',
      'Run the printed Lua command and confirm available is true with backend vim.ui.img',
      'Record skip if the terminal does not speak the Kitty protocol; this is an environment limit',
    ],
    check: 'vim.ui.img is usable in the operator terminal, explicitly skipped otherwise',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':checkhealth strdl',
      ':luafile tests/integration/hydra_visual_render.lua',
      ":lua local n=require('strdl.visual.native_img'); print(n.setup({backend='vim.ui.img'}), n.available())",
      ':q',
    ],
    mode: 'capability',
  },
  {
    id: 'H004-one-frame', tier: 'T3', step: 1, complexity: 4,
    title: 'one real Hydra PNG renders inline under the source line',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'Confirm a real image appears below the osc line, not in a window or as text',
      'Confirm the buffer text is unchanged and :checkhealth strdl names vim.ui.img',
      'Quit and confirm no image remains after the session closes',
    ],
    check: 'a real Hydra frame is placed inline with no text fallback or managed window',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ':q',
    ],
    mode: 'single',
  },
  {
    id: 'H005-refresh', tier: 'T3', step: 2, complexity: 5,
    title: 'changed bytes replace the inline image',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'Watch the bounded replay: the image should change without leaving a ghost behind it',
      'Confirm no text placeholder or second window appears during the replay',
      'Record fail if the old image stays visible after new bytes arrive',
    ],
    check: 'new bytes create a new placement and delete the previous one',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ':q',
    ],
    mode: 'refresh',
  },
  {
    id: 'H006-stacked', tier: 'T4', step: 1, complexity: 6,
    title: 'two Hydra frames on one source line stay stacked',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'Confirm both frames are visible below the same line and do not overlap',
      'Confirm no buffer text was inserted to make room for them',
      'Quit and confirm both placements are removed',
    ],
    check: 'two inline frames share one source row without overlap or buffer mutation',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ':q',
    ],
    mode: 'stack',
  },
  {
    id: 'H007-edit-cleanup', tier: 'T4', step: 2, complexity: 7,
    title: 'edits and cleanup leave no inline ghosts',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'The probe inserts a line above the osc line and prints anchor_row before->after',
      'Confirm the image itself moves down one row with the source line',
      'Run the printed clear command and confirm the image and its reserved rows disappear',
      'Quit and confirm nothing remains on screen',
    ],
    check: 'extmark anchoring follows edits and clear removes placements and reserved rows',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ":lua require('strdl.visual.native_img').clear(vim.api.nvim_get_current_buf(), 'hydra:0')",
      ':q',
    ],
    mode: 'edit',
  },
  {
    id: 'H008-live-redraw', tier: 'STRESS', step: 1, complexity: 8,
    title: 'bounded replay survives cursor movement and scrolling',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'During the replay move the cursor, scroll a few lines and resizing the window once',
      'Confirm the image stays near its source line and editing remains responsive',
      'Record skip for a known terminal redraw loss; fail if Neovim itself becomes unresponsive',
      'Quit and confirm all placements are removed',
    ],
    check: 'the inline image survives redraw stress or an explicit environment skip is recorded',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ':q',
    ],
    mode: 'stress',
  },
  {
    id: 'H009-background', tier: 'STRESS', step: 2, complexity: 9,
    title: 'Hydra fills the window behind buffer text',
    lines: ['osc(10, 0.1, 1.2).out(o0)'],
    steps: [
      'Run :luafile tests/integration/hydra_visual_render.lua from the command block',
      'Confirm a real Hydra frame fills the whole window behind the text',
      'Confirm buffer text remains readable and no window or text fallback appears',
      'Record skip if the terminal does not support negative z-index placements',
      'Quit and confirm the background image is removed',
    ],
    check: 'the opt-in negative-z background covers the window without text fallback',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [
      ':luafile tests/integration/hydra_visual_render.lua',
      ":lua require('strdl.visual.native_img').clear(vim.api.nvim_get_current_buf(), 'hydra:background')",
      ':q',
    ],
    mode: 'background',
  },
]);

/**
 * Build the case ids needed for a focused rerun.
 *
 * Neovim cases replay real PNGs from the wizard work directory, which is fresh
 * for every run. A focused rerun must therefore include H001 so the manifest
 * exists in the same run; shell cases capture their own frames and need only
 * themselves.
 *
 * @param {HydraCase} testCase - Case whose rerun command is rendered.
 * @returns {string} Comma-separated `--only` ids for the focused rerun.
 * @private
 */
function rerun_ids(testCase) {
  return testCase.launch === 'nvim' ? `H001,${testCase.id}` : testCase.id;
}

/**
 * Render one case into a self-contained `.strudel` buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, the repeatable commands and a focused rerun command.
 * Pure: returns text without writing files.
 *
 * @param {HydraCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see HydraCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {HydraTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    '// HYDRA ANCHOR: the real frame renders below the next line',
    ...testCase.lines,
    '',
    `// @strdl title: Hydra visual ${testCase.id}`,
    '// @strdl tags: test, visual, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/HYDRA_VISUAL_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/hydra-visual-manual.mjs --only ${rerun_ids(testCase)} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {HydraCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {HydraTier} */ (TIERS.find((item) => item.id === testCase.tier));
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
    'Usage: node scripts/hydra-visual-manual.mjs [options]',
    '',
    'Progressive, human-executed Hydra inline visual checks. T1 captures real',
    'frames, T2 checks the terminal backend, T3 places and refreshes one frame,',
    'T4 stacks and cleans up, and STRESS replays under edits and movement.',
    'Opt-in only: never part of tests/run.sh, make check, make verify, or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '                      (Neovim cases need H001 first to capture real frames)',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/HYDRA_VISUAL_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * Shell cases receive a local frame directory; Neovim cases receive the
 * generated buffer, the real-frame manifest and the case's render mode.
 *
 * @param {HydraCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @param {string} workDir - Local temp directory holding real captured frames.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, workDir) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', testCase.command], {
      cwd: REPO_ROOT, stdio: 'inherit',
      env: { ...process.env, STRDL_HYDRA_FRAME_DIR: workDir },
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const manifest = join(workDir, 'manifest.json');
  if (!existsSync(manifest)) {
    return 'no real frame manifest exists; run H001 first or record skip';
  }
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: {
      ...process.env,
      STRDL_SESSION_FILE: file,
      STRDL_HYDRA_MANIFEST: manifest,
      STRDL_HYDRA_RENDER_MODE: testCase.mode || 'capability',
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
 * @returns {HydraCase[]} Selected cases in catalog order.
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
 * Run the interactive Hydra visual walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-hydra-visual-'));

  process.stdout.write(`${blue('Hydra visual walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from scripted capture to live redraw. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing terminal image protocol or browser.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/HYDRA_VISUAL_MANUAL.md\n\n');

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
