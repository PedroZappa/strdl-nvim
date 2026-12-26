#!/usr/bin/env node
/**
 * Progressive, human-executed checks of the opt-in `strudel-mcp` client.
 *
 * Walks the real-binary boundary in escalating tiers: deterministic baseline,
 * handshake-free status, documentation lookup, structural inspection, failure
 * and lifecycle handling, then bounded concurrent stress. Neovim cases open an
 * isolated dev session on a generated self-contained buffer and load the
 * committed probe with `:luafile`; the operator supplies a locally built server
 * path in `STRDL_MCP_COMMAND`. Nothing is installed, downloaded or built here.
 * Case details print before and after each launch, and each verdict is appended
 * to a local JSONL log. Opt-in only: never called by tests/run.sh, make check,
 * make verify or CI.
 *
 * @module scripts/mcp-manual
 * @see docs/MCP_MANUAL.md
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/mcp-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/mcp-manual/1';

/** Placeholder path for cases that must never spawn a real server. */
export const PLACEHOLDER_COMMAND = '/nonexistent/strudel-mcp';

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
 * @typedef {object} McpTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: deterministic baseline first, concurrency last. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic specs and inert setup' },
  { id: 'T2', title: 'lookup', focus: 'real Atlas hits and bounded filters' },
  { id: 'T3', title: 'inspect', focus: 'structural parse with no evaluation' },
  { id: 'T4', title: 'failure and lifecycle', focus: 'invalid input, bad command, stop' },
  { id: 'T5', title: 'guide docs', focus: 'full guide prose via resources/read' },
  { id: 'STRESS', title: 'concurrency', focus: 'queued lookups and editor responsiveness' },
]);

/**
 * Fields shared by every MCP client case.
 *
 * @typedef {object} McpCaseBase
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
 * @property {string|null} mode - Probe mode, or null for shell cases.
 * @property {boolean} [badCommand] - Use a nonexistent binary path on purpose.
 */

/**
 * A case launched by a repeatable shell command.
 *
 * @typedef {McpCaseBase & {launch: 'shell', command: string}} McpShellCase
 */

/**
 * A case launched by opening the generated buffer in Neovim.
 *
 * @typedef {McpCaseBase & {launch: 'nvim', command: null}} McpNvimCase
 */

/**
 * One MCP client case, discriminated by `launch`.
 *
 * @typedef {McpShellCase|McpNvimCase} McpCase
 */

/**
 * Read-only list of MCP client cases, as produced by Object.freeze on CASES.
 *
 * @typedef {ReadonlyArray<McpCase>} McpCaseList
 */

/** Frozen case catalog. Complexity increases strictly across the whole walk. */
/** @type {McpCaseList} */
export const CASES = Object.freeze([
  {
    id: 'M001-deterministic-baseline', tier: 'T1', step: 1, complexity: 1,
    title: 'the fake-transport spec passes without a real server',
    lines: ['note("c3")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm all unit cases pass and no real strudel-mcp process appears',
      'Confirm the command never installs or downloads anything',
    ],
    check: 'deterministic MCP client specs are green with no external binary',
    launch: 'shell', command: 'NO_COLOR=1 tests/run.sh tests/unit/mcp_spec.lua',
    shell_commands: ['NO_COLOR=1 tests/run.sh tests/unit/mcp_spec.lua'],
    nvim_commands: [], mode: null,
  },
  {
    id: 'M002-inert-setup', tier: 'T1', step: 2, complexity: 2,
    title: 'the client starts disabled and spawns nothing',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=status enabled=true ready=false pending=0; the command',
      'may be a placeholder because this case never spawns a server',
      'Confirm :checkhealth strdl still succeeds; no MCP-specific health line is expected',
    ],
    check: 'the configured client records settings but starts no process before a tool call',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':checkhealth strdl',
      ':q',
    ],
    mode: 'status',
  },
  {
    id: 'M003-real-lookup', tier: 'T2', step: 1, complexity: 3,
    title: 'a real Atlas lookup returns structured hits',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=lookup ok=true with returned>0 and source=strudel-atlas',
      'Confirm the summary names a real hit and the buffer text is unchanged',
    ],
    check: 'strudel_lookup returns real, bounded structured results through the client',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'lookup',
  },
  {
    id: 'M004-filtered-lookup', tier: 'T2', step: 2, complexity: 4,
    title: 'lookup filters and limits reach the real server',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=lookup_filtered ok=true with returned<=2',
      'Confirm the first hit belongs to the requested package filter',
    ],
    check: 'limit and package are forwarded without mutating editor state',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'lookup_filtered',
  },
  {
    id: 'M005-real-inspect', tier: 'T3', step: 1, complexity: 5,
    title: 'a real parse outcome arrives without evaluating code',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=inspect ok=true root=source_file',
      'Confirm buffer_lines is unchanged and no audio or visual state starts',
    ],
    check: 'strudel_inspect returns a structural tree and leaves the buffer untouched',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'inspect',
  },
  {
    id: 'M006-invalid-source', tier: 'T3', step: 2, complexity: 6,
    title: 'malformed source reports parse diagnostics without a crash',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=inspect_invalid ok=true with diagnostics>0',
      'The probe uses an unclosed call; an unknown function name is syntactically valid',
      'Confirm the editor stays responsive and no notice contains raw protocol JSON',
    ],
    check: 'a real syntax error becomes structured diagnostics, not an exception',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'inspect_invalid',
  },
  {
    id: 'M007-invalid-input', tier: 'T4', step: 1, complexity: 7,
    title: 'invalid input is rejected before a process spawns',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=invalid_input code=mcp_invalid_params starting=false pending=0',
      'Confirm no server process was started for this case',
    ],
    check: 'client-side validation prevents useless traffic and process creation',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'invalid_input',
  },
  {
    id: 'M008-bad-command', tier: 'T4', step: 2, complexity: 8,
    title: 'a missing binary yields a non-modal, explicit error',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=bad_command code=mcp_unavailable ready=false',
      'Confirm the editor is still usable and no modal prompt or stack trace appears',
    ],
    check: 'spawn failure is explicit and never breaks editing or LSP state',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'bad_command', badCommand: true,
  },
  {
    id: 'M009-stop-cleanup', tier: 'T4', step: 3, complexity: 9,
    title: 'stop fails in-flight work and clears readiness',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=stop callback=mcp_stopped stopped=true ready=false',
      'Confirm no child process remains after the Neovim session closes',
    ],
    check: 'stop() resolves pending callbacks and leaves no background server',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'stop',
  },
  {
    id: 'M011-mcp-doc', tier: 'T5', step: 1, complexity: 10,
    title: 'full guide prose and attribution render through resources/read',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=doc ok=true with id=concept.learn.accumulation.echo',
      'Run :StrdlMcpDoc concept.learn.accumulation.echo and confirm a read-only',
      'number-free float shows prose, Sources: and Attribution: lines',
      'Confirm K hover and the buffer text are unchanged, then press q to close the float',
    ],
    check: 'full Atlas guide prose is readable in Neovim without duplicating docs or mutating buffers',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':StrdlMcpDoc concept.learn.accumulation.echo',
      ':q',
    ],
    mode: 'doc',
  },
  {
    id: 'M010-concurrent-stress', tier: 'STRESS', step: 1, complexity: 11,
    title: 'three queued lookups complete without blocking the editor',
    lines: ['note("c3")'],
    steps: [
      'Run :luafile tests/integration/mcp_probe.lua from the command block',
      'Read MCP_WALK mode=stress completed=3 failed=0 pending=0',
      'Move the cursor and edit a line while the calls are in flight',
      'Record skip if the local server is too slow for three calls; fail if Neovim freezes',
    ],
    check: 'bounded concurrency completes with responsive editing or an explicit skip',
    launch: 'nvim', command: null,
    shell_commands: [], nvim_commands: [
      ':luafile tests/integration/mcp_probe.lua',
      ':q',
    ],
    mode: 'stress',
  },
]);

/**
 * Make the probe command independent of Neovim's current working directory.
 *
 * The generated case buffer is opened from a dev session that normally starts
 * at the repository root, but an operator can change directory before loading
 * the probe. An absolute path removes that environment dependency.
 *
 * @param {string} command - Command text printed by the wizard.
 * @returns {string} Command with the probe path made absolute.
 * @private
 */
function probe_command(command) {
  return command.replace(
    'tests/integration/mcp_probe.lua',
    join(REPO_ROOT, 'tests/integration/mcp_probe.lua'),
  );
}

/**
 * Render one case into a self-contained `.strudel` buffer.
 *
 * Includes the Strudel lines, @strdl metadata, case id/title, tier, numbered
 * steps, expected check, the repeatable commands and a focused rerun command.
 * Pure: returns text without writing files.
 *
 * @param {McpCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 * @see McpCase
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {McpTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  const commands = [
    '// Commands (run in order):',
    ...(testCase.shell_commands || []).map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...(testCase.nvim_commands || []).map((command) => `//   nvim:  ${probe_command(command)}`),
  ];
  return [
    ...commands,
    '',
    '// MCP CLIENT PROBE: the configured binary is used only on a tool call',
    ...testCase.lines,
    '',
    `// @strdl title: MCP client ${testCase.id}`,
    '// @strdl tags: test, mcp, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    `// Probe mode: ${testCase.mode || 'shell-only'}`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/MCP_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/mcp-manual.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {McpCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {McpTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands || []) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands || []) {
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
    'Usage: node scripts/mcp-manual.mjs [options]',
    '',
    'Progressive, human-executed checks of the opt-in strdl-mcp client. T1 is',
    'the deterministic baseline, T2 looks up docs, T3 inspects source, T4 covers',
    'failures and cleanup, and STRESS queues concurrent calls. Set',
    'STRDL_MCP_COMMAND to a locally built strudel-mcp binary before --run.',
    'Opt-in only: never part of tests/run.sh, make check, make verify, or CI.',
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
    'See docs/MCP_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Resolve the server path passed to a Neovim case.
 *
 * The inert status case never spawns, so it can run with a placeholder when the
 * operator has no local binary. M008 always uses the placeholder to exercise
 * spawn failure. Every other case needs the real configured path; an empty
 * value makes the probe report `no_command`, which is an environment skip.
 *
 * @param {McpCase} testCase - Case whose command is resolved.
 * @param {string} envCommand - Value of `STRDL_MCP_COMMAND` from the environment.
 * @returns {string} Command path exported to the dev session.
 */
export function command_for_case(testCase, envCommand) {
  if (testCase.badCommand) {
    return PLACEHOLDER_COMMAND;
  }
  if (testCase.mode === 'status') {
    return envCommand || PLACEHOLDER_COMMAND;
  }
  return envCommand || '';
}

/**
 * Launch a case by running its shell command or opening the dev session.
 *
 * Neovim cases receive the generated buffer, the selected probe mode and the
 * resolved server path (a placeholder for the inert and bad-command cases).
 *
 * @param {McpCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @param {string} workDir - Local temp directory for shell-case output.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, workDir) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', testCase.command], {
      cwd: REPO_ROOT, stdio: 'inherit',
      env: { ...process.env, STRDL_MCP_WIZARD_DIR: workDir },
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const mcpCommand = command_for_case(testCase, process.env.STRDL_MCP_COMMAND || '');
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: {
      ...process.env,
      STRDL_SESSION_FILE: file,
      STRDL_ROOT: REPO_ROOT,
      STRDL_MCP_COMMAND: mcpCommand,
      STRDL_MCP_MODE: testCase.mode || 'status',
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
 * @returns {McpCase[]} Selected cases in catalog order.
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
 * Run the interactive MCP client walk.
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-mcp-manual-'));

  process.stdout.write(`${blue('MCP client walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from the deterministic baseline to concurrent calls. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing local binary or a slow server.\n');
  process.stdout.write(`Server command: ${process.env.STRDL_MCP_COMMAND || '(unset)'}\n`);
  if (!process.env.STRDL_MCP_COMMAND) {
    process.stdout.write('M002 uses a placeholder because it never spawns; other\n');
    process.stdout.write('Neovim cases print no_command and should be recorded as skip.\n');
  } else {
    const executable = spawnSync('test', ['-x', process.env.STRDL_MCP_COMMAND]);
    if (executable.status !== 0) {
      process.stdout.write(`WARN: not executable: ${process.env.STRDL_MCP_COMMAND}\n`);
      process.stdout.write('Real lookup and inspect cases will report mcp_unavailable; record skip.\n');
    }
  }
  process.stdout.write('Case details print before and after each launch. Procedure: docs/MCP_MANUAL.md\n\n');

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
