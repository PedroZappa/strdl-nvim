#!/usr/bin/env node
/**
 * Opt-in progressive human parity walk for the inline `_pitchwheel` widget.
 *
 * @module scripts.pitchwheel-parity
 */
// Progressive, human-executed inline pitchwheel parity checks. Each tier adds
// complexity; the last tier is stress. Opt-in only: never called by
// tests/run.sh, make check, make verify, or CI.
// See docs/PITCHWHEEL_PARITY_MANUAL.md for the procedure and result contract.

import { appendFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import readline from 'node:readline/promises';
import { blue, bold, cyan, dim, green, magenta, red, verdict_keys, verdict_prompt, yellow } from './wizard-colors.mjs';

export const REPO_ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
export const RESULTS_DIR = join(REPO_ROOT, 'tests/fixtures/pitchwheel-parity/results');
export const CHECKLIST_VERSION = 'strdl/pitchwheel-parity/1';

export const TIERS = Object.freeze([
  { id: 'T1', title: 'baseline rendering', focus: 'one frame, correct anchor, negative case' },
  { id: 'T2', title: 'single options', focus: 'one pitchwheel setting at a time' },
  { id: 'T3', title: 'option combinations', focus: 'interacting settings on one call' },
  { id: 'T4', title: 'multiple widgets', focus: 'per-line frames, ids, and anchors' },
  { id: 'T5', title: 'edit and lifecycle', focus: 're-evaluation, toggling, and scrolling' },
  { id: 'STRESS', title: 'stress', focus: 'many notes, many widgets, rapid eval, option overload' },
]);

// No gain here: the pinned painter uses gain as globalAlpha, so a quiet gain
// makes notes hard to see. Parity cases are refresh-only by default.
/**
 * Build a refresh-only note pattern for a parity case.
 *
 * @param {string} pattern - Mini-notation fragment.
 * @returns {string} Strudel source for the pattern.
 */
const quiet = (pattern) => `note("${pattern}")`;
/**
 * Build the graphics call for a parity case.
 *
 * @param {string} [options] - Literal option object source.
 * @returns {string} Strudel source for the call.
 */
const call = (options) => (options ? `._pitchwheel(${options})` : '._pitchwheel()');

// complexity is a design annotation for ordering the walk: it must increase
// strictly from the first case to the last. The deterministic catalog test
// checks this so the human run really does escalate.
export const CASES = Object.freeze([
  {
    id: 'N001-empty', tier: 'T1', step: 1, complexity: 1,
    title: 'no graphics call renders nothing',
    lines: [quiet('c4 e4 g4')],
    steps: [
      'Run :StrdlEval and confirm zero inline images appear',
      'Confirm no unavailable-backend notice is shown',
      'Confirm the buffer text is unchanged',
    ],
    check: 'zero frames and no backend notice without a graphics call',
  },
  {
    id: 'N002-baseline', tier: 'T1', step: 2, complexity: 2,
    title: 'one pitchwheel below its source line',
    no_audio: true,
    lines: [quiet('c4 e4 g4 b4') + call()],
    steps: [
      'Run :StrdlEval and confirm one inline PNG below the _pitchwheel line',
      'Confirm the frame is 200x200 with note marks around the circle',
      'Confirm no error notice appeared and no audio grant is needed',
    ],
    check: 'one 200x200 frame, correct anchor, no audio consent needed',
  },

  {
    id: 'N010-hapcircles', tier: 'T2', step: 1, complexity: 3,
    title: 'hapcircles draws a ring per note',
    lines: [quiet('c4 e4 g4') + call('{ hapcircles: 1 }')],
    steps: [
      'Evaluate and compare with N002: each note gets its own small circle',
      'Confirm the frame stays 200x200',
    ],
    check: 'hapcircles reaches the pinned painter',
  },
  {
    id: 'N011-circle', tier: 'T2', step: 2, complexity: 4,
    title: 'circle draws the outer guide ring',
    lines: [quiet('c4 e4 g4') + call('{ circle: 1 }')],
    steps: [
      'Evaluate and confirm one outer ring in addition to the note marks',
      'Confirm no error notice is reported',
    ],
    check: 'circle adds the guide ring',
  },
  {
    id: 'N012-edo', tier: 'T2', step: 3, complexity: 5,
    title: 'edo changes the number of pitch marks',
    lines: [quiet('c4 e4 g4') + call('{ edo: 24 }')],
    steps: [
      'Evaluate and confirm twice as many radial marks as N002',
      'Confirm the frame is not clipped',
    ],
    check: 'edo reaches the painter and stays bounded',
  },
  {
    id: 'N013-root', tier: 'T2', step: 4, complexity: 6,
    title: 'root rotates the pitch reference',
    lines: [quiet('<c4 e4 g4 b4>*2') + call('{ root: 60 }')],
    steps: [
      'Evaluate and compare mark positions with N002',
      'Confirm the marks remain inside the canvas',
    ],
    check: 'root reaches the painter',
  },
  {
    id: 'N014-thickness', tier: 'T2', step: 5, complexity: 7,
    title: 'thickness changes strokes',
    lines: [quiet('c4 e4 g4') + call('{ thickness: 55 }')],
    steps: [
      'Evaluate and confirm the ring strokes are visibly heavier than N002',
      'Confirm the large 55px width renders as it does in the web REPL',
      'Confirm no error notice is reported',
    ],
    check: 'thickness reaches the canvas lineWidth',
  },
  {
    id: 'N015-hapRadius', tier: 'T2', step: 6, complexity: 8,
    title: 'hapRadius changes note mark size',
    lines: [quiet('c4 e4 g4') + call('{ hapRadius: 12 }')],
    steps: [
      'Evaluate and confirm the note marks are larger than N002',
      'Confirm marks stay within the canvas',
    ],
    check: 'hapRadius reaches the painter',
  },
  {
    id: 'N016-mode', tier: 'T2', step: 7, complexity: 9,
    title: 'polygon mode replaces the flake layout',
    lines: [quiet('c4 e4 g4') + call('{ mode: "polygon" }')],
    steps: [
      'Evaluate and confirm the note marks form a polygon layout',
      'Confirm the frame renders without an error',
    ],
    check: 'mode reaches the pinned painter',
  },
  {
    id: 'N017-margin', tier: 'T2', step: 8, complexity: 10,
    title: 'margin shrinks the drawing area',
    lines: [quiet('c4 e4 g4') + call('{ margin: 30 }')],
    steps: [
      'Evaluate and compare the ring radius with N002',
      'Confirm the drawing remains centered',
    ],
    check: 'margin reaches the painter geometry',
  },

  {
    id: 'N020-combo', tier: 'T3', step: 1, complexity: 11,
    title: 'circle and hapcircles together',
    lines: [quiet('c4 e4 g4') + call('{ circle: 1, hapcircles: 1 }')],
    steps: [
      'Evaluate and confirm both the guide ring and per-note circles',
      'Confirm the drawing stays centered in 200x200',
    ],
    check: 'boolean marks compose',
  },
  {
    id: 'N021-all-options', tier: 'T3', step: 2, complexity: 12,
    title: 'every documented option on one call',
    lines: [quiet('<c4 e4 g4 b4>*2') + call('{ hapcircles: 1, circle: 1, edo: 16, root: 60, thickness: 5, hapRadius: 9, mode: "polygon", margin: 12 }')],
    steps: [
      'Evaluate and confirm one frame with no error notice',
      'Confirm the buffer text is unchanged',
    ],
    check: 'all documented pitchwheel settings are accepted together',
  },
  {
    id: 'N022-invalid-values', tier: 'T3', step: 3, complexity: 13,
    title: 'invalid values fall back to painter defaults',
    lines: [quiet('c4 e4 g4') + call('{ edo: 0, root: "x", thickness: -3, hapRadius: null, margin: 999, mode: "wheel", id: 1 }')],
    steps: [
      'Evaluate and confirm a frame renders instead of an error or an empty canvas',
      'Compare with N002 and confirm defaults are used for invalid values',
    ],
    check: 'invalid values are bounded or dropped before the painter',
  },

  {
    id: 'N030-two-wheels', tier: 'T4', step: 1, complexity: 14,
    title: 'two pitchwheels on separate lines',
    lines: [
      quiet('c4 e4') + call(),
      quiet('g4 b4') + call('{ mode: "polygon" }'),
    ],
    steps: [
      'Evaluate and confirm two frames on their own source rows',
      'Confirm each wheel uses its own line pattern',
    ],
    check: 'per-line capture keeps two independent pitchwheels',
  },
  {
    id: 'N031-mixed-widget', tier: 'T4', step: 2, complexity: 15,
    title: 'pitchwheel beside another graphics call',
    lines: [
      quiet('c4 e4') + call(),
      quiet('g4 b4') + '._pianoroll()',
    ],
    steps: [
      'Evaluate and confirm one 200x200 pitchwheel and one piano-roll frame',
      'Confirm both are anchored below their own lines',
    ],
    check: 'mixed widgets do not interfere',
  },
  {
    id: 'N032-repeated', tier: 'T4', step: 3, complexity: 16,
    title: 'the same call repeated keeps distinct keys',
    lines: [
      quiet('c4') + call(),
      quiet('e4') + call(),
    ],
    steps: [
      'Evaluate and confirm two frames with different note marks',
      'Confirm no frame from the first line is reused on the second',
    ],
    check: 'repeated calls keep occurrence-specific frames',
  },

  {
    id: 'N040-reevaluate', tier: 'T5', step: 1, complexity: 17,
    title: 're-evaluation replaces the frame in place',
    lines: [quiet('c4 e4') + call()],
    steps: [
      'Evaluate, edit the note line to "e4 g4", then evaluate again',
      'Confirm the frame updates and no stale image remains',
    ],
    check: 're-evaluation is latest-wins and keeps the anchor',
  },
  {
    id: 'N041-toggle', tier: 'T5', step: 2, complexity: 18,
    title: 'visual toggle clears and restores the frame',
    lines: [quiet('c4 e4') + call()],
    steps: [
      'Run :StrdlVisual off and confirm the frame is removed',
      'Run :StrdlVisual on and :StrdlEval and confirm it returns',
    ],
    check: 'the visual gate controls inline frames only',
  },
  {
    id: 'N042-scroll', tier: 'T5', step: 3, complexity: 19,
    title: 'frames follow their source line when scrolling',
    lines: [
      quiet('c4') + call(),
      quiet('e4') + call(),
      quiet('g4') + call(),
    ],
    steps: [
      'Insert several blank lines above the pattern and re-evaluate',
      'Scroll until the first line leaves the viewport and confirm its frame is hidden',
      'Scroll back and confirm the frame returns at the right row',
    ],
    check: 'source-row anchoring survives edits and scrolling',
  },

  {
    id: 'N050-many-notes', tier: 'STRESS', step: 1, complexity: 20,
    title: 'dense pattern stress',
    lines: [quiet('<c4 e4 g4 b4 c5 e5 g5 b5>*2') + call()],
    steps: [
      'Evaluate and confirm one readable frame with many note marks',
      'Confirm no truncation or canvas error',
    ],
    check: 'dense haps stay bounded and readable',
  },
  {
    id: 'N051-two-options', tier: 'STRESS', step: 2, complexity: 21,
    title: 'two fully configured wheels',
    lines: [
      quiet('c4 e4 g4') + call('{ hapcircles: 1, circle: 1, edo: 24, root: 60, thickness: 5, hapRadius: 9, mode: "polygon", margin: 12 }'),
      quiet('b4 c5 e5') + call('{ hapcircles: 1, edo: 12, thickness: 2, margin: 20 }'),
    ],
    steps: [
      'Evaluate and confirm two distinct frames on their own rows',
      'Confirm neither frame leaks options from the other call',
    ],
    check: 'per-line option objects stay isolated',
  },
  {
    id: 'N052-rapid-eval', tier: 'STRESS', step: 3, complexity: 22,
    title: 'rapid re-evaluation keeps only the latest frame',
    lines: [quiet('c4 e4') + call()],
    steps: [
      'Run :StrdlEval three times in quick succession',
      'Confirm exactly one frame remains and it matches the current buffer',
    ],
    check: 'latest-wins coalescing survives rapid evaluation',
  },
  {
    id: 'N053-option-stress', tier: 'STRESS', step: 4, complexity: 23,
    title: 'all options with edits and scrolling',
    lines: [
      quiet('c4 e4 g4 b4') + call('{ hapcircles: 1, circle: 1, edo: 24, root: 60, thickness: 5, hapRadius: 9, mode: "polygon", margin: 12 }'),
      quiet('c5 e5 g5') + call(),
    ],
    steps: [
      'Evaluate, edit both option objects, and re-evaluate three times',
      'Scroll past both lines and back; confirm frames return on their own rows',
      'Confirm no stale frame, ghost, or evaluation error survives',
    ],
    check: 'full option set, edits and scrolling stay stable',
  },

]);

/**
 * Render the Strudel buffer for one parity case.
 *
 * @private
 */
export function render_case_buffer(testCase) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  const steps = testCase.steps.map((step, index) => `//   ${index + 1}. ${step}`);
  return [
    ...testCase.lines,
    '',

    `// @strdl title: Pitchwheel parity ${testCase.id}`,
    '// @strdl tags: test, spiral, manual',
    `// @strdl description: ${testCase.title}`,
    `// CASE ${testCase.id} — ${testCase.title}`,
    `// Tier ${testCase.tier} (${tier.title}, complexity ${testCase.complexity})`,
    '// Manual test sequence:',
    ...steps,
    `// Check: ${testCase.check}`,
    '// Full procedure: docs/PITCHWHEEL_PARITY_MANUAL.md',
    '// Commands to test this buffer:',
    '//   :StrdlEval            re-evaluate this buffer (the wizard already did once)',
    '//   :StrdlStart           start a set only for the live rotation case',
    '//   :StrdlVisual off      clear inline frames',
    '//   :StrdlVisual on       restore inline frames',
    '//   :StrdlEval            re-evaluate after toggling',
    '//   :checkhealth strdl    confirm Neovim 0.13+, vim.ui.img and terminal support',
    '//   :q                    return to the wizard; record pass/fail/skip/note',
    `//   shell: node scripts/pitchwheel-parity.mjs --only ${testCase.id} --run`,
    '//          (focused rerun of this exact buffer)',
    '// Return with :q when done, then record the result in the wizard.',
    '',

  ].join('\n');
}

/**
 * Print one case id, steps and check criterion.
 *
 * @private
 */
function print_case(testCase, index, total) {
  const tier = TIERS.find((item) => item.id === testCase.tier);
  process.stdout.write(`\n${bold(`[${index + 1}/${total}]`)} ${blue(`Tier ${testCase.tier} — ${tier.title}`)}: ${cyan(testCase.id)} — ${testCase.title}\n`);
  for (const step of testCase.steps) {
    process.stdout.write(`  ${step}\n`);
  }
  process.stdout.write(`  ${yellow('CHECK:')} ${testCase.check}\n`);
}

/**
 * Parse CLI flags for the parity wizard.
 *
 * @private
 */
function parse_args(argv) {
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
 * Return the CLI help text.
 *
 * @private
 */
function usage() {
  return [
    'Usage: node scripts/pitchwheel-parity.mjs [options]',
    '',
    'Progressive, human-executed inline _pitchwheel parity checks. Tiers T1..T5 add',
    'complexity one step at a time; STRESS runs last. Opt-in only: never part of',
    'tests/run.sh, make check, make verify, or CI.',
    '',
    '  --run               interactive wizard (default action with no flags)',
    '  --list              list cases grouped by tier',
    '  --no-launch         record responses without opening Neovim',
    '  --resume            skip cases already passed in the latest result log',
    '  --only <id>         restrict to one case id (or id substring)',
    '  --tier <id>         restrict to one tier (T1..T5 or STRESS)',
    '  --stress            shorthand for --tier STRESS',
    '  --results <path>    result JSONL path (default: timestamped local file)',
    '  -h, --help          show this help',
    '',
    'Responses: [p]ass, [f]ail, [s]kip, [n]ote, [r]elaunch, [q]uit.',
    'See docs/PITCHWHEEL_PARITY_MANUAL.md for the full procedure.',
  ].join('\n');
}

/**
 * Open the isolated visual session for a case.
 *
 * Audio consent is granted by default; a case with `no_audio` opts out so its
 * baseline check stays valid.
 *
 * @private
 */
function launch_neovim(testCase, file) {
  const script = join(REPO_ROOT, 'scripts/visual-session.sh');
  const env = {
    ...process.env,
    STRDL_VISUAL_CASE: testCase.id,
    STRDL_VISUAL_FILE: file,
    STRDL_VISUAL_AUDIO: testCase.no_audio ? '0' : '1',
  };
  const result = spawnSync('sh', [script], { env, stdio: 'inherit' });
  if (result.error) return `launch failed: ${result.error.message}`;
  if (result.status !== 0) return `Neovim exited with status ${result.status}`;
  return null;
}

/**
 * List saved result logs, oldest first.
 *
 * @private
 */
export function result_files() {
  if (!existsSync(RESULTS_DIR)) return [];
  return readdirSync(RESULTS_DIR)
    .filter((name) => name.endsWith('.jsonl'))
    .sort()
    .map((name) => join(RESULTS_DIR, name));
}

/**
 * Append one JSONL verdict record.
 *
 * @private
 */
export function append_result(file, record) {
  mkdirSync(dirname(file), { recursive: true });
  appendFileSync(file, `${JSON.stringify({ version: CHECKLIST_VERSION, at: new Date().toISOString(), ...record })}\n`);
}

/**
 * Filter the catalog by id, tier, stress or resume.
 *
 * @private
 */
export function select_cases(options, passed = new Set()) {
  let cases = CASES;
  if (options.only) {
    cases = cases.filter((testCase) => testCase.id.includes(options.only));
    if (cases.length === 0) throw new Error(`no case matches --only ${options.only}`);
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
 * Print the final verdict counts and result path.
 *
 * @private
 */
function summarize(totals, failures, resultsFile) {
  process.stdout.write(`\n${bold('Result:')} ${green(`${totals.pass} pass`)}, ${red(`${totals.fail} fail`)}, ${yellow(`${totals.skip} skip`)}, ${magenta(`${totals.note} note`)}\n`);
  if (failures.length > 0) process.stdout.write(`${red('Failures:')} ${failures.join(', ')}\n`);
  process.stdout.write(`${dim('Saved:')} ${resultsFile}\n`);
}

/**
 * Run the interactive parity walk.
 *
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
  const responses = { p: 'pass', pass: 'pass', f: 'fail', fail: 'fail', s: 'skip', skip: 'skip' };
  const totals = { pass: 0, fail: 0, skip: 0, note: 0 };
  const failures = [];
  const work_dir = mkdtempSync(join(tmpdir(), 'strdl-pitchwheel-parity-'));

  process.stdout.write(`${blue('Pitchwheel parity walk:')} ${cases.length} case(s)\n`);
  process.stdout.write(`${cyan('Results:')} ${resultsFile}\n`);
  process.stdout.write('Tiers escalate from a baseline frame to stress. Do not skip ahead.\n');
  process.stdout.write('Audio is granted by default; the baseline case opts out of audio consent.\n');
  process.stdout.write('Case details print before Neovim opens, then repeat after it closes.\n');
  process.stdout.write('Then record the result. Procedure: docs/PITCHWHEEL_PARITY_MANUAL.md\n\n');

  try {
    for (const [index, testCase] of cases.entries()) {
      const file = join(work_dir, `${testCase.id}.strudel`);
      writeFileSync(file, render_case_buffer(testCase));
      const relaunch_case = (initial = false) => {
        if (options.noLaunch) {
          if (!initial) {
            process.stdout.write(dim('  --no-launch: case details repeated instead of opening Neovim.\n'));
            print_case(testCase, index, cases.length);
          }
          return;
        }
        const problem = launch_neovim(testCase, file);
        if (problem) process.stdout.write(`  ${yellow('WARN:')}  ${problem}; record skip if unrelated to the visual\n`);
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
 * Dispatch CLI options to listing or the wizard.
 *
 * @private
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
  return wizard(options);
}

const invokedDirectly = process.argv[1]
  && import.meta.url === pathToFileURL(resolve(process.argv[1])).href;
if (invokedDirectly) {
  main(process.argv.slice(2)).catch((error) => {
    process.stderr.write(`ERROR: ${error.message}\n`);
    process.exitCode = 1;
  });
}
