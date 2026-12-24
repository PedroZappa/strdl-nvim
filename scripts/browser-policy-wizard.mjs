#!/usr/bin/env node
/**
 * Opt-in interactive human wizard for the hidden Chromium launch policy.
 *
 * Escalates from deterministic baseline and safe launch through rejected CDP
 * flags, external URLs, inert cdp_port and loopback/CHROMIUM_PATH checks to a
 * repeated start/stop stress case. Verdicts are recorded in a local JSONL log.
 * Strictly opt-in: never called by tests/run.sh, make check, make verify or CI.
 *
 * Usage: node scripts/browser-policy-wizard.mjs --run
 *
 * @module scripts.browser-policy-wizard
 */

import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync, appendFileSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createInterface } from 'node:readline/promises';
import { bold, cyan, dim, magenta, verdict_keys, verdict_prompt } from './wizard-colors.mjs';

/** Absolute repository root used as the working directory for launches. */
export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
/** Directory holding local operator verdict logs. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/browser-policy-wizard/results');
/** Version stamped on every JSONL verdict record. */
export const CHECKLIST_VERSION = 'strdl/browser-policy-wizard/1';

/** @typedef {object} PolicyTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: baseline first, stress last. */
/** @type {ReadonlyArray<PolicyTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic gate and safe real launch' },
  { id: 'T2', title: 'policy rejection', focus: 'CDP flags, external URL and inert cdp_port' },
  { id: 'T3', title: 'operator overrides', focus: 'loopback URL, CHROMIUM_PATH and safe args' },
  { id: 'STRESS', title: 'stress', focus: 'repeated start/stop with no leaked ports or processes' },
]);

/** @typedef {object} PolicyCase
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
 * @property {'shell'|'nvim'} launch - How the case is launched.
 * @property {string|null} command - Repeatable shell command, if any.
 */

/** Frozen case catalog with strictly increasing complexity. */
/** @type {ReadonlyArray<PolicyCase>} */
export const CASES = Object.freeze([
  {
    id: 'BP001-baseline-gate', tier: 'T1', step: 1, complexity: 1,
    title: 'deterministic gate and real full-window checks pass',
    lines: ['note("c4 e4").pianoroll()'],
    steps: [
      'Confirm the shell commands pass before human cases begin',
      'Confirm no browser window, install or network fetch is triggered by the wizard',
    ],
    check: 'deterministic gate and real checks pass',
    launch: 'shell',
    command: 'NO_COLOR=1 make verify && make real-full-window',
    shell_commands: ['NO_COLOR=1 make verify && make real-full-window'],
    nvim_commands: [],
  },
  {
    id: 'BP002-safe-launch', tier: 'T1', step: 2, complexity: 2,
    title: 'default hidden launch opens no window and no CDP port',
    lines: ['note("c4 e4").pianoroll()'],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Confirm no visible browser window appears',
      'Check that no Chromium process listens on a debugging TCP port (e.g. ss -ltnp)',
    ],
    check: 'hidden Chromium starts cleanly with no visible window and no CDP listener',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':checkhealth strdl', ':StrdlQuit', ':q'],
  },
  {
    id: 'BP003-reject-cdp-flag', tier: 'T2', step: 1, complexity: 3,
    title: '--remote-debugging-port is rejected before launch',
    lines: ['note("c4 e4")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm setup fails with "runtime.engine.launch_args contains a CDP ... flag (R-126)"',
      'Confirm no Chromium process or debugging port appears',
    ],
    check: 'CDP flag fails loudly at config validation with no browser launch',
    launch: 'shell',
    command: 'nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={launch_args={"--remote-debugging-port=9222"}}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\'',
    shell_commands: ['nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={launch_args={"--remote-debugging-port=9222"}}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\''],
    nvim_commands: [],
  },
  {
    id: 'BP004-reject-external-url', tier: 'T2', step: 2, complexity: 4,
    title: 'non-loopback url is rejected at setup',
    lines: ['note("c4 e4")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm setup fails with the R-126 loopback URL error',
      'Confirm no navigation to the external URL is attempted',
    ],
    check: 'external URL fails loudly before any browser navigation',
    launch: 'shell',
    command: 'nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={url="https://example.com/strudel"}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\'',
    shell_commands: ['nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={url="https://example.com/strudel"}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\''],
    nvim_commands: [],
  },
  {
    id: 'BP005-reject-inert-cdp-port', tier: 'T2', step: 3, complexity: 5,
    title: 'nonzero cdp_port is rejected as inert',
    lines: ['note("c4 e4")'],
    steps: [
      'Run the shell command from the command block in a separate terminal',
      'Confirm setup fails with the inert cdp_port error naming ADR-0008 and R-126',
      'Confirm no TCP debugging port is opened',
    ],
    check: 'inert cdp_port cannot imply CDP control',
    launch: 'shell',
    command: 'nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={cdp_port=9222}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\'',
    shell_commands: ['nvim --headless --noplugin -u NONE -c \'lua vim.opt.rtp:prepend("."); local ok=require("strdl").setup({config_version=1,runtime={engine={cdp_port=9222}}}); assert(not ok); print("POLICY_OK", table.concat(require("strdl.config").errors(), "; "))\' -c \'qa!\''],
    nvim_commands: [],
  },
  {
    id: 'BP006-loopback-and-chromium-path', tier: 'T3', step: 1, complexity: 6,
    title: 'CHROMIUM_PATH and safe launch args still launch cleanly',
    lines: ['note("c4 e4").pianoroll()'],
    steps: [
      'In the generated dev session, run :StrdlGo and wait for "runtime ready"',
      'Confirm :checkhealth strdl reports the configured Chromium version and no WARN',
      'Confirm a real pianoroll frame is captured and no CDP port is opened',
    ],
    check: 'operator executable override and benign flags work under the policy',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':checkhealth strdl', ':StrdlQuit', ':q'],
  },
  {
    id: 'BP007-start-stop-stress', tier: 'STRESS', step: 1, complexity: 7,
    title: 'repeated start/stop cycles leave no leaked Chromium or CDP port',
    lines: ['note("c4 e4").pianoroll()'],
    steps: [
      'In the generated dev session, run :StrdlGo and :StrdlStop five times in a row',
      'Confirm each cycle reaches "runtime ready" without errors in :StrdlLogs',
      'After :StrdlQuit, confirm no stray Chromium process or debugging port remains',
    ],
    check: 'policy enforcement stays deterministic under repeated lifecycle transitions',
    launch: 'nvim', command: null,
    shell_commands: [],
    nvim_commands: [':StrdlGo', ':StrdlStop', ':StrdlGo', ':StrdlStop', ':StrdlQuit', ':q'],
  },
]);

/**
 * Render one case's self-contained fixture buffer.
 *
 * @param {PolicyCase} testCase - Case to render.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase) {
  const tier = /** @type {PolicyTier} */ (TIERS.find((item) => item.id === testCase.tier));
  return [
    '// Commands (run in order):',
    ...testCase.shell_commands.map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...testCase.nvim_commands.map((command) => `//   nvim:  ${command}`),
    '',
    '// BROWSER POLICY WIZARD: no install or download happens here',
    ...testCase.lines,
    '',
    `// @strdl title: Browser policy walk ${testCase.id}`,
    '// @strdl tags: test, policy, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`),
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/BROWSER_POLICY_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/browser-policy-wizard.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Build the CLI help text.
 *
 * @returns {string} Multiline usage text.
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/browser-policy-wizard.mjs [options]',
    '',
    'Progressive human checks of hidden Chromium launch policy (ADR-0071).',
    'T1 baseline, T2 policy rejection, T3 operator overrides, STRESS lifecycle.',
    'Opt-in only: never part of tests/run.sh, make check, make verify or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without launching a case',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict by case id (substring); comma-separate ids',
    '  --tier <id>         restrict to one tier (T1..T3 or STRESS)',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/BROWSER_POLICY_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Parse CLI flags into wizard options.
 *
 * @param {string[]} argv - Arguments after the script name.
 * @returns {{help: boolean, list: boolean, run: boolean, noLaunch: boolean,
 *   resume: boolean, only: string|null, tier: string|null, results: string|null}}
 *   Parsed options.
 * @throws {Error} On an unknown flag or a missing value.
 * @private
 */
function parse_args(argv) {
  /** @type {{help: boolean, list: boolean, run: boolean, noLaunch: boolean,
   *   resume: boolean, only: string|null, tier: string|null,
   *   results: string|null}} */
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
 * Print one case's details before and after its launch.
 *
 * @param {PolicyCase} testCase - Active case.
 * @param {number} index - Zero-based case index.
 * @param {number} total - Total selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {PolicyTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${cyan(`Tier ${testCase.tier} — ${tier.title}`)}: ${bold(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands) {
    process.stdout.write(`  nvim:  ${command}\n`);
  }
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${magenta('CHECK:')} ${testCase.check}\n`);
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
    .map((name) => join(RESULTS_DIR, name))
    .sort();
}

/**
 * Append one verdict record to a JSONL result log.
 *
 * @param {string} file - Absolute path of the result log.
 * @param {{case_id: string, title?: string, tier?: string,
 *   status: 'pass'|'fail'|'skip'|'note', note?: string}} record - Verdict.
 * @returns {void}
 */
export function append_result(file, record) {
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Select cases by --only, --tier and --resume.
 *
 * @param {{tier?: string|null, only?: string|null, resume?: boolean}} options
 *   Parsed CLI options.
 * @param {Set<string>} [passed=new Set()] - Case ids already passed.
 * @returns {PolicyCase[]} Selected cases in catalog order.
 * @throws {Error} When no case matches a filter.
 */
export function select_cases(options, passed = new Set()) {
  let cases = [...CASES];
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
    throw new Error('no case matches the requested filters');
  }
  return cases;
}

/**
 * Launch a case's shell command or generated dev session.
 *
 * @param {PolicyCase} testCase - Case to launch.
 * @param {string} file - Generated fixture path.
 * @returns {string|null} Problem description, or null on success.
 * @private
 */
function launch_case(testCase, file) {
  if (testCase.launch === 'shell') {
    const result = spawnSync('sh', ['-c', /** @type {string} */ (testCase.command)], {
      cwd: REPO_ROOT, stdio: 'inherit',
    });
    if (result.error) return `command failed: ${result.error.message}`;
    if (result.status !== 0) return `command exited with status ${result.status}`;
    return null;
  }
  const result = spawnSync('sh', ['scripts/dev-session.sh'], {
    cwd: REPO_ROOT, stdio: 'inherit',
    env: { ...process.env, STRDL_SESSION_FILE: file, STRDL_ROOT: REPO_ROOT },
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * Print the final verdict summary.
 *
 * @param {Record<string, number>} totals - Verdict counts.
 * @param {string[]} failures - Failed case ids.
 * @param {string} resultsFile - Absolute path of the result log.
 * @returns {void}
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${totals.pass} pass, ${totals.fail} fail, ${totals.skip} skip, ${totals.note} note\n`);
  if (failures.length > 0) process.stdout.write(`${magenta('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive policy walk.
 *
 * @param {{help: boolean, list: boolean, run: boolean, noLaunch: boolean,
 *   resume: boolean, only: string|null, tier: string|null,
 *   results: string|null}} options - Parsed CLI options.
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
  const prompt = createInterface({ input: process.stdin, output: process.stdout });
  /** @type {Record<string, string>} */
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  /** @type {Record<string, number>} */
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-browser-policy-wizard-'));

  process.stdout.write(`${cyan('Browser policy walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from deterministic specs to repeated lifecycle. Do not skip ahead.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/BROWSER_POLICY_MANUAL.md\n\n');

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
        if (problem) process.stdout.write(`  ${magenta('WARN:')}  ${problem}; record skip if it is an environment limitation\n`);
        print_case(testCase, index, cases.length);
      };
      print_case(testCase, index, cases.length);
      relaunch_case(true);

      /** @type {'pass'|'fail'|'skip'|null} */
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
          append_result(resultsFile, {
            case_id: testCase.id, status: 'note', note,
            title: testCase.title, tier: testCase.tier,
          });
          totals.note += 1;
          continue;
        }
        if (Object.hasOwn(responses, answer)) {
          status = /** @type {'pass'|'fail'|'skip'} */ (responses[answer]);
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
      process.stdout.write(`\n${cyan(tier.id)} — ${bold(tier.title)} ${dim(`(${tier.focus})`)}\n`);
      for (const testCase of CASES.filter((item) => item.tier === tier.id)) {
        process.stdout.write(`  ${testCase.id}  ${testCase.title}\n`);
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
    process.stderr.write(`${magenta('browser-policy-wizard:')} ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  });
}
