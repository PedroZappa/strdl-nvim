#!/usr/bin/env node
/**
 * Progressive, human-executed checks of the opt-in live editor context walk.
 *
 * Walks the real Neovim-writer -> strudel-mcp boundary in escalating tiers:
 * deterministic baseline, default-off config, live snapshot publication,
 * stale-snapshot failure and interactive editing under repeated reads. The
 * operator supplies a locally built `strudel-mcp` binary in
 * `STRDL_MCP_CONTEXT_SERVER`; nothing is installed, downloaded or built here.
 * Case details print before and after each launch, and each verdict is appended
 * to a local JSONL log. Opt-in only: never called by tests/run.sh, make check,
 * make verify or CI.
 *
 * @module scripts.mcp-context-manual
 * @see docs/MCP_CONTEXT_MANUAL.md
 */

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_prompt, yellow } from './wizard-colors.mjs';

/** Repository root, derived from this script's location. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Directory holding this walk's JSONL result logs under `tests/fixtures`. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/mcp-context-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/mcp-context-manual/1';

/** Placeholder path for the inert status case that never spawns. */
export const PLACEHOLDER_CONTEXT = '/nonexistent/strdl-mcp-context.json';

/**
 * Parsed CLI options for the manual walk.
 *
 * @typedef {object} WizardOptions
 * @property {boolean} help - Print help and exit.
 * @property {boolean} list - List cases grouped by tier.
 * @property {boolean} run - Run the interactive wizard.
 * @property {boolean} noLaunch - Record responses without launching a case.
 * @property {boolean} resume - Skip cases already passed in any result log.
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

/** Fields shared by every context-walk case. */
/**
 * @typedef {object} ContextCaseBase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id.
 * @property {number} step - Position inside the tier.
 * @property {number} complexity - Strictly increasing escalation annotation.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 * @property {string|null} mode - Probe mode, or null for shell cases.
 * @property {boolean} [badContext] - Use a nonexistent snapshot path on purpose.
 */

/**
 * A case launched by a repeatable shell command.
 *
 * @typedef {ContextCaseBase & {launch: 'shell', command: string,
 *   shell_commands: string[], nvim_commands: string[]}} ContextShellCase
 */

/**
 * A case launched by opening the generated buffer in Neovim.
 *
 * @typedef {ContextCaseBase & {launch: 'nvim', command: null,
 *   shell_commands: string[], nvim_commands: string[]}} ContextNvimCase
 */

/** One context-walk case, discriminated by `launch`. */
/**
 * @typedef {ContextShellCase|ContextNvimCase} ContextCase
 */

/** Read-only list of cases, as produced by Object.freeze on CASES. */
/**
 * @typedef {ReadonlyArray<ContextCase>} ContextCaseList
 */

/** Ordered escalation tiers: deterministic baseline first, editing stress last. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic writer specs' },
  { id: 'T2', title: 'default-off config', focus: 'inert setup and no snapshot' },
  { id: 'T3', title: 'live snapshot', focus: 'writer -> strudel://session/buffer' },
  { id: 'T4', title: 'explicit failure', focus: 'stale snapshot error reporting' },
  { id: 'STRESS', title: 'live editing', focus: 'repeated reads during cursor edits' },
]);

/** Frozen case catalog; complexity increases strictly across the whole walk. */
/** @type {ContextCaseList} */
export const CASES = Object.freeze([
  {
    id: 'C001-deterministic-writer', tier: 'T1', step: 1, complexity: 1,
    title: 'the writer unit specs pass without Neovim UI or MCP binary',
    lines: ['s("bd sd")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm the allow-listed schema, 0600 mode, throttling and cleanup cases pass',
      'Confirm no real strudel-mcp process or network access appears',
    ],
    check: 'deterministic context writer specs are green with no external binary',
    launch: 'shell', command: 'NO_COLOR=1 tests/run.sh tests/unit/context_writer_spec.lua',
    shell_commands: ['NO_COLOR=1 tests/run.sh tests/unit/context_writer_spec.lua'],
    nvim_commands: [], mode: null,
  },
  {
    id: 'C002-inert-default', tier: 'T2', step: 1, complexity: 2,
    title: 'setup with context disabled writes no snapshot',
    lines: ['// The writer stays off until editor.mcp.context.enable = true'],
    steps: [
      'Run :luafile tests/integration/context_probe.lua from the command block',
      'Read CTX_WALK mode=status enabled=false exists=false',
      'Confirm :checkhealth strdl still succeeds; no MCP-specific health line is expected',
    ],
    check: 'default-off config writes no snapshot and starts no process',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':luafile tests/integration/context_probe.lua', ':checkhealth strdl', ':q'],
    mode: 'status', badContext: true,
  },
  {
    id: 'C003-live-snapshot', tier: 'T3', step: 1, complexity: 3,
    title: 'Neovim writes a live snapshot that strudel-mcp reads',
    lines: ['😀 s("bd sd")', 'stack(s("hh"))'],
    steps: [
      'Keep this Neovim session open while running the shell command below',
      'Run :luafile tests/integration/context_probe.lua; expect mode=write ok=true',
      'While the session is open, run `node scripts/mcp-context-query.mjs strudel://session/buffer "$STRUDEL_MCP_CONTEXT_FILE"`',
      'Confirm uri, cursor.utf16_column=2 (after the emoji), pattern_excerpt and resource=strudel://session/buffer',
      'Confirm :q removes the snapshot and the buffer text was never mutated',
    ],
    check: 'real writer output satisfies the Rust SessionContext schema and session resource',
    launch: 'nvim', command: null,
    shell_commands: ['node scripts/mcp-context-query.mjs strudel://session/buffer "$STRUDEL_MCP_CONTEXT_FILE"'],
    nvim_commands: [':luafile tests/integration/context_probe.lua', ':q'],
    mode: 'write',
  },
  {
    id: 'C004-stale-snapshot', tier: 'T4', step: 1, complexity: 4,
    title: 'a stale snapshot produces an explicit server error',
    lines: ['// Deliberately stale snapshot: expect an error, never an empty result'],
    steps: [
      'Run the first shell command to write a 60-second-old snapshot',
      'Run the second shell command to query strudel://session/buffer',
      'Confirm the JSON error names "stale" and the heartbeat guidance',
      'Confirm no empty success result is returned',
    ],
    check: 'stale context is rejected with an informative unavailable error',
    launch: 'shell',
    command: 'STRDL_MCP_CONTEXT_MODE=stale sh -c \'STRDL_ROOT="$STRDL_ROOT" nvim --headless --noplugin -u NONE -i NONE -l tests/integration/context_probe.lua\'',
    shell_commands: [
      'STRDL_MCP_CONTEXT_MODE=stale sh -c \'STRDL_ROOT="$STRDL_ROOT" nvim --headless --noplugin -u NONE -i NONE -l tests/integration/context_probe.lua\'',
      'node scripts/mcp-context-query.mjs strudel://session/buffer "$STRUDEL_MCP_CONTEXT_FILE"',
    ],
    nvim_commands: [], mode: null,
  },
  {
    id: 'C005-live-editing-stress', tier: 'STRESS', step: 1, complexity: 5,
    title: 'repeated reads stay fresh while the user keeps editing',
    lines: ['😀 s("bd sd")', 'stack(s("hh"))'],
    steps: [
      'Run :luafile tests/integration/context_probe.lua in the open session',
      'Move the cursor and edit a line, then run :luafile again',
      'Run the shell query twice while continuing to move the cursor',
      'Confirm editor input stays responsive, captured_at_ms advances and no stale error appears',
    ],
    check: 'throttled writes and the heartbeat keep live context fresh without freezing Neovim',
    launch: 'nvim', command: null,
    shell_commands: ['node scripts/mcp-context-query.mjs strudel://session/buffer "$STRUDEL_MCP_CONTEXT_FILE"'],
    nvim_commands: [':luafile tests/integration/context_probe.lua', ':q'],
    mode: 'write',
  },
]);

/**
 * Render a self-contained case buffer with numbered steps and repeatable commands.
 *
 * @param {ContextCase} testCase - Case to render.
 * @param {string} contextFile - Snapshot path exported for this case.
 * @returns {string} Buffer contents with instructions embedded as comments.
 */
export function render_case_buffer(testCase, contextFile) {
  const lines = [
    `// Case: ${testCase.id} [${testCase.tier}]`,
    `// Title: ${testCase.title}`,
    `// Pass when: ${testCase.check}`,
    `// Context file: ${contextFile}`,
    '',
    '// DO THESE STEPS:',
    ...testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`),
    '',
    '// REPEATABLE COMMANDS:',
    ...testCase.shell_commands.map((command) => `//   sh: ${command}`),
    ...testCase.nvim_commands.map((command) => `//   nvim: ${command}`),
    '',
    '// SOURCE:',
    ...testCase.lines.map((line) => (line.startsWith('//') ? line : `-- ${line}`)),
    '',
  ];
  return lines.join('\n');
}

/**
 * Parse CLI flags into wizard options.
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
    'Usage: node scripts/mcp-context-manual.mjs [options]',
    '',
    'Progressive, human-executed checks of the live editor context bridge.',
    'Set STRDL_MCP_CONTEXT_SERVER to a locally built strudel-mcp binary.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in any result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '  --tier <id>         restrict to one tier (T1..T4 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/MCP_CONTEXT_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Resolve the snapshot path passed to a case session.
 *
 * @param {ContextCase} testCase - Case whose path is resolved.
 * @param {string} envPath - Value of `STRUDEL_MCP_CONTEXT_FILE` from the environment.
 * @param {string} workDir - Generated per-run working directory.
 * @returns {string} Path exported to the dev session.
 */
export function context_path_for_case(testCase, envPath, workDir) {
  if (testCase.badContext || !envPath) {
    return join(workDir, 'strdl-mcp-context.json');
  }
  return envPath;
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
 * @returns {ContextCase[]} Selected cases in catalog order.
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
 * List cases grouped by tier without launching anything.
 *
 * @returns {void}
 * @private
 */
function list_cases() {
  for (const tier of TIERS) {
    process.stdout.write(`${bold(tier.id)} ${cyan(tier.title)}${dim(` — ${tier.focus}`)}\n`);
    for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
      process.stdout.write(`  ${testCase.id} ${dim(`[${testCase.complexity}]`)} ${testCase.title}\n`);
    }
  }
}

/**
 * Collect case ids with a recorded passing verdict from JSONL records.
 *
 * Accepts both the single-letter `p` verdict written by this wizard and the
 * expanded `pass` spelling used by older wizards.
 *
 * @param {Array<{status?: string, case_id?: string}>} records - Parsed result records.
 * @returns {Set<string>} Ids of cases already marked passed.
 */
export function passed_ids(records) {
  /** @type {Map<string, string>} */
  const latest = new Map();
  for (const record of records) {
    if (record.case_id && record.status && record.status !== 'note') {
      latest.set(record.case_id, record.status);
    }
  }
  /** @type {Set<string>} */
  const ids = new Set();
  for (const [caseId, status] of latest) {
    if (status === 'p' || status === 'pass') ids.add(caseId);
  }
  return ids;
}

/**
 * Launch one case by running its shell command or opening the dev session.
 *
 * @param {ContextCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @param {string} workDir - Generated per-run working directory.
 * @param {string} contextFile - Snapshot path exported for this case.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, workDir, contextFile) {
  const env = {
    ...process.env,
    STRDL_ROOT: REPO_ROOT,
    STRDL_SESSION_FILE: file,
    STRDL_MCP_CONTEXT_MODE: testCase.mode || 'status',
    STRUDEL_MCP_CONTEXT_FILE: contextFile,
    STRDL_MCP_WIZARD_DIR: workDir,
  };
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', testCase.command], {
      cwd: REPO_ROOT, stdio: 'inherit', env,
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit', env,
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Render a copyable shell command with the case's snapshot path substituted.
 *
 * @param {string} command - Catalog shell command.
 * @param {string} contextFile - Absolute snapshot path for this case.
 * @returns {string} Command with `$STRUDEL_MCP_CONTEXT_FILE` expanded safely.
 */
export function with_context_file(command, contextFile) {
  return command.replaceAll('"$STRUDEL_MCP_CONTEXT_FILE"',
    `'${contextFile.replace(/'/g, "'\\''")}'`);
}

/**
 * Print case details before and after a launch.
 *
 * @param {ContextCase} testCase - Case being described.
 * @param {string} phase - Label such as BEFORE LAUNCH or AFTER LAUNCH.
 * @param {string} file - Generated buffer path.
 * @param {string} contextFile - Snapshot path exported for this case.
 * @returns {void}
 * @private
 */
function print_details(testCase, phase, file, contextFile) {
  process.stdout.write(`\n${bold(cyan(`=== ${testCase.title} — ${testCase.id} [${testCase.tier}] ===`))}\n`);
  process.stdout.write(`${blue('Phase:')} ${phase}\n`);
  process.stdout.write(`${dim('Fixture:')} ${file}\n`);
  process.stdout.write(`${dim('Snapshot path:')} ${contextFile}\n`);
  for (const [index, step] of testCase.steps.entries()) {
    process.stdout.write(`  ${index + 1}. ${step}\n`);
  }
  process.stdout.write(`  ${testCase.steps.length + 1}. Compare what you saw with PASS WHEN below.\n`);
  process.stdout.write(`${green('PASS WHEN:')} ${testCase.check}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`${dim(`SH: ${with_context_file(command, contextFile)}`)}\n`);
  }
}

/**
 * Print a prompt and read the next line from the shared stdin iterator.
 *
 * @param {string} prompt - Text printed before waiting for input.
 * @param {AsyncIterableIterator<string>} lines - Shared stdin line iterator.
 * @returns {Promise<string>} Trimmed input line, or `'q'` on EOF.
 * @private
 */
async function ask_line(prompt, lines) {
  process.stdout.write(prompt);
  const next = await lines.next();
  return next.done ? 'q' : next.value.trim();
}

/**
 * Prompt for one verdict and append its JSONL record.
 *
 * @param {ContextCase} testCase - Active case.
 * @param {string} file - Generated buffer path.
 * @param {string} workDir - Generated per-run working directory.
 * @param {string} resultsFile - Target JSONL log.
 * @param {boolean} noLaunch - Skip launching when true.
 * @param {AsyncIterableIterator<string>} lines - Shared stdin line iterator.
 * @returns {Promise<boolean>} False when the operator quits early.
 * @private
 */
async function run_case(testCase, file, workDir, resultsFile, noLaunch, lines) {
  const contextFile = context_path_for_case(testCase, process.env.STRUDEL_MCP_CONTEXT_FILE || '', workDir);
  let quit = false;
  while (!quit) {
    print_details(testCase, 'BEFORE LAUNCH', file, contextFile);
    if (noLaunch) {
      process.stdout.write(`${yellow('Launch skipped (--no-launch). Run the steps yourself.')}\n`);
    } else {
      const problem = launch_case(testCase, file, workDir, contextFile);
      if (problem) process.stdout.write(`${red(`Launch problem: ${problem}`)}\n`);
    }
    print_details(testCase, 'AFTER LAUNCH', file, contextFile);
    const verdict = (await ask_line(verdict_prompt(), lines)).toLowerCase();
    const status = verdict[0];
    if (status === 'r') continue;
    if (status === 'q') {
      quit = true;
      continue;
    }
    let note;
    if (['f', 's', 'n'].includes(status)) {
      const label = status === 'f' ? 'Short reason for FAIL'
        : status === 's' ? 'Environment limit for SKIP' : 'Note';
      note = await ask_line(`${label}: `, lines) || undefined;
    }
    if (['p', 'f', 's', 'n'].includes(status)) {
      /** @type {ResultRecord} */
      const record = {
        case_id: testCase.id, status, title: testCase.title, tier: testCase.tier,
      };
      if (note) record.note = note;
      append_result(resultsFile, record);
      process.stdout.write(`Recorded ${bold(status.toUpperCase())} ${testCase.id}\n`);
      break;
    } else {
      process.stdout.write(`${red(`Unknown verdict: ${verdict}. Use p, f, s, n, r, or q.`)}\n`);
    }
  }
  return !quit;
}

/**
 * Run the interactive context wizard.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @returns {Promise<void>} Resolves when the walk finishes or quits.
 * @private
 */
async function main(options) {
  if (options.help) {
    process.stdout.write(`${usage()}\n`);
    return;
  }
  if (options.list) {
    list_cases();
    return;
  }
  if (!options.run) {
    process.stdout.write('Nothing to do. Pass --run to start the wizard or --list to inspect cases.\n');
    return;
  }
  mkdirSync(RESULTS_DIR, { recursive: true });
  const resultsFile = options.results || join(
    RESULTS_DIR,
    `${new Date().toISOString().replace(/[:.]/g, '-')}.jsonl`,
  );
  mkdirSync(dirname(resultsFile), { recursive: true });
  /** @type {Array<{status?: string, case_id?: string}>} */
  const records = [];
  if (options.resume) {
    for (const file of result_files()) {
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (line.trim()) records.push(JSON.parse(line));
      }
    }
  }
  const passed = passed_ids(records);
  const workDir = mkdtempSync(join(tmpdir(), 'strdl-mcp-context-wizard-'));
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  const lines = rl[Symbol.asyncIterator]();
  try {
    const cases = select_cases(options, passed);
    for (const testCase of cases) {
      const dir = join(workDir, testCase.id);
      mkdirSync(dir, { recursive: true });
      const file = join(dir, 'case.strudel');
      writeFileSync(file, render_case_buffer(testCase,
        context_path_for_case(testCase, process.env.STRUDEL_MCP_CONTEXT_FILE || '', dir)));
      const continueWalk = await run_case(testCase, file, workDir, resultsFile,
        options.noLaunch, lines);
      if (!continueWalk) break;
    }
    process.stdout.write(`\nSaved: ${resultsFile}\n`);
  } finally {
    rl.close();
    rmSync(workDir, { recursive: true, force: true });
  }
}

const invokedDirectly = process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (invokedDirectly) {
  try {
    await main(parse_args(process.argv.slice(2)));
  } catch (error) {
    process.stderr.write(`${red(error instanceof Error ? error.message : String(error))}\n`);
    process.exitCode = 1;
  }
}
