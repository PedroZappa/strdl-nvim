#!/usr/bin/env node
/**
 * Opt-in diagnostic walk for duplicate completion / hover documentation.
 *
 * Systematically isolates which editor window produces each documentation
 * popup when typing `method(`, including the reported `pianoroll()` case.
 * Each case opens an isolated dev session on a generated self-contained buffer
 * with numbered steps and a `:StrdlDocProbe` Lua probe that snapshots every
 * floating window, popup state and attached LSP client into a local JSONL file.
 * `:StrdlDocClose <winid>` permits A/B isolation of individual windows.
 * No install, download or build happens here. Never called by tests/run.sh,
 * make check, make verify or CI.
 *
 * @module scripts.completion-doc-wizard
 * @see docs/COMPLETION_DOC_MANUAL.md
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
/** Directory holding this walk's JSONL verdict and probe logs. */
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/completion-doc-wizard/results');
/** Protocol version stamped into every appended verdict record. */
export const CHECKLIST_VERSION = 'strdl/completion-doc-wizard/1';

/**
 * Parsed CLI options for the diagnostic walk.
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
 * One verdict record appended to the JSONL log.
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
 * @typedef {object} DocTier
 * @property {string} id - Short tier identifier such as T1 or STRESS.
 * @property {string} title - Human-readable tier title.
 * @property {string} focus - What the tier exercises, shown by --list.
 */

/** Ordered escalation tiers: deterministic baseline first, isolation last. */
/** @type {ReadonlyArray<DocTier>} */
export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline', focus: 'deterministic specs and window inventory' },
  { id: 'T2', title: 'call parens', focus: 'gain( and pianoroll( documentation windows' },
  { id: 'T3', title: 'options blocks', focus: '{} option keys beside method docs' },
  { id: 'T4', title: 'isolation', focus: 'toggle completion sources and close floats' },
  { id: 'STRESS', title: 'stress', focus: 'rapid mixed typing and stale popups' },
]);

/**
 * One case in the diagnostic catalog.
 *
 * @typedef {object} DocCase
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

/** Frozen case catalog; complexity increases strictly across the walk. */
/** @type {ReadonlyArray<DocCase>} */
export const CASES = Object.freeze(/** @type {Array<Partial<DocCase> & Pick<DocCase, 'id'|'tier'|'step'|'complexity'|'title'|'lines'|'steps'|'nvim_commands'|'check'>>} */ ([
  {
    id: 'D001-deterministic-specs', tier: 'T1', step: 1, complexity: 1,
    title: 'completion and paren-doc deterministic specs pass',
    lines: ['note("c4 e4")'],
    steps: [
      'Run the shell command in a separate terminal',
      'Confirm the lsp_spec completion and paren-doc cases pass',
      'Confirm no browser, visible window or install happens',
    ],
    shell_commands: ['NO_COLOR=1 sh tests/run.sh unit'],
    nvim_commands: [],
    check: 'deterministic specs are green; no doc window is opened',
    launch: 'shell',
    command: 'NO_COLOR=1 sh tests/run.sh unit',
  },
  {
    id: 'D002-window-inventory', tier: 'T1', step: 2, complexity: 2,
    title: 'inventory baseline on a plain note call',
    lines: ['note("c4 e4")'],
    steps: [
      'Source the probe file with the nvim command below to install :StrdlDocProbe and :StrdlDocClose',
      'In insert mode after note(, press <C-s> to request signature help; if your terminal swallows <C-s>, leave insert mode and press <leader>si instead. <C-space> only opens completion items',
      'Run :StrdlDocProbe and read the probe JSONL path printed in messages',
      'Confirm the baseline: strudel-lsp-server@1.9.4 has no signature help for bare note(, so no float opens; 0 documentation floats with clients=["strudel_lsp"] is expected. D003 shows a real signature float on gain(',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', '<C-s>', ':StrdlDocProbe'],
    check: 'at most one documentation window appears; 0 floats is expected for note(; probe lists win ids, lines and zindex',
  },
  {
    id: 'D003-gain-call-paren', tier: 'T2', step: 1, complexity: 3,
    title: 'duplicate docs after a gain statement',
    lines: ['note("c4 e4").gain(0.5)'],
    steps: [
      'Place the cursor after gain( and press <C-s> (or <leader>si) to open signature help documentation',
      'Run :StrdlDocProbe and note the count of identical documentation floats',
      'Close one float with :StrdlDocClose <winid> and identify what disappears',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', '<C-s>', ':StrdlDocProbe'],
    check: 'one documentation window remains after () is typed; record both win ids if doubled',
  },
  {
    id: 'D004-pianoroll-call-paren', tier: 'T2', step: 2, complexity: 4,
    title: 'duplicate docs after a pianoroll statement',
    lines: ['note("c4 e4").pianoroll({ labels: 1 })'],
    steps: [
      'Type pianoroll( on a fresh line after this statement and press <C-s> (or <leader>si) for signature help documentation',
      'Run :StrdlDocProbe immediately while two docs are visible',
      'Record the probe path and both window ids in the verdict note',
      'Close each float in turn with :StrdlDocClose <winid> to identify its source',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', '<C-s>', ':StrdlDocProbe'],
    check: 'one documentation window remains; if doubled, probe identifies both windows',
  },
  {
    id: 'D005-options-block', tier: 'T3', step: 1, complexity: 5,
    title: 'options block shows widget option keys below method docs',
    lines: ['note("c4 e4").pianoroll({ labels: 1 })'],
    steps: [
      'Open { inside pianoroll({ and type a partial option key',
      'Confirm the lower popup lists widget option keys for pianoroll',
      'Run :StrdlDocProbe and record which window holds option keys vs method docs',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', ':StrdlDocProbe'],
    check: 'lower popup lists option keys; method docs do not duplicate the option list',
  },
  {
    id: 'D006-stacked-visual-statement', tier: 'T3', step: 2, complexity: 6,
    title: 'call paren following a complete visual statement',
    lines: [
      'note("c4 e4").pianoroll({ labels: 1 })',
      'note("c4 e4")._pianoroll({ cycles: 2 })',
      'note("c4 e4").gain(',
    ],
    steps: [
      'Move to the final line after gain( and press <C-s> (or <leader>si) for signature help documentation',
      'Run :StrdlDocProbe while the doubled doc is visible',
      'Compare float ids and lines with D004',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', '<C-s>', ':StrdlDocProbe'],
    check: 'one documentation window; if doubled, probe distinguishes earlier statement docs',
  },
  {
    id: 'D007-disable-widget-options', tier: 'T4', step: 1, complexity: 7,
    title: 'disable widget option completion before pianoroll(',
    lines: ['note("c4 e4").pianoroll('],
    steps: [
      'Run the config command to disable lsp.completion.widget_options',
      'Type pianoroll( and press <C-s> (or <leader>si) for signature help; run :StrdlDocProbe',
      'Confirm whether the duplicate disappears without widget option completion',
    ],
    nvim_commands: [
      ':lua dofile("__PROBE__")',
      ':lua require("strdl.config").set("lsp.completion.widget_options", false)',
      'i', '<C-s>', ':StrdlDocProbe',
    ],
    check: 'duplicate source identified by comparing with D004',
  },
  {
    id: 'D008-disable-all-completion', tier: 'T4', step: 2, complexity: 8,
    title: 'disable built-in completion sources before pianoroll(',
    lines: ['note("c4 e4").pianoroll('],
    steps: [
      'Run both config commands to disable identifier_trigger and widget_options',
      'Trigger plain <C-x><C-o> completion after pianoroll(, then <C-s> for signature help, and run :StrdlDocProbe',
      'Report whether any duplicate documentation remains with only built-in omnifunc',
    ],
    nvim_commands: [
      ':lua dofile("__PROBE__")',
      ':lua require("strdl.config").set("lsp.completion.identifier_trigger", false)',
      ':lua require("strdl.config").set("lsp.completion.widget_options", false)',
      'i', '<C-x><C-o>', '<C-s>', ':StrdlDocProbe',
    ],
    check: 'isolates whether the duplicate belongs to omnifunc/LSP resolve or another float',
  },
  {
    id: 'D009-rapid-mixed-typing', tier: 'STRESS', step: 1, complexity: 9,
    title: 'rapid mixed () and {} typing with probe snapshots',
    lines: ['note("c4 e4").pianoroll({ labels: 1 })'],
    steps: [
      'Rapidly type gain(, then {, then close both, then pianoroll( and press <C-s> for signature help',
      'Run :StrdlDocProbe and confirm no stale documentation float survives',
      'Record any lingering window ids and their first lines in the verdict note',
    ],
    nvim_commands: [':lua dofile("__PROBE__")', 'i', '<C-s>', ':StrdlDocProbe'],
    check: 'no stale duplicate documentation float remains after rapid typing',
  },
])).map((testCase) => Object.freeze(/** @type {DocCase} */ ({
  shell_commands: [], launch: 'nvim', command: null, ...testCase,
})));

/**
 * Generate the Lua probe installed in each dev session.
 *
 * The probe writes one JSON line per `:StrdlDocProbe` invocation to the path in
 * `STRDL_DOC_PROBE_OUT`, listing every floating window (id, relative, zindex,
 * size, anchor, buffer name, filetype and first lines), popup visibility,
 * `complete_info()` and attached LSP clients. `:StrdlDocClose <winid>` closes
 * one window for A/B isolation.
 *
 * @returns {string} Lua source for the diagnostic probe.
 */
export function doc_probe_lua() {
  return [
    '-- Generated by scripts/completion-doc-wizard.mjs. Do not commit.',
    'local function doc_probe_dump()',
    '  local out = vim.env.STRDL_DOC_PROBE_OUT',
    '  local floats = {}',
    '  for _, win in ipairs(vim.api.nvim_list_wins()) do',
    '    local cfg = vim.api.nvim_win_get_config(win)',
    '    if cfg.relative ~= "" then',
    '      local buf = vim.api.nvim_win_get_buf(win)',
    '      local count = vim.api.nvim_buf_line_count(buf)',
    '      floats[#floats + 1] = {',
    '        win = win, relative = cfg.relative, zindex = cfg.zindex,',
    '        width = cfg.width, height = cfg.height,',
    '        anchor = cfg.anchor and cfg.anchor[1] or vim.NIL,',
    '        buf_name = vim.api.nvim_buf_get_name(buf),',
    '        filetype = vim.bo[buf].filetype,',
    '        lines = vim.api.nvim_buf_get_lines(buf, 0, math.min(count, 12), false),',
    '      }',
    '    end',
    '  end',
    '  local complete = vim.fn.complete_info({ "mode", "items" })',
    '  local clients = {}',
    '  if type(vim.lsp.get_clients) == "function" then',
    '    for _, client in ipairs(vim.lsp.get_clients()) do clients[#clients + 1] = client.name end',
    '  end',
    '  local record = {',
    '    at = os.date("!%Y-%m-%dT%H:%M:%SZ"),',
    '    pumvisible = vim.fn.pumvisible(),',
    '    complete_mode = complete.mode,',
    '    complete_items = type(complete.items) == "table" and #complete.items or 0,',
    '    clients = clients, floats = floats,',
    '  }',
    '  if out and out ~= "" then',
    '    local fh = assert(io.open(out, "a"))',
    '    fh:write(vim.json.encode(record) .. "\\n")',
    '    fh:close()',
    '  end',
    '  print(string.format("[StrdlDocProbe] pumvisible=%s floats=%d -> %s",',
    '    tostring(record.pumvisible), #floats, tostring(out)))',
    'end',
    'vim.api.nvim_create_user_command("StrdlDocProbe", doc_probe_dump, {})',
    'vim.api.nvim_create_user_command("StrdlDocClose", function(opts)',
    '  local id = tonumber(opts.args)',
    '  if id and vim.api.nvim_win_is_valid(id) then vim.api.nvim_win_close(id, true) end',
    'end, { nargs = 1 })',
    'vim.keymap.set("n", "<leader>D", ":StrdlDocProbe<CR>",',
    '  { desc = "Strudel: dump doc window inventory" })',
    '',
  ].join('\n');
}

/**
 * Render one case's self-contained fixture buffer.
 *
 * Replaces `__PROBE__` with the absolute probe Lua path and embeds all
 * instructions as comments. Pure: returns text without writing files.
 *
 * @param {DocCase} testCase - Case to render.
 * @param {string} probePath - Absolute path to the generated probe Lua file.
 * @returns {string} Buffer contents for the generated case file.
 */
export function render_case_buffer(testCase, probePath = '/tmp/strdl-doc-probe.lua') {
  const tier = /** @type {DocTier} */ (TIERS.find((item) => item.id === testCase.tier));
  const commands = [
    '// Commands (run in order):',
    ...testCase.shell_commands.map((command) =>
      `//   shell (separate terminal, not Neovim): ${command}`),
    ...testCase.nvim_commands.map((command) =>
      `//   nvim:  ${command.replaceAll('__PROBE__', probePath)}`),
  ];
  return [
    ...commands,
    '',
    '// COMPLETION DOC WIZARD: no install or download happens here',
    ...testCase.lines,
    '',
    `// @strdl title: Completion doc walk ${testCase.id}`,
    '// @strdl tags: test, completion, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`),
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/COMPLETION_DOC_MANUAL.md',
    '// Focused rerun:',
    `//   shell: node scripts/completion-doc-wizard.mjs --only ${testCase.id} --run`,
    '',
  ].join('\n');
}

/**
 * Print a case's tier, title, commands, steps and check to stdout.
 *
 * Called before launching and again afterwards, because Neovim's alternate
 * screen can erase the first print.
 *
 * @param {DocCase} testCase - Case being shown.
 * @param {number} index - Zero-based position in the selected list.
 * @param {number} total - Number of selected cases.
 * @returns {void}
 * @private
 */
function print_case(testCase, index, total) {
  const tier = /** @type {DocTier} */ (TIERS.find((item) => item.id === testCase.tier));
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const command of testCase.shell_commands) {
    process.stdout.write(`  shell (separate terminal, not Neovim): ${command}\n`);
  }
  for (const command of testCase.nvim_commands) {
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
    'Usage: node scripts/completion-doc-wizard.mjs [options]',
    '',
    'Diagnostic walk for duplicate completion / hover documentation windows,',
    'including the pianoroll() case. Uses a generated :StrdlDocProbe window',
    'inventory and :StrdlDocClose for A/B isolation. Opt-in only: never part of',
    'tests/run.sh, make check, make verify or CI.',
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
    'See docs/COMPLETION_DOC_MANUAL.md for the full procedure.',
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
 * @returns {DocCase[]} Selected cases in catalog order.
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
 * Launch a dev session on a generated case buffer with the probe enabled.
 *
 * @param {DocCase} testCase - Case to launch.
 * @param {string} file - Generated buffer path for Neovim.
 * @param {string} probeOut - Absolute path of the probe JSONL output file.
 * @returns {string|null} Problem description on failure, otherwise null.
 * @private
 */
function launch_case(testCase, file, probeOut) {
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
    env: {
      ...process.env,
      STRDL_SESSION_FILE: file,
      STRDL_ROOT: REPO_ROOT,
      STRDL_DOC_PROBE_OUT: probeOut,
    },
  });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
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
 * Run the interactive completion-doc diagnostic walk.
 *
 * Requires a TTY. Writes the probe and each case buffer into a fresh temp
 * directory, launches Neovim unless --no-launch, prints case details before
 * and after, and prompts for pass/fail/skip/note/relaunch/quit. All verdicts
 * are appended to the JSONL log; the readline interface and temp directory are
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
  const probeOut = join(dirname(resultsFile), `${stamp}-probes.jsonl`);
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
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-doc-wizard-'));
  const probePath = join(work_dir, 'doc-probe.lua');
  writeFileSync(probePath, doc_probe_lua());

  process.stdout.write(`${blue('Completion doc diagnostic:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write(`${cyan('Probe snapshots:')} ${probeOut}\n`);
  process.stdout.write('Tiers escalate from deterministic specs to rapid mixed typing. Do not skip ahead.\n');
  process.stdout.write('Record skip, not fail, for a missing LSP server or dev-session environment.\n');
  process.stdout.write('Case details print before and after each launch. Procedure: docs/COMPLETION_DOC_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase, probePath));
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
        const problem = launch_case(testCase, file, probeOut);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if it is an environment limitation\n`);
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
    process.stderr.write(`${red('completion-doc-wizard:')} ${error instanceof Error ? error.message : String(error)}\n`);
    process.exitCode = 1;
  });
}
