#!/usr/bin/env node
/**
 * Progressive, human-executed checks of the opt-in muted runtime bridge.
 *
 * Walks the real Neovim grant -> dedicated muted Chromium listener ->
 * strudel-mcp boundary in escalating tiers: deterministic specs, default-off
 * status, muted evaluation, explicit failure reporting and revocation under
 * editing. The operator supplies a locally built `strudel-mcp` binary in
 * `STRDL_MCP_CONTEXT_SERVER`. Opt-in only; never called by tests/run.sh,
 * make check, make verify or CI.
 *
 * @module scripts.mcp-runtime-manual
 * @see docs/MCP_RUNTIME_MANUAL.md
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
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/mcp-runtime-manual/results');
/** Protocol version stamped into every appended result record. */
export const CHECKLIST_VERSION = 'strdl/mcp-runtime-manual/1';
/** Portable shell expression for the grant file written by `strdl.mcp_runtime`. */
export const GRANT_FILE_EXPR = '"$(nvim --headless -u NONE -i NONE '
  + '-c \'lua io.write(vim.fn.stdpath("run") .. "\\n")\' -c \'qa!\' 2>/dev/null)'
  + '/strdl-mcp-runtime/grant.json"';

/**
 * Build a copyable `strudel_pattern_events` shell query with an explicit grant.
 *
 * @param {string} source - Bounded Strudel source to evaluate.
 * @returns {string} Shell command passing the endpoint and grant file explicitly.
 * @private
 */
function grant_query_command(source) {
  return `node scripts/mcp-runtime-query.mjs '${source}' 127.0.0.1:43995 ${GRANT_FILE_EXPR}`;
}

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

/** Fields shared by every runtime-walk case. */
/**
 * @typedef {object} RuntimeCase
 * @property {string} id - Stable identifier used by --only and result logs.
 * @property {string} tier - Owning tier id.
 * @property {number} step - Position inside the tier.
 * @property {number} complexity - Strictly increasing escalation annotation.
 * @property {string} title - Short human-readable case title.
 * @property {string[]} lines - Strudel source lines for the generated buffer.
 * @property {string[]} steps - Numbered manual verification instructions.
 * @property {string} check - Expected-result summary printed by the wizard.
 * @property {string|null} mode - Probe mode, or null for shell cases.
 * @property {boolean} [needsGrant] - Start a real muted runtime grant for the case.
 * @property {string[]} shell_commands - Copyable shell commands.
 * @property {string[]} nvim_commands - Copyable Neovim commands.
 */

/** Ordered escalation tiers: deterministic baseline first, revocation last. */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic grant and listener specs' },
  { id: 'T2', title: 'default-off config', focus: 'inert setup and no grant' },
  { id: 'T3', title: 'muted evaluation', focus: 'strudel_pattern_events real events' },
  { id: 'T4', title: 'explicit failure', focus: 'network prefilter and playback refusal' },
  { id: 'STRESS', title: 'revocation', focus: 'grant teardown while editing' },
]);

/** Frozen case catalog; complexity increases strictly across the whole walk. */
/** @type {ReadonlyArray<RuntimeCase>} */
export const CASES = Object.freeze([
  {
    id: 'R001-deterministic-specs', tier: 'T1', step: 1, complexity: 1,
    title: 'grant and listener specs pass without Chromium or MCP binary',
    lines: ['s("bd sd")'],
    steps: [
      'Run both shell commands from the command block in a separate terminal',
      'Confirm grant lifecycle, listener caps, prefilter and revoke specs pass',
      'Confirm no real browser, MCP binary or network access appears',
    ],
    check: 'deterministic muted runtime specs are green with no external binary',
    mode: null,
    shell_commands: [
      'NO_COLOR=1 tests/run.sh tests/unit/mcp_runtime_spec.lua',
      'STRDL_HELPER_TESTS=mcp-runtime,mcp-runtime-manual NO_COLOR=1 node tests/helper/run.mjs',
    ],
    nvim_commands: [],
  },
  {
    id: 'R002-inert-default', tier: 'T2', step: 1, complexity: 2,
    title: 'runtime evaluation stays off until explicitly granted',
    lines: ['// editor.mcp.runtime_eval.enable defaults to false'],
    steps: [
      'Run :luafile tests/integration/mcp_runtime_probe.lua',
      'Read RT_WALK mode=status enabled=false granted=false',
      'Run the shell query; expect backend_unavailable without a grant',
    ],
    check: 'default-off config issues no grant and evaluates no source',
    mode: 'status',
    shell_commands: ['node scripts/mcp-runtime-query.mjs \'s("bd sd")\''],
    nvim_commands: [':luafile tests/integration/mcp_runtime_probe.lua', ':q'],
  },
  {
    id: 'R003-muted-evaluation', tier: 'T3', step: 1, complexity: 3,
    title: 'grant issues a private token and muted evaluation returns events',
    lines: ['s("bd sd")'],
    steps: [
      'Note the literal loopback Endpoint printed by the wizard (default 127.0.0.1:43995); shell queries use it by default or via STRUDEL_MCP_RUNTIME_ENDPOINT',
      'Neovim writes the grant to stdpath("run")/strdl-mcp-runtime/grant.json (/run/user/1000/... on Neovim 0.13, $XDG_RUNTIME_DIR/nvim/... on 0.11/0.12); the query resolves it from stdpath("run") or you can pass it as the third argument',
      'Run :luafile tests/integration/mcp_runtime_probe.lua with STRDL_MCP_RUNTIME_MODE=grant',
      'Confirm RT_WALK mode=grant ok=true and no token is printed',
      'Run the shell query within the 60-second grant TTL; confirm evaluated=true, audible=false and two events',
    ],
    check: 'granted muted evaluation returns bounded real events with no audio',
    mode: 'grant', needsGrant: true,
    shell_commands: [
      'node scripts/mcp-runtime-query.mjs \'s("bd sd")\'',
      grant_query_command('s("bd sd")'),
    ],
    nvim_commands: [':luafile tests/integration/mcp_runtime_probe.lua', ':q'],
  },
  {
    id: 'R004-explicit-failures', tier: 'T4', step: 1, complexity: 4,
    title: 'network maps and playback entrypoints are rejected loudly',
    lines: ['// Prefilter and playback refusals never return empty success'],
    steps: [
      'Keep the grant active from R003 (60-second TTL) and run both shell queries',
      'If T3 passed but T4 reports cannot inspect runtime grant: No such file or directory, the server used its stale $XDG_RUNTIME_DIR/nvim path on Neovim 0.13; re-grant and use the explicit grant-file commands below',
      'Confirm network_samples_blocked for samples("https://...")',
      'Confirm sandbox_failure for s("bd").play()',
    ],
    check: 'blocked sources produce explicit structured errors, never empty success',
    mode: 'grant', needsGrant: true,
    shell_commands: [
      grant_query_command('samples("https://x/strudel.json")'),
      grant_query_command('s("bd").play()'),
    ],
    nvim_commands: [],
  },
  {
    id: 'R005-revoke-stress', tier: 'STRESS', step: 1, complexity: 5,
    title: 'revocation stops the helper while editing stays responsive',
    lines: ['s("bd sd")', 'stack(s("hh"))'],
    steps: [
      'With a grant active, edit the buffer and move the cursor',
      'Run :luafile tests/integration/mcp_runtime_probe.lua with STRDL_MCP_RUNTIME_MODE=revoke',
      'Confirm RT_WALK mode=revoke ok=true and the shell query reports backend_unavailable',
      'Confirm Neovim remains responsive and no muted Chromium process survives',
    ],
    check: 'revocation is acknowledged, the helper exits and editing stays responsive',
    mode: 'revoke',
    shell_commands: ['node scripts/mcp-runtime-query.mjs \'s("bd sd")\''],
    nvim_commands: [':luafile tests/integration/mcp_runtime_probe.lua', ':q'],
  },
]);

/**
 * Render a self-contained case buffer with numbered steps and commands.
 *
 * @param {RuntimeCase} testCase - Case to render.
 * @returns {string} Buffer contents with instructions embedded as comments.
 */
export function render_case_buffer(testCase) {
  return [
    `// Case: ${testCase.id} [${testCase.tier}]`,
    `// Title: ${testCase.title}`,
    `// Pass when: ${testCase.check}`,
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
  ].join('\n');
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
    'Usage: node scripts/mcp-runtime-manual.mjs [options]',
    '',
    'Progressive, human-executed checks of the opt-in muted runtime bridge.',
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
    'See docs/MCP_RUNTIME_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Select cases by --only, --tier and --resume.
 *
 * @param {WizardOptions} options - Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already passed.
 * @returns {RuntimeCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.tier) cases = cases.filter((item) => item.tier === options.tier);
  if (options.only) {
    const needles = options.only.split(',')
      .map((value) => value.trim().toLowerCase())
      .filter((value) => value.length > 0);
    cases = cases.filter((item) => needles.some(
      (needle) => item.id.toLowerCase().includes(needle),
    ));
  }
  if (options.resume) cases = cases.filter((item) => !passed.has(item.id));
  if (cases.length === 0) {
    throw new Error(`no case matches the requested filters (tier=${options.tier}, only=${options.only})`);
  }
  return [...cases];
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
 * Collect case ids with a recorded passing verdict from JSONL records.
 *
 * Accepts both the single-letter `p` verdict written by this wizard and the
 * expanded `pass` spelling used by older wizards.
 *
 * @param {Array<{status?: string, case_id?: string}>} records - Parsed JSONL result records.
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
 * @param {RuntimeCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim cases.
 * @param {string} workDir - Generated per-run working directory.
 * @param {string} endpoint - Literal loopback endpoint exported to the session.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, workDir, endpoint) {
  const env = {
    ...process.env,
    STRDL_ROOT: REPO_ROOT,
    STRDL_SESSION_FILE: file,
    STRDL_MCP_RUNTIME_MODE: testCase.mode || 'status',
    STRUDEL_MCP_RUNTIME_ENDPOINT: endpoint,
    STRDL_MCP_WIZARD_DIR: workDir,
  };
  if (!testCase.mode) {
    for (const command of testCase.shell_commands) {
      const result = spawnSync('sh', ['-c', command], {
        cwd: REPO_ROOT, stdio: 'inherit', env,
      });
      if (result.error) return `command failed: ${result.error.message}`;
      if (result.status !== 0) return `command exited with status ${result.status}`;
    }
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
 * Render a shell env prefix for the locally built MCP server binary.
 *
 * @param {string|undefined} server - Configured `STRDL_MCP_CONTEXT_SERVER`.
 * @returns {string} Copyable `VAR='...' ` prefix, or empty when unset.
 */
export function server_env_prefix(server) {
  if (!server) return '';
  return `STRDL_MCP_CONTEXT_SERVER='${server.replace(/'/g, "'\\''")}' `;
}

/**
 * Print case details before and after a launch.
 *
 * @param {RuntimeCase} testCase - Active case.
 * @param {string} phase - Label such as BEFORE LAUNCH.
 * @param {string} file - Generated buffer path.
 * @param {string} endpoint - Literal loopback endpoint.
 * @returns {void}
 * @private
 */
function print_details(testCase, phase, file, endpoint) {
  process.stdout.write(`\n${bold(cyan(`=== ${testCase.title} — ${testCase.id} [${testCase.tier}] ===`))}\n`);
  process.stdout.write(`${blue('Phase:')} ${phase}\n`);
  process.stdout.write(`${dim('Fixture:')} ${file}\n`);
  process.stdout.write(`${dim('Endpoint:')} ${endpoint}\n`);
  for (const [index, step] of testCase.steps.entries()) {
    process.stdout.write(`  ${index + 1}. ${step}\n`);
  }
  process.stdout.write(`  ${testCase.steps.length + 1}. Compare what you saw with PASS WHEN below.\n`);
  process.stdout.write(`${green('PASS WHEN:')} ${testCase.check}\n`);
  const serverPrefix = server_env_prefix(process.env.STRDL_MCP_CONTEXT_SERVER);
  for (const command of testCase.shell_commands) {
    const full = command.includes('mcp-runtime-query.mjs')
      ? `${serverPrefix}${command}` : command;
    process.stdout.write(`${dim(`SH: ${full}`)}\n`);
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
 * @param {RuntimeCase} testCase - Active case.
 * @param {string} file - Generated buffer path.
 * @param {string} workDir - Generated per-run working directory.
 * @param {string} resultsFile - Target JSONL log.
 * @param {string} endpoint - Literal loopback endpoint.
 * @param {boolean} noLaunch - Skip launching when true.
 * @param {AsyncIterableIterator<string>} lines - Shared stdin line iterator.
 * @returns {Promise<boolean>} False when the operator quits early.
 * @private
 */
async function run_case(testCase, file, workDir, resultsFile, endpoint, noLaunch, lines) {
  let quit = false;
  while (!quit) {
    print_details(testCase, 'BEFORE LAUNCH', file, endpoint);
    if (noLaunch) {
      process.stdout.write(`${yellow('Launch skipped (--no-launch). Run the steps yourself.')}\n`);
    } else {
      const problem = launch_case(testCase, file, workDir, endpoint);
      if (problem) process.stdout.write(`${red(`Launch problem: ${problem}`)}\n`);
    }
    print_details(testCase, 'AFTER LAUNCH', file, endpoint);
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
 * Run the interactive muted runtime walk.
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
    for (const tier of TIERS) {
      process.stdout.write(`${bold(tier.id)} ${cyan(tier.title)}${dim(` — ${tier.focus}`)}\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id} ${dim(`[${testCase.complexity}]`)} ${testCase.title}\n`);
      }
    }
    return;
  }
  if (!options.run) {
    process.stdout.write('Nothing to do. Pass --run to start the wizard or --list to inspect cases.\n');
    return;
  }
  mkdirSync(RESULTS_DIR, { recursive: true });
  const resultsFile = options.results || join(
    RESULTS_DIR, `${new Date().toISOString().replace(/[:.]/g, '-')}.jsonl`,
  );
  mkdirSync(dirname(resultsFile), { recursive: true });
  /** @type {Array<{ status?: string, case_id?: string }>} */
  const records = [];
  if (options.resume) {
    for (const file of result_files()) {
      for (const line of readFileSync(file, 'utf8').split('\n')) {
        if (line.trim()) records.push(JSON.parse(line));
      }
    }
  }
  const passed = passed_ids(records);
  const workDir = mkdtempSync(join(tmpdir(), 'strdl-mcp-runtime-wizard-'));
  const endpoint = process.env.STRUDEL_MCP_RUNTIME_ENDPOINT || '127.0.0.1:43995';
  const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
  const lines = rl[Symbol.asyncIterator]();
  try {
    const cases = select_cases(options, passed);
    for (const testCase of cases) {
      const dir = join(workDir, testCase.id);
      mkdirSync(dir, { recursive: true });
      const file = join(dir, 'case.strudel');
      writeFileSync(file, render_case_buffer(testCase));
      const continueWalk = await run_case(testCase, file, workDir, resultsFile, endpoint,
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
